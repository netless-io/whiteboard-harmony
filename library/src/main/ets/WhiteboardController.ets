import { DsBridge } from './DsBridge';
import { buildRoomOptions } from './WhiteboardJoinOptions';
import {
  SlideListener,
  AnimationMode,
  Appliance,
  BroadcastState,
  GlobalState,
  ImageInformation,
  MemberState,
  RoomMember,
  RoomPhase,
  RoomState,
  Scene,
  SceneState,
  ShapeType,
  toRoomPhase,
  ViewMode,
  WindowDocsEvent,
  WindowPageStateOptions,
  DispatchDocsEventResult,
  UnifiedPageState,
  WhiteRegisterAppParams,
  WindowAppParam,
  WindowAppSyncAttrs,
  WindowPrefersColorScheme,
  AddPageParam,
  RemovePageParam,
} from './Types';
import { util } from '@kit.ArkTS';
import { SDKError } from './JsInterfaces';
import { ColorMetrics } from '@kit.ArkUI';
import { HasBackgroundImageParams, ReloadBackgroundImageParams, ReloadBackgroundImageResult, SdkOptions, WhiteboardRoomOptions, PreparationInfo } from './WhiteboardOptions';

interface JoinRoomReadyResult {
  isWritable: boolean;
  observerId: number;
  state: object;
}

class EmptyDisconnectResult {
}

class ResolvedWindowAppAttributes {
  originSize?: object
}

interface RoomOwner {
  bridge: DsBridge;
}

export class WhiteboardController {
  private attachment?: DsBridge;
  private detachedAttachment?: DsBridge;
  private owner?: RoomOwner;
  // A new attachment can prepare a Room while the previous host still owns it.
  private get whiteboard(): DsBridge | undefined {
    return this.attachment ? this.owner?.bridge ?? this.attachment : undefined;
  }
  private writable = false
  private sdkOptions?: SdkOptions
  private roomReady?: (writable: boolean) => void
  private attachWaiters: (() => void)[] = []
  private preparationCancels: ((reason: Error) => void)[] = []
  private attachEpoch: number = 0
  private joinCancels: ((reason: Error) => void)[] = []

  private slideListenerBinder?: (listener?: SlideListener) => void;
  private slideListener?: SlideListener;
  private slideListenerWasSet: boolean = false;

