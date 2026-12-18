## [0.2.20] - 2026-12-18

- 新增本端 Slide 渲染开始和完成回调，Slide 错误可返回课件窗口 ID。
- 支持自定义字体列表、加载超时与旧 WebView 字体请求取消。
- 内嵌 Bridge f39a948，使用 app-slide 0.2.113 和 White Web SDK 2.16.66。

## [0.2.19] - 2026-12-17

- 修复老师在最后一个动画结束前后连续点击下一步，导致学生停留在上一页的问题。
- 资源重试耗尽回调新增应用、幻灯片实例、页码和预加载标记。资源恢复后可调用 `WhiteboardController.recoverSlideSync` 继续同步。
- 退房或销毁宿主时结束仍在等待的恢复请求。
- 内嵌 Bridge `7e4a8a9`，使用 app-slide `0.2.113` 和 Slide `1.4.68`。

## [0.2.18] - 2026-12-09

- 新增 `WhiteboardController.registerAppWithParams`，支持在入房前注册自定义多窗口应用。
- 新增 HTML 课件 Demo，支持整页状态、一次性提醒和共用滚动位置。

## [0.2.17] - 2026-12-03

- 开放上传队列压力、异常、长度查询与可选逐帧结果。
- 保留离房中的结算事件，隔离旧房间回调。旧 Bridge 返回不支持，握手未完成返回 StaleScope。
- 内嵌官方主线 Bridge adc4096。

## [0.2.16] - 2026-12-02

- 补齐 19 项可选 Slide JSON 配置及 SlideFixedFrameSize，公开配置共 34 项，保留 false、合法 0 和省略值。
- 补齐 Controller.setSlideListener 的动态替换/清除、updateSlideVolume、recoverSlide，以及 Android/iOS 已有的 15 项音效、5 项混音和 iOS PCM Native 代理与状态回传。
- 内嵌 Bridge 94e1dea，使用 app-slide 0.2.111、Web SDK 2.16.64、WindowManager 1.0.30 和 Appliance Plugin 1.1.50。

- 新增 Controller.getSlideVolume / requestSlideLog，提供音量查询、Slide 日志 UTF-8 追加导出及 Promise 成功/失败结果，支持超时和宿主生命周期清理。
- onSlideError 与 Android/iOS 统一：未知错误类型为 UNKNOWN，缺失或无效索引为 -1，保留非负 32 位整数索引（包括 0）。

## [0.2.15] - 2026-11-28

- Embed Bridge 914f623 to restore standard WebSocket constructor state constants and avoid an unnecessary close-wait timeout after the old socket is already CLOSED.
- Keep genuine CLOSING waits and existing reconnect/cleanup behavior; preserve Web SDK 2.16.63, WindowManager 1.0.29, Appliance Plugin 1.1.49 and app-slide 0.2.109.

# 版本更新记录

## [0.2.14] - 2026-11-12

- 修复 getRoomState / entireScenes / 多窗口 API 的返回解析、错误透传及缺少 Bridge 时永久等待的问题。
- 修复组件卸载后的旧 owner 残留、同身份宿主接替和同宿主再次入房；旧离房失败/超时记录异常后继续新的入房。
- 支持页面重载/导航后重新入房，隔离迟到回调；保持普通入房、显式预加载与后台自动重连的现有行为。
- 内嵌 Bridge 6b1e3cd；Web SDK 2.16.63、WindowManager 1.0.29、Appliance Plugin 1.1.49、app-slide 0.2.109 均保持不变。

## [0.2.13] - 2026-11-09

- 内嵌正式 Bridge 0a3fd1f：white-web-sdk 2.16.63、appliance-plugin 1.1.49、window-manager 1.0.29、app-slide 0.2.109。
- 普通模式隔离可选预加载：App 列表省略/[] 均关闭；新增 enablePreLoadAppliancePlugin 默认 false，与 enableAppliancePlugin 同时开启才提前准备教具探针及所需 Worker。
- 保留显式模型、动态配置、App 类和教具准备能力；构造阶段无隐式 15 秒截止时间，入房复用准备任务并按既有超时/失败规则回退。
- Demo 对齐 Android/iOS：普通点击后挂载立即入房，预加载候课复用同一 Web/Controller，区分基础 prepareCompletion 与单次可选 onPreloadStateChange。

