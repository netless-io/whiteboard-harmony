import { SlideAudioEffectBridge, SlideAudioMixerBridge } from './SlideAudioBridge';
import {
  EventEntry,
  RoomDisconnectError,
  RoomKickedReason,
  RoomPhase,
  RoomState,
  UnifiedPageStateChange,
  SlideErrorType,
  SlideListener,
} from './Types';
import { SDKError } from './SDKError';

/** Status values are warning, recovered and session-reset. */
export interface IllusionQueuePressureEvent {
  status: string;
  length: number;
  generation: number;
}

export interface ActionQueueErrorEvent {
  generation: number;
  reason: string;
  message: string;
  frameId?: number;
  requiredScopeCount?: number;
  availableScopeCount?: number;
  networkState?: string;
}

export interface ActionFrameResultEvent {
  generation: number;
  status: string;
  delivery: string;
  timestamp: number;
  taskId?: number;
  frameId?: number;
  reason?: string;
  networkState?: string;
  restored?: boolean;
}

export interface NoteDrainErrorEvent {
  reason: 'set-readonly' | 'disconnect';
  kind: 'timeout' | 'failure';
  stage: 'appliance' | 'sdk';
  failureReasons: string[];
}

export interface ViewStorageDeleteErrorEvent {
  viewId: string;
  stage: 'collector' | 'sdk';
  reason: string;
  delivery?: 'not-sent' | 'unknown';
}

export type BackgroundImageSource = 'appliance' | 'whiteSdk';

/** One completion of configured optional preparation; not room readiness. */
export interface WhitePreloadResult {
  state: 'success' | 'warn';
  message: string;
}

export interface BackgroundImageLoadEvent {
  name: 'backgroundImageLoad';
  state: 'success' | 'failed' | 'cancelled';
  source: BackgroundImageSource;
  resourceId: string;
  resourceUrl: string;
  viewId: string;
  scenePath: string;
}

export interface ApplianceInitLoadingChangeEvent {
  name: 'applianceInitLoadingChange';
  loading: boolean;
  phase: 'plugin' | 'worker' | 'scene' | 'ready';
  status: 'start' | 'success' | 'timeout' | 'error';
}

export interface RoomInitializationProgressEvent {
  roomUUID: string;
  stage: 'joinRoom' | 'windowManagerMount' | 'appliancePluginInit' | 'slideInit';
  status: 'start' | 'success' | 'error';
  /** Unix milliseconds at the source milestone. */
  timestamp: number;
  /** Milliseconds since Web T1 / Native dispatch T0, respectively. */
  elapsedMs: number;
  nativeElapsedMs: number;
  appId?: string;
  setupCause?: string;
  initialSnapshotId?: string;
  reasonCode?: string;
  appGeneration?: number;
  page?: number;
}

export class WhiteboardCallbacks {
  /** Configure before SDK preparation. PCM > effects > legacy mixing, as on Android/iOS. */
  audioEffectBridge?: SlideAudioEffectBridge;
  audioMixerBridge?: SlideAudioMixerBridge;
  onPcmDataUpdate?: (samples: number[]) => void;
  onIllusionQueuePressure?: (event: IllusionQueuePressureEvent) => void;

  setOnIllusionQueuePressure(callback: (event: IllusionQueuePressureEvent) => void): WhiteboardCallbacks {
    this.onIllusionQueuePressure = callback;
    return this;
  }

  onActionQueueError?: (event: ActionQueueErrorEvent) => void;

  setOnActionQueueError(callback: (event: ActionQueueErrorEvent) => void): WhiteboardCallbacks {
    this.onActionQueueError = callback;
    return this;
  }

  onActionFrameResult?: (event: ActionFrameResultEvent) => void;

  setOnActionFrameResult(callback: (event: ActionFrameResultEvent) => void): WhiteboardCallbacks {
    this.onActionFrameResult = callback;
    return this;
  }

