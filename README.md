[简体中文](README.md) | [English](README.en.md)

# MelismaKit

**Native Music UI Toolkit for Apple Platforms**

面向 macOS 15+、iOS 18+ 与 iPadOS 18+ 的原生 Swift 音乐 UI 工具包。不依赖 WebView，基于 Core Text、Metal 与 Core Animation 提供逐字歌词渲染、封面驱动流动背景、动画播放控件，以及 8 种歌词格式的解析、修复、清洗与转换。

<p align="center">
  <img src="Documentation/images/playback-preview.webp" width="688" alt="MelismaKit 歌词静态预览，展示逐字高亮、对唱分列、中文翻译与景深模糊">
</p>

## 核心能力

### 原生歌词渲染 (`MelismaKit`)

使用 Core Text 排版并由单条 Metal 管线绘制，在支持 ProMotion 的设备上可请求最高 120 Hz 刷新率。字形缓存至 `.r8Unorm` 纹理图集，逐字扫亮在着色器内解析计算，长音重音辉光在局部多尺度纹理上重建衰减，非焦点行按距离施加独立景深模糊。

- 支持平滑逐字扫亮与离散高亮、长音节上浮缩放与辉光、伴唱独立展开收缩、间奏三点呼吸标记。
- 支持对唱左右分列、多语种翻译副行、日文 Ruby 注音、罗马音、RTL 文本与独立拉丁/CJK 字体字重配置。
- 提供 SwiftUI `LyricsPlayer`（声明式与 `LyricsController` 零父视图重绘两种入口）及 AppKit/UIKit `LyricsView`。

<p align="center">
  <img src="Documentation/images/playback.gif" width="688" alt="MelismaKit 两首曲目的并排动态播放预览">
</p>

| | |
| :---: | :---: |
| <img src="Documentation/images/word-highlight.png" width="440" alt="逐字扫亮与对唱排版"> | <img src="Documentation/images/ruby.png" width="440" alt="主文本上方的 Ruby 注音与罗马音"> |
| 活跃行逐字扫亮与对唱分列 | 日文 Ruby 注音、翻译与罗马音 |
| <img src="Documentation/images/interlude-dots.png" width="440" alt="间奏三点呼吸动效"> | <img src="Documentation/images/glow.png" width="440" alt="长音重音上浮与辉光"> |
| 演唱间隙的间奏三点呼吸 | 长音节重音上浮、辉光与伴唱 |

### 流动封面背景 (`MelismaBackground`)

基于 Metal 的封面驱动流体网格与四分之一分辨率高斯模糊管线，内置 `MelismaBackdropView`（SwiftUI）与 `FluidBackdropView`（AppKit/UIKit）。

- 支持专辑封面切换交叉淡入淡出（默认 0.8 秒）及感知色域控制，避免高亮度封面影响前景文字可读性。
- 支持四频段音频能量驱动（`BackdropAudioEnergy`）与逐帧采样回调（`audioEnergyProvider`），避免音频分析高频触发 SwiftUI 视图刷新。
- 当 `isPlaying` 为 `false` 且 `pauseWhenIdle` 为 `true`（默认开启）时，过渡结束后自动暂停渲染循环以降低能耗。

<p align="center">
  <img src="Documentation/images/backdrop-preview.png" width="688" alt="MelismaBackground 三种不同配色封面的实时 Metal 丝绸流动背景效果">
</p>

### 动画播放控件 (`MelismaControls`)

提供播放/暂停形变按钮（`PlayPauseButton`）、上一曲/下一曲三箭头接力按钮（`SkipButton`）与三键播放控制条（`TransportControls`），对应原生视图为 `PlayPauseButtonView`、`SkipButtonView` 与 `TransportControlsView`。

- 所有弹簧运动与矢量形变直接在 Core Animation 渲染服务器执行，不依赖 SwiftUI `@State` 逐帧驱动。
- 内置平台适配尺寸规范（`ControlMetrics.regular`：macOS 36 pt 点击区 / iOS 44 pt 点击区；`ControlMetrics.compact`：26 pt 点击区）。
- 支持 18 种混合模式（`ControlBlendMode`）、自定义触觉反馈策略及系统 Reduce Motion 适配，不依赖 Metal。

