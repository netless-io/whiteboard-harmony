import { Logger } from './Logger';
import {
  EventEntry,
  RoomDisconnectError,
  RoomKickedReason,
  RoomState,
  SlideErrorType,
  SlideListener,
  UnifiedPageStateChange,
  toRoomPhase,
} from './Types';
import {
  RoomInitializationProgressEvent,
  IllusionQueuePressureEvent,
  ActionQueueErrorEvent,
  ActionFrameResultEvent,
  NoteDrainErrorEvent,
  ViewStorageDeleteErrorEvent,
  ApplianceInitLoadingChangeEvent,
  BackgroundImageLoadEvent,
  WhiteboardCallbacks,
} from './WhiteboardCallbacks';
import { SDKError, SDKErrorPayload } from './SDKError';

export { SDKError } from './SDKError';

interface PostMessageCallback {
  onMessage(jsonObject: object): void;
}

interface CompletionHandler<T> {
  complete(result: T): void;
}

function parseJsonOrNull<T>(input: string): T | null {
  try {
    return JSON.parse(input) as T;
  } catch (error) {
    Logger.error("parse json failed", error);
    return null;
  }
}

export class SdkJsInterface {
  private whiteboardCallbacks?: WhiteboardCallbacks;
  private slideListener?: SlideListener;
  private slideListenerWasSet: boolean = false;
  private postMessageCallback?: PostMessageCallback;

  constructor(callbacks?: WhiteboardCallbacks) {
    this.whiteboardCallbacks = callbacks;
  }

  setPostMessageCallback = (postMessageCallback: PostMessageCallback): void => {
    this.postMessageCallback = postMessageCallback;
  };
  setSlideListener = (slideListener?: SlideListener): void => {
    this.slideListenerWasSet = true;
    this.slideListener = slideListener;
  };
  private getSlideListener(): SlideListener | undefined {
    return this.slideListenerWasSet ? this.slideListener : this.whiteboardCallbacks?.slideListener;
  }
  private notify(callback: () => void): void {
    try {
      callback();
    } catch (error) {
      Logger.error('WhiteSDK callback failed: ' + String(error));
    }
  }
  private slidePayload(args: string | object): Record<string, Object> | null {
    const value = typeof args === 'string' ? parseJsonOrNull<Record<string, Object>>(args) : args;
    return value !== null && typeof value === 'object' && !Array.isArray(value)
      ? value as Record<string, Object> : null;
  }
  slideUrlInterrupter = (args: object, handler: CompletionHandler<string>): void => {
    const url = String(args);
    let completed: boolean = false;
    const complete = (result: string): void => {
      if (completed) return;
      completed = true;
      handler.complete(typeof result === 'string' ? result : url);
    };
    const listener = this.getSlideListener();
    try {
      if (this.whiteboardCallbacks?.slideUrlInterrupter) {
        this.whiteboardCallbacks.slideUrlInterrupter(url, complete);
      } else if (listener?.slideUrlInterrupter) {
        listener.slideUrlInterrupter(url, complete);
      } else {
        complete(url);
      }
    } catch (error) {
      Logger.error('WhiteSDK slideUrlInterrupter failed: ' + String(error));
      complete(url);
    }
  };
  slideOpenUrl = (args: object): void => {
    if (typeof args !== 'string') return;
    this.notify(() => this.getSlideListener()?.slideOpenUrl?.(args));
    this.notify(() => this.whiteboardCallbacks?.slideOpenUrl?.(args));
  };
  slideResourceMaxRetries = (args: string | object): void => {
    const payload = this.slidePayload(args);
    if (!payload) return;
    const url: string = typeof payload.url === 'string' ? payload.url : '';
    const message: string = typeof payload.message === 'string' ? payload.message : '';
    const jsStack: string = typeof payload.jsStack === 'string' ? payload.jsStack : '';
    const appId = typeof payload.appId === 'string' ? payload.appId : undefined;
    const slideId = typeof payload.slideId === 'string' ? payload.slideId : undefined;
    const index = payload.pageIndex;
    let pageIndex: number | null | undefined = undefined;
    if (index === null) pageIndex = null;
    else if (typeof index === 'number' && Number.isInteger(index) && index >= 1 && index <= 2147483647) pageIndex = index;
    const isPreload = typeof payload.isPreload === 'boolean' ? payload.isPreload : undefined;
    if (appId === undefined && slideId === undefined && pageIndex === undefined && isPreload === undefined) {
      this.notify(() => this.getSlideListener()?.onSlideResourceMaxRetries?.(url, message, jsStack));
      this.notify(() => this.whiteboardCallbacks?.onSlideResourceMaxRetries?.(url, message, jsStack));
      return;
    }
    this.notify(() => this.getSlideListener()?.onSlideResourceMaxRetries?.(url, message, jsStack, appId, slideId, pageIndex, isPreload));
    this.notify(() => this.whiteboardCallbacks?.onSlideResourceMaxRetries?.(url, message, jsStack, appId, slideId, pageIndex, isPreload));
  };
  slidePageStateChanged = (args: string | object): void => {
    const jsonObject: Record<string, Object> | null = this.slidePayload(args);
    if (!jsonObject) {
      Logger.error('WhiteSDK slidePageStateChanged received invalid JSON');
      return;
    }

    const appId = jsonObject.appId;
    const page = jsonObject.page;
    const pageCount = jsonObject.pageCount;
    if (typeof appId !== 'string' || appId.length === 0
      || typeof page !== 'number' || !Number.isInteger(page) || page < 1
      || typeof pageCount !== 'number' || !Number.isInteger(pageCount) || pageCount < 1) {
      Logger.error('WhiteSDK slidePageStateChanged received invalid payload');
      return;
    }

    Logger.info(`WhiteSDK slidePageStateChanged received ${JSON.stringify({ appId, page, pageCount })}`);
    this.notify(() => this.getSlideListener()?.onSlidePageStateChanged?.(appId, page, pageCount));
    this.notify(() => this.whiteboardCallbacks?.onSlidePageStateChanged?.(appId, page, pageCount));
  };
  slideRenderStart = (args: string | object): void => {
    this.dispatchSlideRender(args, true);
  };

