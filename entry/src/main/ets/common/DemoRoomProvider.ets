import { http } from '@kit.NetworkKit';
import { fileIo } from '@kit.CoreFileKit';

export interface DemoRoomCredentials {
  uuid: string;
  roomToken: string;
}

interface DemoRoomProviderConfig {
  appIdentifier: string;
  sdkToken: string;
}

interface CreatedRoom {
  uuid?: string;
}

export class DemoRoomProvider {
  private readonly config: DemoRoomProviderConfig;
  private request?: http.HttpRequest;
  private cancelled: boolean = false;

  constructor(filesDir: string) {
    try {
      const appConfig = filesDir + '/demo-sdk.private.json';
      const configPath = fileIo.accessSync(appConfig) ? appConfig : '/data/storage/el2/base/files/demo-sdk.private.json';
      this.config = JSON.parse(fileIo.readTextSync(configPath)) as DemoRoomProviderConfig;
      if (!this.config.appIdentifier?.trim() || !this.config.sdkToken?.trim()) throw new Error();
    } catch (_) {
      throw new Error('请在 Demo 沙箱配置 demo-sdk.private.json');
    }
  }

  get appIdentifier(): string {
    return this.config.appIdentifier;
  }

  async createRoom(): Promise<DemoRoomCredentials> {
    const created = JSON.parse(await this.post('/rooms', '{"limit":0,"isRecord":false}')) as CreatedRoom;
    if (!created || typeof created.uuid !== 'string' || !created.uuid) throw new Error('建房响应缺少房间 ID');
    const response = await this.post('/tokens/rooms/' + encodeURIComponent(created.uuid),
      '{"lifespan":3600000,"role":"admin"}');
    const roomToken = JSON.parse(response) as string;
    if (typeof roomToken !== 'string' || !roomToken) throw new Error('建房响应缺少 Room Token');
    return { uuid: created.uuid, roomToken: roomToken };
  }

  cancel(): void {
    this.cancelled = true;
    this.request?.destroy();
    this.request = undefined;
  }

  private async post(path: string, body: string): Promise<string> {
    if (this.cancelled) throw new Error('Cancelled');
    const request = http.createHttp();
    this.request = request;
    try {
      const response = await request.request('https://api.netless.link/v5' + path, {
        method: http.RequestMethod.POST,
        header: { 'Content-Type': 'application/json', region: 'cn-hz', token: this.config.sdkToken },
        extraData: body,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 10000,
        readTimeout: 10000
      });
      if (response.responseCode !== 201) throw new Error('创建测试房间失败 HTTP ' + response.responseCode);
      if (typeof response.result !== 'string') throw new Error('创建测试房间响应格式错误');
      return response.result;
    } finally {
      if (this.request === request) {
        this.request = undefined;
        request.destroy();
      }
    }
  }
}
