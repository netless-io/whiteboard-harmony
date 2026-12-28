import { Logger } from './Logger';
import { RoomOptions, SdkOptions, PreparationInfo } from './WhiteboardOptions';
import { util } from '@kit.ArkTS';
import { WhitePreloadResult } from './WhiteboardCallbacks';
import { SlideDiagnostics, SlideDiagnosticRequest } from './SlideDiagnostics';

export interface SlideControlMessage {
  type: string;
  volume?: number;
  slideId?: string;
  recoverBy?: string;
  payload?: SlideRecoveryPayload;
}
interface SlideRecoveryPayload { slideIndex: number; }

interface NativeJoinRoomOptions extends RoomOptions {
  __nativeTags?: Record<string, string>;
}

export class LifecycleScope {
  documentId: string = '';
  generation: number = 0;
}
class LifecycleMarker { __whiteScope: LifecycleScope = new LifecycleScope(); }
class LifecycleEnvelope { scope: LifecycleScope = new LifecycleScope(); value?: ESObject; }
class LifecycleState { state: string = ''; }
class LifecycleDocument { documentId: string = ''; supportsIllusionQueueLength?: boolean; }
class LifecycleErrorInfo { message: string = ''; code?: string; }
class LifecycleErrorResult { __error: LifecycleErrorInfo = new LifecycleErrorInfo(); }
class NativeCompletionHandler {
  complete: (result: ESObject) => void;
  constructor(complete: (result: ESObject) => void) { this.complete = complete; }
}
class Replacement {
  host: DsBridge;
  key: string;
  ready: Callback<object>;
  waiting: boolean = true;
  constructor(host: DsBridge, key: string, ready: Callback<object>) { this.host = host; this.key = key; this.ready = ready; }
}


export class DsBridge {
  private static readonly LOG_TAG = "DsBridge";
  private namespaceInterfaces: Map<string, object> = new Map<string, object>();
  private webView: WebviewController;
  private dsInitBridge: DsInitBridge;
  private scope: LifecycleScope = new LifecycleScope();
  private state: string = 'idle';
  private initialized: boolean = false;
  private supportsIllusionQueueLength: boolean = false;
  private invalid: boolean = false;
  private destroyed: boolean = false;
  private navigationInvalid: boolean = false;
  private recoverDocument?: () => void;
  private joinDeadline?: number;
  private leaveDeadline?: number;
  private pending?: Callback<object>;
  private ready: (() => void)[] = [];
  private closeCallbacks?: Callback<object>[];
  private closeResult?: object;
  private static owners: Map<string, DsBridge> = new Map<string, DsBridge>();
  private static replacements: Map<string, Replacement> = new Map<string, Replacement>();
  private replacement?: Replacement;
  private admissionEpoch: number = 0;
  private identity?: string;
  private sdkOptions?: object;
  private viewId: string = util.generateRandomUUID();
  private preparedKey: string = '';
  private preparingKey: string = '';
  private preparationEpoch: number = 0;
  private preparationWaiters?: Callback<object>[];
  private setupCount: number = 0;
  private preparationStarted: number = 0;
  private preparationElapsed: number = 0;
  private preloadCallback?: (result: WhitePreloadResult) => void;
  private preloadResult?: WhitePreloadResult;
  private preloadEpoch: number = 0;
  private preloadObserved: boolean = false;
  private preloadDelivered: boolean = false;
  private slideDiagnostics?: SlideDiagnostics;
  private slideSyncRecoveries: Map<string, Callback<object>> = new Map<string, Callback<object>>();

  setDocumentRecovery(action: () => void): void { this.recoverDocument = action; }
  private recoverNavigation(): void {
    if (!this.navigationInvalid || this.destroyed) return;
    this.navigationInvalid = false; this.invalid = false;
    this.slideDiagnostics?.reset();
    if (this.identity && DsBridge.owners.get(this.identity) === this) DsBridge.owners.delete(this.identity);
    this.identity = undefined;
    this.scope.documentId = ''; this.supportsIllusionQueueLength = false; this.scope.generation++;
    this.state = 'idle'; this.initialized = false;
    this.closeResult = undefined; this.closeCallbacks = undefined; this.ready = [];
    this.cancelPreparation(); this.dsInitBridge.invalidate();
    this.recoverDocument?.();
  }