  onNoteDrainError?: (event: NoteDrainErrorEvent) => void;

  setOnNoteDrainError(callback: (event: NoteDrainErrorEvent) => void): WhiteboardCallbacks {
    this.onNoteDrainError = callback;
    return this;
  }

  onViewStorageDeleteError?: (event: ViewStorageDeleteErrorEvent) => void;

  setOnViewStorageDeleteError(callback: (event: ViewStorageDeleteErrorEvent) => void): WhiteboardCallbacks {
    this.onViewStorageDeleteError = callback;
    return this;
  }

  onRoomInitializationProgress?: (event: RoomInitializationProgressEvent) => void;

  setOnRoomInitializationProgress(callback: (event: RoomInitializationProgressEvent) => void): WhiteboardCallbacks {
    this.onRoomInitializationProgress = callback;
    return this;
  }

  /** Once per SDK batch; warn does not prevent normal room initialization. */
  onPreloadStateChange?: (result: WhitePreloadResult) => void;
  /** 动态 PPT 音视频播放通知；与 Android / iOS 一致，不传媒体标识或类型。 */
  onPPTMediaPlay?: () => void;
  /** 动态 PPT 音视频暂停通知；与 Android / iOS 一致，不传媒体标识或类型。 */
  onPPTMediaPause?: () => void;
  /**
   * 错误回调函数，处理错误信息。
   * @param args 错误信息对象
   */
  throwError?: (args: object) => void;

  /**
   * 消息回调函数，用于处理接收到的消息。
   * @param args 消息对象
   */
  onMessage?: (args: object) => void;
  onBackgroundImageLoad?: (event: BackgroundImageLoadEvent) => void;
  onApplianceInitLoadingChange?: (event: ApplianceInitLoadingChangeEvent) => void;

  /** 可选 Slide 监听器；通知事件也会分发给直接回调；URL 拦截优先使用直接回调。 */
  slideListener?: SlideListener;
  /** Slide 错误。appId 标识出错的课件窗口，无法确定时省略。无效索引为 -1。 */
  onSlideError?: (type: SlideErrorType, errorMsg: string, slideId: string, slideIndex: number, appId?: string) => void;
  /** 本端开始渲染指定课件页，pageIndex 从 1 开始。 */
  onSlideRenderStart?: (appId: string, pageIndex: number) => void;
  /** 本端成功渲染指定课件页，pageIndex 从 1 开始。 */
  onSlideRenderEnd?: (appId: string, pageIndex: number) => void;
  /** Slide 资源加载重试耗尽；与通用 onSlideError 分开通知。 */
  onSlideResourceMaxRetries?: (url: string, message: string, jsStack?: string, appId?: string,
    slideId?: string, pageIndex?: number | null, isPreload?: boolean) => void;
  /** 点击 Slide 中的链接时通知宿主。 */
  slideOpenUrl?: (url: string) => void;
  /** 需 enableSlideInterrupterAPI=true；异步处理后必须调用 complete 返回替换 URL。 */
  slideUrlInterrupter?: (url: string, complete: (result: string) => void) => void;

  /**
   * Slide 页面状态变化回调，页码从 1 开始。
   */
  onSlidePageStateChanged?: (appId: string, page: number, pageCount: number) => void;
  /** MainView, DocsViewer, Slide or Presentation page/scale state change. */
  onUnifiedPageStateChange?: (state: UnifiedPageStateChange) => void;

  /**
   * 日志回调函数，用于记录日志。
   * @param args 日志信息对象
   */
  onLogger?: (args: object) => void;

  /**
   * WebView 内本地日志状态变化回调。
   * @param state 本地日志运行状态
   */
  onLocalLogStateChange?: (state: object) => void;

  /**
   * 房间准备就绪回调函数，房间准备好后调用。
   */
  onRoomReady?: () => void;

