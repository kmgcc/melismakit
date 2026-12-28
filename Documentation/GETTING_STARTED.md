[简体中文](GETTING_STARTED.md) | [English](en/GETTING_STARTED.md)

# 快速开始

本指南面向首次接入 MelismaKit 1.x 的 macOS 15+、iOS 18+ 与 iPadOS 18+ 开发者，覆盖依赖安装、按业务场景选择公开产物、4 项核心能力与单画布舞台的最小 SwiftUI 接入，以及常见初始化问题排查。

## 环境要求

- **操作系统**：macOS 15.0+、iOS 18.0+ / iPadOS 18.0+
- **工具链**：Swift 6.1+（Xcode 16.3+）
- **图形与框架**：歌词与背景渲染依赖 Metal；播放控件依赖 Core Animation；多格式解析与数据模型仅依赖 Foundation。
- **依赖与隐私**：零第三方包依赖；不发起网络请求、不采集遥测、不请求系统权限，六个公开模块均自带 `PrivacyInfo.xcprivacy`。

## 1. 安装依赖

### 使用 Swift Package Manager

1. 在 `Package.swift` 的 `dependencies` 中声明 MelismaKit（目标版本 `1.0.0`）：

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0")
]
```

2. 在应用或库目标的 `dependencies` 中按需添加对应产物：

```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "MelismaKit", package: "melismakit"),
        .product(name: "MelismaModel", package: "melismakit"),
        .product(name: "MelismaFormats", package: "melismakit"),
        .product(name: "MelismaBackground", package: "melismakit"),
        .product(name: "MelismaControls", package: "melismakit"),
        .product(name: "MelismaStage", package: "melismakit")
    ]
)
```

### 使用 Xcode

1. 打开工程后点击 **File -> Add Package Dependencies...**。
2. 在搜索栏输入 `https://github.com/kmgcc/melismakit.git`。
3. 版本规则选择 **Up to Next Major Version**，填写 `1.0.0`。
4. 在弹窗中仅勾选当前场景需要的产物，避免引入无用依赖。

## 2. 按场景选择模块

| 业务需求 | 需链接的公开产物 | 说明 |
|---|---|---|
| 仅在已有界面叠放逐字歌词（输入为 TTML） | `MelismaKit` | 内置 `LyricsPlayer`、`LyricsView`、`LyricsController` 与 `TTMLDecoder` |
| 歌词来源包含 LRC / YRC / QRC / LYS / LYL / LQE | `MelismaKit` + `MelismaFormats` | `MelismaFormats` 负责多格式解析、修复清洗与合并，输出 `LyricsDocument` |
| 仅需独立封面流动背景 | `MelismaBackground` | 不引入歌词排版与解析代码 |
| 仅需播放/暂停与切歌动画按钮 | `MelismaControls` | 基于 Core Animation，不依赖 Metal |
| 背景与歌词同屏单画布渲染 | `MelismaStage` + `MelismaKit`（如需调色再加 `MelismaBackground`） | 共享单个 `CAMetalLayer` 与命令缓冲区 |
| 后台任务、CLI、歌词转换工具或纯模型层 | `MelismaFormats` 或 `MelismaModel` | 纯 Foundation 实现，无 GPU 与 UI 框架依赖 |

## 3. 各能力最小 SwiftUI 接入

### 3.1 原生歌词渲染 (`MelismaKit`)

声明式入口 `LyricsPlayer(document:time:isPlaying:)` 内置基于存储地址的 O(1) 文档身份快路径，周期性传入 `time` 时不会对整份 `LyricsDocument` 做深比较：

```swift
import Foundation
import MelismaKit
import SwiftUI

struct MinimalLyricsView: View {
    let ttmlData: Data
    let currentTime: Double
    let isPlaying: Bool
    let onSeek: (Double) -> Void

    @State private var document: LyricsDocument?

    var body: some View {
        LyricsPlayer(
            document: document,
            time: currentTime,
            isPlaying: isPlaying
        )
        .onLineTap { event in
            onSeek(event.seekTime)
        }
        .task(id: ttmlData) {
            document = try? await TTMLDecoder().decodeAsync(ttmlData)
        }
    }
}
```

