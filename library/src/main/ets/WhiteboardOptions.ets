import { PresentationAppOptions, Region, WindowParams, SlideInvisibleBehavior } from './Types';
import { BackgroundImageSource, WhiteboardCallbacks } from './WhiteboardCallbacks';

/** Region -> public OSS latest.json URL for Harmony; missing regions/download failures keep local defaults. */
export type DynamicConfigOptions = Record<string, string>;

export type SlideSyncEventQueuePolicy = 'fifo' | 'latest-pending-render';
export type SlideNavigationButtonMode = 'page' | 'step';

/** Fixed Slide frame in Web CSS pixels, not vp. */
export interface SlideFixedFrameSize {
  width: number;
  height: number;
}

export interface SlideAppOptions {
  /** 是否开启 Slide 课件媒体音量共享，默认 false。 */
  enableSharedMediaVolume?: boolean;
  /** 显示 Slide 渲染错误提示。默认 false，与 Android / iOS 一致。 */
  showRenderError?: boolean;
  /** 开启 Slide 调试日志，默认 false。 */
  debug?: boolean;
  /** 最大资源重试次数，默认 3；0 表示不重试。 */
  resourceMaxRetries?: number;
  /** 强制 Canvas 2D 渲染，默认 false。 */
  forceCanvas?: boolean;
  /** 动画背景色，例如 #ffffff。 */
  bgColor?: string;
  /** 隐藏后的行为，默认 frozen。 */
  invisibleBehavior?: SlideInvisibleBehavior;
  /** 是否允许缩放 Slide 内容，默认 false */
  enableScale?: boolean;
  /** 渲染分辨倍率，未设置时由内嵌 Bridge 根据 WebView UA 决定 */
  resolution?: number;
  /** 取值范围 0~4，未设置时由内嵌 Bridge 根据 WebView UA 决定 */
  maxResolutionLevel?: number;
  /** 最小 fps，未设置时由内嵌 Bridge 根据 WebView UA 决定 */
  minFPS?: number;
  /** 最大 fps，未设置时由内嵌 Bridge 根据 WebView UA 决定 */
  maxFPS?: number;
  /** 是否开启全局点击功能，默认 true */
  enableGlobalClick?: boolean;
  /** Slide 同步事件队列策略；未设置时由 Slide 使用 fifo */
  syncEventQueuePolicy?: SlideSyncEventQueuePolicy;
  /** 底部前后导航按钮按页或按动画步骤切换；未设置时按页切换。 */
  navigationButtonMode?: SlideNavigationButtonMode;
  /** 缩放时同步调整分辨率，未设置沿用 Slide 默认 false。 */
  resize?: boolean;
  /** 关闭 300ms 点击防抖，默认 false。 */
  disableClickDebounce?: boolean;
  /** Slide 内置日志追踪，默认 false；不同于 Native 本地日志。 */
  enableTracking?: boolean;
  /** 按 PPT 自动换片时间推进，默认 false。 */
  enableAutoForward?: boolean;
  /** 抗锯齿，默认 true。 */
  antialias?: boolean;
  /** 自动降低 FPS，默认 true。 */
  autoFPS?: boolean;
  /** 自动调整分辨率，默认 true。 */
  autoResolution?: boolean;
  /** 旧版 NVIDIA 兼容选项，默认 false，上游已废弃。 */
  enableNvidiaDetect?: boolean;
  /** Slide 音频播放选项，默认 true。 */
  enableWebAudio?: boolean;
  /** WebView IndexedDB 资源缓存，默认 true。 */
  useLocalCache?: boolean;
  /** 冻结时跳过动作，默认 true。 */
  skipActionWhenFrozen?: boolean;
  /** 仅 Slide 内容只读，默认 false；保留上游参数拼写。 */
  justSildeReadonly?: boolean;
  /** 方向键导航，默认 true。 */
  enableHotKey?: boolean;
  /** 切页截图分辨率等级，0~4。 取值 0…4。 */
  transitionResolutionLevel?: number;
  /** 单 GIF 压缩数据大小上限（bytes），默认 64 MiB。 取值 1…9007199254740991。 */
  localGifMaxCompressedBytes?: number;
  /** 单缓存页 GIF 估算工作集（bytes），非桌面默认 192 MiB。 取值 1…9007199254740991。 */
  localGifMaxWorkingSetBytes?: number;
  /** 单次资源加载超时（ms），默认 15000。 取值 1…2147483647。 */
  resourceTimeout?: number;
  /** 首屏等待阈值（ms），默认 5000；0 为立即触发阈值，lazy host 仍等真实就绪。 取值 0…2147483647。 */
  setupReadyTimeout?: number;
  /** 固定渲染尺寸（CSS px）；未设随容器。 */
  fixedFrameSize?: SlideFixedFrameSize;
}

