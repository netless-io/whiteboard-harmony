import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { Whiteboard, WhiteboardCallbacks, WhiteboardController, WhiteboardSdkOptions, WhiteboardRoomOptions, WindowParams, WindowAppParam, PreparationInfo, Region } from '@shengwang/whiteboard';
import { AppIdentifier } from '../common/constant';
import { PreloadRoomUuid, PreloadRoomToken } from '../common/preload.local';
import { DemoRoomCredentials, DemoRoomProvider } from '../common/DemoRoomProvider';

interface PreloadDemoRecord {
  event: string;
  timeMs: number;
  sincePrepareRequestMs: number;
  native?: PreparationInfo;
}

interface PreloadBoardRoute {
  mode?: string;
}

interface DemoSlideAttributes {
  taskId: string;
  url: string;
}

interface DemoSlideOptions {
  scenePath: string;
  title: string;
}

@Entry
@Component
struct PreloadBoard {
  private controller: WhiteboardController = new WhiteboardController();
  private sdkOptions: WhiteboardSdkOptions = { appIdentifier: AppIdentifier, useMultiViews: true, enableAppliancePlugin: true, enablePreLoadAppliancePlugin: true, preloadBuiltinApps: ['Slide', 'Presentation'], appliancePluginOptions: { extras: { useWorker: "auto", useSimple: true, allowImageBitmapFallback: true } } };
  private callbacks: WhiteboardCallbacks = new WhiteboardCallbacks();
  @State status: string = '正在准备白板…';
  @State prepared: boolean = false;
  @State joined: boolean = false;
  @State multiViews: boolean = true;
  @State diagrams: boolean = false;
  @StorageLink('WhiteWorkerProbeAction') @Watch('onWorkerProbeAction') private workerAction: string = '';
  @State joining: boolean = false;
  @State leaving: boolean = false;
  private disposed: boolean = false;
  private selectedMode: boolean = false;
  private roomProvider?: DemoRoomProvider;
  private roomGeneration: number = 0;
  private probeTimer?: number;
  private prepareRequestedAt: number = 0;

  private onWorkerProbeAction(): void {
    if (!AppStorage.get<boolean>('WhiteWorkerProbe')) return;
    if (this.workerAction === 'join' && this.prepared) this.enterClass();
    if (this.workerAction === 'leave' && this.joined) this.leaveClass();
  }

  private record(event: string): void {
    const record: PreloadDemoRecord = { event: event, timeMs: new Date().getTime(), sincePrepareRequestMs: new Date().getTime() - this.prepareRequestedAt, native: this.controller.getPreparationInfo() };
    console.info('WHITE_PRELOAD_DEMO ' + JSON.stringify(record));
  }
  aboutToAppear(): void {
    const mode = (router.getParams() as PreloadBoardRoute | undefined)?.mode;
    if (mode === 'single-off' || mode === 'single-on' || mode === 'multi-off' || mode === 'multi-on') {
      this.selectedMode = true;
      try {
        const context = getContext(this) as common.UIAbilityContext;
        this.roomProvider = new DemoRoomProvider(context.filesDir);
      } catch (error) {
        this.status = (error as Error).message;
        return;
      }
      this.multiViews = mode.startsWith('multi');
      this.diagrams = mode.endsWith('-on');
      this.sdkOptions = {
        appIdentifier: this.roomProvider.appIdentifier,
        region: Region.CN_HZ,
        useMultiViews: this.multiViews,
        enableModelPreload: true,
        enableAppliancePlugin: this.diagrams,
        enableApplianceDiagrams: this.diagrams,
        enablePreLoadAppliancePlugin: this.diagrams,
        preloadBuiltinApps: this.multiViews ? ['Slide', 'Presentation'] : [],
        appliancePluginOptions: this.diagrams ?
          { extras: { useWorker: 'auto', useSimple: true, allowImageBitmapFallback: true } } : undefined
      };
    }
    if (AppStorage.get<boolean>('WhiteWorkerProbe')) {
      const mode = AppStorage.get<string>('WhiteWorkerProbeMode');
      this.sdkOptions.appliancePluginOptions = { extras: { useWorker: mode === 'mainThread' ? 'mainThread' : 'auto', useSimple: mode !== 'dual', allowImageBitmapFallback: true } };
    }
    this.callbacks.onPreloadStateChange = (result): void => {
      if (this.disposed) return;
      // Reports optional preparation only; input readiness is checked after join.
      console.info('WHITE_PRELOAD_OPTIONAL ' + JSON.stringify(result));
      this.record('optional_preload_complete');
    };
    this.prepareRequestedAt = new Date().getTime(); this.record('prepare_request');
    // Optional base JS readiness; onPreloadStateChange reports optional preparation separately.
    // Wait for room/input readiness before actual drawing.
    this.controller.prepareCompletion().then(() => {
      if (this.disposed) return;
      this.prepared = true; this.status = '白板已准备，等待进入课堂'; this.record('prepared');
      if (AppStorage.get<boolean>('WhitePreloadProbe')) this.probeTimer = setTimeout(() => this.enterClass(), 2000);
    }).catch((error: Error) => {
      if (!this.disposed) { this.status = error.message; this.record('prepare_error'); }
    });
  }
  aboutToDisappear(): void {
    this.disposed = true;
    this.roomGeneration++;
    this.clearProbeTimer();
    this.roomProvider?.cancel();
    this.controller.cancelPreparation();
    if (!this.leaving) this.controller.leaveRoom().catch((error: Error) => console.error('Preload leave failed: ' + error.message));
  }
  private clearProbeTimer(): void {
    if (this.probeTimer !== undefined) clearTimeout(this.probeTimer);
    this.probeTimer = undefined;
  }
  private isCurrentRoom(generation: number): boolean {
    return !this.disposed && this.roomGeneration === generation;
  }
  private async enterClass(): Promise<void> {
    if (!this.prepared || this.joining || this.joined || this.leaving || this.disposed) return;
    this.clearProbeTimer();
    const generation = ++this.roomGeneration;
    this.joining = true; this.status = '正在进入课堂…'; this.record('join_entry');
    try {
      const credentials: DemoRoomCredentials = this.roomProvider ? await this.roomProvider.createRoom() :
        { uuid: PreloadRoomUuid, roomToken: PreloadRoomToken };
      if (!this.isCurrentRoom(generation)) return;
      const windowParams = this.multiViews ? new WindowParams() : undefined;
      if (this.selectedMode) {
        windowParams?.setForceMaximized(true).setLazySetupInMaximizedMode(true).setMaxCachedAppsInMaximizedMode(1);
      }
      const room: WhiteboardRoomOptions = { roomUuid: credentials.uuid, roomToken: credentials.roomToken,
        uid: 'harmony-preload-' + new Date().getTime(), region: Region.CN_HZ, writable: true, windowParams: windowParams };
      await this.controller.joinRoom(room);
      if (!this.isCurrentRoom(generation)) return;
      this.joined = true; this.status = '已进入课堂'; this.record('room_ready');
      if (AppStorage.get<boolean>('WhitePreloadProbe')) {
        this.probeTimer = setTimeout(() => { if (this.isCurrentRoom(generation)) this.leaveClass(); }, 5000);
      }
    } catch (error) {
      if (this.isCurrentRoom(generation)) { this.status = (error as Error).message; this.record('join_error'); }
    } finally {
      if (this.isCurrentRoom(generation)) this.joining = false;
    }
  }
  private async leaveClass(): Promise<void> {
    if (!this.joined || this.leaving || this.disposed) return;
    this.clearProbeTimer();
    const generation = ++this.roomGeneration;
    this.leaving = true;
    this.joined = false;
    this.status = '正在退出课堂…';
    try {
      await this.controller.leaveRoom();
      if (this.isCurrentRoom(generation)) { this.status = '已退出课堂'; this.record('left'); }
    } catch (error) {
      if (this.isCurrentRoom(generation)) { this.status = (error as Error).message; this.record('leave_error'); }
    } finally {
      if (this.isCurrentRoom(generation)) this.leaving = false;
    }
  }

