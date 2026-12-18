# PPT 资源失败后的同步恢复

内嵌 Bridge `1731d818d13430e27b30e1fbd0681b90302ce4f6`，使用 `@netless/app-slide@0.2.113`。资源目录和 `carrot.yml` 对应同一提交。

## 监听本端渲染进度

入房前通过`WhiteboardCallbacks` 或其 `setSlideListener` 注册监听，以便收到首屏通知。`onSlideRenderStart` 和 `onSlideRenderEnd` 依次传入窗口 ID `appId` 和从 1 开始的页码 `pageIndex`。开始时可启动加载计时，成功完成时按窗口和页码收起提示。

渲染失败时可能没有完成通知，请一并处理 `onSlideError`。`onSlideError` 保留原有四个参数，末尾增加可选的 `appId`。两个入口都注册时会各自收到通知。恢复仍使用资源重试耗尽通知中的 `appId` 和 `slideId`。

## 监听资源失败

```typescript
callbacks.onSlideResourceMaxRetries = (url: string, message: string,
  jsStack?: string, appId?: string, slideId?: string,
  pageIndex?: number | null, isPreload?: boolean): void => {
  if (isPreload !== false || !appId || !slideId) return;
  // 业务展示提示，并保存这一次通知的 appId 和 slideId。
};
```

- `appId` 是课件窗口 ID，与白板应用的 App Identifier 不同。
- `slideId` 是该窗口内的 Slide 实例 ID。
- `pageIndex` 从 1 开始；资源不关联页面时可以为 `null`。
- `isPreload=true` 表示预加载失败；`false` 表示前台加载失败。
- 原有 `url`、`message`、`jsStack` 参数位置不变；新增上下文是可选参数。
- 新增参数顺序与 Android/iOS 一致：`appId`、`slideId`、`pageIndex`、`isPreload`。

## 从业务提示框恢复

用户在提示框中确认恢复后，使用原 `WhiteboardController` 和同一次通知的两个 ID：

```typescript
try {
  await controller.recoverSlideSync(appId, slideId);
  // 本次同步恢复完成。
} catch (error) {
  const code: string | undefined = (error as SDKError).code;
  // 按稳定字符串错误码处理提示框或稍后重试。
}
```

提示框由业务提供，恢复可以在通知回调返回以后发起。恢复期间的新翻页由 Slide 同步流程处理，学生保持只读。

| code | 业务处理 |
| --- | --- |
| `SLIDE_SYNC_RECOVERY_INVALID_ARGUMENT` | `appId` 或 `slideId` 为空。使用同一次失败通知中的两个非空 ID。 |
| `SLIDE_SYNC_RECOVERY_NOT_READY` | 房间、窗口或 Slide 尚未完成初始化。等待初始化完成后，由业务再次请求；SDK 不会自动补发这次调用。 |
| `SLIDE_SYNC_RECOVERY_UNAVAILABLE` | 当前没有可用的待补记录，例如记录已过期或操作缓存达到上限。停止对这次记录反复重试，等待有效同步状态或新的失败通知。 |
| `SLIDE_SYNC_RECOVERY_INSTANCE_INVALIDATED` | 原窗口、原实例或该次初始化已失效，结束这个实例的恢复提示。 |
| `SLIDE_SYNC_RECOVERY_CANCELLED` | 本次恢复已取消，可能因目标更新、连接状态变化或实例销毁。按当前房间状态处理；该码不代表恢复成功。 |
| `RESOURCE_ERROR` | 恢复过程中资源再次失败，业务可继续提供手动恢复。 |

待补记录从失败时起保留 120 秒，最多缓存 256 条页内操作；记录过期或再接收操作时已达到上限会清掉记录。因此，即使房间保持连接、两个 ID 仍有效，长时间后点击恢复也可能返回 `UNAVAILABLE`。若目标页已经渲染成功，调用仍可能直接成功，不会仅因超过 120 秒而失败。

完整结果以 `SDKError.code` 返回的 Bridge 字符串错误码为准。

## 验证记录

2026-12-11 在 MatePad DMG-W00（API 24 / ArkWeb 6.1）上通过延迟恢复第 4 页、补渲期间老师翻至第 5/6 页两个原生用例。设备内 13 个 Bridge 文件通过 Native ResourceManager SHA-256 核对；HAR、签名测试 HAP 构建成功，8 个离线测试脚本通过。详见 [验收记录](validation/slide-sync-recovery-3b2290d.json)。

2026-12-14 补充宿主失效、JS 投递失败时的恢复收尾，并统一新增回调参数顺序。本轮 8 个离线测试脚本通过，其中实际 Native/Bridge 协议测试 37 项，覆盖同步/异步投递失败、迟到回包及旧三参数回调兼容。当前环境缺少 Harmony 构建工具链，未重建 HAR/HAP、未重跑真机；上述产物和真机结果对应 2026-12-11 的源码。

普通退房会以 `SLIDE_SYNC_RECOVERY_CANCELLED` 结束该 Room 的待完成恢复，并清理传输回调，不依赖旧 JS 回包。新增正常退房、退房超时后替换 Room 的定向用例后，协议测试共 39 项通过，覆盖旧响应不影响新 Room；仍未重建 HAR/HAP 或重跑真机。详见[本轮验证记录](validation/slide-sync-recovery-lifecycle-20261214.json)。

同日补齐启动队列投递失败处理：提供投递错误回调的请求，在同步异常和异步拒绝时均一次性通知失败，启动回放继续处理后续调用，迟到响应不会重复通知。握手未完成时调用同步恢复会直接返回 `StaleScope`，不排队或自动补发。8 个离线检查脚本及 46 项 Native/Bridge 协议用例通过，含 5 项新增回归；未重建 HAR/HAP 或重跑真机。详见[投递修复验证记录](validation/slide-sync-recovery-dispatch-20261214.json)。

随后以 `e327d81` 的生产源码补做合入前验证：HAR、测试 HAP 构建通过，在 DMG-W00（OpenHarmony 6.1 / API 24）上通过延迟恢复第 4 页、补渲期间老师翻至第 5/6 页、补渲挂起时退房取消恢复三个用例。Native 参数与 13 项运行时 Bridge 资源逐项核对，页面截图已检查；三个临时房间禁用且关闭录制，测试凭据和转发清理完成。测试使用受控 HTTP 503 与挂起请求，没有模拟整机断网或强杀渲染进程；见[本轮构建及真机记录](validation/slide-sync-recovery-premerge-20261214.json)。
