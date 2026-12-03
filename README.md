# Whiteboard Harmony

**Whiteboard Harmony** 是一个适用于 HarmonyOS 的 Whiteboard SDK，提供与 Whiteboard 服务交互的接口。  
该项目分为两部分：

- **`library` 目录**：包含 Whiteboard 功能的接口实现代码。
- **`entry` 目录**：包含使用该 SDK 开发的示例应用。

## 功能简介

该项目展示了如何使用 Whiteboard 的核心功能：

- **[SingleBoard](entry/src/main/ets/pages/SingleBoard.ets)**：单白板模式示例。
- **[MultipleBoard](entry/src/main/ets/pages/MultipleBoard.ets)**：多窗口白板模式示例。

## 快速开始

1. 确保使用 **DevEco Studio 5.0.0 Release** 或更高版本。
2. 下载或克隆该项目到本地。
3. 使用 DevEco Studio 打开项目并运行。

## White Web SDK 3.x Demo

`release/1.x` 使用内嵌的 White Web SDK 3.x Bridge。启动页提供单白板、多窗口各自开启或关闭 Appliance 的四种入口。四种入口默认预加载，多窗口预加载 Slide 和 Presentation，并开启最大化模式的课件懒加载。

四种模式每次进入课堂都会创建新房间。在调试版 Demo 的应用沙箱放置一次 `demo-sdk.private.json`，包含测试项目的 `appIdentifier` 和 `sdkToken`。例如通过 HDC 将本机私有文件送入沙箱。

```sh
hdc file send -b io.agora.whiteboard.example /path/to/demo-sdk.private.json /data/storage/el2/base/files/demo-sdk.private.json
```

首页单独的「预加载候课」示例使用 `demo.local.ets` 和 `preload.local.ets` 配置固定房间。

启用 `enableAppliancePlugin` 和 `enableApplianceDiagrams` 后，可在已连接的可写房间调用 `WhiteboardController.insertDiagram('markmap' | 'mermaid', source)`，返回图表 ID。图表开关同时适用于单白板和多窗口。

## 贡献指南

如果您在使用过程中遇到问题或有改进建议，欢迎通过以下方式贡献：

- 提交 [Issue](https://github.com/netless-io/whiteboard-harmony/issues) 描述问题。
- 创建 [Pull Request](https://github.com/netless-io/whiteboard-harmony/pulls) 贡献代码改进。

## 开源许可

本项目基于 [MIT 协议](./LICENSE) 开源。
