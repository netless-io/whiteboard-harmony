import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import {
  Region, Whiteboard, WhiteboardCallbacks, WhiteboardController, WhiteboardRoomOptions,
  WhiteboardSdkOptions, WindowAppParam, WindowParams
} from '@shengwang/whiteboard';
import { AppIdentifier, RoomId, RoomToken } from '../common/constant';

const QUIZ_URL = 'https://sdk.netless.link/whiteboard-native/demos/wb499/64f799b0280074e1/course.html';
const SCROLL_URL = 'https://sdk.netless.link/whiteboard-native/demos/wb499/1e92b8e0687fa78a/scroll-course.html';
const CONTAINER_RATIO = 3 / 4;

interface CoursePosition {
  sectionId: string;
  progress: number;
}

interface CourseState {
  containerSizeRatio: number;
  question?: number;
  revealed?: boolean;
  scrollPosition?: CoursePosition;
}

interface CourseStore {
  state: CourseState;
}

interface CourseAttributes {
  src: string;
  store: CourseStore;
  page: string;
}

interface CourseOptions {
  title: string;
}

@Entry
@Component
struct EmbeddedPageBoard {
  private controller: WhiteboardController = new WhiteboardController();
  private callbacks: WhiteboardCallbacks = new WhiteboardCallbacks();
  private sdkOptions: WhiteboardSdkOptions = {
    appIdentifier: AppIdentifier, useMultiViews: true, region: Region.CN_HZ,
  };
  private windowParams: WindowParams = new WindowParams().setContainerSizeRatio(CONTAINER_RATIO);
  private appId: string = '';
  private disposed: boolean = false;
  @State writable: boolean = true;
  @State joined: boolean = false;
  @State busy: boolean = false;
  @State status: string = '选择身份并入房';

  aboutToDisappear(): void {
    this.disposed = true;
    this.controller.cancelPreparation();
    this.controller.leaveRoom().catch((error: Error) => console.warn('EmbeddedPage leave: ' + error.message));
  }

  private async joinRoom(): Promise<void> {
    if (this.busy || this.joined || this.disposed) return;
    this.busy = true;
    this.status = '正在注册 EmbeddedPage';
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const bytes = await context.resourceManager.getRawFileContent('embedded-page/embedPage.iife.js');
      if (this.disposed) return;
      await this.controller.registerAppWithParams({
        kind: 'EmbeddedPage',
        javascriptString: util.TextDecoder.create('utf-8').decodeToString(bytes),
        variable: 'NetlessAppEmbeddedPage.default',
      });
      if (this.disposed) return;
      this.status = '正在入房';
      const roomOptions: WhiteboardRoomOptions = {
        roomUuid: RoomId, roomToken: RoomToken,
        uid: 'embedded-page-harmony-' + Date.now(), region: Region.CN_HZ,
        writable: this.writable, windowParams: this.windowParams,
      };
      await this.controller.joinRoom(roomOptions);
      if (this.disposed) return;
      this.joined = true;
      this.status = '已入房';
    } catch (error) {
      if (!this.disposed) this.status = (error as Error).message;
    } finally {
      if (!this.disposed) this.busy = false;
    }
  }

  private async openCourse(scroll: boolean): Promise<void> {
    if (this.busy || !this.joined || !this.writable) return;
    this.busy = true;
    try {
      if (this.appId) {
        await this.controller.closeApp(this.appId);
        this.appId = '';
      }
      const ratio = this.windowParams.containerSizeRatio ?? CONTAINER_RATIO;
      const state: CourseState = scroll
        ? { containerSizeRatio: ratio, scrollPosition: { sectionId: 'observe', progress: 0 } }
        : { containerSizeRatio: ratio, question: 0, revealed: false };
      const options: CourseOptions = { title: scroll ? '等值分数 · 滚动课件' : '课堂答题' };
      const attributes: CourseAttributes = {
        src: scroll ? SCROLL_URL : QUIZ_URL,
        store: { state },
        page: '',
      };
      const app: WindowAppParam = { kind: 'EmbeddedPage', options, attributes };
      this.appId = await this.controller.addApp(app);
      this.status = '已打开课件';
    } catch (error) {
      this.status = (error as Error).message;
    } finally {
      this.busy = false;
    }
  }

  private async leaveRoom(): Promise<void> {
    if (this.busy || !this.joined) return;
    this.busy = true;
    try {
      await this.controller.leaveRoom();
      this.appId = '';
      this.joined = false;
      this.status = '已离房';
    } catch (error) {
      this.status = (error as Error).message;
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 8 }) {
      Text(this.status).fontSize(16)
      Row({ space: 8 }) {
        Button(this.writable ? '可写' : '只读')
          .enabled(!this.joined && !this.busy)
          .onClick(() => { this.writable = !this.writable; })
        Button('入房').enabled(!this.joined && !this.busy).onClick(() => { this.joinRoom(); })
        Button('离房').enabled(this.joined && !this.busy).onClick(() => { this.leaveRoom(); })
      }
      Row({ space: 8 }) {
        Button('整页课件').enabled(this.joined && this.writable && !this.busy)
          .onClick(() => { this.openCourse(false); })
        Button('滚动课件').enabled(this.joined && this.writable && !this.busy)
          .onClick(() => { this.openCourse(true); })
      }
      Whiteboard({
        options: this.sdkOptions, controller: this.controller, callbacks: this.callbacks, autoJoin: false,
      }).layoutWeight(1).width('100%')
    }.width('100%').height('100%').padding({ top: 8 })
  }
}