<p align="center">
  <img src="Documentation/images/controls.gif" width="680" alt="MelismaControls 播放、暂停形变与上一曲、下一曲三箭头接力动画演示">
</p>

### 多格式歌词处理与转换 (`MelismaFormats` 与 `MelismaModel`)

纯 Foundation 实现，无 UI 框架与 GPU 依赖，适用于 App 客户端、扩展程序或命令行工具。

- 自动检测并解析 8 种格式：`TTML`、`LRC`、`LRC-A2`、`YRC`、`QRC`、`LYS`、`LYL`、`LQE`。
- `LyricsPipeline` 按固定 7 阶段顺序执行解析、时间偏移与边界修复、双语折叠、制作信息清洗、长间奏截断、括号伴唱/对唱推断与外挂翻译/罗马音辅轨合并，内置 `.raw`、`.standard`、`.playback` 三档预设。
- `LyricsConverter` 与 `LyricsExporter` 支持导出为 `TTML`、`LRC` 或 `LRC-A2`，并在发生信息降级时返回精确的结构化诊断列表（`LyricsExportDiagnostic`）。

### 单画布舞台合成 (`MelismaStage`)

`MelismaStage`（SwiftUI）与 `MelismaStageView`（AppKit/UIKit）将流动背景与歌词编码至同一个 `CAMetalLayer` 与单次命令缓冲区中完成合成，减少第二层 Metal 表面的显存与合成开销。默认 `backdropFrameStride` 为 `2`（60 fps 歌词搭配 30 fps 背景，120 fps 歌词搭配 60 fps 背景）。

## 系统要求与安装

- **系统版本**：macOS 15.0+、iOS 18.0+ / iPadOS 18.0+
- **工具链**：Swift 6.1+（Package 使用 Swift 5 语言模式）
- **图形要求**：`MelismaKit`、`MelismaBackground`、`MelismaStage` 渲染需要 Metal 设备；`MelismaControls` 仅依赖 Core Animation；`MelismaModel` 与 `MelismaFormats` 仅依赖 Foundation，无需 GPU。

当前文档面向 **MelismaKit 1.0**。

### Swift Package Manager

在 `Package.swift` 中添加包依赖（目标版本 `1.0.0`）：

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0")
]
```

在目标中按需链接公开产物：

```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "MelismaKit", package: "melismakit"),
        .product(name: "MelismaBackground", package: "melismakit"),
        .product(name: "MelismaControls", package: "melismakit"),
        .product(name: "MelismaFormats", package: "melismakit"),
        .product(name: "MelismaStage", package: "melismakit")
    ]
)
```

### Xcode

1. 打开菜单 **File -> Add Package Dependencies...**。
2. 输入仓库地址 `https://github.com/kmgcc/melismakit.git`。
3. 依赖规则选择 **Up to Next Major Version**，起始版本填写 `1.0.0`。
4. 在产物列表中勾选实际需要的库并添加到应用目标。

## 模块选择

MelismaKit 共对外导出 6 个库产物，可独立或组合链接：

| 公开产物 | 适用场景 | 图形 / 框架依赖 |
|---|---|---|
| `MelismaKit` | SwiftUI `LyricsPlayer`、原生 `LyricsView`、`LyricsController`、配置模型与 `TTMLDecoder` | Metal、Core Text、SwiftUI / AppKit / UIKit |
| `MelismaBackground` | 独立封面流动背景（`MelismaBackdropView`、`FluidBackdropView`） | Metal、MetalKit、SwiftUI / AppKit / UIKit |
| `MelismaControls` | 动画播放控制按钮（`TransportControls`、`PlayPauseButton`、`SkipButton`） | Core Animation、SwiftUI / AppKit / UIKit（无需 Metal） |
| `MelismaFormats` | 8 种歌词格式检测、解析、修复、清洗、合并与转换（同时导出 `MelismaModel` 与 `TTMLDecoder`） | 仅 Foundation（无需 GPU） |
| `MelismaModel` | 仅需格式无关的歌词数据结构（`LyricsDocument`、`LyricGroup`、`LyricLine`、`LyricWord`） | 仅 Foundation（无需 GPU） |
| `MelismaStage` | 单画布背景与歌词联合渲染（`MelismaStage`、`MelismaStageView`） | Metal、SwiftUI / AppKit / UIKit |

