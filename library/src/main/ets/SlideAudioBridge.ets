import { WhiteboardCallbacks } from './WhiteboardCallbacks';
import { Logger } from './Logger';

/** RTC effect methods already exposed by Android AudioEffectBridge / iOS effectMixer. */
export interface SlideAudioEffectBridge {
  getEffectsVolume(): number | Promise<number>;
  setEffectsVolume(volume: number): number | Promise<number>;
  setVolumeOfEffect(soundId: number, volume: number): number | Promise<number>;
  playEffect(soundId: number, filePath: string, loopCount: number, pitch: number, pan: number,
    gain: number, publish: boolean, startPos: number, identifier?: string): number | Promise<number>;
  stopEffect(soundId: number): number | Promise<number>;
  stopAllEffects(): number | Promise<number>;
  preloadEffect(soundId: number, filePath: string, startPos: number): number | Promise<number>;
  unloadEffect(soundId: number): number | Promise<number>;
  pauseEffect(soundId: number): number | Promise<number>;
  pauseAllEffects(): number | Promise<number>;
  resumeEffect(soundId: number): number | Promise<number>;
  resumeAllEffects(): number | Promise<number>;
  getEffectDuration(filePath: string): number | Promise<number>;
  setEffectPosition(soundId: number, pos: number): number | Promise<number>;
  getEffectCurrentPosition(soundId: number): number | Promise<number>;
}

/** Legacy RTC mixing callback interface, matching Android/iOS. Positions are ms. */
export interface SlideAudioMixerBridge {
  startAudioMixing(filePath: string, loopback: boolean, replace: boolean, cycle: number): void;
  stopAudioMixing(): void;
  pauseAudioMixing(): void;
  resumeAudioMixing(): void;
  setAudioMixingPosition(position: number): void;
}

interface NumberCompletion { complete(result: number): void; }
interface EffectVolume { soundId: number; volume: number; }
interface EffectPosition { soundId: number; pos: number; }
interface EffectFile { soundId: number; filePath: string; startPos: number; }
interface EffectPlay extends EffectFile {
  loopCount: number; pitch: number; pan: number; gain: number; publish: boolean; identifier?: string;
}
interface MixingStart { filePath: string; loopback: boolean; replace: boolean; cycle: number; }

/** Adapts the existing rtc.* wire messages; callback objects are never serialized. */
export class SlideRtcJsInterface {
  private callbacks: WhiteboardCallbacks;
  constructor(callbacks: WhiteboardCallbacks) { this.callbacks = callbacks; }

  private number(action: () => number | Promise<number> | undefined, complete: NumberCompletion): void {
    let settled: boolean = false;
    const finish = (value: number): void => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      complete.complete(value);
    };
    const timer: number = setTimeout(() => finish(-1), 15000);
    try {
      Promise.resolve(action()).then((value: number | undefined) => {
        finish(typeof value === 'number' && Number.isFinite(value) ? value : -1);
      }).catch(() => finish(-1));
    } catch (_) { finish(-1); }
  }

  private notify(action: () => void): void {
    try { action(); } catch (_) { Logger.error('Slide RTC mixer callback failed'); }
  }

  getEffectsVolume = (_: object, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.getEffectsVolume(), done);
  };
  setEffectsVolume = (volume: number, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.setEffectsVolume(volume), done);
  };
  setVolumeOfEffect = (params: EffectVolume, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.setVolumeOfEffect(params.soundId, params.volume), done);
  };
  playEffect = (params: EffectPlay, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.playEffect(params.soundId, params.filePath,
      params.loopCount, params.pitch, params.pan, params.gain, params.publish, params.startPos, params.identifier), done);
  };
  stopEffect = (soundId: number, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.stopEffect(soundId), done);
  };
  stopAllEffects = (_: object, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.stopAllEffects(), done);
  };
  preloadEffect = (params: EffectFile, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.preloadEffect(params.soundId, params.filePath, params.startPos), done);
  };
  unloadEffect = (soundId: number, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.unloadEffect(soundId), done);
  };
  pauseEffect = (soundId: number, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.pauseEffect(soundId), done);
  };
  pauseAllEffects = (_: object, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.pauseAllEffects(), done);
  };
  resumeEffect = (soundId: number, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.resumeEffect(soundId), done);
  };
  resumeAllEffects = (_: object, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.resumeAllEffects(), done);
  };
  getEffectDuration = (filePath: string, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.getEffectDuration(filePath), done);
  };
  setEffectPosition = (params: EffectPosition, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.setEffectPosition(params.soundId, params.pos), done);
  };
  getEffectCurrentPosition = (soundId: number, done: NumberCompletion): void => {
    this.number(() => this.callbacks.audioEffectBridge?.getEffectCurrentPosition(soundId), done);
  };
  startAudioMixing = (params: MixingStart): void => {
    this.notify(() => this.callbacks.audioMixerBridge?.startAudioMixing(params.filePath, params.loopback, params.replace, params.cycle));
  };
  stopAudioMixing = (): void => { this.notify(() => this.callbacks.audioMixerBridge?.stopAudioMixing()); };
  pauseAudioMixing = (): void => { this.notify(() => this.callbacks.audioMixerBridge?.pauseAudioMixing()); };
  resumeAudioMixing = (): void => { this.notify(() => this.callbacks.audioMixerBridge?.resumeAudioMixing()); };
  setAudioMixingPosition = (position: number): void => {
    this.notify(() => this.callbacks.audioMixerBridge?.setAudioMixingPosition(position));
  };
}

/** Signed PCM16 samples, mono, nominal 48kHz / 4096 samples, matching iOS PCMProxy. */
export class SlidePcmJsInterface {
  private callbacks: WhiteboardCallbacks;
  constructor(callbacks: WhiteboardCallbacks) { this.callbacks = callbacks; }
  pcmDataUpdate = (samples: number[]): void => {
    if (!Array.isArray(samples) || samples.some((value: number) =>
      typeof value !== 'number' || !Number.isInteger(value) || value < -32768 || value > 32767)) return;
    try { this.callbacks.onPcmDataUpdate?.(samples); }
    catch (_) { Logger.error('Slide PCM callback failed'); }
  };
}
