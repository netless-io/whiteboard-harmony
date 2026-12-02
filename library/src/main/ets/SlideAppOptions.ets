import { SlideAppOptions, SlideFixedFrameSize } from './WhiteboardOptions';

function validateBoolean(value: boolean | undefined, key: string): void {
  if (value != undefined && typeof value !== 'boolean') {
    throw new TypeError('slideAppOptions.' + key + ' must be a boolean');
  }
}

function validateInteger(value: number | undefined, minimum: number, maximum: number, key: string): void {
  if (value != undefined && (typeof value !== 'number' || !Number.isSafeInteger(value) || value < minimum || value > maximum)) {
    throw new RangeError('slideAppOptions.' + key + ' must be an integer from ' + minimum + ' to ' + maximum);
  }
}

/** Snapshot only JSON configuration. Callback objects never enter SDK serialization. */
export function copySlideAppOptions(options?: SlideAppOptions): SlideAppOptions {
  if (!options) return {};
  validateBoolean(options.resize, 'resize');
  validateBoolean(options.disableClickDebounce, 'disableClickDebounce');
  validateBoolean(options.enableTracking, 'enableTracking');
  validateBoolean(options.enableAutoForward, 'enableAutoForward');
  validateBoolean(options.antialias, 'antialias');
  validateBoolean(options.autoFPS, 'autoFPS');
  validateBoolean(options.autoResolution, 'autoResolution');
  validateBoolean(options.enableNvidiaDetect, 'enableNvidiaDetect');
  validateBoolean(options.enableWebAudio, 'enableWebAudio');
  validateBoolean(options.useLocalCache, 'useLocalCache');
  validateBoolean(options.skipActionWhenFrozen, 'skipActionWhenFrozen');
  validateBoolean(options.justSildeReadonly, 'justSildeReadonly');
  validateBoolean(options.enableHotKey, 'enableHotKey');
  validateInteger(options.transitionResolutionLevel, 0, 4, 'transitionResolutionLevel');
  validateInteger(options.localGifMaxCompressedBytes, 1, 9007199254740991, 'localGifMaxCompressedBytes');
  validateInteger(options.localGifMaxWorkingSetBytes, 1, 9007199254740991, 'localGifMaxWorkingSetBytes');
  validateInteger(options.resourceTimeout, 1, 2147483647, 'resourceTimeout');
  validateInteger(options.setupReadyTimeout, 0, 2147483647, 'setupReadyTimeout');
  let fixedFrameSize: SlideFixedFrameSize | undefined = undefined;
  if (options.fixedFrameSize != undefined) {
    const width: number = options.fixedFrameSize.width;
    const height: number = options.fixedFrameSize.height;
    if (typeof width !== 'number' || typeof height !== 'number' ||
      !Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
      throw new RangeError('slideAppOptions.fixedFrameSize requires positive finite width and height in CSS pixels');
    }
    fixedFrameSize = { width: width, height: height };
  }
  return {
    enableSharedMediaVolume: options.enableSharedMediaVolume ?? undefined,
    showRenderError: options.showRenderError ?? undefined,
    debug: options.debug ?? undefined,
    resourceMaxRetries: options.resourceMaxRetries ?? undefined,
    forceCanvas: options.forceCanvas ?? undefined,
    bgColor: options.bgColor ?? undefined,
    invisibleBehavior: options.invisibleBehavior ?? undefined,
    enableScale: options.enableScale ?? undefined,
    resolution: options.resolution ?? undefined,
    maxResolutionLevel: options.maxResolutionLevel ?? undefined,
    minFPS: options.minFPS ?? undefined,
    maxFPS: options.maxFPS ?? undefined,
    enableGlobalClick: options.enableGlobalClick ?? undefined,
    syncEventQueuePolicy: options.syncEventQueuePolicy ?? undefined,
    navigationButtonMode: options.navigationButtonMode ?? undefined,
    resize: options.resize ?? undefined,
    disableClickDebounce: options.disableClickDebounce ?? undefined,
    enableTracking: options.enableTracking ?? undefined,
    enableAutoForward: options.enableAutoForward ?? undefined,
    antialias: options.antialias ?? undefined,
    autoFPS: options.autoFPS ?? undefined,
    autoResolution: options.autoResolution ?? undefined,
    enableNvidiaDetect: options.enableNvidiaDetect ?? undefined,
    enableWebAudio: options.enableWebAudio ?? undefined,
    useLocalCache: options.useLocalCache ?? undefined,
    skipActionWhenFrozen: options.skipActionWhenFrozen ?? undefined,
    justSildeReadonly: options.justSildeReadonly ?? undefined,
    enableHotKey: options.enableHotKey ?? undefined,
    transitionResolutionLevel: options.transitionResolutionLevel ?? undefined,
    localGifMaxCompressedBytes: options.localGifMaxCompressedBytes ?? undefined,
    localGifMaxWorkingSetBytes: options.localGifMaxWorkingSetBytes ?? undefined,
    resourceTimeout: options.resourceTimeout ?? undefined,
    setupReadyTimeout: options.setupReadyTimeout ?? undefined,
    fixedFrameSize: fixedFrameSize,
  };
}
