import { copySlideAppOptions } from './SlideAppOptions';
import { WhiteboardCallbacks } from './WhiteboardCallbacks';
import { RoomOptions, WhiteboardRoomOptions, WhiteboardSdkOptions, SdkOptions, SlideAppOptions } from './WhiteboardOptions';

export function buildRoomOptions(options: WhiteboardRoomOptions): RoomOptions {
  return {
    uuid: options.roomUuid,
    roomToken: options.roomToken,
    region: options.region,
    uid: options.uid,
    userPayload: options.userPayload,
    isWritable: options.writable ?? true,
    disableCameraTransform: options.disableCameraTransform,
    disableDeviceInputs: options.disableDeviceInputs,
    disableOperations: options.disableOperations,
    floatBar: options.floatBar,
    timeout: options.timeout,
    undoCacheScenesCount: options.undoCacheScenesCount,
    windowParams: options.windowParams,
    appliancePluginOptions: options.appliancePluginOptions,
    actionQueue: options.actionQueue === undefined ? undefined : {
      enabled: options.actionQueue.enabled ?? true,
      windowBytes: options.actionQueue.windowBytes,
      maxBatchDurationMs: options.actionQueue.maxBatchDurationMs,
      safetyFactor: options.actionQueue.safetyFactor,
      fixedAllowanceMs: options.actionQueue.fixedAllowanceMs,
      responseReserveMs: options.actionQueue.responseReserveMs,
      drainTimeoutMs: options.actionQueue.drainTimeoutMs,
    },
  };
}

/** Optional host values stay absent, except the shared Native defaults applied below. */
export function buildSdkOptions(options: WhiteboardSdkOptions, callbacks?: WhiteboardCallbacks): SdkOptions {
  const slideAppOptions: SlideAppOptions = copySlideAppOptions(options.slideAppOptions);
  slideAppOptions.showRenderError = options.slideAppOptions?.showRenderError ?? false;
  return {
    appIdentifier: options.appIdentifier,
    apiHosts: options.apiHosts === undefined ? undefined : [...options.apiHosts],
    enableModelPreload: options.enableModelPreload,
    preloadBuiltinApps: options.preloadBuiltinApps === undefined ? undefined : [...options.preloadBuiltinApps],
    region: options.region,
    dynamicConfig: options.dynamicConfig,
    log: true,
    useMultiViews: options.useMultiViews,
    userCursor: options.userCursor,
    disableNewPencilStroke: false,
    enableAppliancePlugin: options.enableAppliancePlugin,
    enableApplianceDiagrams: options.enableApplianceDiagrams,
    enablePreLoadAppliancePlugin: options.enablePreLoadAppliancePlugin,
    appliancePluginOptions: options.appliancePluginOptions,
    presentationAppOptions: options.presentationAppOptions,
    slideAppOptions: slideAppOptions,
    enableSlideInterrupterAPI: options.enableSlideInterrupterAPI,
    enableRtcIntercept: callbacks?.audioMixerBridge !== undefined ? true : undefined,
    enableRtcAudioEffectIntercept: callbacks?.audioEffectBridge !== undefined ? true : undefined,
    enablePcmDataCallback: callbacks?.onPcmDataUpdate !== undefined ? true : undefined,
    loggerOptions: options.localLogOptions ? { localLog: options.localLogOptions } : undefined,
    backgroundImageLoadOptions: options.backgroundImageLoadOptions,
  };
}