如果播放器以高频回调驱动时间、需要非 1x 倍速播放，或希望跳转时启用 `.cascade` 级联滚动而不触发父级 SwiftUI 视图重绘，改用 `LyricsController`：

```swift
import MelismaKit
import SwiftUI

struct ControllerLyricsView: View {
    let controller: LyricsController
    let onSeek: (Double) -> Void

    var body: some View {
        LyricsPlayer(controller: controller)
            .onLineTap { event in
                onSeek(event.seekTime)
            }
    }
}
```

在播放器状态管理对象（`@MainActor`）中直接驱动控制器：

```swift
controller.install(document: document, mediaDuration: 214.0, time: 0, playing: true)
controller.synchronize(time: currentTime, playing: true, rate: 1.0)
controller.synchronize(time: targetTime, playing: true, rate: 1.0, seek: true, motion: .cascade)
```

### 3.2 流动封面背景 (`MelismaBackground`)

`MelismaBackdropView` 跨平台接受 `CGImage?`，并在 macOS 与 iOS 分别提供 `nsImage:` / `uiImage:` 便利构造器：

```swift
import CoreGraphics
import MelismaBackground
import SwiftUI

struct MinimalBackdropView: View {
    let artwork: CGImage?
    let isPlaying: Bool

    var body: some View {
        MelismaBackdropView(
            artwork: artwork,
            configuration: .standard,
            isPlaying: isPlaying
        )
        .ignoresSafeArea()
    }
}
```

如需接入实时音频频段能量，避免把采样值写入 `@State` 引起 SwiftUI 重绘，改用 `audioEnergyProvider` 闭包，由渲染循环在每帧主线程绘制前按需读取。

### 3.3 动画播放控件 (`MelismaControls`)

`TransportControls` 组合了上一曲、播放/暂停与下一曲三个按钮；需要单独摆放时可直接使用 `PlayPauseButton` 与 `SkipButton`：

```swift
import MelismaControls
import SwiftUI

struct MinimalTransportBar: View {
    @Binding var isPlaying: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void

    var body: some View {
        TransportControls(
            isPlaying: isPlaying,
            canSkipPrevious: true,
            canSkipNext: true,
            configuration: .standard,
            onPrevious: onPrevious,
            onPlayPause: { isPlaying.toggle() },
            onNext: onNext
        )
    }
}
```

工具栏或迷你播放条等紧凑布局可将 `configuration` 改为 `.compact`。

### 3.4 多格式解析与转换 (`MelismaFormats`)

用于播放器展示时，使用 `LyricsPipeline(.playback)` 自动检测格式并完成偏移修复、双语折叠、制作信息清洗与间奏截断：

```swift
import Foundation
import MelismaFormats

func loadLyricsForPlayback(data: Data) async throws -> LyricsDocument {
    let result = try await LyricsPipeline(.playback).processAsync(data)
    return result.document
}
```

用于格式互转（例如将 LRC / YRC / QRC 转为 TTML 或 LRC-A2）时，使用 `LyricsConverter` 并检查有损诊断：

```swift
import MelismaFormats

func convertLyricsToTTML(_ rawText: String) async throws -> (text: String, isLossless: Bool) {
    let converted = try await LyricsConverter.convertAsync(rawText, to: .ttml)
    return (converted.text, converted.isLossless)
}
```

`LyricsConverter` 默认使用 `.standard` 管线配置（仅做确定性结构与时间修复，不删除制作信息或间奏占位行）；需要零改动原样解析时传入 `configuration: .raw`。

### 3.5 单画布背景与歌词合成 (`MelismaStage`)

需要同时展示流动背景与逐字歌词时，使用 `MelismaStage` 将两层合并至同一个 `CAMetalLayer`：

```swift
import CoreGraphics
import MelismaKit
import MelismaStage
import SwiftUI

struct MinimalNowPlayingStage: View {
    let document: LyricsDocument?
    let currentTime: Double
    let isPlaying: Bool
    let artwork: CGImage?
    let onSeek: (Double) -> Void

    var body: some View {
        MelismaStage(
            document: document,
            time: currentTime,
            isPlaying: isPlaying,
            artwork: artwork
        )
        .onLineTap { event in
            onSeek(event.seekTime)
        }
    }
}
```

