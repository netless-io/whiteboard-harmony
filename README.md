# Whiteboard Harmony

**Whiteboard Harmony** 是一个适用于 HarmonyOS 的 Whiteboard SDK，提供与 Whiteboard 服务交互的接口。  
该项目分为两部分：

- **`library` 目录**：包含 Whiteboard 功能的接口实现代码。
- **`entry` 目录**：包含使用该 SDK 开发的示例应用。

## 功能简介

该项目展示了如何使用 Whiteboard 的核心功能：

- **[SingleBoard](entry/src/main/ets/pages/SingleBoard.ets)**：单白板模式示例。
- **[MultipleBoard](entry/src/main/ets/pages/MultipleBoard.ets)**：多窗口白板模式示例。
- **[HTML 课件](entry/src/main/ets/pages/EmbeddedPageBoard.ets)**：在入房前注册本地插件，在同一房间同步答题和滚动。拷贝 `demo.local.example.ets` 为同目录下的 `demo.local.ets` 并填入测试房间配置后运行。

## 快速开始

1. 确保使用 **DevEco Studio 5.0.0 Release** 或更高版本。
2. 下载或克隆该项目到本地。
3. 使用 DevEco Studio 打开项目并运行。

## 多窗口教具的自定义字体

开启 `useMultiViews` 和 `enableAppliancePlugin` 后，通过 `appliancePluginOptions.extras.textEditor` 注册字体。使用教具预加载时，在初始化 SDK 前传入配置。各端应使用相同的字体名称、文件和回退顺序。

```ts
import { ApplianceTextEditorOptions, WhiteboardOptions, WindowParams } from '@shengwang/whiteboard'

function configureFonts(options: WhiteboardOptions): void {
  const textEditor: ApplianceTextEditorOptions = {
    showFloatBar: false,
    canSelectorSwitch: false,
    rightBoundBreak: true,
    extendFontFaces: [
      { fontFamily: 'Noto Sans SC', src: 'https://example.com/fonts/sc.woff2' },
      { fontFamily: 'Noto Emoji', src: 'https://example.com/fonts/emoji.woff2' }
    ],
    loadFontFacesTimeout: 12000
  }
  options.useMultiViews = true
  options.enableAppliancePlugin = true
  options.appliancePluginOptions = { extras: { textEditor } }
  options.windowParams = new WindowParams().setOverwriteStyles(
    'html { font-family: "Noto Sans SC", "Noto Emoji", sans-serif; }'
  )
}
```

示例适用于新建配置。已有配置请将字段合入现有的 `extras` 和窗口样式。将示例 URL 换成允许 WebView 跨域读取的 HTTPS 字体文件地址。超时单位为毫秒，省略时使用插件默认值。字体注册完成后，`overwriteStyles` 中的 `font-family` 决定新建文字使用的字体。

## 贡献指南

如果您在使用过程中遇到问题或有改进建议，欢迎通过以下方式贡献：

- 提交 [Issue](https://github.com/netless-io/whiteboard-harmony/issues) 描述问题。
- 创建 [Pull Request](https://github.com/netless-io/whiteboard-harmony/pulls) 贡献代码改进。

## 开源许可

本项目基于 [MIT 协议](./LICENSE) 开源。