export interface LocalLogOptions {
  /** 是否开启 WebView 内本地日志。未设置时不启用，需要显式设置为 true。 */
  enabled?: boolean;
  /** 是否触发本地日志上传。该开关仅在 enabled 为 true 时生效，不影响本地日志写入。 */
  enabledUpload?: boolean;
}

export interface LoggerOptions {
  localLog?: LocalLogOptions;
}

export interface BackgroundImageLoadOptions {
  /** 背景图片加载重试次数。-1 表示无限重试（内部映射为 Infinity），取值范围为 -1 或 0~10。 */
  maxRetries?: number;
  /** 背景图片加载超时时间，单位为毫秒，取值范围 1000~120000。 */
  timeoutMs?: number;
  /** 背景图片加载失败后的重试间隔，单位为毫秒，取值范围 0~30000。 */
  retryIntervalMs?: number;
}

export interface ReloadBackgroundImageParams {
  source: BackgroundImageSource;
  viewId: string;
  scenePath?: string;
  url?: string;
}

export interface ReloadBackgroundImageResult {
  accepted: boolean;
  reloadedCount: number;
  reason?: 'viewNotFound' | 'sceneNotFocused' | 'resourceNotFound' | 'alreadyLoading';
}

export interface HasBackgroundImageParams {
  viewId: string;
  scenePath: string;
  imageUrl: string;
  sources: BackgroundImageSource[];
}

export interface ApplianceCursorOptions {
  enable: boolean;
  expirationTime: number;
  syncedLabel?: ApplianceCursorSyncedLabelOptions;
  appearance?: ApplianceCursorAppearanceMap;
}

export interface ApplianceCursorSyncedLabelOptions {
  enableShowName: boolean;
}

export interface ApplianceCursorAppearanceOptions {
  synced?: ApplianceCursorSyncedAppearanceOptions;
}

export interface ApplianceCursorAppearanceMap {
  pencil?: ApplianceCursorAppearanceOptions;
  clicker?: ApplianceCursorAppearanceOptions;
}

export interface ApplianceCursorSyncedAppearanceOptions {
  enableShowName?: boolean;
  images?: ApplianceCursorImagesOptions;
}

export interface ApplianceCursorImagesOptions {
  standardResolution: string;
}

export interface ApplianceSyncOptions {
  interval?: number;
  smoothSync?: boolean;
  perKeyUpdates?: boolean;
  batchRender?: boolean;
  monitorActionQueue?: boolean;
}

export interface AppliancePencilEraserOptions {
  useBitMap?: boolean;
}

export interface ApplianceBezierOptions {
  enable: boolean;
  maxDrawCount: number;
}

/** A downloadable font registered for the WebView and active rendering workers. */
export interface ApplianceFontFaceOptions {
  /** Font family used in the whiteboard's CSS font-family list. */
  fontFamily: string;
  /** URL of the font file. */
  src: string;
}

