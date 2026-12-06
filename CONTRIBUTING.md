# 贡献指南

MelismaKit 是面向 macOS、iOS 和 iPadOS 的原生 Swift 歌词渲染组件。欢迎修复缺陷、补充测试、完善文档、优化性能或改进排版与动效体验。

## 1. 职责边界

MelismaKit 专注歌词解码、排版、动画与手势交互。以下能力由宿主应用负责，不在本组件范围内：

- 音频播放、解码、同步调度与音频设备管理；
- 曲库扫描、元数据管理、歌词搜索与网络抓取；
- 封面提取、主题持久化与应用级设置存储；
- 特定播放器的窗口布局、全屏模式或皮肤框架；
- LRC / YRC / ASS 等非 TTML 格式的解析与转换（可在宿主转为 TTML 或直接构建 `LyricsDocument`）。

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
Sources/MelismaKit/           核心解码、计时、排版、图层、动效、交互与跨平台 API
Sources/MelismaKitSwiftUI/    跨平台 SwiftUI 挂载层（NSViewRepresentable / UIViewRepresentable）
Sources/MelismaKitDemo/       macOS AppKit 示例应用
Sources/MelismaKitProbe/      确定性渲染探针
Sources/MelismaKitBench/      性能基准 CLI
Sources/MelismaKitBenchCore/  测量与合成语料生成器
Sources/MelismaKitParity/     macOS 烘焙与实时模糊像素一致性诊断工具
Tests/MelismaKitTests/        macOS 与 iOS XCTest 测试套件
Fixtures/                     可复现的合成 TTML 语料库
Documentation/                技术文档与预览素材
script/                       性能门禁与辅助脚本
```

## 4. 提交前测试

### macOS

```sh
swift build --configuration debug -Xswiftc -warnings-as-errors
swift test --configuration debug
git diff --check
```

### iOS / iPadOS

修改涉及公共 API、排版、图层渲染、模糊、辉光或触控交互时，一并验证 iOS 构建与模拟器测试：

```sh
xcodebuild build -scheme MelismaKit -destination 'generic/platform=iOS' \
  OTHER_SWIFT_FLAGS='$(inherited) -warnings-as-errors' -quiet
xcodebuild build -scheme MelismaKitSwiftUI -destination 'generic/platform=iOS' \
  OTHER_SWIFT_FLAGS='$(inherited) -warnings-as-errors' -quiet

DEVICE=$(xcrun simctl list devices available | grep -m1 -oE 'iPhone [^(]+' | sed 's/ *$//')
xcodebuild test -scheme MelismaKitTests -destination "platform=iOS Simulator,name=$DEVICE"
```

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
- 解析可放后台线程，安装与图层提交留在主线程。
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

1. 确认 `main` 分支的 macOS 与 iOS CI 全部通过且工作树干净。
2. 更新 `CHANGELOG.md`，列出用户可见变更、破坏性改动与迁移指引。
3. 核对 `README.md` 中的安装版本示例与最低系统要求。
4. 创建 annotated tag 并推送：

   ```sh
   git tag -a v0.5.3 -m "MelismaKit v0.5.3"
   git push origin main
   git push origin v0.5.3
   ```

5. 在 GitHub 发布 Release，正文引用 `CHANGELOG.md` 对应版本条目。

版本规则：`0.x` 阶段破坏性 API 变更提升次版本号，补丁版本保持源码兼容；标签统一采用 `vX.Y.Z` annotated tag。

## 8. 文档入口

- 使用与接入：[README](README.md)、[接入指南](Documentation/INTEGRATION.md)、[配置参考](Documentation/CONFIGURATION.md)
- 架构与维护：[架构](Documentation/ARCHITECTURE.md)、[性能与基准](Documentation/PERFORMANCE.md)、[测试指南](Documentation/TESTING.md)
- 许可与归属：[LICENSE](LICENSE)、[NOTICE](NOTICE)