  slideRenderEnd = (args: string | object): void => {
    this.dispatchSlideRender(args, false);
  };

  private dispatchSlideRender(args: string | object, started: boolean): void {
    const payload = this.slidePayload(args);
    if (!payload) return;
    const appId = payload.appId;
    const pageIndex = payload.pageIndex;
    if (typeof appId !== 'string' || appId.trim().length === 0 ||
      typeof pageIndex !== 'number' || !Number.isInteger(pageIndex) || pageIndex < 1 || pageIndex > 2147483647) return;
    if (started) {
      this.notify(() => this.getSlideListener()?.onSlideRenderStart?.(appId, pageIndex));
      this.notify(() => this.whiteboardCallbacks?.onSlideRenderStart?.(appId, pageIndex));
    } else {
      this.notify(() => this.getSlideListener()?.onSlideRenderEnd?.(appId, pageIndex));
      this.notify(() => this.whiteboardCallbacks?.onSlideRenderEnd?.(appId, pageIndex));
    }
  }

  unifiedPageStateChange = (args: string | object): void => {
    const state = this.convertToJsonOrNull(args) as UnifiedPageStateChange | null;
    if (state) {
      this.whiteboardCallbacks?.onUnifiedPageStateChange?.(state);
    }
  };
  throwError = (args: object): void => {
    Logger.info(`WhiteSDK throwError: ${args}`);
    this.whiteboardCallbacks?.throwError?.(args);
  };
  roomInitializationProgress = (args: object): void => {
    const event = args as RoomInitializationProgressEvent;
    if (!event || typeof event.roomUUID !== 'string' || !event.roomUUID ||
      !['joinRoom', 'windowManagerMount', 'appliancePluginInit', 'slideInit'].includes(event.stage) ||
      !['start', 'success', 'error'].includes(event.status) ||
      (event.status === 'start' && event.stage !== 'joinRoom') ||
      typeof event.timestamp !== 'number' || typeof event.elapsedMs !== 'number' || typeof event.nativeElapsedMs !== 'number' ||
      !Number.isFinite(event.timestamp) || !Number.isFinite(event.elapsedMs) || !Number.isFinite(event.nativeElapsedMs) ||
      event.elapsedMs < 0 || event.nativeElapsedMs < event.elapsedMs) return;
    this.notify(() => this.whiteboardCallbacks?.onRoomInitializationProgress?.(event));
  };
  logger = (args: object): void => {
    Logger.info(`WhiteSDK logger: ${args}`);
    this.whiteboardCallbacks?.onLogger?.(args);
  };
  localLogStateChange = (args: object): void => {
    Logger.info(`WhiteSDK localLogStateChange: ${args}`);
    this.whiteboardCallbacks?.onLocalLogStateChange?.(args);
  };
  postMessage = (args: object): void => {
    Logger.info(`WhiteSDK postMessage: ${args}`);
    try {
      if (!args) {
        return;
      }
      const message = typeof args === 'string'
        ? parseJsonOrNull<Record<string, Object>>(args)
        : args as Record<string, Object>;
      if (!message) {
        return;
      }
      if (message.name === 'backgroundImageLoad') {
        try {
          const event = typeof args === 'string'
            ? parseJsonOrNull<BackgroundImageLoadEvent>(args)
            : args as BackgroundImageLoadEvent;
          if (event) {
            this.whiteboardCallbacks?.onBackgroundImageLoad?.(event);
          }
        } catch (err) {
          Logger.error(`WhiteSDK onBackgroundImageLoad callback failed: ${String(err)}`);
        }
      }
      if (message.name === 'applianceInitLoadingChange') {
        try {
          const event = typeof args === 'string'
            ? parseJsonOrNull<ApplianceInitLoadingChangeEvent>(args)
            : args as ApplianceInitLoadingChangeEvent;
          if (event) {
            this.whiteboardCallbacks?.onApplianceInitLoadingChange?.(event);
          }
        } catch (err) {
          Logger.error('WhiteSDK onApplianceInitLoadingChange callback failed: ' + String(err));
        }
      }
      this.notify(() => this.whiteboardCallbacks?.onMessage?.(message));
      this.notify(() => this.postMessageCallback?.onMessage(message));
      this.handleSlideEvent(message);
    } catch (err) {
      Logger.error(`WhiteSDK postMessage handle err: Code is ${err.code}, message is ${err.message}`)
    }
  };
  private handleSlideEvent = (jsonObject: Record<string, Object>): void => {
    const type = jsonObject.type;
    if (type === "@slide/_error_") {
      const errorType = this.convertToSlideErrorType(String(jsonObject.errorType));
      const errorMsg: string = typeof jsonObject.errorMsg === 'string' ? jsonObject.errorMsg : '';
      const slideId: string = typeof jsonObject.slideId === 'string' ? jsonObject.slideId : '';
      const slideIndex: number = typeof jsonObject.slideIndex === 'number' && Number.isInteger(jsonObject.slideIndex)
        && jsonObject.slideIndex >= 0 && jsonObject.slideIndex <= 2147483647
        ? jsonObject.slideIndex : -1;
      const appId: string | undefined = typeof jsonObject.appId === 'string' && jsonObject.appId.trim().length > 0
        ? jsonObject.appId : undefined;
      if (appId === undefined) {
        this.notify(() => this.getSlideListener()?.onSlideError?.(errorType, errorMsg, slideId, slideIndex));
        this.notify(() => this.whiteboardCallbacks?.onSlideError?.(errorType, errorMsg, slideId, slideIndex));
        return;
      }
      this.notify(() => this.getSlideListener()?.onSlideError?.(errorType, errorMsg, slideId, slideIndex, appId));
      this.notify(() => this.whiteboardCallbacks?.onSlideError?.(errorType, errorMsg, slideId, slideIndex, appId));
    }
  };
  private convertToSlideErrorType = (errorType: string): SlideErrorType => {
    switch (errorType) {
      case "RESOURCE_ERROR":
        return SlideErrorType.RESOURCE_ERROR;
      case "RUNTIME_ERROR":
        return SlideErrorType.RUNTIME_ERROR;
      case "RUNTIME_WARN":
        return SlideErrorType.RUNTIME_WARN;
      case "CANVAS_CRASH":
        return SlideErrorType.CANVAS_CRASH;
      default:
        return SlideErrorType.UNKNOWN;
    }
  };
  onPPTMediaPlay = (args: object): void => {
    Logger.info("onPPTMediaPlay called");
    this.notify(() => this.whiteboardCallbacks?.onPPTMediaPlay?.());
  };
  onPPTMediaPause = (args: object): void => {
    Logger.info("onPPTMediaPause called");
    this.notify(() => this.whiteboardCallbacks?.onPPTMediaPause?.());
  };
  setupFail = (args: object | string): void => {
    const jsonObject = this.convertToJsonOrNull(args);
    if (jsonObject) {
      const sdkError = SDKError.parseError(jsonObject as SDKErrorPayload);
      this.whiteboardCallbacks?.sdkSetupFail?.(sdkError);
    }
  };
  private convertToJsonOrNull = (args: object | string): object | null => {
    if (typeof args === 'object') {
      return args;
    }
    try {
      return JSON.parse(args);
    } catch (e) {
      Logger.error("convertToJson exception", e);
      return null;
    }
  };
}

