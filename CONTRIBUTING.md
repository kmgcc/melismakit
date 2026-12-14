# 贡献指南

MelismaKit 是面向 macOS、iOS 和 iPadOS 的原生 Swift 歌词渲染组件。欢迎修复缺陷、补充测试、完善文档、优化性能或改进排版与动效体验。

## 1. 职责边界

MelismaKit 专注歌词解码、排版、动画与手势交互。以下能力由宿主应用负责，不在本组件范围内：

- 音频播放、解码、同步调度与音频设备管理；
- 曲库扫描、元数据管理、歌词搜索与网络抓取；
- 封面提取、主题持久化与应用级设置存储；
- 特定播放器的窗口布局、全屏模式或皮肤框架；
- 未支持的格式（如 ASS）及第三方服务专用的网络协议。LRC、YRC 等已支持格式请在 `MelismaFormats` 内维护。

如果不确定改动是否落在边界内，建议先提交 Issue 讨论。

## 2. 开发环境

- macOS 15 或更高版本
- Xcode（含 iOS 18+ Simulator 与 Swift 6.1+ 工具链）
- 仅依赖 Apple 系统框架，无需额外第三方包

```sh
git clone https://github.com/kmgcc/melismakit.git
cd melismakit
swift build
swift test
swift run MelismaKitDemo
```

`MelismaKitDemo` 为 macOS AppKit 应用，需在图形会话中运行；`MelismaKitProbe` 与 `MelismaKitBench` 可直接在命令行运行。

## 3. 仓库结构

```text
Sources/MelismaModel/         跨模块文档与歌词模型
Sources/MelismaTTML/          共享解码器（内部目标）
Sources/MelismaKit/           计时、排版、Metal、动效、交互、SwiftUI 与原生视图
Sources/MelismaFormats/       格式处理与导出
Sources/MelismaBackground/    独立背景
Sources/MelismaControls/      播控按钮
Sources/MelismaStage/         背景与歌词共享画布
Examples/ConsumerSmoke/       独立 Swift 6 客户端（只使用公开 API）
Sources/MelismaKitDemo/       macOS AppKit 示例应用
Sources/MelismaKitProbe/      确定性渲染探针
Sources/MelismaKitBench/      性能基准 CLI
Sources/MelismaKitBenchCore/  测量与合成语料生成器
Sources/MelismaKitParity/     macOS 稳定行缓存开关像素一致性诊断工具
Tests/                        七个 XCTest 测试目标
Fixtures/                     可复现的合成 TTML 语料库
Documentation/                技术文档与预览素材
script/                       性能门禁与辅助脚本
```

## 4. 提交前测试

### macOS

```sh
swift build --configuration debug -Xswiftc -warnings-as-errors
swift test --configuration debug
bash script/check-architecture.sh --strict
swift build --package-path Examples/ConsumerSmoke -c release
git diff --check
```

### iOS / iPadOS

修改涉及公共 API、排版、图层渲染、模糊、辉光或触控交互时，一并验证 iOS 构建与模拟器测试：

[测试指南](Documentation/TESTING.md) 列出六个公开库、独立客户端与共享模拟器测试方案的命令。新增测试目标时同步维护 `.swiftpm/xcode/xcshareddata/xcschemes/MelismaKitTests.xcscheme`。

### 性能与视觉改动

- 性能改动请运行并附上前后对比：

```sh
swift run -c release MelismaKitBench --scale 120 --json > /tmp/bench.json
python3 script/bench_gate.py /tmp/bench.json
```

- 视觉或动效改动请附上同一输入的前后截图或录屏，并运行 Probe 冒烟：

```sh
swift run MelismaKitProbe Sources/MelismaKitDemo/Resources/complex.ttml /tmp/probe 10 760 720 --paused
```

完整测试说明见 [测试指南](Documentation/TESTING.md)。

## 5. 代码与文档约定

- 使用 Swift 6.1 tools version，包维持 `swiftLanguageModes: [.v5]`。
- 视图与渲染状态统一标注 `@MainActor`，纯值模型保持 `Sendable`。
- 依赖限于系统框架；双端共享逻辑优先放在公共路径，平台差异封装在 `Platform.swift` 及清晰的 `#if os(...)` 边界内。
- 宿主接口通过 `LyricsConfiguration` 与明确的 `LyricsView` 方法暴露，避免泄露内部 `CALayer` 结构。
- 日志使用 `OSLog`，不留临时 `print`。
- 新增公共 API 时补充文档注释，写明参数单位、默认值与线程约束，并同步更新 `README.md`、`Documentation/` 与 `CHANGELOG.md`。
- 文档使用中文，代码注释沿用所在文件既有语言。

### 性能约定

- 修改性能敏感路径前先记录基线数字；纯性能优化与视觉行为改动尽量拆分为独立提交。
- 解析可放后台线程，视图状态在主线程修改，Metal 编码与提交遵守渲染队列的所有权。
- 新增缓存须带明确容量预算与清理路径（配合 `pruneTransientCaches()` / `releaseRenderingResources()`）。

### 许可证与归属

本项目采用 **AGPL-3.0** 分发。引入来自 AMLL 或其他兼容开源项目的代码时，请遵循原许可证要求，在 [NOTICE](NOTICE) 及相应源文件头部保留必要的版权与修改声明。

## 6. 提交与 PR 规范

- 单次提交聚焦一件事，提交信息清晰描述可观察变化。
- 格式化、重命名与行为改动尽量分开提交。
- PR 说明包含：改动内容、动机、关键取舍、实际执行的验证命令，以及尚未覆盖的边界。
- 行为或视觉改动附截图/录屏；性能改动附同环境基准前后数据。
- 请勿提交 `.build/`、DerivedData、临时截图或本机路径。

## 7. 发布流程

发布由维护者执行：

1. 确认候选提交工作树干净，macOS / iOS 的 CI 与外部客户端编译均通过，检查跳过的用例并完成[真机验收](Documentation/TESTING.md#hardware)。
2. 对照[兼容边界](Documentation/ARCHITECTURE.md)审查公开符号差异，核对迁移指南、默认值、系统要求、NOTICE 与安装示例。新主版本发布前，在迁移分支验证既有下游应用。
3. 确定版本号与发布日期，整理 `CHANGELOG.md` 和 README 的版本规则；正式发布前不要宣称对应标签已存在。
4. 将已验证的候选更改合入发布分支，复查最终提交的两端 CI，确认授权后才由维护者创建 `vX.Y.Z` annotated tag 并发布 Release。

1.x 的兼容性以公开源码接入为准；破坏性改动需要新的主版本。内部目标与性能数字不属于稳定接入契约。

## 8. 文档入口

- 使用与接入：[README](README.md)、[快速开始](Documentation/GETTING_STARTED.md)、[歌词渲染指南](Documentation/LYRICS.md)、[配置参考](Documentation/CONFIGURATION.md)
- 架构与维护：[架构](Documentation/ARCHITECTURE.md)、[性能与基准](Documentation/PERFORMANCE.md)、[测试指南](Documentation/TESTING.md)
- 许可与归属：[LICENSE](LICENSE)、[NOTICE](NOTICE)