  /**
   * SDK 初始化失败回调。触发后需要重新初始化 SDK，再重新加入房间。
   * @param error 初始化失败错误
   */
  sdkSetupFail?: (error: SDKError) => void;

  /**
   * 房间状态变更回调函数，当房间阶段发生变化时调用。
   * @param roomPhase 房间阶段
   */
  onRoomPhaseChanged?: (roomPhase: RoomPhase) => void;

  /**
   * 房间状态变化回调函数，当房间状态变化时调用。
   * @param roomState 房间状态
   */
  onRoomStateChanged?: (roomState: RoomState) => void;

  /**
   * 可撤销步骤更新回调函数，当可撤销步骤发生变化时调用。
   * @param steps 当前可撤销的步骤数
   */
  onCanUndoStepsUpdate?: (steps: number) => void;

  /**
   * 可重做步骤更新回调函数，当可重做步骤发生变化时调用。
   * @param steps 当前可重做的步骤数
   */
  onCanRedoStepsUpdate?: (steps: number) => void;

  /**
   * 自定义事件回调函数。
   * @param event 自定义事件
   */
  onMagixEvent?: (event: EventEntry) => void;

  /**
   * 高频事件回调函数。
   * @param events 高频事件列表
   */
  onHighFrequencyEvent?: (events: EventEntry[]) => void;

  /**
   * 房间断连错误回调函数。
   * @param error 断连错误
   */
  onDisconnectWithError?: (error: RoomDisconnectError) => void;

  /**
   * 被踢下线回调函数。
   * @param reason 原因
   */
  onKickedWithReason?: (reason: RoomKickedReason) => void;

  /**
   * 设置错误回调函数。
   * @param callback 错误回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setThrowError(callback: (args: object) => void): WhiteboardCallbacks {
    this.throwError = callback;
    return this;
  }

  setOnBackgroundImageLoad(callback: (event: BackgroundImageLoadEvent) => void): WhiteboardCallbacks {
    this.onBackgroundImageLoad = callback;
    return this;
  }

  setOnPPTMediaPlay(callback?: () => void): WhiteboardCallbacks {
    this.onPPTMediaPlay = callback;
    return this;
  }

  setOnPPTMediaPause(callback?: () => void): WhiteboardCallbacks {
    this.onPPTMediaPause = callback;
    return this;
  }

  setOnApplianceInitLoadingChange(
    callback: (event: ApplianceInitLoadingChangeEvent) => void,
  ): WhiteboardCallbacks {
    this.onApplianceInitLoadingChange = callback;
    return this;
  }

  setOnSlidePageStateChanged(
    callback: (appId: string, page: number, pageCount: number) => void,
  ): WhiteboardCallbacks {
    this.onSlidePageStateChanged = callback;
    return this;
  }

  /** Configure before SDK preparation. PCM takes priority over effects, then legacy mixing. */
  setAudioEffectBridge(bridge?: SlideAudioEffectBridge): WhiteboardCallbacks {
    this.audioEffectBridge = bridge;
    return this;
  }
  setAudioMixerBridge(bridge?: SlideAudioMixerBridge): WhiteboardCallbacks {
    this.audioMixerBridge = bridge;
    return this;
  }
  setOnPcmDataUpdate(callback?: (samples: number[]) => void): WhiteboardCallbacks {
    this.onPcmDataUpdate = callback;
    return this;
  }

  setSlideListener(listener?: SlideListener): WhiteboardCallbacks {
    this.slideListener = listener;
    return this;
  }

  setOnSlideRenderStart(callback: (appId: string, pageIndex: number) => void): WhiteboardCallbacks {
    this.onSlideRenderStart = callback;
    return this;
  }

  setOnSlideRenderEnd(callback: (appId: string, pageIndex: number) => void): WhiteboardCallbacks {
    this.onSlideRenderEnd = callback;
    return this;
  }