export interface ApplianceTextEditorOptions {
  showFloatBar?: boolean;
  canSelectorSwitch?: boolean;
  rightBoundBreak?: boolean;
  /** With appliance preloading, configure fonts before initializing the SDK. A prepared snapshot takes precedence over Room options. */
  /** Additional fonts to register. Set WindowParams.overwriteStyles to select a default family. */
  extendFontFaces?: ApplianceFontFaceOptions[];
  /** Font load timeout in milliseconds. Omit to use the Appliance Plugin default. */
  loadFontFacesTimeout?: number;
}

export type VersionWorkerBlacklist = Record<string, number>;

export interface WorkerBlacklistByRuntime {
  androidWebView?: VersionWorkerBlacklist;
  iosWebView?: VersionWorkerBlacklist;
  harmonyArkWeb?: VersionWorkerBlacklist;
  web?: Record<string, VersionWorkerBlacklist>;
}

export interface ApplianceCanvasOptions {
  /** 画布上下文类型，例如 "2d" */
  contextType?: string;
}

export interface AppliancePluginExtrasOptions {
  /** 是否使用 worker，默认 "auto" */
  useWorker?: 'auto' | 'mainThread';
  /** 是否使用简单模式，默认 true */
  useSimple?: boolean;
  /** Coordinate rounding tolerance; 0 disables rounding. Default 0.01 in the supporting plugin. */
  coordinateTolerance?: number;
  pencilEraser?: AppliancePencilEraserOptions;
  /** 是否使用背景 Svg 功能，默认 false */
  useBackgroundThread?: boolean;
  /** 画布配置项 */
  canvasOpt?: ApplianceCanvasOptions;
  cursor?: ApplianceCursorOptions;
  syncOpt?: ApplianceSyncOptions;
  bezier?: ApplianceBezierOptions;
  textEditor?: ApplianceTextEditorOptions;
  /** Allow the ImageBitmap readback fallback used by the Android demo entry. */
  allowImageBitmapFallback?: boolean;
  workerRenderModeBlacklist?: WorkerBlacklistByRuntime;
  workerCanvasContextBlacklist?: WorkerBlacklistByRuntime;
}

export interface AppliancePluginOptions {
  extras?: AppliancePluginExtrasOptions;
}

/**
 * Whiteboard 统一的配置项目
 */
/** Candidate-room configuration contains no room credentials. Keep the actual Web node mounted. */
export type BuiltinAppPreloadKind = 'Slide' | 'Presentation' | 'MediaPlayer' | 'DocsViewer';

export interface WhiteboardSdkOptions {
  appIdentifier: string;
  /** 自定义 API hosts；省略时保留 Web SDK 的默认环境。 */
  apiHosts?: string[];
  /** 提前查询并下载房间模型，默认 false；仅对已完成服务端准备的项目和区域显式开启。 */
  enableModelPreload?: boolean;
  /** SDK 构造时后台准备 App 类。省略或 [] 关闭；只有显式非空列表开启。
   * 不创建实例或加载课件内容，独立于 enableModelPreload。
   */
  preloadBuiltinApps?: BuiltinAppPreloadKind[];
  /** Region used during candidate-room preparation; a Room may override it. */
  region?: Region;
  dynamicConfig?: DynamicConfigOptions;
  userCursor?: boolean;
  useMultiViews?: boolean;
  /** 启用教具功能，默认在入房后初始化，不触发预加载。 */
  enableAppliancePlugin?: boolean;
  /** 显式提前准备教具探针及所需 Worker，默认 false；还需 enableAppliancePlugin 为 true。
   * mainThread 不准备 Worker；useSimple 省略/true 仅 Full，false 为 Full + Sub。
   */
  enablePreLoadAppliancePlugin?: boolean;
  /** SDK 级教具配置。未提前取得配置快照时，Room 可按字段覆盖。
   * 显式预加载取得首次配置快照后，本次 WebView 文档使用该快照。字体列表和加载超时需在 SDK 初始化前配置。
   */
  appliancePluginOptions?: AppliancePluginOptions;
  presentationAppOptions?: PresentationAppOptions;
  slideAppOptions?: SlideAppOptions;
  /** 开启 Slide 资源 URL 异步拦截，默认 false。 */
  enableSlideInterrupterAPI?: boolean;
  localLogOptions?: LocalLogOptions;
  backgroundImageLoadOptions?: BackgroundImageLoadOptions;
}
/** Optional upload scheduling; omission preserves the embedded SDK default. */
export interface ActionQueueOptions {
  enabled?: boolean;
  windowBytes?: number;
  maxBatchDurationMs?: number;
  safetyFactor?: number;
  fixedAllowanceMs?: number;
  responseReserveMs?: number;
  drainTimeoutMs?: number;
}