在声明式构造器 `MelismaStage(document:time:isPlaying:...)` 中，`isPlaying` 会同时同步到歌词时钟与 `stageConfiguration.isPlaying`。如需独立控制背景播放状态或指定倍速，改用 `MelismaStage(controller:configuration:stageConfiguration:artwork:audioEnergyProvider:)`。

## 4. 首次接入常见排障

| 现象 | 原因 | 解决方法 |
|---|---|---|
| 歌词或背景视图在无 GPU 虚拟机 / CI 中显示空白 | `LyricsView` 与 `FluidBackdropView` 初始化时调用 `MTLCreateSystemDefaultDevice()`，返回 `nil` 时不创建 Metal 管线 | 在具备 Metal 设备的真机或支持的模拟器上验证渲染；需要做无头检查时使用 `MTLCreateSystemDefaultDevice() != nil` 提前判断，纯解析任务只链接 `MelismaFormats` 或 `MelismaModel` |
| iOS 真机上 Plus Lighter 看起来和普通混合一样 | 背景与歌词是两个独立图层，混合依赖系统合成 | 改用 `MelismaStage` 在同一画布内混合，见 [iOS 上 Plus Lighter 看起来不生效](STAGE.md#ios-上-plus-lighter-看起来不生效) |
| 编译报错找不到模块 `MelismaTTML` | `MelismaTTML` 是包内部目标，未列入 `Package.swift` 的 `products` | 删除对 `MelismaTTML` 的链接与 `import`，改为导入 `MelismaKit` 或 `MelismaFormats` 后直接使用 `TTMLDecoder` |
| 导入 `MelismaStage` 后提示找不到 `LyricsDocument`、`LyricsController` 或 `BackdropConfiguration` | `MelismaStage` 不对外重新导出 `MelismaKit` 与 `MelismaBackground` | 在目标依赖与源码中显式链接并导入 `MelismaKit`（及定制背景时的 `MelismaBackground`） |
| 歌词在两个视图间切换时原视图突然清空 | 同一个 `LyricsController` 实例同时只能绑定一个可见表面，绑定到新视图时会主动解除并清空旧视图 | 为每个同时可见的歌词视图分配独立的 `LyricsController` 实例 |
| 声明式 `LyricsPlayer` 无法触发倍速或 `.cascade` 跳转 | 声明式入口固定 `playbackRate = 1` 且不支持自定义 `LyricsSeekMotion` | 切换为 `LyricsPlayer(controller:)` 并通过 `controller.synchronize(time:playing:rate:seek:motion:)` 驱动 |
| `MelismaStage` 传入封面后背景不显示图像 | `MelismaStage` 统一接收 `CGImage?`，而通过 `CIImage` 创建的 `UIImage` 的 `.cgImage` 属性为 `nil` | macOS 使用 `nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)`；iOS 当 `uiImage.cgImage == nil` 时通过 `CIContext().createCGImage(_:from:)` 或 `UIGraphicsImageRenderer` 生成 `CGImage` |

## 5. 下一步

- 运行内置交互示例：打开 `Examples/MelismaPlayground/MelismaPlayground.xcodeproj`，在 macOS 或 iOS / iPadOS 18+ 模拟器上预览各公开模块并导出参数差异代码。
- 查看公开 API 编译契约：参考 [Examples/ConsumerSmoke](../Examples/ConsumerSmoke)。
- 查看公开 API 兼容边界、版本规则与发布流程：[API 稳定性与发布规范](API_STABILITY.md)。
- 深入各模块文档：
  - [歌词渲染指南](LYRICS.md) 与 [歌词配置参考](CONFIGURATION.md)
  - [流动背景指南](BACKGROUND.md)
  - [播放控件指南](CONTROLS.md)
  - [多格式处理指南](FORMATS.md) 与 [数据模型参考](MODEL.md)
  - [单画布舞台指南](STAGE.md) 与 [播放器时钟与交互集成](PLAYBACK_INTEGRATION.md)