function isQueueInteger(value?: number): boolean {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0;
}

export class RoomJsInterface {
  private callbacks?: WhiteboardCallbacks;

  constructor(callbacks: WhiteboardCallbacks) {
    this.callbacks = callbacks;
  }

  setCallbacks = (callbacks: WhiteboardCallbacks): void => {
    this.callbacks = callbacks;
  };
  fireCanUndoStepsUpdate = (steps: number): void => {
    Logger.info(`fireCanUndoStepsUpdate ${steps}`);
    this.callbacks?.onCanUndoStepsUpdate?.(steps)
  };
  fireCanRedoStepsUpdate = (steps: number): void => {
    Logger.info(`fireCanRedoStepsUpdate ${steps}`);
    this.callbacks?.onCanRedoStepsUpdate?.(steps)
  };
  fireMagixEvent = (args: string): void => {
    Logger.info(`fireMagixEvent ${args}`);
    const event: EventEntry | null = parseJsonOrNull<EventEntry>(args);
    if (event) {
      this.callbacks?.onMagixEvent?.(event);
    }
  };
  fireHighFrequencyEvent = (args: string): void => {
    Logger.info(`fireHighFrequencyEvent ${args}`);
    const events: EventEntry[] | null = parseJsonOrNull<EventEntry[]>(String(args));
    if (events) {
      this.callbacks?.onHighFrequencyEvent?.(events);
    }
  };
  fireIllusionQueuePressure = (input: string): void => {
    const event = parseJsonOrNull<IllusionQueuePressureEvent>(input);
    if (!event || typeof event !== "object" || Array.isArray(event)) return;
    if (!isQueueInteger(event.generation) || typeof event.status !== "string" || !isQueueInteger(event.length)) return;
    this.callbacks?.onIllusionQueuePressure?.({ generation: event.generation, status: event.status, length: event.length });
  };