## [0.2.12] - 2026-11-06

- 升级内嵌正式 Bridge 至 c577b39：white-web-sdk 2.16.62、window-manager 1.0.28、appliance-plugin 1.1.48、app-slide 0.2.109；同步正式 Worker 资源。
- 新增推荐基础准备接口 prepareCompletion(timeoutMs = 15000): Promise<void>，使用 getPreparationInfo 读取诊断；旧 prepare 标记 deprecated 并保留原返回及错误。支持同一 Whiteboard/Controller 候课、取消准备并复用 SDK 入房，隔离卸载、替换和旧入房回调。
- 新增 enableModelPreload（默认 false）与 preloadBuiltinApps（默认 Slide/Presentation，[] 关闭额外类预热）；App 类、模型和教具准备相互独立。
- 新增单次 onPreloadStateChange，支持 success/warn、晚监听与旧文档/取消过滤；可选准备失败不阻塞正常入房。
- 补齐 SDK region、apiHosts、Slide 共享媒体音量配置（默认 false），保留配置快照及真实 JSON 中显式 false/0 与省略的区别。
- 对齐 Slide showRenderError 默认 false，保留显式 true；补齐可选的 PPT 音视频播放/暂停无参通知并隔离宿主异常。
- 补齐 Slide 渲染错误、资源重试耗尽、链接点击与异步资源 URL 拦截，通过 WhiteboardCallbacks 或 SlideListener 接入。
- 补齐 enableSlideInterrupterAPI 和 Slide 资源重试、错误显示、调试、Canvas 2D、背景色及隐藏行为配置。
- 支持异步 Bridge 回传和回调作用域校验，保留原始错误消息与 JS 堆栈。

## [0.2.11] - 2026-10-21

- 升级内嵌 Bridge 至 30bf490，app-slide 0.2.108、Slide 1.4.65；沿用 white-web-sdk 2.16.59、window-manager 1.0.25、appliance-plugin 1.1.45。
- 新增 leaveRoom，保留 disconnect 原有公开入口；两者等待所属 Room 完成清理并返回异步结果，重复调用复用清理结果。
- 隔离移动端 Room 生命周期与旧回调，同身份替换前等待旧实例退出；入房派发时记录 Native T0 和 traceId。
- 补充生命周期及真实 JSON 传输契约验证；本次缺少 Harmony 设备，设备 E2E 按发布负责人指示未执行。

## [0.2.10] - 2026-10-12

- 新增按入房 region 读取对应平台 OSS 动态配置，下载超时 5 秒，缺省或读取失败时沿用本地参数。
- 保留参数来源：宿主显式配置 > OSS 动态配置 > Native/Bridge 内置值 > Web SDK 默认值。
- 更新内嵌 Bridge 至 921f313：white-web-sdk 2.16.59、window-manager 1.0.25、appliance-plugin 1.1.45、app-slide 0.2.107。
- 添加 Native JSON 序列化及显式默认值回归测试。

## [0.2.9] - 2026.09.28

- 内嵌正式版 Bridge：`@netless/window-manager@1.0.23`、`@netless/app-slide@0.2.106`、`@netless/appliance-plugin@1.1.44`。
- 新增强制最大化、lazy setup、本地 App 缓存及 Slide `navigationButtonMode` 配置。
- `focusApp` 返回最终焦点提交结果；setup 失败或超时不单独决定返回值。
- 同步 Bridge 构建资源 `27527d0` 并扩展 LocalUnit 测试。

## [0.2.8] - 2026.09.14

- `dispatchDocsEvent` 扩展为 MainView、DocsViewer、Slide、Presentation 的统一异步入口；新增 `originSize`、`pageScaleRange`、`getPageState` 和 `onUnifiedPageStateChange` 契约。
- 升级内嵌正式版 `Whiteboard-bridge`，包含 `@netless/appliance-plugin@1.1.43`。
- 同步 ImageBitmap simple Worker service render barrier 修复，并保持 MainThread、OffscreenTransfer 流程隔离。
- 升级内嵌 Bridge 运行时依赖至 `@netless/window-manager@1.0.21`、`@netless/app-slide@0.2.104`。
- `WindowAppParam` 新增强类型 `originSize`，序列化为 `attributes.originSize`。
- `WhiteboardController.addApp` 等待 Web App setup 完成，失败时 reject 并清理半初始化窗口；新增 `fitOriginSizeAndCamera`。