  setPreloadCallback(callback?: (result: WhitePreloadResult) => void): void {
    this.preloadCallback = callback;
    setTimeout(() => this.deliverPreloadResult(), 0);
  }
  private deliverPreloadResult(): void {
    if (this.invalid || !this.preparedKey || this.preloadDelivered || !this.preloadResult || !this.preloadCallback) return;
    this.preloadDelivered = true;
    try { this.preloadCallback(this.preloadResult); }
    catch (_) { Logger.error('onPreloadStateChange callback failed'); }
  }
  private observePreload(): void {
    if (!this.sdkOptions) return;
    const options: SdkOptions = this.sdkOptions as SdkOptions;
    const optional: boolean = options.enableModelPreload === true || options.dynamicConfig != undefined ||
      (options.preloadBuiltinApps !== undefined && options.preloadBuiltinApps.length > 0) ||
      (options.enableAppliancePlugin === true && options.enablePreLoadAppliancePlugin === true);
    if (!optional || this.preloadObserved || !this.preparedKey) return;
    this.preloadObserved = true;
    const epoch: number = this.preloadEpoch;
    const key: string = this.preparedKey;
    const document: string = this.scope.documentId;
    const marker: LifecycleMarker = new LifecycleMarker(); marker.__whiteScope.documentId = document;
    this.dsInitBridge.callHandler('sdk.observePreload', [marker, this.sdkOptions], (result: object) => {
      const envelope: LifecycleEnvelope = result as LifecycleEnvelope;
      if (this.invalid || epoch !== this.preloadEpoch || key !== this.preparedKey ||
        !envelope.scope || envelope.scope.documentId !== document || this.scope.documentId !== document || envelope.scope.generation !== 0) return;
      try {
        const value: WhitePreloadResult = JSON.parse(envelope.value as string) as WhitePreloadResult;
        if (typeof value.message !== 'string' || !((value.state === 'success' && value.message === '') ||
          (value.state === 'warn' && value.message.trim().length > 0))) return;
        this.preloadResult = value;
        setTimeout(() => { if (epoch === this.preloadEpoch) this.deliverPreloadResult(); }, 0);
      } catch (_) { Logger.error('Invalid preload completion payload'); }
    });
  }