  setOnSlideError(
    callback: (type: SlideErrorType, errorMsg: string, slideId: string, slideIndex: number, appId?: string) => void,
  ): WhiteboardCallbacks {
    this.onSlideError = callback;
    return this;
  }

  setOnSlideResourceMaxRetries(
    callback: (url: string, message: string, jsStack?: string, appId?: string,
    slideId?: string, pageIndex?: number | null, isPreload?: boolean) => void,
  ): WhiteboardCallbacks {
    this.onSlideResourceMaxRetries = callback;
    return this;
  }

  setSlideOpenUrl(callback: (url: string) => void): WhiteboardCallbacks {
    this.slideOpenUrl = callback;
    return this;
  }

  setSlideUrlInterrupter(callback: (url: string, complete: (result: string) => void) => void): WhiteboardCallbacks {
    this.slideUrlInterrupter = callback;
    return this;
  }

  setOnUnifiedPageStateChange(
    callback: (state: UnifiedPageStateChange) => void,
  ): WhiteboardCallbacks {
    this.onUnifiedPageStateChange = callback;
    return this;
  }

  /**
   * 设置日志回调函数。
   * @param callback 日志回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnLogger(callback: (args: object) => void): WhiteboardCallbacks {
    this.onLogger = callback;
    return this;
  }

  /**
   * 设置 WebView 内本地日志状态变化回调函数。
   * @param callback 本地日志状态变化回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnLocalLogStateChange(callback: (state: object) => void): WhiteboardCallbacks {
    this.onLocalLogStateChange = callback;
    return this;
  }

  /**
   * 设置房间准备就绪回调函数。
   * @param callback 房间准备就绪的回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnRoomReady(callback: () => void): WhiteboardCallbacks {
    this.onRoomReady = callback;
    return this;
  }

  /**
   * 设置房间阶段变更回调函数。
   * @param callback 房间阶段变更的回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnRoomPhaseChanged(callback: (roomPhase: RoomPhase) => void): WhiteboardCallbacks {
    this.onRoomPhaseChanged = callback;
    return this;
  }

  /**
   * 设置房间状态变化回调函数。
   * @param callback 房间状态变化的回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnRoomStateChanged(callback: (roomState: RoomState) => void): WhiteboardCallbacks {
    this.onRoomStateChanged = callback;
    return this;
  }

  /**
   * 设置可撤销步骤更新回调函数。
   * @param callback 可撤销步骤更新的回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnCanUndoStepsChanged(callback: (steps: number) => void): WhiteboardCallbacks {
    this.onCanUndoStepsUpdate = callback;
    return this;
  }

  /**
   * 设置可重做步骤更新回调函数。
   * @param callback 可重做步骤更新的回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnCanRedoStepsChanged(callback: (steps: number) => void): WhiteboardCallbacks {
    this.onCanRedoStepsUpdate = callback;
    return this;
  }

  /**
   * 设置自定义事件回调函数。
   * @param callback 自定义事件回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnMagixEvent(callback: (event: EventEntry) => void): WhiteboardCallbacks {
    this.onMagixEvent = callback;
    return this;
  }

  /**
   * 设置高频事件回调函数。
   * @param callback 高频事件回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnHighFrequencyEvent(callback: (events: EventEntry[]) => void): WhiteboardCallbacks {
    this.onHighFrequencyEvent = callback;
    return this;
  }

  /**
   * 设置房间断连错误回调函数。
   * @param callback 房间断连错误回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnDisconnectWithError(callback: (error: RoomDisconnectError) => void): WhiteboardCallbacks {
    this.onDisconnectWithError = callback;
    return this;
  }

  /**
   * 设置被踢下线回调函数。
   * @param callback 被踢下线回调函数
   * @returns 当前的 WhiteboardCallbacks 实例
   */
  setOnKickedWithReason(callback: (reason: RoomKickedReason) => void): WhiteboardCallbacks {
    this.onKickedWithReason = callback;
    return this;
  }
}