## [0.2.7] - 2026.08.27

- 升级内嵌 `Whiteboard-bridge` 至提交 `f1dd751`，包含 `@netless/app-slide@0.2.103`。

## [0.2.6] - 2026.08.27

- 新增 Slide 页面状态变化回调 `onSlidePageStateChanged`，透传 `appId`、`page` 和 `pageCount`，页码从 1 开始。
- 修复 `setupFail` 回调对 Bridge JSON 字符串和对象参数的兼容处理。
- 修复 Harmony library 单元测试中的 ArkTS 类型错误，完整测试套件通过。

## [0.2.5] - 2026.08.21

- 修复 Harmony Bridge 回调参数为 JSON 字符串时无法正确解析的问题，确保 `onBackgroundImageLoad`、`onApplianceInitLoadingChange`、`onMessage` 和 Slide 错误事件能够正常分发。

## [0.2.4] - 2026.08.21

- `WhiteboardCallbacks` 新增 `sdkSetupFail`，用于在 SDK 初始化失败时通知业务侧重新初始化并重新加房，并与 Android、iOS 的公开接口命名保持一致。
- 公开导出 `SDKError`，提供初始化失败原因和 JS 堆栈信息。

## [0.2.3] - 2026.08.15

- 升级内嵌 `Whiteboard-bridge` 资源至提交 `42c7f0d`，将 `@netless/appliance-plugin` 从 `1.1.39` 升级至 `1.1.40`。
- 新增 `workerRenderModeBlacklist` 与 `workerCanvasContextBlacklist` 配置类型，支持按 Harmony ArkWeb 等运行时版本覆盖 Appliance Plugin Worker 渲染和 Canvas context 兼容性策略。
- 导出 `VersionWorkerBlacklist` 与 `WorkerBlacklistByRuntime`，供 Harmony 业务侧构造类型安全的 Worker 黑名单配置。

## [0.2.2] - 2026.08.14

- 升级内嵌 `Whiteboard-bridge` 资源至提交 `aa1dfd7`，包含 `appliance-plugin@1.1.39` 和 `window-manager@1.0.18`。
- 新增 `enableAppliancePlugin` 与 `appliancePluginOptions`，支持透传 cursor、同步、贝塞尔曲线和文本编辑器配置。
- Harmony demo 增加自定义 cursor 配置；模拟器验证时局部使用 2D canvas context。

## [0.2.1] - 2026.07.17

- 升级内嵌 `Whiteboard-bridge` jsbridge 资源，包含 `white-web-sdk@2.16.56`、本地日志上传链路、`window-manager@1.0.17` 以及 Presentation/Docs/Slide 课件能力更新。
- `WhiteboardOptions` 新增 `localLogOptions`，支持 Harmony 侧显式开启 WebView 内本地日志与上传配置。
- `WhiteboardCallbacks` 新增 `onLocalLogStateChange`，用于接收 bridge 侧本地日志运行状态变化。
- `WhiteboardOptions` 新增 `slideAppOptions`、`presentationAppOptions`，支持透传 Slide 缩放配置和 Presentation 内置课件配置。
- `WindowParams` 新增 `useBoxesStatus` 参数，用于开启每个窗口独立的状态管理；新增 `builtinAppOptions` 用于配置 window-manager 内置 App。
- 多窗口 API 补充 `dispatchDocsEvent` 的 `scalePage` 事件类型，用于统一缩放 DocsViewer、Slide 和 Presentation 课件页面。
- 更新 Harmony demo：开启本地日志、Slide `enableScale`、Presentation 课件插入、`scalePage` 操作按钮，以及固定高度滚动测试按钮区域。
- 补充单元测试覆盖本地日志 bridge 方法、内置 App 配置、`useBoxesStatus` 和课件配置透传。

## [0.2.0] - 2026.05.09

- 升级内嵌 `Whiteboard-bridge` jsbridge 资源。
- 对齐 Harmony 与 Android 已公开且 bridge 已支持的 `joinRoom`、`room`、多窗口和多页相关接口。
- 新增 `WhiteboardController` / 回调解析 / join 参数映射单元测试支持。

## [0.1.0] - 2024.12.09

- initial