  private async openSlide(): Promise<void> {
    if (!this.joined || this.leaving || this.disposed) return;
    const generation = this.roomGeneration;
    const attributes: DemoSlideAttributes = {
      taskId: '9340e8e067bc11ec8f582b1b98453394',
      url: 'https://convertcdn.netless.link/dynamicConvert'
    };
    const options: DemoSlideOptions = { scenePath: '/harmony-demo-slide/' + Date.now(), title: 'Slide' };
    const app: WindowAppParam = {
      kind: 'Slide',
      options: options,
      attributes: attributes
    };
    try {
      await this.controller.addApp(app);
      if (this.isCurrentRoom(generation)) this.status = '已打开 Slide';
    } catch (error) {
      if (this.isCurrentRoom(generation)) this.status = (error as Error).message;
    }
  }

  private async insertDiagram(kind: 'markmap' | 'mermaid'): Promise<void> {
    if (!this.joined || this.leaving || this.disposed) return;
    const generation = this.roomGeneration;
    const source = kind === 'markmap' ? '# 白板\n- 课程\n- 批注' : 'flowchart LR\nA[进入课堂] --> B[白板]';
    try {
      await this.controller.insertDiagram(kind, source);
      if (this.isCurrentRoom(generation)) this.status = '已插入 ' + kind;
    } catch (error) {
      if (this.isCurrentRoom(generation)) this.status = (error as Error).message;
    }
  }
  build() {
    Column() {
      Text(this.status).fontSize(20).padding(12)
      Row() {
        Button('进入测试课堂').enabled(this.prepared && !this.joining && !this.joined && !this.leaving).onClick(() => { this.enterClass(); })
        Button('退出课堂').enabled(this.joined && !this.leaving).onClick(() => { this.leaveClass(); })
      }
      if (this.joined) {
        Row() {
          if (this.multiViews) {
            Button('Slide').onClick(() => { this.openSlide(); })
          }
          if (this.diagrams) {
            Button('Markmap').onClick(() => { this.insertDiagram('markmap'); })
            Button('Mermaid').onClick(() => { this.insertDiagram('mermaid'); })
          }
        }
      }
      // This Web node stays mounted while waiting, joining and teaching.
      Whiteboard({ options: this.sdkOptions, controller: this.controller, callbacks: this.callbacks, autoJoin: false }).layoutWeight(1)
    }.width('100%').height('100%')
  }
}
