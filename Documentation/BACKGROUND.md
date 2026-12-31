[简体中文](BACKGROUND.md) | [English](en/BACKGROUND.md)

# MelismaBackground 使用指南

`MelismaBackground` 是基于 Metal 的专辑封面动态折皱背景库，面向需要在播放页、媒体卡片或自定义 Metal 管线中呈现封面动态背景的 Apple 平台开发者。它将封面下采样为 `256×256` 纹理，经三层旋转合成、四分之一分辨率可分离高斯模糊与 `64×64` 单调折皱网格渲染为全屏动态背景，支持封面交叉淡入淡出、音频能量驱动和空闲休眠。

该模块在 `Package.swift` 中不依赖 `MelismaKit`、`MelismaModel` 或其他包内目标，仅打包内置的 Metal 着色器资源。

## 选型说明

- 独立使用 `MelismaBackground`：界面不需要同步歌词，或仅在播放卡片、专辑头图、自定义 SwiftUI/AppKit/UIKit 覆盖层以及自建 Metal 管线中绘制动态封面背景。
- 改用 `MelismaStage`：界面需要同时显示动态封面背景与 `MelismaKit` 同步歌词。若在 SwiftUI 中用 `ZStack` 把 `MelismaBackdropView` 叠在 `LyricsPlayer` 下方，会产生两层 `CAMetalLayer`、两次命令缓冲区提交与额外的窗口合成开销；`MelismaStage` 在单个 Metal drawable 和单次命令缓冲区中先编码 `BackdropRenderPass` 再合成歌词。

## 安装与平台要求

### 运行环境

- 系统版本：macOS 15+、iOS 18+、iPadOS 18+
- 工具链：Swift 6.1+
- 图形接口：Metal（每帧只用渲染 pass，不使用计算 pass）

### 添加依赖

在 `Package.swift` 中引入 `MelismaKit` 包，并只链接 `MelismaBackground` 产物：

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "MyPlayer",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "MyPlayer",
            dependencies: [
                .product(name: "MelismaBackground", package: "melismakit"),
            ]
        ),
    ]
)
```

在 SwiftUI 或 AppKit/UIKit 视图中使用 `MelismaBackdropView` 与 `FluidBackdropView` 时导入 `MelismaBackground` 即可，无需导入 `MetalKit`。使用底层 `BackdropRenderPass` 时需额外 `import Metal`。

## SwiftUI 最小接入

### 跨平台 `CGImage` 入口

`MelismaBackdropView` 是主线程隔离（`@MainActor`）的 SwiftUI 视图，内部桥接 `FluidBackdropView`。传入 `CGImage?` 即可在 macOS 与 iOS/iPadOS 上复用同一套代码：

```swift
import CoreGraphics
import MelismaBackground
import SwiftUI