约束说明：

- `MelismaTTML` 为仓库内部目标，并非公开产物。外部目标请勿直接导入或链接 `MelismaTTML`，统一通过 `MelismaKit` 或 `MelismaFormats` 使用 `TTMLDecoder`。
- `MelismaStage` 不会对外重新导出 `MelismaKit` 与 `MelismaBackground` 的符号。在代码中使用 `LyricsDocument`、`LyricsController` 或 `BackdropConfiguration` 时，需同时链接并导入对应模块。

## 快速示例

以下示例分别对应 4 项核心能力与单画布组合接入。

### 1. 渲染歌词 (`MelismaKit`)

先使用 `let document = try await TTMLDecoder().decodeAsync(ttmlData)` 解码歌词，再传入 `LyricsPlayer`：

```swift
import MelismaKit
import SwiftUI

struct LyricsPanel: View {
    let document: LyricsDocument
    let time: Double
    let isPlaying: Bool
    let seek: (Double) -> Void

    var body: some View {
        LyricsPlayer(document: document, time: time, isPlaying: isPlaying)
            .onLineTap { seek($0.seekTime) }
    }
}
```

### 2. 显示流动封面背景 (`MelismaBackground`)

```swift
import CoreGraphics
import MelismaBackground
import SwiftUI

struct CoverBackdrop: View {
    let artwork: CGImage?
    let isPlaying: Bool

    var body: some View {
        MelismaBackdropView(
            artwork: artwork,
            configuration: .standard,
            isPlaying: isPlaying
        )
    }
}
```

### 3. 接入动画播放控件 (`MelismaControls`)

```swift
import MelismaControls
import SwiftUI

struct PlaybackBar: View {
    let isPlaying: Bool
    let onPrevious: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void

    var body: some View {
        TransportControls(
            isPlaying: isPlaying,
            configuration: .standard,
            onPrevious: onPrevious,
            onPlayPause: onPlayPause,
            onNext: onNext
        )
    }
}
```

### 4. 多格式解析与转换 (`MelismaFormats`)

```swift
import MelismaFormats

func convertToTTML(_ rawLyrics: String) async throws -> String {
    let result = try await LyricsConverter.convertAsync(rawLyrics, to: .ttml)
    return result.text
}
```

### 5. 单画布背景与歌词组合 (`MelismaStage`)

```swift
import CoreGraphics
import MelismaKit
import MelismaStage
import SwiftUI

struct NowPlayingStage: View {
    let document: LyricsDocument?
    let time: Double
    let isPlaying: Bool
    let artwork: CGImage?
    let seek: (Double) -> Void

    var body: some View {
        MelismaStage(
            document: document,
            time: time,
            isPlaying: isPlaying,
            artwork: artwork
        )
        .onLineTap { seek($0.seekTime) }
    }
}
```

## 示例工程

- **[Examples/MelismaPlayground](Examples/MelismaPlayground/README.md)**：跨平台（macOS / iOS / iPadOS）SwiftUI 交互调参与播放应用，涵盖 Lyrics、Formats、Controls、Background、Now Playing 五个页面及性能 HUD。打开 `MelismaPlayground.xcodeproj` 即可运行。
- **[Examples/ConsumerSmoke](Examples/ConsumerSmoke)**：独立包名的外部依赖验证工程，用于确保全部 6 个公开产物在 Swift 6 并发检查下仅凭公开符号即可编译通过。

## 详细文档