export interface WhiteboardRoomOptions {
  roomUuid: string;
  roomToken: string;
  uid: string;
  region: Region;
  userPayload?: object;
  writable?: boolean;
  disableCameraTransform?: boolean;
  disableDeviceInputs?: boolean;
  disableOperations?: boolean;
  floatBar?: boolean;
  timeout?: number;
  undoCacheScenesCount?: number;
  windowParams?: WindowParams;
  /** Room 级教具配置。未提前取得配置快照时覆盖 SDK 配置；若已有预加载快照，则沿用快照。 */
  appliancePluginOptions?: AppliancePluginOptions;
  actionQueue?: ActionQueueOptions;
  /** Opt in to per-frame upload results. Disabled by default. */
  enableActionFrameResult?: boolean;
}
/** Existing automatic-join integrations stay source compatible. */
export interface WhiteboardOptions extends WhiteboardSdkOptions, WhiteboardRoomOptions {
  region: Region;
  callbacks?: WhiteboardCallbacks;
}
export interface PreparationInfo {
  ready: boolean;
  viewId: string;
  documentId: string;
  setupCount: number;
  elapsedMs: number;
  generation: number;
  roomState: string;
}

export interface SdkOptions {
  /** Derived from Native callbacks; never serialize the callback objects themselves. */
  enableRtcIntercept?: boolean;
  enableRtcAudioEffectIntercept?: boolean;
  enablePcmDataCallback?: boolean;
  dynamicConfig?: DynamicConfigOptions;
  enableModelPreload?: boolean;
  preloadBuiltinApps?: BuiltinAppPreloadKind[];
  appIdentifier: string;
  apiHosts?: string[];
  region?: Region;
  log: boolean;
  useMultiViews?: boolean;
  userCursor?: boolean;
  disableNewPencilStroke: boolean;
  enableAppliancePlugin?: boolean;
  /** 显式提前准备教具探针及所需 Worker，默认 false；还需 enableAppliancePlugin 为 true。
   * mainThread 不准备 Worker；useSimple 省略/true 仅 Full，false 为 Full + Sub。
   */
  enablePreLoadAppliancePlugin?: boolean;
  appliancePluginOptions?: AppliancePluginOptions;
  presentationAppOptions?: PresentationAppOptions;
  slideAppOptions?: SlideAppOptions;
  enableSlideInterrupterAPI?: boolean;
  loggerOptions?: LoggerOptions;
  backgroundImageLoadOptions?: BackgroundImageLoadOptions;
}

export interface RoomOptions {
  uuid: string;
  roomToken: string;
  uid: string;
  region: Region;
  userPayload?: object;
  isWritable?: boolean;
  disableDeviceInputs?: boolean;
  disableOperations?: boolean;
  floatBar?: boolean;
  disableCameraTransform?: boolean;
  timeout?: number;
  undoCacheScenesCount?: number;
  windowParams?: WindowParams;
  appliancePluginOptions?: AppliancePluginOptions;
  actionQueue?: ActionQueueOptions;
  /** Opt in to per-frame upload results. Disabled by default. */
  enableActionFrameResult?: boolean;
}