struct NowPlayingBackdrop: View {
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

### 平台原生图片构造器

除 `init(artwork: CGImage? = nil, ...)` 外，`MelismaBackdropView` 按平台提供便捷构造器：

- macOS：`MelismaBackdropView(artwork: NSImage, ...)` 与 `MelismaBackdropView(nsImage: NSImage?, ...)`
- iOS / iPadOS：`MelismaBackdropView(artwork: UIImage, ...)` 与 `MelismaBackdropView(uiImage: UIImage?, ...)`

```swift
#if os(macOS)
import AppKit
import MelismaBackground
import SwiftUI

struct MacBackdrop: View {
    let cover: NSImage?

    var body: some View {
        MelismaBackdropView(nsImage: cover)
            .ignoresSafeArea()
    }
}
#elseif os(iOS)
import MelismaBackground
import SwiftUI
import UIKit

struct IOSBackdrop: View {
    let cover: UIImage?

    var body: some View {
        MelismaBackdropView(uiImage: cover)
            .ignoresSafeArea()
    }
}
#endif
```

macOS 构造器内部通过 `cgImage(forProposedRect: nil, context: nil, hints: nil)` 转换图片，iOS 构造器内部读取 `uiImage.cgImage`。若父视图因其他状态高频刷新，建议提前缓存 `CGImage` 并走 `artwork: CGImage?` 入口，避免 macOS 每次求值生成新 `CGImage` 实例而重复触发封面切换。

## 常见使用场景

### 封面切换与过渡动画

`MelismaBackdropView` 与 `FluidBackdropView` 均按 `CGImage` 引用相等性（`!==`）判断封面是否变化：

1. 首次挂载视图时直接显示初始封面，不播放过渡动画。
2. 后续更换封面时按 `configuration.crossfadeDuration`（默认 `0.8` 秒）执行 ease-out cubic 交叉淡入淡出。将该值设为 `<= 0.001` 或在 `FluidBackdropView` 上调用 `setArtwork(_:animated: false)` 可立即切换。
3. 传入 `nil`（或图片上传失败）时，渲染器自动回退为程序生成的 `64×64` 深岩灰双光斑纹理，不会输出纯黑或未初始化内存；从有效封面切到 `nil`（或反过来）同样执行交叉淡入淡出。
4. 含透明通道的封面在上传前会先铺一层不透明深底色 `RGB(0.04, 0.05, 0.08)`，防止透明边缘漏出脏数据。

### 色彩分级与动态调优

渲染管线按固定顺序处理画面：先压暗（`dimAmount`）并按 Rec.709 亮度拉升饱和度（`saturation`），经四分之一分辨率模糊（`blurScale`）与 `64×64` 折皱网格（`foldIntensity`、`flowSpeed`）变形后，再执行暗部雾化抬升（`shadowLift`）、高饱和色域收敛与近白软限幅，最后乘以整体亮度（`brightness`）；写入整数像素格式时施加全分辨率 `64×64` 蓝噪声抖动（`ditherStrength`）消除色带（浮点目标如 `.rgba16Float` 自动跳过抖动）。

当背景上叠加浅色文字或控制栏时，可提高 `dimAmount` 并适度收敛饱和度与亮度：

```swift
import MelismaBackground

let lyricFriendlyConfig = BackdropConfiguration(
    saturation: 1.50,
    dimAmount: 0.42,
    shadowLift: 0.06,
    brightness: 0.92,
    blurScale: 0.90,
    foldIntensity: 0.85,
    flowSpeed: 0.80,
    ditherStrength: 1.0
)
```

- 将 `foldIntensity` 设为 `0` 可关闭折皱变形，保留纯粹的旋转模糊色彩层。
- 将 `flowSpeed` 设为 `0` 可冻结持续旋转与网格周期形变，同时仍保留封面切换与音频响应。

### 帧率与空闲功耗控制

通过 `preferredFramesPerSecond`、`isPlaying` 与 `pauseWhenIdle` 控制 GPU 刷新负载：

```swift
import MelismaBackground

let lowPowerConfig = BackdropConfiguration(
    preferredFramesPerSecond: 30,
    pauseWhenIdle: true
)
```

`pauseWhenIdle` 为 `true` 且 `isPlaying` 切为 `false` 时，视图按以下步骤平滑收敛后停帧：

1. 运动速度以时间常数 `0.45` 秒平滑衰减至 `0`，折皱网格同步舒展放大至 `1.22` 倍，高斯模糊半径扩大至 `1.55` 倍。
2. 音频能量按 `0.28` 秒的时间常数快速归零。
3. 当封面过渡结束且运动速度、峰值保持能量和平滑后能量均低于 `0.001` 时，渲染最后一帧静止画面并置 `MTKView.isPaused = true`，此后 GPU 帧率为 `0`。

若希望暂停播放时背景仍继续缓慢流动，将 `pauseWhenIdle` 设为 `false`。

### 减少动态效果

`MelismaBackdropView` 会读取 SwiftUI 环境值 `accessibilityReduceMotion`，原生 `FluidBackdropView` 自动监听系统「减少动态效果」设置（macOS `NSWorkspace.accessibilityDisplayShouldReduceMotion`、iOS `UIAccessibility.isReduceMotionEnabled`），`BackdropRenderPass` 则通过线程安全属性 `isReduceMotionEnabled` 接收该状态。策略由 `BackdropConfiguration.reduceMotionBehavior`（`BackdropReduceMotionBehavior`）控制：

- `.system`（默认）：跟随系统无障碍设置（`FluidBackdropView.reduceMotionOverride` 可在主执行器上覆盖）。
- `.forceReduced`：始终启用静态柔和背景。
- `.ignore`：忽略系统设置，保持完整流动与音频律动。

减弱动态效果生效时，背景会暂停持续旋转与音频脉冲、舒展为柔和的静态封面渐变并自动休眠停帧；更换封面时的交叉淡入淡出（`crossfadeDuration`）仍会平滑播放，过渡完成后再次休眠。低电量模式不改变背景默认行为。

### 音频律动响应

音频能量由 `BackdropAudioEnergy` 表示，提供四频段构造器 `init(bass:lowMid:midHigh:presence:)` 与单标量快捷构造器 `init(level:)`。各分量期望归一化在 `0...1`，越界值与非有限浮点数会在内部自动钳位或归零。`init(level:)` 会将输入按 `1.0 / 0.85 / 0.70 / 0.55` 权重分配到四个频段。

响应曲线由 `BackdropAudioResponse` 控制，支持按默认参数构造 `BackdropAudioResponse(threshold:lowMidMix:zoom:decay:colorResponse:)` 或先调用 `BackdropAudioResponse()` 再按字段修改，赋值给 `BackdropConfiguration.audioResponse`。

在 SwiftUI 中接入高频音频分析（60/120 Hz）时，应通过 `audioEnergyProvider` 闭包按帧拉取数据，不要把音频能量放进 `@State` 或 `@Observable` 属性传入 `audioEnergy` 参数：

- 使用 `audioEnergyProvider`：`FluidBackdropView` 在每帧 `MTKViewDelegate.draw(in:)` 回调中直接调用闭包采样，完全绕过 SwiftUI 视图树重算，且仍遵守 `isPlaying` 与 `pauseWhenIdle` 休眠策略。
- 使用 `audioEnergy`：仅适合低频更新或 AppKit/UIKit 中直接赋值。在 SwiftUI 中每帧修改该参数会触发父视图 `body` 以 60/120 Hz 重建。

```swift
import CoreGraphics
import MelismaBackground
import SwiftUI

@MainActor
final class AudioMeterBridge {
    private var latestEnergy: BackdropAudioEnergy = .zero

    func update(bass: Float, lowMid: Float, midHigh: Float, presence: Float) {
        latestEnergy = BackdropAudioEnergy(
            bass: bass,
            lowMid: lowMid,
            midHigh: midHigh,
            presence: presence
        )
    }

    func update(level: Float) {
        latestEnergy = BackdropAudioEnergy(level: level)
    }

    func currentEnergy() -> BackdropAudioEnergy {
        latestEnergy
    }
}

struct ReactiveBackdrop: View {
    let artwork: CGImage?
    let isPlaying: Bool
    let meter: AudioMeterBridge

    private var configuration: BackdropConfiguration {
        let response = BackdropAudioResponse(
            threshold: 0.12,
            lowMidMix: 0.25,
            zoom: 0.20,
            decay: 0.35,
            colorResponse: 0.20
        )

        return BackdropConfiguration(
            audioReactivity: 0.90,
            audioResponse: response
        )
    }

    var body: some View {
        MelismaBackdropView(
            artwork: artwork,
            configuration: configuration,
            isPlaying: isPlaying,
            audioEnergyProvider: { meter.currentEnergy() }
        )
        .ignoresSafeArea()
    }
}
```

渲染器内部对音频输入执行三级整形（低通滤波、带泄漏峰值保持、快攻慢释跟随与五次平滑阶跃 `quinticSmootherstep`）。其中 `bass` 与 `lowMid` 驱动图层缩放脉冲（`bass` 同时微调对比度），`midHigh` 经 `colorResponse` 增益后微调饱和度；`presence` 当前参与能量保持与空闲收敛判定，暂不单独调制着色器参数。

### AppKit 与 UIKit 原生接入

`FluidBackdropView` 在 macOS 上继承 `NSView`，在 iOS/iPadOS 上继承 `UIView`，内部自持不透明 `MTKView`，外部无需直接操作 Metal 对象。

`FluidBackdropView` 公开成员一览（均为 `@MainActor`）：

| 成员 | 类型 / 签名 | 说明 |
|---|---|---|
| `artwork` | `CGImage?` | 当前专辑封面图像（读写；首次设置立即生效，后续变更自动交叉淡入淡出） |
| `configuration` | `BackdropConfiguration` | 调色、流动速度、帧率与空闲暂停配置（默认 `.standard`） |
| `isPlaying` | `Bool` | 控制流动动画启停（默认 `true`） |
| `audioEnergy` | `BackdropAudioEnergy` | 离散推送的四频段音频能量（默认 `.zero`） |
| `audioEnergyProvider` | `(@MainActor () -> BackdropAudioEnergy)?` | 每帧绘制前主线程同步采样的能量回调，避免高频状态驱动 |
| `setArtwork(_:animated:)` | `(CGImage?, Bool)` / macOS `(NSImage?, Bool)` / iOS `(UIImage?, Bool)` | 设置专辑封面并可选播放交叉淡入淡出过渡 |
| `renderSnapshot(size:)` | `(CGSize) -> CGImage?` | 同步导出当前状态的 sRGB `CGImage` 快照 |
| `releaseRenderingResources()` | `Void` | 停止显示循环并释放 GPU 纹理与管线资源 |

macOS 示例：

```swift
#if os(macOS)
import AppKit
import CoreGraphics
import MelismaBackground

@MainActor
final class BackdropViewController: NSViewController {
    private let backdropView = FluidBackdropView(frame: .zero)

    override func loadView() {
        view = backdropView
    }

    func update(cover: NSImage?, isPlaying: Bool) {
        backdropView.configuration = BackdropConfiguration(
            crossfadeDuration: 0.8,
            preferredFramesPerSecond: 60,
            pauseWhenIdle: true
        )
        backdropView.isPlaying = isPlaying
        backdropView.setArtwork(cover, animated: true)
    }

    func capturePreview() -> CGImage? {
        backdropView.renderSnapshot(size: CGSize(width: 640, height: 360))
    }

    func releaseGPU() {
        backdropView.releaseRenderingResources()
    }
}
#endif
```

iOS / iPadOS 示例：

```swift
#if os(iOS)
import MelismaBackground
import UIKit

@MainActor
final class BackdropViewController: UIViewController {
    private let backdropView = FluidBackdropView(frame: .zero)

    override func viewDidLoad() {
        super.viewDidLoad()
        backdropView.frame = view.bounds
        backdropView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(backdropView, at: 0)
    }

    func update(cover: UIImage?, isPlaying: Bool) {
        backdropView.isPlaying = isPlaying
        backdropView.setArtwork(cover, animated: true)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        if view.window == nil {
            backdropView.releaseRenderingResources()
        }
    }
}
#endif
```

### 自定义 Metal 管线接入

当宿主应用已有自建 `MTKView` 或 `CAMetalLayer` 渲染循环时，使用 `BackdropRenderPass` 将背景直接编码进外部 `MTLCommandBuffer` 与目标 `MTLTexture`。

`BackdropRenderPass` 的关键行为约束：

1. **初始播放状态**：`BackdropRenderPass` 创建后 `isPlaying` 默认为 `false`（与 `FluidBackdropView` 默认 `true` 不同），需要显式置为 `true` 才会持续推进动画。
2. **线程安全**：`configuration`、`artwork`、`isPlaying`、`audioEnergy`、`frameStride` 均通过内部锁发布，可在主线程更新、在渲染线程调用 `encode(into:commandBuffer:hostTime:)`。
3. **帧步长缓存（`frameStride`）**：默认值为 `2`，即每 2 帧完整执行一次折皱渲染并写入内部 `.rgba16Float` 缓存纹理（保留完整浮点渐变避免色带），中间帧仅用一次全屏三角形 pass 回放缓存，从而在 60/120 Hz 显示刷新下将背景渲染降至 30/60 Hz。设为 `1` 可禁用缓存。若配置、封面、目标尺寸、网格变体变化或到达空闲静止尾帧，会自动强制重绘缓存。
4. **目标纹理要求**：`target` 必须与构造 `BackdropRenderPass` 时传入的 `MTLDevice` 一致、`sampleCount == 1` 且宽高大于 0，否则 `encode` 返回 `false`。最终呈现 pass 会对缓存的 sRGB 色彩执行 sRGB 到线性空间转换，因此目标纹理应为线性扩展 sRGB 渲染目标（例如 `.rgba16Float` 或硬件自动转 sRGB 的 `.bgra8Unorm_srgb`）。直接写入非 sRGB 的 `.bgra8Unorm` 纹理会导致画面偏暗。

```swift
import CoreGraphics
import MelismaBackground
import Metal
import QuartzCore

final class CustomBackdropPipeline {
    private let pass: BackdropRenderPass

    init(device: MTLDevice) throws {
        pass = try BackdropRenderPass(device: device)
        pass.configuration = BackdropRenderPass.Configuration(
            frameStride: 2,
            backdrop: .standard
        )
        pass.isPlaying = true
    }

    func setArtwork(_ image: CGImage?) {
        pass.artwork = image
    }

    func setAudioEnergy(_ energy: BackdropAudioEnergy) {
        pass.audioEnergy = energy
    }

    @discardableResult
    func encodeFrame(into linearTarget: MTLTexture, commandBuffer: MTLCommandBuffer) -> Bool {
        pass.encode(
            into: linearTarget,
            commandBuffer: commandBuffer,
            hostTime: CACurrentMediaTime()
        )
    }

    func purgeCache() {
        pass.releaseResources()
    }
}
```

## 公开配置与类型参考

### `BackdropConfiguration`

默认值集合可通过 `BackdropConfiguration.standard` 获取。非有限浮点数（`NaN`、`infinity`）在渲染期会回退为对应默认值（`audioReactivity` 回退为 `0`，`crossfadeDuration` 回退为 `0`）。

| 属性 | 类型 | 默认值 | 内部钳位范围 | 作用说明 |
|---|---|---|---|---|
| `saturation` | `Float` | `1.80` | `>= 0` | Rec.709 色彩饱和度倍率，作用于 sRGB 感知空间 |
| `dimAmount` | `Float` | `0.30` | `0...0.95` | 饱和度提升前的预压暗比例，抑制亮色封面过曝 |
| `shadowLift` | `Float` | `0.08` | `0...0.5` | 暗部向白色微幅混合的比例，避免深色区域死黑 |
| `brightness` | `Float` | `1.0` | `0.1...2.0` | 色域收敛与近白限幅之后的整体亮度乘数 |
| `blurScale` | `Float` | `0.75` | `0.25...2.0` | 四分之一分辨率高斯模糊基准 sigma 的倍率（最终 sigma 钳位在 `4...130`） |
| `foldIntensity` | `Float` | `1.0` | `0...1` | `64×64` 折皱网格形变强度，`0` 为平坦模糊底色 |
| `flowSpeed` | `Float` | `1.0` | `>= 0` | 旋转周期与约 22 秒网格形变周期的推进速率，`0` 冻结流动 |
| `audioReactivity` | `Float` | `0.85` | `>= 0` | 音频驱动缩放、对比度与饱和度调制的全局倍率，`0` 关闭音频响应 |
| `audioResponse` | `BackdropAudioResponse` | `BackdropAudioResponse()` | 见下表 | 音频门限、频段混合、缩放幅度、衰减时间与色彩增益 |
| `crossfadeDuration` | `Double` | `0.8` | `>= 0`（秒） | 封面切换的 ease-out cubic 过渡时长，`<= 0.001` 立即切换 |
| `preferredFramesPerSecond` | `Int` | `60` | `1...120` | `FluidBackdropView` 内部 `MTKView` 的目标帧率（赋值即钳位） |
| `pauseWhenIdle` | `Bool` | `true` | `true` / `false` | `isPlaying == false` 且动画与能量归零后是否暂停渲染循环 |
| `ditherStrength` | `Float` | `1.0` | `0...2.0` | 整数目标格式的 `64×64` 蓝噪声抖动强度（`1.0` 对应 `±0.5 LSB`；浮点目标自动跳过），`0` 关闭抖动 |
| `reduceMotionBehavior` | `BackdropReduceMotionBehavior` | `.system` | `.system` / `.forceReduced` / `.ignore` | 「减少动态效果」响应策略；生效时暂停持续流动与音频脉冲，仅保留封面淡入淡出 |

### `BackdropAudioEnergy`

默认零值可通过 `BackdropAudioEnergy.zero` 获取。支持 `init(bass:lowMid:midHigh:presence:)` 与 `init(level:)`。

| 属性 | 类型 | 默认值 | 内部钳位范围 | 作用说明 |
|---|---|---|---|---|
| `bass` | `Float` | `0` | `0...1` | 低频能量；经 `threshold` 门限后驱动图层缩放与微幅对比度脉冲 |
| `lowMid` | `Float` | `0` | `0...1` | 中低频能量；按 `audioResponse.lowMidMix` 比例参与图层缩放 |
| `midHigh` | `Float` | `0` | `0...1` | 中高频能量；经 `audioResponse.colorResponse` 增益后调制饱和度 |
| `presence` | `Float` | `0` | `0...1` | 临场高频能量；参与包络峰值与空闲收敛判定，当前未单独驱动着色器效果 |

### `BackdropAudioResponse`

支持按默认参数构造 `BackdropAudioResponse(threshold:lowMidMix:zoom:decay:colorResponse:)`，也支持先调用 `BackdropAudioResponse()` 再按属性修改。

| 属性 | 类型 | 默认值 | 内部钳位范围 | 作用说明 |
|---|---|---|---|---|
| `threshold` | `Float` | `0.10` | `0...0.8` | `bass` 进入峰值包络前的噪声门限 |
| `lowMidMix` | `Float` | `0` | `0...1` | 缩放脉冲由 `lowMid` 替代 `bass` 驱动的比例 |
| `zoom` | `Float` | `0.17` | `0...0.4` | `audioReactivity == 1` 时的最大缩放比例增量 |
| `decay` | `Float` | `0.40` | `0.15...1.5`（秒） | `bass` 泄漏峰值保持的衰减时间常数 |
| `colorResponse` | `Float` | `0.15` | `0...1` | `midHigh` 调制饱和度的独立增益系数 |

### `BackdropRenderPass.Configuration`

提供 `init(frameStride: Int = 2, backdrop: BackdropConfiguration = .standard)`。

| 属性 | 类型 | 默认值 | 内部钳位范围 | 作用说明 |
|---|---|---|---|---|
| `frameStride` | `Int` | `2` | `>= 1` | 每隔 `n` 帧完整重绘一次背景缓存，`1` 表示每帧重绘并禁用缓存复用 |
| `backdrop` | `BackdropConfiguration` | `.standard` | 同 `BackdropConfiguration` | 传递给内部渲染器的视觉与状态配置（`preferredFramesPerSecond` 不影响外部调用频率） |

## 生命周期与资源管理

1. **窗口摘除自动暂停**：`FluidBackdropView` 在 macOS 的 `viewDidMoveToWindow()` 与 iOS 的 `didMoveToWindow()` 中检测 `window == nil`，一旦离开窗口立即置 `MTKView.isPaused = true` 并清空帧时间戳；重新挂回窗口后自动恢复渲染状态。
2. **SwiftUI 卸载释放**：`MelismaBackdropView` 在 `dismantleNSView` / `dismantleUIView` 中自动调用 `releaseRenderingResources()`，销毁底层渲染器及所有封面纹理和四分之一分辨率中间纹理。
3. **手动释放显存**：
   - `FluidBackdropView.releaseRenderingResources()` 会暂停渲染循环并释放全部纹理与 `renderer` 实例；之后若重新挂入窗口、调用 `setArtwork` 或 `renderSnapshot`，会按需重建渲染器并重新上传已保存的 `artwork`。
   - `BackdropRenderPass.releaseResources()` 会释放 `.rgba16Float` 帧缓存纹理与四分之一分辨率中间纹理、重置 `lastHostTime` 并标记强制重绘，但保留管线状态与已上传封面纹理，适合应用退后台或收到内存警告时调用。
4. **空闲恢复换形**：在 `isPlaying` 从已收敛的暂停状态（`motionVelocity < 0.02`）切回 `true` 时，或每经过一次约 22 秒的形变波谷时，状态机都会在 6 套折皱网格变体中无跳变切换下一套构图。
5. **显存与分辨率上限**：四分之一分辨率中间纹理（`.rgba16Float`）的最长边会被限制在 `64...256` 像素之间，封面纹理固定下采样为 `256×256`（`.rgba8Unorm`），大屏或高分屏下中间 pass 的纹理开销保持有界。

## 平台差异

| 差异点 | macOS 15+ | iOS 18+ / iPadOS 18+ |
|---|---|---|
| 原生视图基类 | `FluidBackdropView: NSView` | `FluidBackdropView: UIView` |
| SwiftUI 桥接协议 | `NSViewRepresentable` | `UIViewRepresentable` |
| 图片便捷构造器 | `artwork: NSImage`、`nsImage: NSImage?` | `artwork: UIImage`、`uiImage: UIImage?` |
| `FluidBackdropView` 设图重载 | `setArtwork(_ image: NSImage?, animated:)` | `setArtwork(_ image: UIImage?, animated:)` |
| 窗口生命周期回调 | `viewDidMoveToWindow()` / `layout()` | `didMoveToWindow()` / `layoutSubviews()` |
| 图片转换注意点 | `NSImage.cgImage(...)` 可能每次返回新实例 | 仅由 `CIImage` 支撑的 `UIImage` 其 `.cgImage` 为 `nil` |

在支持 Metal 的 Apple Silicon 模拟器上可正常渲染；在无 GPU 的无头环境（`MTLCreateSystemDefaultDevice()` 返回 `nil`）中，`FluidBackdropView` 会静默跳过内部 `MTKView` 初始化且不崩溃，`renderSnapshot(size:)` 返回 `nil`。着色器加载器会优先读取打包预编译的 `default.metallib`，缺失时自动回退至从 `Bundle.module` 源码编译 `Shaders/FluidBackdrop.metal`。

## 常见问题与排查

### 接入音频后 CPU 占用升高或界面掉帧

- **原因**：将 60/120 Hz 更新的音频能量存入 `@State` 或 `@Observable` 属性，再通过 `MelismaBackdropView(audioEnergy:)` 传入，导致整个 SwiftUI 视图子树每帧重新计算 `body`。
- **处理**：移除高频响应式属性，改为通过普通主线程桥接对象持有最新能量，并传给 `audioEnergyProvider` 闭包，由渲染循环在每帧绘制前主动拉取。

### 视图四周留有系统安全区黑边或白边

- **原因**：`MelismaBackdropView` 默认遵循 SwiftUI 的安全区布局约束，在带刘海、灵动岛或导航栏的页面中不会自动延伸到屏幕边缘。
- **处理**：在视图上添加 `.ignoresSafeArea()`。

### 页面被遮挡或退入后台后仍持续消耗 GPU

- **原因**：视图仍挂载在窗口层级中（例如 `ZStack` 下层被全屏不透明页面盖住、macOS 最小化或 iOS 进入后台前未同步播放态），同时 `isPlaying` 仍保持 `true`。
- **处理**：监听 `scenePhase` 或页面可见性，在视图不可见或应用退后台时将 `isPlaying` 设为 `false`（保持 `pauseWhenIdle = true`）；长期驻留内存但不可见的视图可额外调用 `releaseRenderingResources()` 释放纹理。

### 纯白或高亮度封面导致前景浅色歌词难以辨认

- **原因**：虽然着色器内置了约 `0.72` 亮度的近白软限幅，但当 `dimAmount` 过低、`shadowLift` 过高或 `brightness` 大于 `1.0` 时，浅色封面仍会偏亮。
- **处理**：提高 `dimAmount`（例如调至 `0.40...0.55`），将 `shadowLift` 压低至 `0.03...0.06`，并保持 `brightness <= 1.0`。

### 使用 `NSImage` 或 `UIImage` 时封面反复闪动或显示为默认灰底

- **原因**：
  1. 在 macOS 上直接传入 `MelismaBackdropView(nsImage:)` 且父视图频繁刷新，`NSImage.cgImage(...)` 每次生成不同引用触发重复交叉淡入淡出。
  2. 在 iOS 上传入由 `CIImage` 直接创建的 `UIImage`，读取 `.cgImage` 得到 `nil`，触发了深岩灰回退纹理。
- **处理**：在封面加载阶段预先转换为缓存的 `CGImage`（`CIImage` 需经 `CIContext.createCGImage(_:from:)` 栅格化），再通过 `MelismaBackdropView(artwork: cachedCGImage)` 传入。