  preparationInfo(): PreparationInfo {
    return { ready: !this.invalid && this.preparedKey.length > 0, viewId: this.viewId,
      documentId: this.scope.documentId, setupCount: this.setupCount, elapsedMs: this.preparationElapsed,
      generation: this.scope.generation, roomState: this.state };
  }
  logPreload(event: string): void {
    Logger.info('WhitePreload ' + event + ' ' + JSON.stringify(this.preparationInfo()));
  }
  private finishPreparation(value: object): void {
    const callbacks = this.preparationWaiters;
    this.preparationWaiters = undefined; this.preparationEpoch++;
    if (!callbacks) return;
    this.preparedKey = this.isError(value) ? '' : this.preparingKey;
    this.preparationElapsed = new Date().getTime() - this.preparationStarted;
    this.logPreload(this.isError(value) ? 'prepare_failed' : 'prepare_ready');
    if (!this.isError(value)) this.observePreload();
    callbacks.forEach((callback: Callback<object>) => callback(value));
  }
  cancelPreparation(): void {
    this.preloadEpoch++; this.preloadResult = undefined; this.preloadObserved = false; this.preloadDelivered = false;
    this.preparedKey = '';
    this.finishPreparation(this.error('Cancelled'));
  }
  /** Local document/JS SDK readiness only; no Room, socket or first-frame guarantee. */
  prepareInBackground(sdkOptions: object): void {
    this.prepareConfiguration(sdkOptions, 0, (value: object) => {
      if (this.isError(value)) Logger.error('Background SDK preparation failed');
    }, false);
  }
  prepare(sdkOptions: object, timeoutMs: number, callback: Callback<object>): void {
    if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) { callback(this.error('InvalidPreparationOptions')); return; }
    this.prepareConfiguration(sdkOptions, timeoutMs, callback, false);
  }
  private prepareConfiguration(sdkOptions: object, timeoutMs: number, callback: Callback<object>, admitted: boolean): void {
    this.recoverNavigation();
    if (this.invalid || !Number.isFinite(timeoutMs) || timeoutMs < 0) {
      callback(this.error(this.invalid ? 'HostInvalid' : 'InvalidPreparationOptions')); return;
    }
    const snapshot: object = JSON.parse(JSON.stringify(sdkOptions)) as object;
    const key: string = JSON.stringify(snapshot, (_name: string, value: ESObject): ESObject => {
      if (!value || typeof value !== 'object' || Array.isArray(value)) return value;
      const fields: Record<string, ESObject> = value as Record<string, ESObject>;
      const sorted: Record<string, ESObject> = {};
      Object.keys(fields).sort().forEach((name: string) => { sorted[name] = fields[name]; });
      return sorted;
    });
    if (key === this.preparedKey) { this.logPreload('prepare_cache_hit'); callback('{}' as ESObject); return; }
    if ((this.state === 'joining' && key !== this.preparingKey && !admitted) || this.state === 'active' || this.state === 'closing' || this.state === 'blocked') { callback(this.error('Busy')); return; }
    if (key !== this.preparingKey) this.cancelPreparation();
    const starting: boolean = !this.preparationWaiters;
    if (starting) {
      this.preparedKey = ''; this.preparingKey = key; this.preparationWaiters = [];
      this.preparationStarted = new Date().getTime(); this.preparationEpoch++;
    }
    this.preparationWaiters?.push(callback);
    const epoch: number = this.preparationEpoch;
    if (timeoutMs > 0) setTimeout(() => {
      if (epoch === this.preparationEpoch && this.preparationWaiters) this.finishPreparation(this.error('PrepareTimeout'));
    }, timeoutMs);
    if (!starting) return;
    this.sdkOptions = snapshot; this.initialized = true; this.logPreload('prepare_start');
    const setup = (): void => {
      if (this.invalid || epoch !== this.preparationEpoch || !this.preparationWaiters) return;
      this.setupCount++;
      // Generation zero is document-scoped; preparation does not own a Room generation.
      const marker: LifecycleMarker = new LifecycleMarker(); marker.__whiteScope.documentId = this.scope.documentId;
      this.dsInitBridge.callHandler('sdk.newWhiteSdk', [marker, snapshot], (result: object) => {
        if (this.invalid || epoch !== this.preparationEpoch || !this.preparationWaiters) return;
        const envelope: LifecycleEnvelope = result as LifecycleEnvelope;
        if (!envelope.scope || envelope.scope.documentId !== this.scope.documentId || envelope.scope.generation !== 0) {
          this.finishPreparation(this.error('StaleScope')); return;
        }
        let value: ESObject = envelope.value;
        try {
          if (typeof value !== 'string' || !value.startsWith('{')) value = this.error('InvalidSetupResult');
          else JSON.parse(value as string);
        } catch (_) { value = this.error('InvalidSetupResult'); }
        this.finishPreparation(value);
      });
    };
    if (this.scope.documentId.length > 0) { setup(); return; }
    this.dsInitBridge.callHandler('sdk.getLifecycle', [], (result: object) => {
      if (this.invalid || epoch !== this.preparationEpoch || !this.preparationWaiters) return;
      try {
        const document = JSON.parse((result as LifecycleEnvelope).value as string) as LifecycleDocument;
        if (!document.documentId) { this.finishPreparation(this.error('InvalidHandshake')); return; }
        this.scope.documentId = document.documentId;
        this.supportsIllusionQueueLength = document.supportsIllusionQueueLength === true;
      } catch (_) { this.finishPreparation(this.error('InvalidHandshake')); return; }
      const queued: (() => void)[] = this.ready; this.ready = []; queued.forEach((work: () => void) => work());
      setup();
    });
  }


  constructor(webView: WebviewController) {
    this.webView = webView;
    this.dsInitBridge = new DsInitBridge(this.webView, this)
    this.addJavascriptObject(this.dsInitBridge, "_dsb")
  }

  private printDebugInfo(error: string): void {
    Logger.error(`${DsBridge.LOG_TAG} DEBUG ERR MSG:\n${error.replace(/'/g, "\\'")}`);
  }

  private diagnostics(): SlideDiagnostics {
    if (!this.slideDiagnostics) {
      this.slideDiagnostics = new SlideDiagnostics((request: SlideDiagnosticRequest): Promise<void> => {
        if (this.invalid || this.state !== 'active') return Promise.reject(new Error('StaleScope'));
        return this.webView.runJavaScript(`window.postMessage(${JSON.stringify(request)}, '*');`).then((): void => {});
      }, (resolve: (volume: number) => void, reject: (error: Error) => void): (() => void) | undefined => {
        return this.send('sdk.getSlideVolume', null, (value: object) => {
          try {
            if (typeof value !== 'string') {
              reject(new Error('InvalidSlideVolume'));
              return;
            }
            if (this.isError(value)) {
              reject(new Error((JSON.parse(value) as LifecycleErrorResult).__error.message));
              return;
            }
            const volume = (JSON.parse(value) as Record<string, Object>).volume;
            if (typeof volume !== 'number' || !Number.isFinite(volume) || volume < 0 || volume > 1) {
              reject(new Error('InvalidSlideVolume'));
              return;
            }
            resolve(volume);
          } catch (error) {
            reject(error as Error);
          }
        }, reject);
      });
    }
    return this.slideDiagnostics;
  }

  /** Guard queued JavaScript with the Room generation as well as the Native state. */
  postSlideMessage(message: SlideControlMessage): Promise<void> {
    if (this.invalid || this.state !== 'active') return Promise.reject(new Error('StaleScope'));
    const scope: LifecycleScope = { documentId: this.scope.documentId, generation: this.scope.generation };
    return this.webView.runJavaScript(`window.__whiteRunScoped(${JSON.stringify(scope)},()=>{window.postMessage(${JSON.stringify(message)},'*');return true;})`)
      .then((result: string): void => {
        if (this.invalid || !this.matches(scope) || result !== 'true') throw new Error('StaleScope');
      });
  }

  getSlideVolume(timeoutMs: number): Promise<number> {
    if (this.invalid || this.state !== 'active') return Promise.reject(new Error('StaleScope'));
    return this.diagnostics().getSlideVolume(timeoutMs);
  }

  requestSlideLog(path: string, timeoutMs: number): Promise<boolean> {
    if (this.invalid || this.state !== 'active') return Promise.reject(new Error('StaleScope'));
    return this.diagnostics().requestSlideLog(path, timeoutMs);
  }

  // JSSdk call native entry
  public call(methodName: string, argStr: string): string {
    class Args {
      _dscbstub?: string | null
      data?: string | null
    }

    class Result {
      code: number = 0;
      data?: object
    }

    let error = "Js bridge called, but can't find a corresponding JavascriptInterface object, please check your code!";
    const nameStr = DsBridge.parseNamespace(methodName.trim());
    methodName = nameStr[1];
    const jsb: object | undefined = this.namespaceInterfaces.get(nameStr[0]);
    const ret: Result = { code: -1 };
    if (!jsb) {
      this.printDebugInfo(error + argStr);
      return JSON.stringify(ret);
    }

    let arg: string | null = null;
    let method: Function | undefined;
    let callbackId: string | undefined;
    let callbackScope: LifecycleScope | undefined;

    try {
      const args: Args = JSON.parse(argStr)
      if (typeof args._dscbstub === 'string') callbackId = args._dscbstub;
      if (nameStr[0] === 'rtc' || nameStr[0] === 'pcm') {
        // Existing Android/iOS audio protocols use flat data, including 0 and null.
        // Snapshot the current scope so an async result cannot reach a replacement Room.
        if (this.invalid || (this.state !== 'joining' && this.state !== 'active')) return JSON.stringify(ret);
        callbackScope = { documentId: this.scope.documentId, generation: this.scope.generation };
        arg = args.data ?? null;
      } else if (args.data && nameStr[0] !== '_dsb') {
        const envelope = args.data as ESObject as LifecycleEnvelope;
        if (!this.matches(envelope.scope) || this.invalid) return JSON.stringify(ret);
        const isScopedRoomEvent: boolean = nameStr[0] === 'room' &&
          (nameStr[1] === 'fireIllusionQueuePressure' || nameStr[1] === 'fireActionQueueError' ||
            nameStr[1] === 'fireActionFrameResult' || nameStr[1] === 'fireNoteDrainError' ||
            nameStr[1] === 'fireViewStorageDeleteError');
        if (isScopedRoomEvent && (!envelope.scope || envelope.scope.generation === 0 ||
          this.state === 'idle')) return JSON.stringify(ret);
        const isJoiningOrActiveEvent: boolean = nameStr[0] === 'sdk' &&
          (nameStr[1] === 'roomInitializationProgress' || nameStr[1] === 'slideRenderStart' || nameStr[1] === 'slideRenderEnd');
        if (isJoiningOrActiveEvent &&
          (!envelope.scope || envelope.scope.generation === 0 || (this.state !== 'joining' && this.state !== 'active'))) return JSON.stringify(ret);
        callbackScope = envelope.scope;
        if (nameStr[0] === 'sdk' && nameStr[1] === 'documentNavigating') {
          this.pageBegin(); return JSON.stringify(ret);
        }
        if (nameStr[0] === 'sdk' && nameStr[1] === 'lifecycleState') {
          const next: string = (envelope.value as LifecycleState).state;
          if (next === 'blocked' || (next === 'idle' && this.closeResult !== undefined && !this.isError(this.closeResult))) this.state = next;
          return JSON.stringify(ret);
        }
        arg = envelope.value;
        if (nameStr[0] === 'sdk' && nameStr[1] === 'postMessage') this.slideDiagnostics?.onMessage(arg);
      } else if (args.data) {
        arg = args.data;
      }
    } catch (e) {
      error = `The argument of "${methodName}" must be a JSON object string!`;
      this.printDebugInfo(error);
      console.error(e);
      return JSON.stringify(ret);
    }

    const cls: object = jsb;

    try {
      method = cls[methodName] as Function;
    } catch (ex) {
      this.printDebugInfo(error);
      return JSON.stringify(ret);
    }

    if (!method) {
      error =
        `Not find method "${methodName}" implementation! Please check if the signature or namespace of the method is right.`;
      this.printDebugInfo(error);
      return JSON.stringify(ret);
    }

    try {
      ret.code = 0;
      if (callbackId) {
        const name: string = callbackId;
        const scope: LifecycleScope | undefined = callbackScope;
        let completed: boolean = false;
        const handler = new NativeCompletionHandler((result: ESObject): void => {
          if (completed) return;
          completed = true;
          if (this.invalid || (scope && !this.matches(scope))) return;
          // JSON quoting protects both callback name and result, including URLs with quotes/newlines.
          const key: string = JSON.stringify(name);
          this.webView.runJavaScript(`if(typeof window[${key}]==='function'){const cb=window[${key}];delete window[${key}];cb(${JSON.stringify(result)});}`);
        });
        method(arg, handler);
      } else {
        ret.data = method(arg);
      }
      return JSON.stringify(ret);
    } catch (e) {
      ret.code = -1;
      console.error(e);
      error = `Call failed: The parameter of "${methodName}" in Java is invalid.`;
      this.printDebugInfo(error);
      return JSON.stringify(ret);
    }
  }

  public addJavascriptObject(object: object, namespace: string | null) {
    namespace = namespace || "";
    if (object) {
      this.namespaceInterfaces.set(namespace, object);
    }
  }

  public removeJavascriptObject(namespace: string | null) {
    namespace = namespace || "";
    this.namespaceInterfaces.delete(namespace);
  }

  public static parseNamespace(method: string): [string, string] {
    const pos = method.lastIndexOf('.');
    let namespace = "";
    if (pos !== -1) {
      namespace = method.substring(0, pos);
      method = method.substring(pos + 1);
    }
    return [namespace, method];
  }

  public hasNativeMethod(args: object): boolean {
    interface Args {
      name: string;
      type: string;
    }

    const jsonObject = args as Args;
    const methodName = jsonObject.name.trim();
    const type = jsonObject.type.trim();
    const nameStr = DsBridge.parseNamespace(methodName);
    const jsb = this.namespaceInterfaces.get(nameStr[0]);

    if (jsb) {
      const cls = jsb.constructor;
      let asyn = false;
      let method: Function | undefined;

      try {
        method = cls.prototype[nameStr[1]];
        asyn = true;
      } catch {
        try {
          method = cls.prototype[nameStr[1]];
        } catch {
        }
      }
      if (method) {
        if (
          type === "all" ||
            (asyn && type === "asyn") ||
            (!asyn && type === "syn")
        ) {
          return true;
        }
      }
    }
    return false;
  }

  private matches(scope?: LifecycleScope): boolean {
    return scope !== undefined && scope.documentId === this.scope.documentId &&
      (scope.generation === 0 || scope.generation === this.scope.generation);
  }

  private error(message: string, code?: string): object {
    const result: LifecycleErrorResult = new LifecycleErrorResult();
    result.__error.message = message;
    result.__error.code = code;
    return JSON.stringify(result) as ESObject;
  }

  /** Explicit initialization replaces the previous Room, including a detached component with the same identity. */
  initializeRoom(sdkOptions: object, roomOptions: object, ready: Callback<object>, initializationStartMs: number = Date.now(),
    previousOwner?: DsBridge, onAdmitted?: () => void): boolean {
    this.recoverNavigation();
    this.logPreload('native_join_entry');
    const sdkSnapshot: SdkOptions = JSON.parse(JSON.stringify(sdkOptions)) as SdkOptions;
    const parameters: RoomOptions = JSON.parse(JSON.stringify(roomOptions)) as RoomOptions;
    if (!parameters.uuid || !parameters.roomToken || !parameters.uid) {ready(this.error('InvalidJoinParameters'));return false;}
    this.addNativeTags(parameters as NativeJoinRoomOptions, initializationStartMs);
    const key: string = JSON.stringify([sdkSnapshot.appIdentifier, parameters.uuid, parameters.uid]);
    const admission: number = this.admissionEpoch;
    const previousGeneration = previousOwner?.scope.generation;
    Promise.resolve(true).then(() => {
      if (this.invalid || admission !== this.admissionEpoch) {
        ready(this.error(this.invalid ? 'HostInvalid' : 'Cancelled')); return;
      }
      const request: Replacement = new Replacement(this, key, ready);
      const previous = DsBridge.replacements.get(key);
      const local = this.replacement;
      DsBridge.replacements.set(key, request); this.replacement = request;
      if (previous) previous.host.cancelReplacement(previous);
      if (local && local !== previous) this.cancelReplacement(local);
      const begin = (): void => {
        request.waiting = false; DsBridge.replacements.delete(key); this.replacement = undefined;
        DsBridge.owners.set(key, this); this.identity = key;
        onAdmitted?.();
        this.beginRoom(sdkSnapshot, parameters, ready);
      };
      const closeMatchingOwner = (): void => {
        // Resolve the identity again after closing the Controller's previous host.
        const old = DsBridge.owners.get(key);
        if (old && old !== this) this.closeRoomForReplacement(old, request, begin);
        else begin();
      };
      this.closeRoomForReplacement(this, request, () => {
        if (previousOwner && previousOwner !== this && previousOwner.scope.generation === previousGeneration) {
          this.closeRoomForReplacement(previousOwner, request, closeMatchingOwner);
        } else closeMatchingOwner();
      });
    });
    return true;
  }
  private closeRoomForReplacement(owner: DsBridge, request: Replacement, ready: () => void): void {
    const generation: number = owner.scope.generation;
    owner.closeRoom((result: object) => {
      if (!this.currentReplacement(request)) return;
      if (this.leaveRetainsRoom(result)) { this.finishReplacement(request, result); return; }
      if (this.isError(result)) owner.continueAfterFailedLeave(generation, result);
      if (this.currentReplacement(request)) ready();
    });
  }
  private isError(value: object): boolean { return typeof value === 'string' && (value as string).includes('"__error"'); }
  private leaveRetainsRoom(value: object): boolean {
    if (typeof value !== 'string') return false;
    try {
      const code = (JSON.parse(value as string) as LifecycleErrorResult).__error?.code;
      return code === 'LeavePending' || code === 'LeaveRetryable';
    } catch (_) { return false; }
  }
  private currentReplacement(request: Replacement): boolean {
    return request.waiting && this.replacement === request && DsBridge.replacements.get(request.key) === request;
  }
  private cancelReplacement(request: Replacement): void {
    if (!request.waiting) return;
    request.waiting = false;
    if (DsBridge.replacements.get(request.key) === request) DsBridge.replacements.delete(request.key);
    if (this.replacement === request) this.replacement = undefined;
    request.ready(this.error('Cancelled'));
  }
  private finishReplacement(request: Replacement, error: object): void {
    if (!this.currentReplacement(request)) return;
    request.waiting = false; DsBridge.replacements.delete(request.key); this.replacement = undefined; request.ready(error);
  }
  private beginRoom(sdkOptions: object, roomOptions: object, ready: Callback<object>): void {
    if (this.invalid) { ready(this.error('HostInvalid')); return; }
    this.sdkOptions = sdkOptions;
    this.initialized = true;
    this.state = 'joining';
    this.scope.generation++;
    this.closeResult = undefined; this.closeCallbacks = undefined;
    this.pending = ready;
    const generation: number = this.scope.generation;
    this.joinDeadline = setTimeout(() => {
      if (this.scope.generation !== generation || !this.pending || this.state !== 'joining') return;
      this.state = 'closing'; const pending = this.pending; this.pending = undefined;
      pending(this.error('JoinTimeout'));
      this.cancelPreparation();
      this.closeRoom(() => {});
    }, (roomOptions as RoomOptions).timeout ?? 45000);
    this.prepareConfiguration(sdkOptions, (roomOptions as RoomOptions).timeout ?? 45000, (setupValue: object) => {
      if (this.invalid || generation !== this.scope.generation || !this.pending) return;
      if (this.isError(setupValue)) { this.cancelJoinDeadline(); const pending = this.pending; this.pending = undefined; this.state = 'blocked'; pending(setupValue); return; }
      this.logPreload('join_dispatch');
      this.send('sdk.joinRoom', [roomOptions], (value: object) => {
        if (this.invalid || generation !== this.scope.generation || !this.pending) return;
        this.cancelJoinDeadline();
        const pending = this.pending; this.pending = undefined;
        if (!this.isError(value)) { this.state = 'active'; this.logPreload('room_ready'); }
        else if (this.state !== 'idle' && this.state !== 'closing') this.state = 'blocked';
        pending(value);
      });
    }, true);
  }

  private addNativeTags(parameters: NativeJoinRoomOptions, initializationStartMs: number): void {
    const now: Date = new Date();
    const pad = (value: number): string => value.toString().padStart(2, '0');
    const nativeTags: Record<string, string> = parameters.__nativeTags ?? {};
    nativeTags['traceId'] = util.generateRandomUUID();
    nativeTags['time'] = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())} ${pad(now.getHours())}:${pad(now.getMinutes())}:${pad(now.getSeconds())}`;
    nativeTags['initializationStartMs'] = initializationStartMs.toString();
    parameters.__nativeTags = nativeTags;
  }

  private send(method: string, args: ESObject[] | null, handler?: Callback<object>,
    onDispatchError?: (error: Error) => void): (() => void) | undefined {
    if (this.scope.documentId.length === 0) {
      if (onDispatchError) onDispatchError(new Error('StaleScope'));
      else this.ready.push(() => { this.send(method, args, handler); });
      return undefined;
    }
    const marker: LifecycleMarker = new LifecycleMarker();
    marker.__whiteScope.documentId = this.scope.documentId;
    marker.__whiteScope.generation = this.scope.generation;
    const response: Callback<object> | undefined = handler ? (result: object) => {
      const envelope = result as LifecycleEnvelope;
      if (!this.matches(envelope.scope) || this.invalid) { handler?.(this.error('StaleScope')); return; }
      handler(envelope.value);
    } : undefined;
    return this.dsInitBridge.callHandler(method, [marker, ...(args ?? [])], response, onDispatchError);
  }

  /** Cancel admissions even before their replacement microtask has run. */
  cancelPendingJoins(): void {
    this.slideDiagnostics?.cancel(new Error('Cancelled'));
    this.admissionEpoch++;
    if (this.replacement) this.cancelReplacement(this.replacement);
  }
  leaveRoom(handler: Callback<object>): void {
    this.cancelPendingJoins();
    Promise.resolve(true).then(() => {
      if (this.replacement) this.cancelReplacement(this.replacement);
      this.closeRoom(handler);
    });
  }
  private closeRoom(handler: Callback<object>): void {
    this.slideDiagnostics?.cancel(new Error('Cancelled'));
    if (this.destroyed) { handler('{}' as ESObject); return; }
    if (this.invalid) { handler(this.error('HostInvalid')); return; }
    if (this.closeResult !== undefined) { handler(this.closeResult); return; }
    if (this.closeCallbacks) { this.closeCallbacks.push(handler); return; }
    if (this.state === 'idle') { handler('{}' as ESObject); return; }
    const wasActive = this.state === 'active';
    this.state = 'closing'; this.closeCallbacks = [handler];
    // A reused WebView must not retain recoveries from the Room being closed.
    this.cancelSlideSyncRecoveries('SLIDE_SYNC_RECOVERY_CANCELLED');
    this.cancelJoinDeadline();
    const pending = this.pending; this.pending = undefined; pending?.(this.error('Cancelled'));
    if (pending) this.cancelPreparation();
    const generation: number = this.scope.generation;
    const attempt = this.closeCallbacks;
    this.leaveDeadline = setTimeout(() => {
      if (wasActive) this.reportPendingLeaveTimeout(generation, attempt);
      else this.finishLeave(generation, attempt, this.error('LeaveTimeout'));
    }, 20000);
    try { this.send('sdk.leaveRoom', [], (value: object) => this.finishLeave(generation, attempt, value)); }
    catch (error) { this.finishLeave(generation, attempt, this.error('LeaveFailed')); }
  }
  private reportPendingLeaveTimeout(generation: number, attempt: Callback<object>[]): void {
    if (generation !== this.scope.generation || this.closeCallbacks !== attempt) return;
    this.leaveDeadline = undefined;
    const failure = this.error('LeaveTimeout', 'LeavePending');
    this.closeResult = failure;
    // Keep the transport's original reply handler and notify Native callers once.
    attempt.splice(0).forEach((callback: Callback<object>) => callback(failure));
  }
  private continueAfterFailedLeave(generation: number, result: object): void {
    if (generation !== this.scope.generation) return;
    let message: string = 'LeaveFailed';
    try { if (typeof result === 'string') message = (JSON.parse(result) as LifecycleErrorResult).__error.message; } catch (_) {}
    try { Logger.error('Previous room leave failed; continuing replacement: ' + message); } catch (_) {}
    try { this.send('sdk.continueAfterLeaveFailure', [message]); } catch (_) {}
    if (this.identity && DsBridge.owners.get(this.identity) === this) DsBridge.owners.delete(this.identity);
    this.identity = undefined;
    this.cancelJoinDeadline();
    if (this.leaveDeadline !== undefined) clearTimeout(this.leaveDeadline);
    this.leaveDeadline = undefined;
    this.scope.generation++;
    this.closeResult = undefined;
    this.state = this.invalid ? 'blocked' : 'idle';
  }
  private finishLeave(generation: number, attempt: Callback<object>[], value: object): void {
    if (generation !== this.scope.generation || this.closeCallbacks !== attempt) return;
    if (this.leaveDeadline !== undefined) clearTimeout(this.leaveDeadline);
    this.leaveDeadline = undefined;
    let retryable = false;
    const failure = typeof value === 'string' && (value as string).includes('"__error"');
    if (failure) {
      try { retryable = (JSON.parse(value as string) as LifecycleErrorResult).__error.code === 'LeaveRetryable'; }
      catch (_) {}
    }
    this.closeResult = retryable ? undefined : value;
    this.state = retryable ? 'active' : failure ? 'blocked' : 'idle';
    if (this.state === 'idle' && this.identity && DsBridge.owners.get(this.identity) === this) DsBridge.owners.delete(this.identity);
    const callbacks = this.closeCallbacks; this.closeCallbacks = undefined;
    callbacks?.forEach((callback: Callback<object>) => callback(value));
  }
  invalidate(): void {
    if (this.invalid) return;
    this.invalid = true; this.state = 'blocked'; this.ready = [];
    this.cancelSlideSyncRecoveries('SLIDE_SYNC_RECOVERY_INSTANCE_INVALIDATED');
    this.slideDiagnostics?.cancel(new Error('HostInvalid'));
    this.cancelJoinDeadline();
    if (this.leaveDeadline !== undefined) clearTimeout(this.leaveDeadline);
    this.leaveDeadline = undefined;
    this.admissionEpoch++;
    this.finishPreparation(this.error('HostInvalid')); this.preparedKey = '';
    if (this.replacement) this.finishReplacement(this.replacement, this.error('HostInvalid'));
    const pending = this.pending; this.pending = undefined; pending?.(this.error('HostInvalid'));
    const callbacks = this.closeCallbacks; this.closeCallbacks = undefined;
    callbacks?.forEach((callback: Callback<object>) => callback(this.error('HostInvalid')));
    this.dsInitBridge.invalidate();
  }
  private cancelSlideSyncRecoveries(code: string): void {
    const recoveries: Callback<object>[] = [];
    this.slideSyncRecoveries.forEach((callback: Callback<object>) => { recoveries.push(callback); });
    recoveries.forEach((callback: Callback<object>) =>
      callback(this.error('Slide recovery is no longer active', code)));
  }
  /** The SDK component/renderer is gone; no old JS reply is required. */
  destroy(): void {
    if (this.destroyed) return;
    this.destroyed = true;
    if (this.identity && DsBridge.owners.get(this.identity) === this) DsBridge.owners.delete(this.identity);
    this.identity = undefined;
    const callbacks = this.closeCallbacks; this.closeCallbacks = undefined;
    this.invalidate();
    this.closeResult = '{}' as ESObject;
    callbacks?.forEach((callback: Callback<object>) => callback(this.closeResult!));
  }
  private cancelJoinDeadline(): void {
    if (this.joinDeadline !== undefined) clearTimeout(this.joinDeadline);
    this.joinDeadline = undefined;
  }
  private logNavigationFailure(message: string): void {
    try { Logger.error(message); } catch (_) { /* Host logging must not prevent navigation recovery. */ }
  }
  pageBegin(): boolean {
    if (this.scope.documentId.length === 0 || this.invalid) return false;
    this.navigationInvalid = true;
    if (this.state !== 'idle') {
      try { this.send('sdk.leaveRoom', [], (value: object) => {
        if (this.isError(value)) this.logNavigationFailure('Room close during navigation: ' + String(value));
      }); } catch (_) { this.logNavigationFailure('Room close during navigation failed'); }
      this.logNavigationFailure('Room document navigated; closure unconfirmed, next join will restore the SDK page');
    }
    this.invalidate();
    return false;
  }

  /** A registration belongs to the WebView document and can run before admission. */
  registerApp(params: object, callback: Callback<object>): void {
    if (this.invalid || !this.preparedKey || !this.scope.documentId) {
      callback(this.error('StaleScope'));
      return;
    }
    const marker: LifecycleMarker = new LifecycleMarker();
    const documentId: string = this.scope.documentId;
    marker.__whiteScope.documentId = documentId;
    let timer: number = -1;
    let settled: boolean = false;
    let cancel: (() => void) | undefined;
    const finish = (value: object): void => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      cancel?.();
      callback(value);
    };
    timer = setTimeout(() => finish(this.error('RegisterAppTimeout')), 15000);
    cancel = this.dsInitBridge.callHandler('sdk.registerApp', [marker, params], (result: object) => {
      const envelope: LifecycleEnvelope = result as LifecycleEnvelope;
      if (this.invalid || this.scope.documentId !== documentId ||
        envelope.scope?.documentId !== documentId || envelope.scope.generation !== 0) {
        finish(this.error('StaleScope'));
        return;
      }
      finish(envelope.value as object);
    }, (error: Error) => finish(this.error(error.message)));
  }

  private callSlideSyncRecovery(args: ESObject[] | null, handler: Callback<object>,
    onDispatchError?: (error: Error) => void): void {
    if (this.scope.documentId.length === 0) {
      handler(this.error('StaleScope'));
      return;
    }
    const identifier: string = util.generateRandomUUID();
    let cancel: (() => void) | undefined;
    const complete: Callback<object> = (result: object): void => {
      if (!this.slideSyncRecoveries.delete(identifier)) return;
      cancel?.();
      handler(result);
    };
    const failed = (error: Error): void => {
      if (!this.slideSyncRecoveries.has(identifier)) return;
      if (!onDispatchError) {
        complete(this.error(error.message, 'SLIDE_SYNC_RECOVERY_FAILED'));
        return;
      }
      this.slideSyncRecoveries.delete(identifier);
      cancel?.();
      onDispatchError(error);
    };
    this.slideSyncRecoveries.set(identifier, complete);
    try {
      cancel = this.send('room.recoverSlideSync', args, complete, failed);
      if (!this.slideSyncRecoveries.has(identifier)) cancel?.();
    } catch (error) {
      failed(error as Error);
    }
  }

  callHandler(method: string, args: ESObject[] | null, handler?: Callback<object>,
    onDispatchError?: (error: Error) => void): void {
    if (method === 'sdk.joinRoom' && this.sdkOptions && args?.[0]) {
      this.initializeRoom(this.sdkOptions, args[0] as object, handler ?? (() => {})); return;
    }
    if (method === 'sdk.replayRoom' || method === 'sdk.newWhiteSdk' || method === 'sdk.joinRoom') {
      handler?.(this.error(this.state === 'active' ? 'AlreadyJoined' : 'Busy')); return;
    }
    if (method === 'room.disconnect') { this.leaveRoom(handler ?? (() => {})); return; }
    if (this.invalid || (this.state !== 'active' && this.state !== 'joining')) { handler?.(this.error('StaleScope')); return; }
    if (method === 'room.getIllusionQueueLength') {
      if (this.scope.documentId.length === 0) { handler?.(this.error('StaleScope')); return; }
      if (!this.supportsIllusionQueueLength) { handler?.(this.error('UnsupportedBridgeMethod')); return; }
    }
    if (method === 'room.recoverSlideSync' && handler) {
      this.callSlideSyncRecovery(args, handler, onDispatchError);
      return;
    }
    this.send(method, args, handler, onDispatchError);
  }

}

// 字段约定
class Call {
  callbackId: number;
  data: string;
  method: string;
  onDispatchError?: (error: Error) => void;

  constructor(method: string, id: number, args: object[] = []) {
    this.data = JSON.stringify(args);
    this.callbackId = id;
    this.method = method;
  }
}

// 字段约定
interface CallResponse {
  id: number;
  complete: boolean;
  data: object;
}

export class DsInitBridge {
  dsBridge: DsBridge;
  webController: WebviewController;
  private callID: number = 0;
  private callList: Call[] | null = [];
  private handlerMap: Map<number, Callback<object>> = new Map();

  constructor(webController: WebviewController, dsBridge: DsBridge) {
    this.webController = webController;
    this.dsBridge = dsBridge;
  }

  hasNativeMethod = (obj: object): boolean => this.dsBridge.hasNativeMethod(obj);
  dispatchStartupQueue = (): void => {
    const calls = this.callList;
    while (calls && calls.length > 0 && this.callList === calls) {
      // Remove first: a failure callback can cancel another queued call.
      const call = calls.shift();
      if (!call) continue;
      try {
        this.dispatchJavascriptCall(call);
      } catch (error) {
        this.handlerMap.delete(call.callbackId);
        try { Logger.error('js startup dispatch error', error as Error); } catch (_) {}
      }
    }
    if (this.callList === calls) this.callList = null;
  };
  invalidate(): void { this.callList = []; this.handlerMap.clear(); }
  public dsinit = (): void => {
    this.dispatchStartupQueue();
  };
  private dispatchJavascriptCall = (call: Call): void => {
    const failed = (error: Error): void => {
      if (this.handlerMap.delete(call.callbackId)) call.onDispatchError?.(error);
    };
    try {
      const pending = this.webController.runJavaScript(`window._handleMessageFromNative(${JSON.stringify(call)})`);
      if (call.onDispatchError) pending.catch(failed);
    } catch (error) {
      if (!call.onDispatchError) throw error as Error;
      failed(error as Error);
    }
  };
  public returnValue = (obj: CallResponse): void => {
    const id = obj.id;
    const complete = obj.complete;
    const data = obj.data;

    try {
      const handler = this.handlerMap.get(id);
      if (handler) {
        if (complete) this.handlerMap.delete(id);
        handler(data);
      }
    } catch (e) {
      Logger.error("js callback handle error", e);
    }
  };
  public callHandler = (method: string, args: ESObject[] | null, handler?: Callback<object>,
    onDispatchError?: (error: Error) => void): (() => void) => {
    const call = new Call(method, ++this.callID, args ?? []);
    call.onDispatchError = onDispatchError;

    if (handler) {
      this.handlerMap.set(call.callbackId, handler);
    }

    const cancel = (): void => {
      this.handlerMap.delete(call.callbackId);
      if (this.callList) {
        const index = this.callList.indexOf(call);
        if (index >= 0) this.callList.splice(index, 1);
      }
    };
    try {
      if (this.callList) this.callList.push(call);
      else this.dispatchJavascriptCall(call);
    } catch (error) {
      cancel();
      throw error as Error;
    }
    return cancel;
  };
}