  configureSdk(options: SdkOptions, roomReady: (writable: boolean) => void,
    bindSlideListener?: (listener?: SlideListener) => void): void {
    this.sdkOptions = JSON.parse(JSON.stringify(options)) as SdkOptions;
    this.roomReady = roomReady;
    this.slideListenerBinder = bindSlideListener;
    if (this.slideListenerWasSet) bindSlideListener?.(this.slideListener);
  }
  private attached(timeoutMs: number, registerCancel?: (cancel: (reason: Error) => void) => void): Promise<DsBridge> {
    return new Promise<DsBridge>((resolve, reject) => {
      if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) { reject(new Error('InvalidPreparationOptions')); return; }
      if (this.attachment) { resolve(this.attachment); return; }
      let waiting: boolean = true;
      let timer: number = -1;
      const ready = (): void => {
        if (!waiting) return;
        waiting = false;
        if (timer !== -1) clearTimeout(timer);
        if (this.attachment) resolve(this.attachment); else reject(new Error('HostInvalid'));
      };
      const cancel = (reason: Error): void => {
        if (!waiting) return;
        waiting = false;
        if (timer !== -1) clearTimeout(timer);
        this.attachWaiters = this.attachWaiters.filter((item: () => void) => item !== ready);
        reject(reason);
      };
      this.attachWaiters.push(ready);
      registerCancel?.(cancel);
      timer = setTimeout(() => {
        if (!waiting) return;
        waiting = false;
        this.attachWaiters = this.attachWaiters.filter((item: () => void) => item !== ready);
        reject(new Error('AttachTimeout'));
      }, timeoutMs);
    });
  }
  /**
   * Wait for attachment, Bridge handshake and JS SDK construction. Milliseconds; default 15000.
   * Does not join a Room or wait for optional preloading. Use getPreparationInfo() for diagnostics.
   */
  prepareCompletion(timeoutMs: number = 15000): Promise<void> {
    return this.prepareInternal(timeoutMs).then((): void => {});
  }
  /**
   * Milliseconds; completion means JS SDK constructed, with no room joined.
   * @deprecated Use prepareCompletion(timeoutMs), then getPreparationInfo() for diagnostics.
   */
  prepare(timeoutMs: number = 15000): Promise<PreparationInfo> {
    return this.prepareInternal(timeoutMs);
  }
  private prepareInternal(timeoutMs: number): Promise<PreparationInfo> {
    const started: number = new Date().getTime();
    return new Promise<PreparationInfo>((resolve, reject) => {
      let settled: boolean = false;
      const finish = (error?: Error, info?: PreparationInfo): void => {
        if (settled) return;
        settled = true;
        this.preparationCancels = this.preparationCancels.filter((item: (reason: Error) => void) => item !== cancel);
        if (error) reject(error); else if (info) resolve(info);
      };
      const cancel = (reason: Error): void => finish(reason);
      this.preparationCancels.push(cancel);
      this.attached(timeoutMs).then((bridge: DsBridge) => {
        if (settled) return;
        const sdk: SdkOptions | undefined = this.sdkOptions;
        if (!sdk || this.attachment !== bridge) { finish(new Error('HostInvalid')); return; }
        const remaining: number = timeoutMs - (new Date().getTime() - started);
        if (remaining <= 0) { finish(new Error('PrepareTimeout')); return; }
        bridge.prepare(sdk, remaining, (value: object) => {
          if (typeof value === 'string') {
            const error = SDKError.promiseError(value);
            if (error) { finish(new Error(error.toString())); return; }
          }
          finish(undefined, bridge.preparationInfo());
        });
      }).catch((error: Error) => finish(error));
    });
  }
  cancelPreparation(): void {
    const cancels = this.preparationCancels; this.preparationCancels = [];
    cancels.forEach((cancel: (reason: Error) => void) => cancel(new Error('Cancelled')));
    this.attachment?.cancelPreparation();
  }
  getPreparationInfo(): PreparationInfo | undefined { return this.attachment?.preparationInfo(); }

  async joinRoom(options: WhiteboardRoomOptions): Promise<object> {
    const initializationStartMs: number = Date.now();
    const room: WhiteboardRoomOptions = JSON.parse(JSON.stringify(options)) as WhiteboardRoomOptions;
    return new Promise<object>((resolve, reject) => {
      let settled: boolean = false;
      let cancelAttach: ((reason: Error) => void) | undefined;
      const finish = (error?: Error | SDKError, result?: object): void => {
        if (settled) return;
        settled = true;
        cancelAttach?.(new Error('Cancelled'));
        this.joinCancels = this.joinCancels.filter((item: (reason: Error) => void) => item !== cancel);
        if (error) reject(error); else resolve(result!);
      };
      const cancel = (reason: Error): void => finish(reason);
      // Register before yielding to attachment, including an already attached host.
      this.joinCancels.push(cancel);
      this.attached(room.timeout ?? 45000, (cancelWait: (reason: Error) => void) => { cancelAttach = cancelWait; }).then((bridge: DsBridge) => {
        if (settled) return;
        const sdk: SdkOptions | undefined = this.sdkOptions;
        if (!sdk || this.attachment !== bridge) { finish(new Error('HostInvalid')); return; }
        const epoch: number = this.attachEpoch;
        const roomReady: ((writable: boolean) => void) | undefined = this.roomReady;
        bridge.initializeRoom(sdk, buildRoomOptions(room), (value: object) => {
          if (settled) return;
          if (this.attachment !== bridge || this.attachEpoch !== epoch) { finish(new Error('HostInvalid')); return; }
          const leaveError = typeof value === 'string' ? SDKError.promiseError(value) : null;
          if (leaveError && (leaveError.code === 'LeavePending' || leaveError.code === 'LeaveRetryable')) {
            finish(leaveError);
            return;
          }
          const result = this.parseJsonResult<JoinRoomReadyResult>(value as ESObject, (error: Error) => finish(error));
          if (!result) return;
          this.writable = result.isWritable;
          finish(undefined, result);
          roomReady?.(result.isWritable);
        }, initializationStartMs, this.owner?.bridge, () => {
          if (!settled && this.attachment === bridge && this.attachEpoch === epoch) {
            this.owner = { bridge };
          }
        });
      }).catch((error: Error) => finish(error));
    });
  }

  private cancelPendingJoins(reason: Error = new Error('HostInvalid')): void {
    const cancels = this.joinCancels; this.joinCancels = [];
    cancels.forEach((cancel: (reason: Error) => void) => cancel(reason));
  }

  setInitialWritable(writable: boolean): void {
    this.writable = writable
  }

  attachWhiteboard = (whiteboard: DsBridge): boolean => {
    // The old component remains owned by the replacement coordinator until its Room has left.
    if (this.attachment !== whiteboard) {
      this.attachEpoch++;
      if (this.attachment) {
        this.cancelPendingJoins();
        this.attachment.cancelPendingJoins();
      }
    }
    this.detachedAttachment = undefined;
    this.attachment = whiteboard;
    const waiters = this.attachWaiters; this.attachWaiters = []; waiters.forEach((ready: () => void) => ready());
    return true;
  }
  detachWhiteboard = (whiteboard: DsBridge) => {
    if (this.attachment === whiteboard) {
      this.attachEpoch++;
      this.cancelPendingJoins();
      whiteboard.cancelPendingJoins();
      this.cancelPreparation();
      this.slideListenerBinder = undefined;
      this.detachedAttachment = whiteboard;
      this.attachment = undefined;
    }
  }

  private rejectOnBridgeMissing(reject: (reason: Error) => void): boolean {
    if (!this.whiteboard) {
      reject(new Error("Whiteboard is not attached"));
      return true;
    }
    return false;
  }

  private parseJsonResult<T>(result: object | string | boolean | undefined, reject: (reason: Error) => void, allowBoolean: boolean = false): T | null {
    try {
      // The shared Bridge returns both JSON strings and structured JSON values.
      const value: ESObject = typeof result === 'string' ? JSON.parse(result) : result;
      if (this.rejectOnSdkError(value, reject)) return null;
      if (value === null || value === undefined ||
        (typeof value !== 'object' && !(allowBoolean && typeof value === 'boolean'))) {
        reject(new Error('Expected a JSON object, array or boolean result'));
        return null;
      }
      return value as T;
    } catch (error) {
      reject(error as Error);
      return null;
    }
  }

  private rejectOnSdkError(result: object | string | boolean | undefined, reject: (reason: Error) => void): boolean {
    const error = typeof result === 'string' ? SDKError.promiseError(result) :
      (result !== null && typeof result === 'object' ? SDKError.promiseErrorFromJson(result as ESObject) : null);
    if (!error) return false;
    reject(new Error(error.toString()));
    return true;
  }

  private isRecord(value: ESObject): boolean {
    return value !== null && typeof value === 'object' && !Array.isArray(value);
  }

  private callSdkJsonMethod<T>(method: string): Promise<T> {
    return new Promise<T>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler(method, [], (result: object | string | boolean | undefined) => {
        const resultObj = this.parseJsonResult<T>(result, reject);
        if (resultObj === null) {
          return;
        }
        resolve(resultObj);
      });
    });
  }

  /**
   * 设置用户在房间中是否为互动模式。
   *
   * @param writable 用户在房间中是否为互动模式：
   *  - `true`：互动模式，即具有读写权限。
   *  - `false`：订阅模式，即具有只读权限。
   *
   * @returns Promise
   *  如果方法调用成功，则返回用户在房间中的读写状态（`true` 或 `false`）。
   *  如果方法调用失败，则返回错误信息。
   */
  setWritable(writable: boolean): Promise<boolean> {
    interface WritableResult {
      isWritable: boolean
      observerId: string
    }

    return new Promise<boolean>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.setWritable", [writable], (result: object | string | boolean | undefined) => {
        const resultObj = this.parseJsonResult<WritableResult>(result, reject);
        if (!resultObj) {
          return;
        }
        this.writable = resultObj.isWritable;
        resolve(resultObj.isWritable)
      });
    });
  }

  getWritable(): boolean {
    return this.writable
  }

  /**
   * 设置教具类型
   *
   * @param appliance 教具类型
   * @param shapeType 形状
   */
  setAppliance(appliance: Appliance, shapeType?: ShapeType) {
    let state: MemberState = {
      currentApplianceName: appliance,
      shapeType: shapeType,
    }
    this.whiteboard?.callHandler("room.setMemberState", [state])
  }

  /**
   * 设置画笔颜色
   *
   * @param color
   */
  setStrokeColor(color: ResourceColor) {
    const metrics = ColorMetrics.resourceColor(color)
    let state: MemberState = {
      strokeColor: [metrics.red, metrics.green, metrics.blue],
    }
    this.whiteboard?.callHandler("room.setMemberState", [state])
  }

  /**
   * 设置画笔粗细
   *
   * @param width
   */
  setStrokeWidth(width: number) {
    let state: MemberState = {
      strokeWidth: width,
    }
    this.whiteboard?.callHandler("room.setMemberState", [state])
  }

  /**
   * 设置字大小
   *
   * @param size
   */
  setTextSize(size: number) {
    let state: MemberState = {
      textSize: size,
    }
    this.whiteboard?.callHandler("room.setMemberState", [state])
  }

  /**
   * 设置字颜色
   *
   * @remarks
   * 默认状态下，文字的颜色和画笔颜色保持一致
   *
   * @param color
   */
  setTextColor(color: ResourceColor) {
    const metrics = ColorMetrics.resourceColor(color)
    let state: MemberState = {
      textColor: [metrics.red, metrics.green, metrics.blue],
    }
    this.whiteboard?.callHandler("room.setMemberState", [state])
  }

  /**
   * 修改房间内的白板工具状态。
   */
  setMemberState(state: MemberState) {
    this.whiteboard?.callHandler("room.setMemberState", [state])
  }

  /**
   * 复制选中内容。
   */
  copy(): void {
    this.whiteboard?.callHandler("room.sync.copy", []);
  }

  /**
   * 粘贴复制的内容。
   */
  paste(): void {
    this.whiteboard?.callHandler("room.sync.paste", []);
  }

  /**
   * 复制并粘贴选中的内容。
   */
  duplicate(): void {
    this.whiteboard?.callHandler("room.sync.duplicate", []);
  }

  /**
   * 删除选中的内容。
   */
  deleteOperation(): void {
    this.whiteboard?.callHandler("room.sync.delete", []);
  }

  /**
   * 开启/禁止本地序列化。
   *
   * 设置 `disableSerialization(true)` 后，undo redo 计数不生效、以下方法将不生效：
   * - `redo`
   * - `undo`
   * @param disable 默认为 true
   */
  disableSerialization(disable: boolean): void {
    this.whiteboard?.callHandler("room.sync.disableSerialization", [disable]);
  }

  /**
   * 重做，即回退撤销操作。
   *
   * @note 该方法仅当 disableSerialization 设为 `false` 时生效。
   */
  redo(): void {
    this.whiteboard?.callHandler("room.redo", [])
  }

  /**
   * 撤销上一步操作。
   *
   * @note 该方法仅当 disableSerialization 设为 `false` 时生效。
   */
  undo(): void {
    this.whiteboard?.callHandler("room.undo", [])
  }

  /**
   * 切换视角模式。
   */
  setViewMode(viewMode: ViewMode): void {
    this.whiteboard?.callHandler("room.setViewMode", [viewMode]);
  }

  /**
   * 主动断开与互动白板实时房间实例的连接。
   */
  disconnect(): Promise<object> { return this.leaveRoom(); }

  /** Wait for this actual host's pending/active Room cleanup; detach does not release ownership. */
  leaveRoom = (): Promise<object> => {
    this.cancelPendingJoins(new Error('Cancelled'));
    const owner = this.owner;
    const bridge = owner?.bridge ?? this.attachment ?? this.detachedAttachment;
    if (this.attachment && this.attachment !== bridge) this.attachment.cancelPendingJoins();
    return new Promise<object>((resolve, reject) => {
      if (!bridge) { reject(new Error('Whiteboard is not attached')); return; }
      bridge.leaveRoom((result: object) => {
        if (typeof result === 'string') {
          const error = SDKError.promiseError(result);
          if (error) {
            reject(error.code === 'LeavePending' || error.code === 'LeaveRetryable' ? error : new Error(error.toString()));
            return;
          }
        }
        if (this.owner === owner) this.owner = undefined;
        resolve(typeof result === 'string' ? JSON.parse(result) as object : result);
      });
    });
  }

  /**
   * 插入图片显示区域。
   */
  insertImage(info: ImageInformation): void {
    if (!info.uuid) {
      info.uuid = util.generateRandomUUID();
    }
    this.whiteboard?.callHandler("room.insertImage", [info]);
    this.whiteboard?.callHandler("room.completeImageUpload", [info.uuid, info.url!!])
  }


  /**
   * 获取房间的所有状态。
   */
  getRoomState(): Promise<RoomState> {
    return new Promise<RoomState>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.state.getRoomState", [], (result: object | string | boolean | undefined) => {
        const roomState = this.parseJsonResult<RoomState>(result, reject);
        if (roomState === null) return;
        const pageState: ESObject = roomState.pageState;
        if (!this.isRecord(roomState) || (pageState !== undefined &&
          (!this.isRecord(pageState) || !Number.isFinite(pageState.index) || !Number.isFinite(pageState.length)))) {
          reject(new Error('Invalid room state result'));
          return;
        }
        resolve(roomState);
      });
    });
  }

  /**
   * 获取房间的连接状态。
   */
  getRoomPhase(): Promise<RoomPhase> {
    return new Promise<RoomPhase>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) return;
      this.whiteboard?.callHandler("room.getRoomPhase", [], (result: object | string | boolean | undefined) => {
        if (this.rejectOnSdkError(result, reject)) return;
        if (typeof result === 'string') {
          const phase = toRoomPhase(result)
          if (phase) {
            resolve(phase)
          } else {
            reject(new Error(`can not convert to room phase: ${result}`))
          }
        } else {
          reject(new Error("Expected string result, but got a different type"));
        }
      });
    });
  }

  /** Reads the current length of the local upload queue. */
  getIllusionQueueLength(): Promise<number> {
    return new Promise<number>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) return;
      this.whiteboard?.callHandler("room.getIllusionQueueLength", [], (result: ESObject) => {
        if (this.rejectOnSdkError(result, reject)) return;
        if (typeof result === 'number' && Number.isSafeInteger(result) && result >= 0) {
          resolve(result);
        } else {
          reject(new Error('Invalid illusion queue length'));
        }
      });
    });
  }

  /**
   * 获取房间的用户列表。
   *
   * @remarks
   * 房间的用户列表仅包含互动模式（具有读写权限）的用户，不包含订阅模式（只读权限）的用户。
   *
   * @return 用户列表
   */
  getRoomMembers(): Promise<RoomMember[]> {
    return new Promise<RoomMember[]>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.getRoomMembers", [], (result: object | string | boolean | undefined) => {
        const roomMembers = this.parseJsonResult<RoomMember[]>(result, reject);
        if (roomMembers) {
          resolve(roomMembers)
        }
      });
    });
  }

  /**
   * 获取房间内白板工具状态。
   */
  getMemberState(): Promise<MemberState> {
    return new Promise<MemberState>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.getMemberState", [], (result: object | string | boolean | undefined) => {
        const memberState = this.parseJsonResult<MemberState>(result, reject);
        if (memberState) {
          resolve(memberState)
        }
      });
    });
  }

  /**
   * 获取房间公共全局状态。
   */
  getGlobalState(): Promise<GlobalState> {
    return new Promise<GlobalState>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.getGlobalState", [], (result: object | string | boolean | undefined) => {
        const globalState = this.parseJsonResult<GlobalState>(result, reject);
        if (globalState) {
          resolve(globalState)
        }
      });
    });
  }

  /**
   * 获取当前房间视角状态。
   */
  getBroadcastState(): Promise<BroadcastState> {
    return new Promise<BroadcastState>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.getBroadcastState", [], (result: object | string | boolean | undefined) => {
        const broadcastState = this.parseJsonResult<BroadcastState>(result, reject);
        if (broadcastState) {
          resolve(broadcastState)
        }
      });
    });
  }

  /**
   * 获取房间当前场景组下的场景状态。
   *
   * @note
   * - 该方法为异步调用。
   * - 调用以下方法修改或新增场景后，你可以通过 {@link #getSceneState(Promise<SceneState> promise) getSceneState} 立即获取最新的场景状态。
   *   - {@link #setScenePath(String path) setScenePath}[1/2]
   *   - {@link #setScenePath(String path, Promise<Boolean> promise) setScenePath}[2/2]
   *   - {@link #putScenes(String, Scene[], int)}
   *
   * @param promise `Promise<SceneState>` 接口实例，详见 {@link com.herewhite.sdk.domain.Promise Promise}。你可以通过该接口获取 `getSceneState` 的调用结果：
   *                - 如果方法调用成功，则返回场景状态，详见 {@link com.herewhite.sdk.domain.SceneState SceneState}。
   *                - 如果方法调用失败，则返回错误信息。
   *
   */
  getSceneState(): Promise<SceneState> {
    return new Promise<SceneState>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.getSceneState", [], (result: object | string | boolean | undefined) => {
        const sceneState = this.parseJsonResult<SceneState>(result, reject);
        if (sceneState) {
          resolve(sceneState)
        }
      });
    });
  }

  /**
   * 获取当前房间内所有场景的信息。
   *
   * @param promise `Promise<Map<String, Scene[]>>` 接口实例，详见 {@link com.herewhite.sdk.domain.Promise Promise}。你可以通过该接口获取 `getEntireScenes` 方法的调用结果：
   *                - 如果方法调用成功，将返回当前房间内所有场景的信息。
   *                - 如果方法调用失败，将返回错误信息。
   */
  getEntireScenes(): Promise<Record<string, Scene[]>> {
    return new Promise<Record<string, Scene[]>>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("displayer.entireScenes", [], (result: object | string | boolean | undefined) => {
        const entireScenes = this.parseJsonResult<Record<string, Scene[]>>(result, reject);
        if (entireScenes === null) return;
        if (!this.isRecord(entireScenes) || !Object.keys(entireScenes).every((path: string): boolean => {
          const scenes: ESObject = entireScenes[path];
          return Array.isArray(scenes) && scenes.every((scene: ESObject): boolean =>
            this.isRecord(scene) && typeof scene.name === 'string');
        })) {
          reject(new Error('Invalid entire scenes result'));
          return;
        }
        resolve(entireScenes);
      });
    });
  }

  /**
   * 切换至指定的场景。
   * 方法调用成功后，房间内的所有用户看到的白板都会切换到指定场景。
   */
  setScenePath(path: string): Promise<boolean> {
    return new Promise<boolean>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) return;
      this.whiteboard?.callHandler("room.setScenePath", [path], (result: object | string | boolean | undefined) => {
        if (typeof result === 'string') {
          const error = SDKError.promiseError(result)
          if (error) {
            reject(error)
          } else {
            resolve(true)
          }
        } else {
          reject(new Error("Expected string result, but got a different type"));
        }
      })
    });
  }

  /**
   * 切换至当前场景组下的指定场景。
   *
   * 方法调用成功后，房间内的所有用户看到的白板都会切换到指定场景。
   * 指定的场景必须在当前场景组中，否则方法调用会失败。
   *
   * @param index - 目标场景在当前场景组下的索引号。
   * @returns 一个 `Promise<boolean>`，用于获取 `setSceneIndex` 的调用结果：
   *   - 如果方法调用成功，则返回 `true`。
   *   - 如果方法调用失败，则抛出错误信息。
   */
  setSceneIndex(index: number): Promise<boolean> {
    return new Promise<boolean>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) return;
      this.whiteboard?.callHandler("room.setSceneIndex", [index], (result: object | string | boolean | undefined) => {
        if (typeof result === 'string') {
          const error = SDKError.promiseError(result)
          if (error) {
            reject(error)
          } else {
            resolve(true)
          }
        } else {
          reject(new Error("Expected string result, but got a different type"));
        }
      })
    });
  }

  /**
   * 在指定场景组下插入多个场景。
   *
   * @remarks
   * 调用该方法插入多个场景后不会切换到新插入的场景。如果要切换至新插入的场景，需要调用 `setScenePath`。
   *
   * @param dir - 场景组名称，必须以 `/` 开头。不能为场景路径。
   * @param scenes - 由多个场景构成的数组。单个场景的字段详见 {@link Scene}。
   * @param index - 待插入的多个场景中，第一个场景在该场景组的索引号。
   *   - 如果传入的索引号大于该场景组已有场景总数，新插入的场景会排在现有场景的最后。
   *   - 场景的索引号从 0 开始。
   */
  putScenes(dir: string, scenes: Scene[], index: number) {
    this.whiteboard?.callHandler("room.putScenes", [dir, scenes, index])
  }

  /**
   * 移动场景。
   *
   * 成功移动场景后，场景路径也会改变。
   *
   * @remarks
   * - 该方法只能移动场景，不能移动场景组，即 `sourcePath` 只能是场景路径，不能是场景组路径。
   * - 该方法支持改变指定场景在当前所属场景组下的位置，也支持将指定场景移至其他场景组。
   *
   * @param sourcePath - 需要移动的场景原路径。必须为场景路径，不能是场景组的路径。
   * @param targetDirOrPath - 目标场景组路径或目标场景路径：
   *   - 当 `targetDirOrPath` 设置为目标场景组路径时，表示将指定场景移至其他场景组中，场景路径会发生改变，但是场景名称不变。
   *   - 当 `targetDirOrPath` 设置为目标场景路径时，表示改变指定场景在当前场景组的位置，场景路径和场景名称都会发生改变。
   */
  moveScene(srcPath: string, dstPath: string) {
    this.whiteboard?.callHandler("room.moveScene", [srcPath, dstPath])
  }

  removeScenes(dirOrPath: string) {
    this.whiteboard?.callHandler("room.removeScenes", [dirOrPath])
  }

  /**
   * 清除当前场景的所有内容。
   *
   * @param retainPpt 是否保留 PPT 内容：
   *                  - `true`：保留 PPT。
   *                  - `false`：连 PPT 一起清空。
   */
  cleanScene(retainPpt?: boolean) {
    this.whiteboard?.callHandler("room.cleanScene", [retainPpt ?? true])
  }

  /**
   * 刷新白板的界面。
   * <p>
   * 当 `WhiteboardView` 出现改变时，需要手动调用该方法刷新白板的界面。
   */
  refreshViewSize() {
    this.whiteboard?.callHandler("displayer.refreshViewSize", [])
  }

  /**
   * 根据指定的动画模式调整视角，以保证完整显示 PPT 的内容。
   *
   * @param mode 视角调整时的动画模式。
   */
  scalePptToFit(mode?: AnimationMode) {
    this.whiteboard?.callHandler("displayer.scalePptToFit", [mode ?? AnimationMode.Continuous])
  }

  /**
   * 禁止/允许用户调整视角。
   *
   * 该方法用于禁止或允许用户通过触屏手势移动或缩放视角。
   *
   * @param disable 是否禁止用户调整视角：
   *  - `true`: 禁止用户调整视角。
   *  - `false`: (默认) 允许用户调整视角。
   */
  disableCameraTransform(disable: boolean) {
    this.whiteboard?.callHandler("room.disableCameraTransform", [disable])
  }

  /**
   * 禁止/允许用户操作白板工具。
   *
   * @param disable 是否禁止用户操作白板工具：
   *  - `true`：禁止用户操作白板工具操作。
   *  - `false`：（默认）允许用户操作白板工具输入操作。
   */
  disableDeviceInputs(disable: boolean) {
    this.whiteboard?.callHandler("room.disableDeviceInputs", [disable])
  }

  /**
   * 多窗口模式下，禁止/允许窗口操作。
   *
   * @param disable - 是否禁止窗口操作：
   *   - `true`：禁止窗口操作。
   *   - `false`：（默认）允许窗口操作。
   */
  disableWindowOperation(disable: boolean) {
    this.whiteboard?.callHandler("room.disableWindowOperation", [disable])
  }

  //----------------------------------------------------------------
  // 以下接口为多窗口开启时生效
  //----------------------------------------------------------------

  /**
   * 设置多窗口显示比例
   *
   * @param ratio 高与宽比例, 初始化默认值 9:16
   */
  setContainerSizeRatio(ratio: number) {
    // bridge.callHandler("room.setContainerSizeRatio", new Object[]{ratio});
    this.whiteboard?.callHandler("room.setContainerSizeRatio", [ratio])
  }

  /**
   * 设置设置暗色模式
   *
   * @param colorScheme
   */
  setPrefersColorScheme(colorScheme: WindowPrefersColorScheme) {
    this.whiteboard?.callHandler("room.setPrefersColorScheme", [colorScheme])
  }

  /** Register a custom app in the current WebView. Await before joining to restore existing windows. */
  async registerAppWithParams(params: WhiteRegisterAppParams): Promise<void> {
    const hasScript: boolean = !!params.javascriptString;
    if (!params.kind?.trim() || hasScript === !!params.url ||
      (hasScript && !params.variable?.trim())) {
      throw new Error('InvalidRegisterAppParams');
    }
    const request: WhiteRegisterAppParams = JSON.parse(JSON.stringify(params)) as WhiteRegisterAppParams;
    const bridge: DsBridge = await this.attached(15000);
    if (!bridge.preparationInfo().ready) {
      await this.prepareCompletion();
    }
    if (this.attachment !== bridge) throw new Error('HostInvalid');
    return new Promise<void>((resolve, reject) => {
      bridge.registerApp(request, (result: object) => {
        if (this.attachment !== bridge) {
          reject(new Error('HostInvalid'));
          return;
        }
        if (this.rejectOnSdkError(result, reject)) return;
        if (result !== null && result !== undefined) {
          reject(new Error('InvalidRegisterAppResult'));
          return;
        }
        resolve();
      });
    });
  }

  /**
   * 添加窗口
   *
   * @param appParam
   * @returns appId 唯一窗口ID
   */
  addApp(appParam: WindowAppParam): Promise<string> {
    return new Promise<string>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.addApp", [appParam.kind, appParam.options, this.resolveWindowAppAttributes(appParam)],
        (result: object | string | boolean | undefined) => {
          if (typeof result !== 'string') {
            reject(new Error("Expected string result, but got a different type"));
            return;
          }
          const sdkError = SDKError.promiseError(result);
          if (sdkError) {
            reject(new Error(sdkError.toString()));
          } else {
            resolve(result);
          }
        })
    });
  }

  /** Restores the MainView originSize and origin camera when originSize mode is enabled. */
  fitOriginSizeAndCamera(): void {
    this.whiteboard?.callHandler("room.fitOriginSizeAndCamera", []);
  }

  private resolveWindowAppAttributes(appParam: WindowAppParam): object | undefined {
    if (!appParam.originSize) {
      return appParam.attributes;
    }
    const resolved: ResolvedWindowAppAttributes = appParam.attributes
      ? JSON.parse(JSON.stringify(appParam.attributes)) as ResolvedWindowAppAttributes
      : new ResolvedWindowAppAttributes();
    resolved.originSize = appParam.originSize;
    return resolved;
  }

  /**
   * 关闭窗口
   * @param appId
   */
  closeApp(appId: string): Promise<boolean> {
    return new Promise<boolean>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.closeApp", [appId], (result: object | string | boolean | undefined) => {
        if (this.rejectOnSdkError(result, reject)) return;
        if (result !== undefined && result !== null) {
          reject(new Error('Expected an empty closeApp result'));
          return;
        }
        resolve(true)
      })
    });
  }

  /**
   * 设置多窗口下焦点窗口，并等待焦点真正提交。
   * Lazy 模式等待目标 App setup 和 focus commit；非 Lazy 模式保持同步切换并立即返回 true。
   *
   * @param appId
   * @returns true 表示房间 focus 与本地 Box 焦点、zIndex 已提交；false 表示请求被取代或状态未提交。setup 失败或超时仅记录日志，不决定返回值
   */
  focusApp(appId: string): Promise<boolean> {
    return new Promise<boolean>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.focusApp", [appId], (result: object | string | boolean | undefined) => {
        if (typeof result === 'boolean') {
          resolve(result);
          return;
        }
        const committed = this.parseJsonResult<boolean>(result, reject, true);
        if (committed === null) return;
        if (typeof committed !== 'boolean') {
          reject(new Error('Expected boolean focus result'));
          return;
        }
        resolve(committed);
      });
    });
  }

  /**
   * 查询窗口信息
   *
   * @param appId
   */
  queryApp(appId: string): Promise<WindowAppSyncAttrs> {
    return new Promise<WindowAppSyncAttrs>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.queryApp", [appId], (result: object | string | boolean | undefined) => {
        const appInfo = this.parseJsonResult<WindowAppSyncAttrs>(result, reject);
        if (appInfo) {
          resolve(appInfo)
        }
      })
    });
  }

  /**
   * 查询所有窗口信息
   */
  queryAllApps(): Promise<Record<string, WindowAppSyncAttrs>> {
    return new Promise<Record<string, WindowAppSyncAttrs>>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.queryAllApps", [], (result: object | string | boolean | undefined) => {
        const appMap = this.parseJsonResult<Record<string, WindowAppSyncAttrs>>(result, reject);
        if (appMap === null) return;
        if (!this.isRecord(appMap) || !Object.keys(appMap).every((id: string): boolean =>
          this.isRecord(appMap[id]) && typeof appMap[id].kind === 'string')) {
          reject(new Error('Invalid apps result'));
          return;
        }
        resolve(appMap);
      })
    });
  }

  /**
   * 添加新页面
   *
   * 添加页面之后不自动切换，需要调用`setSceneIndex`或者 `nextPage` 切换页面
   */
  addPage(param: AddPageParam = {}) {
    this.whiteboard?.callHandler("room.addPage", [param])
  }


  /**
   * 删除当前场景集指定页面，多窗口下限定为主白板场景集下页面
   */
  removePage(param: RemovePageParam = {}) {
    this.whiteboard?.callHandler("room.removePage", [param])
  }

  /**
   * 在指定位置插入文字。
   */
  insertText(x: number, y: number, text: string): Promise<string> {
    return new Promise<string>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.insertText", [x, y, text], (result: object | string | boolean | undefined) => {
        if (this.rejectOnSdkError(result, reject)) return;
        if (typeof result === 'string') {
          resolve(result);
        } else {
          reject(new Error("Expected string result, but got a different type"));
        }
      });
    });
  }

  /**
   * 更新指定文字内容。
   */
  updateText(identifier: string, text: string): void {
    this.whiteboard?.callHandler("room.updateText", [identifier, text]);
  }

  /**
   * 控制多窗口文档翻页或步进。
   */
  dispatchDocsEvent(event: WindowDocsEvent): Promise<DispatchDocsEventResult> {
    return new Promise<DispatchDocsEventResult>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.dispatchDocsEvent", [event.event, event.options ?? {}], (result: object | string | boolean | undefined) => {
        const parsed = this.parseJsonResult<DispatchDocsEventResult>(result, reject);
        if (parsed) {
          resolve(parsed);
        }
      });
    });
  }

  /** Returns the current observable unified page state. */
  getPageState(options?: WindowPageStateOptions): Promise<UnifiedPageState> {
    return new Promise<UnifiedPageState>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("room.getPageState", [options ?? {}], (result: object | string | boolean | undefined) => {
        const parsed = this.parseJsonResult<UnifiedPageState>(result, reject);
        if (parsed) {
          resolve(parsed);
        }
      });
    });
  }

  /**
   * 设置同步模式。
   */
  setSyncMode(useSyncMode: boolean): void {
    this.whiteboard?.callHandler("room.syncMode", [useSyncMode]);
  }

  /**
   * 切换到下一个页面
   */
  nextPage(): Promise<boolean> {
    return new Promise<boolean>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) return;
      this.whiteboard?.callHandler("room.nextPage", [], (result: object | string | boolean | undefined) => {
        if (this.rejectOnSdkError(result, reject)) return;
        if (typeof result === 'boolean') {
          resolve(result);
        } else {
          reject(new Error("Expected boolean result, but got a different type"));
        }
      });
    });
  }

  /**
   * 切换到上一个页面
   */
  prevPage(): Promise<boolean> {
    return new Promise<boolean>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) return;
      this.whiteboard?.callHandler("room.prevPage", [], (result: object | string | boolean | undefined) => {
        if (this.rejectOnSdkError(result, reject)) return;
        if (typeof result === 'boolean') {
          resolve(result);
        } else {
          reject(new Error("Expected boolean result, but got a different type"));
        }
      });
    });
  }

  /** Replace or clear the listener, including before attachment. Direct callbacks remain independent. */
  setSlideListener(listener?: SlideListener): void {
    this.slideListenerWasSet = true;
    this.slideListener = listener;
    this.slideListenerBinder?.(listener);
  }

  /** Set global Slide volume (0..1). Resolves after dispatch, not an audio playback ACK. */
  updateSlideVolume(volume: number): Promise<void> {
    if (!Number.isFinite(volume) || volume < 0 || volume > 1) return Promise.reject(new Error('InvalidSlideVolume'));
    if (!this.whiteboard) return Promise.reject(new Error('Whiteboard is not attached'));
    return this.whiteboard.postSlideMessage({ type: '@slide/_update_volume_', volume: volume });
  }

  /** Omit the zero-based index to reload the current page; otherwise render the specified page. */
  recoverSlide(slideId: string, slideIndex?: number): Promise<void> {
    if (!slideId || (slideIndex !== undefined && (!Number.isInteger(slideIndex) || slideIndex < 0 || slideIndex > 2147483647))) {
      return Promise.reject(new Error('InvalidSlideRecovery'));
    }
    if (!this.whiteboard) return Promise.reject(new Error('Whiteboard is not attached'));
    return this.whiteboard.postSlideMessage({ type: '@slide/_recover_', slideId: slideId,
      recoverBy: slideIndex === undefined ? 'reloadCurrentPage' : 'renderOtherPage',
      payload: { slideIndex: slideIndex ?? 0 } });
  }

  /** Recover the original presentation using both IDs from the resource failure callback. */
  recoverSlideSync(appId: string, slideId: string): Promise<void> {
    if (!appId?.trim() || !slideId?.trim()) {
      return Promise.reject(new SDKError('appId and slideId are required', 'Native Error', 'SLIDE_SYNC_RECOVERY_INVALID_ARGUMENT'));
    }
    const bridge = this.whiteboard;
    if (!bridge) {
      return Promise.reject(new SDKError('Whiteboard is not attached', 'Native Error', 'SLIDE_SYNC_RECOVERY_NOT_READY'));
    }
    return new Promise<void>((resolve, reject) => {
      bridge.callHandler('room.recoverSlideSync', [appId, slideId], (result: object | string | boolean | undefined) => {
        try {
          const value: ESObject = typeof result === 'string' ? JSON.parse(result) : result;
          if (this.isRecord(value)) {
            const error = SDKError.promiseErrorFromJson(value);
            if (error) reject(error);
            else resolve();
            return;
          }
        } catch (_) {
          // Surface malformed replies as a structured recovery error.
        }
        reject(new SDKError('Invalid Slide recovery response', 'Native Error', 'SLIDE_SYNC_RECOVERY_FAILED'));
      }, (error: Error): void => {
        reject(new SDKError(error.message, 'Native Error', 'SLIDE_SYNC_RECOVERY_FAILED'));
      });
    });
  }

  private notifySlideRtc(method: string, args: ESObject[], effects: boolean): void {
    const options = this.sdkOptions;
    const enabled: boolean = options !== undefined && options.enablePcmDataCallback !== true &&
      (effects ? options.enableRtcAudioEffectIntercept === true :
        options.enableRtcIntercept === true && options.enableRtcAudioEffectIntercept !== true);
    if (!enabled) throw new Error('SlideAudioBridgeNotEnabled');
    if (!this.whiteboard) throw new Error('Whiteboard is not attached');
    this.whiteboard.callHandler(method, args);
  }

  /** Forward the RTC backend's sound completion notification (Android/iOS setEffectFinished). */
  setEffectFinished(soundId: number): void { this.notifySlideRtc('rtc.setEffectFinished', [soundId], true); }
  /** RTC effect states: 810 playing, 811 paused, 813 stopped, 814 failed. */
  setEffectSoundId(soundId: number, state: number): void {
    this.notifySlideRtc('rtc.audioEffectCallback', [soundId, state], true);
  }
  setEffectDurationUpdate(filePath: string, duration: number): void {
    this.notifySlideRtc('rtc.effectDurationCallback', [filePath, duration], true);
  }
  /** Legacy mixing states: 710 playing, 711 paused, 713 stopped, 714 failed. */
  setMediaState(state: number, errorCode: number): void {
    this.notifySlideRtc('rtc.callback', [state, errorCode], false);
  }

  /** 查询 Slide 全局音量（0..1）。需已入房；默认 15000ms 超时。 */
  getSlideVolume(timeoutMs: number = 15000): Promise<number> {
    if (!this.whiteboard) return Promise.reject(new Error('Whiteboard is not attached'));
    return this.whiteboard.getSlideVolume(timeoutMs);
  }

  /** 导出 Slide 引擎日志，按分片顺序追加到沙箱文件；成功返回 true，失败 reject。 */
  requestSlideLog(path: string, timeoutMs: number = 15000): Promise<boolean> {
    if (!this.whiteboard) return Promise.reject(new Error('Whiteboard is not attached'));
    return this.whiteboard.requestSlideLog(path, timeoutMs);
  }

  /**
   * 获取 WebView 内本地日志状态。
   */
  getLocalLogState(): Promise<object> {
    return this.callSdkJsonMethod<object>("sdk.getLocalLogState");
  }

  /**
   * 收集 WebView 内本地日志。该接口主要用于诊断。
   */
  collectLocalLogs(): Promise<object> {
    return this.callSdkJsonMethod<object>("sdk.collectLocalLogs");
  }

  /**
   * 将 WebView 内本地日志刷新到持久化存储。
   */
  flushLocalLogs(): Promise<object> {
    return this.callSdkJsonMethod<object>("sdk.flushLocalLogs");
  }

  /**
   * 触发 WebView 内本地日志上传。
   */
  uploadLocalLogs(): Promise<object> {
    return this.callSdkJsonMethod<object>("sdk.uploadLocalLogs");
  }

  /** 重新加载当前聚焦场景中此前加载失败的背景图片。 */
  reloadBackgroundImage(params: ReloadBackgroundImageParams): Promise<ReloadBackgroundImageResult> {
    return new Promise<ReloadBackgroundImageResult>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("sdk.reloadBackgroundImage", [params],
        (result: object | string | boolean | undefined) => {
          const resultObj = this.parseJsonResult<ReloadBackgroundImageResult>(result, reject);
          if (resultObj) {
            resolve(resultObj);
          }
        });
    });
  }

  /** 查询指定白板、场景和 URL 是否已有任一来源的背景图。 */
  hasBackgroundImage(params: HasBackgroundImageParams): Promise<boolean> {
    return new Promise<boolean>((resolve, reject) => {
      if (this.rejectOnBridgeMissing(reject)) {
        return;
      }
      this.whiteboard?.callHandler("sdk.hasBackgroundImage", [params],
        (result: object | string | boolean | undefined) => {
          if (typeof result === 'boolean') {
            resolve(result);
            return;
          }
          if (typeof result === 'string') {
            const sdkError: SDKError | null = SDKError.promiseError(result);
            if (sdkError) {
              reject(sdkError);
              return;
            }
          }
          reject(new Error("Expected boolean result from hasBackgroundImage"));
        });
    });
  }
}
