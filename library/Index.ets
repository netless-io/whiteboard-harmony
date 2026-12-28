export { Whiteboard } from './src/main/ets/Whiteboard'

export {
  ApplianceInitLoadingChangeEvent,
  RoomInitializationProgressEvent,
  IllusionQueuePressureEvent,
  ActionQueueErrorEvent,
  ActionFrameResultEvent,
  NoteDrainErrorEvent,
  ViewStorageDeleteErrorEvent,
  BackgroundImageLoadEvent,
  BackgroundImageSource,
  WhiteboardCallbacks,
  WhitePreloadResult,
} from './src/main/ets/WhiteboardCallbacks'

export { WhiteboardController } from "./src/main/ets/WhiteboardController"

export { SDKError } from "./src/main/ets/SDKError"

export {
  DynamicConfigOptions,
  ActionQueueOptions,
  ApplianceFontFaceOptions,
  ApplianceTextEditorOptions,
  AppliancePencilEraserOptions,
  BuiltinAppPreloadKind,
  AppliancePluginExtrasOptions,
  BackgroundImageLoadOptions,
  HasBackgroundImageParams,
  ReloadBackgroundImageParams,
  ReloadBackgroundImageResult,
  AppliancePluginOptions,
  LocalLogOptions,
  SlideAppOptions,
  SlideFixedFrameSize,
  SlideNavigationButtonMode,
  SlideSyncEventQueuePolicy,
  VersionWorkerBlacklist,
  WhiteboardOptions,
  WhiteboardSdkOptions,
  WhiteboardRoomOptions,
  PreparationInfo,
  WorkerBlacklistByRuntime,
} from "./src/main/ets/WhiteboardOptions"
export { buildRoomOptions, buildSdkOptions } from "./src/main/ets/WhiteboardJoinOptions"

export {
  BroadcastState,
  CameraBound,
  EventEntry,
  GlobalState,
  ImageInformation,
  Region,
  Appliance,
  ShapeType,
  MemberState,
  RoomMember,
  RoomDisconnectError,
  RoomKickedReason,
  RoomPhase,
  RoomState,
  Scene,
  PptPage,
  SlideErrorType,
  SlideListener,
  SlideInvisibleBehavior,
  BuiltinAppOptions,
  PresentationAppOptions,
  PresentationViewport,
  WindowOriginSize,
  PageScaleRange,
  WindowDocsEvent,
  WindowDocsEventOptions,
  WindowDocsEventType,
  WindowPageStateOptions,
  DispatchDocsEventFailureReason,
  DispatchDocsEventAcceptedResult,
  DispatchDocsEventRejectedResult,
  DispatchDocsEventResult,
  UnifiedPageState,
  UnifiedPageStateObservation,
  UnifiedPageStateFailure,
  UnifiedPageStateChange,
  WhiteRegisterAppParams,
  WindowAppParam,
  WindowAppSyncAttrs,
  WindowParams,
  AddPageParam,
  RemovePageParam,
} from "./src/main/ets/Types"

export const VERSION = "0.2.20";

export { SlideAudioEffectBridge, SlideAudioMixerBridge } from './src/main/ets/SlideAudioBridge';