  fireActionQueueError = (input: string): void => {
    const event = parseJsonOrNull<ActionQueueErrorEvent>(input);
    if (!event || typeof event !== "object" || Array.isArray(event)) return;
    if (!isQueueInteger(event.generation) || typeof event.reason !== "string" || typeof event.message !== "string") return;
    this.callbacks?.onActionQueueError?.({
      generation: event.generation, reason: event.reason, message: event.message,
      frameId: isQueueInteger(event.frameId) ? event.frameId : undefined,
      requiredScopeCount: isQueueInteger(event.requiredScopeCount) ? event.requiredScopeCount : undefined,
      availableScopeCount: isQueueInteger(event.availableScopeCount) ? event.availableScopeCount : undefined,
      networkState: typeof event.networkState === "string" ? event.networkState : undefined
    });
  };

  fireActionFrameResult = (input: string): void => {
    const event = parseJsonOrNull<ActionFrameResultEvent>(input);
    if (!event || typeof event !== "object" || Array.isArray(event)) return;
    if (!isQueueInteger(event.generation) || typeof event.status !== "string" ||
      typeof event.delivery !== "string" || !isQueueInteger(event.timestamp)) return;
    this.callbacks?.onActionFrameResult?.({
      generation: event.generation, status: event.status, delivery: event.delivery, timestamp: event.timestamp,
      frameId: isQueueInteger(event.frameId) ? event.frameId : undefined,
      taskId: isQueueInteger(event.taskId) ? event.taskId : undefined,
      reason: typeof event.reason === "string" ? event.reason : undefined,
      networkState: typeof event.networkState === "string" ? event.networkState : undefined,
      restored: typeof event.restored === "boolean" ? event.restored : undefined
    });
  };