| 分类 | 文档 | 说明 |
|---|---|---|
| 入门 | [快速开始](Documentation/GETTING_STARTED.md) / [Getting Started (EN)](Documentation/GETTING_STARTED.en.md) | 安装、按场景选模块、首个可运行接入与常见排障 |
| 索引 | [文档总览](Documentation/README.md) | 全部公开文档按模块与专题分类索引 |
| 歌词 | [歌词渲染指南](Documentation/LYRICS.md) | `LyricsPlayer`、`LyricsView`、`LyricsController`、事件、上下文菜单与尾奏状态 |
| 配置 | [歌词配置参考](Documentation/CONFIGURATION.md) | `LyricsConfiguration` 全部参数、macOS/iOS 默认值差异与组合说明 |
| 背景 | [流动背景指南](Documentation/BACKGROUND.md) | `MelismaBackdropView`、`FluidBackdropView`、调色参数与音频能量接入 |
| 控件 | [播放控件指南](Documentation/CONTROLS.md) | `TransportControls`、`PlayPauseButton`、`SkipButton`、尺寸、混合模式与动效配置 |
| 格式 | [多格式处理指南](Documentation/FORMATS.md) | 8 种格式解析、7 阶段管线、清洗修复选项、辅轨合并与有损诊断导出 |
| 模型 | [数据模型参考](Documentation/MODEL.md) | `LyricsDocument`、`LyricGroup`、`LyricLine`、`LyricWord` 与时间边界语义 |
| 合成 | [单画布舞台指南](Documentation/STAGE.md) | `MelismaStage` 与 `MelismaStageView` 帧步长、布局与资源释放 |
| 集成 | [播放器时钟与交互集成](Documentation/PLAYBACK_INTEGRATION.md) | 时钟同步、倍速、Seek 动效、多视图管理与音频分析桥接 |
| 工程 | [内部架构](Documentation/ARCHITECTURE.md) | 解码、排版、Metal 渲染管线、图集与缓存设计 |
| 工程 | [性能与基准](Documentation/PERFORMANCE.md) | 渲染耗时指标、离屏/窗口基准与本地回归方法 |
| 工程 | [测试指南](Documentation/TESTING.md) | 单元测试、渲染探针与像素一致性校验流程 |
| 版本 | [变更记录](CHANGELOG.md) | 各版本功能变更与修复历史 |

## 使用 MelismaKit 的项目

- **[Muci](https://player.kmgccc.cn)**（[GitHub](https://github.com/kmgcc/Muci)）：面向 macOS 的原生本地音乐播放器，使用 MelismaKit 驱动逐字歌词、流动封面背景与播放控件。
- **[MeloX](https://melox.luoxe.cn)**（[GitHub](https://github.com/youshen2/MeloX)）：面向 iOS 与 macOS 的原生第三方网易云音乐客户端，使用 MelismaKit 渲染双端逐字歌词。

如果你的开源或商业应用使用了 MelismaKit，可以通过 Pull Request 或 Issue 提交项目名称、链接与使用模块说明。

## 相关项目

- **[apple-like-waves](https://github.com/kmgcc/apple-like-waves)**：参考 Apple 系统动效实现的音频频谱可视化组件，支持 Swift 与 Web。与 MelismaKit 相互独立，面向同类音乐播放界面的视觉表现，可按需搭配使用。

## 致谢与许可证

MelismaKit 的歌词排版、动效曲线与部分格式规则基于 [AMLL (Apple Music-like Lyrics)](https://github.com/steve-xmh/applemusic-like-lyrics) 转写，并在 Apple 平台上使用 Metal、Core Text 与 Core Animation 重新实现与扩展。

感谢 AMLL 作者 [@Steve-xmh](https://github.com/Steve-xmh) 与社区贡献者的开源工作。

本项目采用 **GNU Affero General Public License v3.0 (AGPL-3.0-only)** 许可分发。完整许可证条款见 [LICENSE](LICENSE)，上游归属与第三方声明见 [NOTICE](NOTICE)。
