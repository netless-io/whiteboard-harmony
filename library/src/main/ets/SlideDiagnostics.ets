import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

export class SlideDiagnosticRequest {
  type: string;
  sessionId?: string;
  constructor(type: string, sessionId?: string) {
    this.type = type;
    this.sessionId = sessionId;
  }
}

class VolumeRequest {
  promise?: Promise<number>;
  resolve: (volume: number) => void = () => {};
  reject: (reason: Error) => void = () => {};
  timer?: number;
  settled: boolean = false;
}

class LogRequest {
  sessionId: string;
  path: string;
  file: fileIo.File;
  resolve: (success: boolean) => void;
  reject: (reason: Error) => void;
  timer?: number;
  total?: number;
  chunks: Map<number, string> = new Map<number, string>();
  constructor(sessionId: string, path: string, file: fileIo.File,
    resolve: (success: boolean) => void, reject: (reason: Error) => void) {
    this.sessionId = sessionId;
    this.path = path;
    this.file = file;
    this.resolve = resolve;
    this.reject = reject;
  }
}

/** Native adapter for the Slide message protocol already embedded in all three SDKs. */
export class SlideDiagnostics {
  private send: (request: SlideDiagnosticRequest) => Promise<void>;
  private volume?: VolumeRequest;
  private logs: Map<string, LogRequest> = new Map<string, LogRequest>();

  constructor(send: (request: SlideDiagnosticRequest) => Promise<void>) { this.send = send; }

  getSlideVolume(timeoutMs: number): Promise<number> {
    if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) return Promise.reject(new Error('InvalidSlideTimeout'));
    // The legacy volume response has no request ID. Share an outstanding query;
    // after cancellation/timeout, drain its response before accepting another one.
    if (this.volume) {
      return this.volume.settled ? Promise.reject(new Error('SlideVolumeResponsePending')) : this.volume.promise!;
    }
    const pending = new VolumeRequest();
    const result = new Promise<number>((resolve, reject) => { pending.resolve = resolve; pending.reject = reject; });
    pending.promise = result;
    this.volume = pending;
    pending.timer = setTimeout(() => this.finishVolume(pending, new Error('SlideVolumeTimeout')), timeoutMs);
    try {
      this.send(new SlideDiagnosticRequest('@slide/_get_volume_')).catch((error: Error) => {
        if (this.volume === pending) this.volume = undefined;
        this.finishVolume(pending, error);
      });
    } catch (error) {
      this.volume = undefined;
      this.finishVolume(pending, error as Error);
    }
    return result;
  }

  requestSlideLog(path: string, timeoutMs: number): Promise<boolean> {
    return new Promise<boolean>((resolve, reject) => {
      if (typeof path !== 'string' || path.length === 0) { reject(new Error('InvalidSlideLogPath')); return; }
      if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) { reject(new Error('InvalidSlideTimeout')); return; }
      let busy: boolean = false;
      this.logs.forEach((pending: LogRequest) => { if (pending.path === path) busy = true; });
      if (busy) { reject(new Error('SlideLogPathBusy')); return; }
      let pending: LogRequest;
      try {
        const sessionId = util.generateRandomUUID();
        const file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.APPEND);
        pending = new LogRequest(sessionId, path, file, resolve, reject);
      } catch (error) { reject(new Error('SlideLogOpenFailed: ' + String(error))); return; }
      this.logs.set(pending.sessionId, pending);
      pending.timer = setTimeout(() => this.finishLog(pending, new Error('SlideLogTimeout')), timeoutMs);
      try {
        this.send(new SlideDiagnosticRequest('@slide/_request_log_', pending.sessionId))
          .catch((error: Error) => this.finishLog(pending, error));
      } catch (error) { this.finishLog(pending, error as Error); }
    });
  }

  onMessage(args: ESObject): void {
    let value: Record<string, Object>;
    try {
      value = (typeof args === 'string' ? JSON.parse(args) : args) as Record<string, Object>;
    } catch (_) { return; }
    if (!value || typeof value !== 'object' || Array.isArray(value)) return;
    if (value.type === '@slide/_report_volume_') {
      const pending = this.volume;
      this.volume = undefined;
      if (!pending || pending.settled) return;
      const volume = value.volume;
      if (typeof volume !== 'number' || !Number.isFinite(volume) || volume < 0 || volume > 1) {
        this.finishVolume(pending, new Error('InvalidSlideVolume'));
      } else this.finishVolume(pending, undefined, volume);
    } else if (value.type === '@slide/_report_log_') {
      if (typeof value.sessionId !== 'string') return;
      const pending = this.logs.get(value.sessionId);
      if (!pending) return;
      const index = value.index;
      const total = value.total;
      const log = value.log;
      if (typeof index !== 'number' || !Number.isInteger(index) || index < 0 || index > 2147483647 ||
        typeof total !== 'number' || !Number.isInteger(total) || total < 1 || total > 2147483647 ||
        typeof log !== 'string' || (pending.total !== undefined && pending.total !== total) ||
        (pending.chunks.has(index) && pending.chunks.get(index) !== log)) {
        this.finishLog(pending, new Error('InvalidSlideLogChunk'));
        return;
      }
      pending.total = total;
      pending.chunks.set(index, log);
      if (pending.chunks.size !== total) return;
      // Slide indices are storage keys, not necessarily 1..total. Count distinct
      // chunks and sort their actual indices, including out-of-order responses.
      try {
        const indices = Array.from(pending.chunks.keys()).sort((a: number, b: number) => a - b);
        indices.forEach((key: number) => {
          const bytes = new util.TextEncoder().encodeInto(pending.chunks.get(key)!);
          const buffer = bytes.buffer as ArrayBuffer;
          let offset: number = 0;
          while (offset < buffer.byteLength) {
            const written = fileIo.writeSync(pending.file.fd, buffer.slice(offset));
            if (written <= 0 || written > buffer.byteLength - offset) throw new Error('ShortSlideLogWrite');
            offset += written;
          }
        });
        this.finishLog(pending);
      } catch (error) { this.finishLog(pending, new Error('SlideLogWriteFailed: ' + String(error))); }
    }
  }

  cancel(reason: Error): void {
    if (this.volume) this.finishVolume(this.volume, reason);
    this.logs.forEach((pending: LogRequest) => this.finishLog(pending, reason));
  }

  reset(): void {
    this.cancel(new Error('HostInvalid'));
    this.volume = undefined;
  }

  private finishVolume(pending: VolumeRequest, error?: Error, volume?: number): void {
    if (pending.settled) return;
    pending.settled = true;
    if (pending.timer !== undefined) clearTimeout(pending.timer);
    pending.timer = undefined;
    if (error) pending.reject(error); else pending.resolve(volume!);
  }

  private finishLog(pending: LogRequest, error?: Error): void {
    if (this.logs.get(pending.sessionId) !== pending) return;
    this.logs.delete(pending.sessionId);
    if (pending.timer !== undefined) clearTimeout(pending.timer);
    pending.chunks.clear();
    try { fileIo.closeSync(pending.file); }
    catch (closeError) { if (!error) error = new Error('SlideLogCloseFailed: ' + String(closeError)); }
    if (error) pending.reject(error); else pending.resolve(true);
  }
}