  fireNoteDrainError = (input: string): void => {
    const event = parseJsonOrNull<NoteDrainErrorEvent>(input);
    if (!event || (event.reason !== 'set-readonly' && event.reason !== 'disconnect') ||
      (event.kind !== 'timeout' && event.kind !== 'failure') ||
      (event.stage !== 'appliance' && event.stage !== 'sdk') ||
      !Array.isArray(event.failureReasons) || !event.failureReasons.every(reason => typeof reason === 'string')) return;
    this.callbacks?.onNoteDrainError?.(event);
  };

  fireViewStorageDeleteError = (input: string): void => {
    const event = parseJsonOrNull<ViewStorageDeleteErrorEvent>(input);
    if (!event || typeof event.viewId !== 'string' || typeof event.reason !== 'string' ||
      (event.stage !== 'collector' && event.stage !== 'sdk')) return;
    this.callbacks?.onViewStorageDeleteError?.({
      viewId: event.viewId, stage: event.stage, reason: event.reason,
      delivery: event.delivery === 'not-sent' || event.delivery === 'unknown' ? event.delivery : undefined,
    });
  };

  firePhaseChanged = (args: string): void => {
    Logger.info("Phase changed " + args);
    const phase = toRoomPhase(args)
    if (phase) {
      this.callbacks?.onRoomPhaseChanged?.(phase);
    } else {
      Logger.error("Invalid phase value:" + args);
    }
  };
  fireKickedWithReason = (args: string): void => {
    Logger.info("fireKickedWithReason " + args);
    this.callbacks?.onKickedWithReason?.(args as RoomKickedReason);
  };
  fireDisconnectWithError = (args: string): void => {
    Logger.info("fireDisconnectWithError " + args);
    this.callbacks?.onDisconnectWithError?.({ message: args } as RoomDisconnectError);
  };
  fireRoomStateChanged = (state: string): void => {
    Logger.info("room state changed from " + state);
    const roomState: RoomState | null = parseJsonOrNull<RoomState>(state);
    if (roomState) {
      this.callbacks?.onRoomStateChanged?.(roomState);
    }
  };
  fireCatchErrorWhenAppendFrame = (args: string): void => {
    Logger.info("room fireCatchErrorWhenAppendFrame " + args);
  };
}
