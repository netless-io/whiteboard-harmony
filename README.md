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

## 贡献指南

如果您在使用过程中遇到问题或有改进建议，欢迎通过以下方式贡献：

- 提交 [Issue](https://github.com/netless-io/whiteboard-harmony/issues) 描述问题。
- 创建 [Pull Request](https://github.com/netless-io/whiteboard-harmony/pulls) 贡献代码改进。

## 开源许可

本项目基于 [MIT 协议](./LICENSE) 开源。