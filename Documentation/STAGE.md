[简体中文](STAGE.md) | [English](en/STAGE.md)

# MelismaStage 单画布舞台指南

`MelismaStage` 将 `MelismaBackground` 的动态流体背景与 `MelismaKit` 的歌词表面合并到同一个 `CAMetalLayer` 与单个 `MTLCommandBuffer` 中渲染。面向 macOS 15+、iOS 18+ 和 iPadOS 18+ 播放器界面，解决双 Metal 图层竞争 drawable、背景全帧率开销过高以及透明叠层无法直接采样背景像素进行显示空间混合的问题。

## 选型判断

`MelismaStage` 内部由 `MelismaStageView` 持有唯一的 `.rgba16Float`（extended linear sRGB）`CAMetalLayer` 与 `BackdropRenderPass`。每帧先将背景编码到目标纹理，再以 `loadAction = .load` 将歌词通道直接叠画到同一纹理上。在支持 framebuffer fetch 的 Apple GPU（A14 / M1 或更新，不含模拟器）上，非 `.normal` 混合模式（默认 `.plusLighter`）以及长音节辉光都会在片元着色器中直接读取实时背景亮度参与计算。

当背景本身就是 `MelismaBackground` 的封面流体效果，且背景与歌词之间不需要插入其他视图层时，优先使用 `MelismaStage`。其余场景使用普通 SwiftUI `ZStack`（`MelismaBackdropView` + `LyricsPlayer` 或自定义背景 + `LyricsPlayer`）。

| 维度 | `MelismaStage` | SwiftUI `ZStack`（`MelismaBackdropView` + `LyricsPlayer`） |
| --- | --- | --- |
| Metal 图层与 Drawable | 单 `CAMetalLayer`，每帧 1 次 drawable 获取与 1 个 `MTLCommandBuffer` | 双 `CAMetalLayer`，每帧各自获取 drawable 并交由系统合成 |
| 背景帧率步长 | 支持 `backdropFrameStride`（默认 `2`，60→30 fps / 120→60 fps） | 背景视图按自身 `preferredFramesPerSecond` 独立刷新 |
| 歌词与背景混合 | 在同一扩展线性 sRGB 纹理内直接与实时背景像素混合，辉光自适应背景亮度 | 通过 SwiftUI `.blendMode(...)` 在视图树层叠合成；[iOS 真机上可能看不出 Plus Lighter 效果](#ios-上-plus-lighter-看起来不生效) |
| 自定义非流体背景 | 不适用（固定使用 `BackdropRenderPass`） | 支持渐变、纯色、视频、自定义 Metal 或 Core Image 背景 |
| 背景与歌词间插入 UI | 不支持（控件只能覆盖在舞台之上或之外） | 支持在两层之间插入毛玻璃卡片、半透明遮罩或装饰层 |
| 独立视图层级与裁剪 | 背景与歌词同属一个宿主视图（可用 `lyricsFrame` 限定歌词区） | 背景与歌词可分属不同层级、窗口或过渡动画 |

## 安装与导入

在 `Package.swift` 中引入 `MelismaStage`，并按需引入 `MelismaKit` 与 `MelismaBackground`：

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0"),
],
targets: [
    .target(
        name: "YourPlayer",
        dependencies: [
            .product(name: "MelismaStage", package: "melismakit"),
            .product(name: "MelismaKit", package: "melismakit"),
            .product(name: "MelismaBackground", package: "melismakit"),
        ]
    ),
]
```

`MelismaStage` 不会自动重新导出 `MelismaKit` 或 `MelismaBackground`。在调用 `LyricsController`、`LyricsDocument`、`LyricsConfiguration`、`BackdropConfiguration` 或 `BackdropAudioEnergy` 时，需要显式导入对应模块：

```swift
import CoreGraphics
import MelismaBackground
import MelismaKit
import MelismaStage
import SwiftUI
```

## 声明式入口

完整构造器签名：

```swift
MelismaStage(
    document: LyricsDocument?,
    time: Double,
    isPlaying: Bool,
    mediaDuration: Double? = nil,
    artwork: CGImage? = nil,
    configuration: LyricsConfiguration = LyricsConfiguration(),
    stageConfiguration: MelismaStageConfiguration = MelismaStageConfiguration(),
    audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
)
```

声明式构造器直接接收 `LyricsDocument?`、当前播放时间与播放状态，适合快速接入或外部状态变化频率较低的页面：

```swift
import CoreGraphics
import MelismaKit
import MelismaStage
import SwiftUI

struct SimpleStageView: View {
    let document: LyricsDocument?
    let artwork: CGImage?
    let currentTime: Double
    let isPlaying: Bool
    let duration: Double?
    let onSeek: (Double) -> Void

    var body: some View {
        MelismaStage(
            document: document,
            time: currentTime,
            isPlaying: isPlaying,
            mediaDuration: duration,
            artwork: artwork
        )
        .onLineTap { event in
            onSeek(event.seekTime)
        }
        .ignoresSafeArea()
    }
}
```

声明式入口的内部行为约束如下：

1. 文档变更检测复用 `LyricsPlayer` 的 O(1) 存储地址快速路径，周期性更新 `time` 不会对整份 `LyricsDocument` 做全量深比较。
2. 构造器会将传入的 `isPlaying` 同步覆盖到 `stageConfiguration.isPlaying`，因此 `isPlaying` 同时驱动歌词时钟和流体背景的播放/暂停状态。
3. 声明式模式固定以 1x 速率推进歌词时钟，也不支持指定跳转动效（如 `.cascade`）。需要变速播放、独立控制背景播放状态或消除父视图重绘时，切换到控制器入口。

`MelismaStage` 提供与 `LyricsPlayer` 一致的 SwiftUI 修饰符：

| 修饰符 | 回调参数类型 | 说明 |
| --- | --- | --- |
| `.onLineTap(_:)` | `LyricsLineTapEvent` | 点击或轻点歌词行，读取 `event.seekTime` 触发跳转 |
| `.onLongPress(_:)` | `LyricsLongPressEvent` | 长按歌词行；在 iOS 上设置后会抑制内置复制上下文菜单 |
| `.onUserScroll(_:)` | `LyricsScrollEvent` | 用户手动滚动歌词时的 `.began` / `.changed` / `.ended` 事件 |
| `.onOutroStateChange(_:)` | `LyricsOutroState` | 尾奏自动隐藏状态变化时的边沿回调 |
| `.onFrame(_:)` | `LyricsFrame` | 每帧渲染快照与耗时、缓存遥测数据 |
| `.onRowVisibilityChange(_:)` | `LyricsRowVisibility` | 用户通过内置菜单切换翻译或音译行可见性时触发 |
| `.contextMenuItems(copyTitle:_:)` | `LyricsMenuContext` | 自定义复制菜单标题并追加宿主上下文菜单项 |
| `.rowVisibilityMenu(translationTitle:romanizationTitle:)` | — | 配置内置翻译与音译切换菜单项的显示标题 |

## 控制器入口

完整构造器签名：

```swift
MelismaStage(
    controller: LyricsController,
    configuration: LyricsConfiguration = LyricsConfiguration(),
    stageConfiguration: MelismaStageConfiguration = MelismaStageConfiguration(),
    artwork: CGImage? = nil,
    audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
)
```

控制器入口接收一个 `LyricsController` 实例。`LyricsController` 刻意不遵循 `ObservableObject` 或 `@Observable`，播放时钟同步通过 `controller.synchronize(...)` 直接送入底层 `LyricsView`，不会触发 SwiftUI 父视图重建。

```swift
import CoreGraphics
import MelismaBackground
import MelismaKit
import MelismaStage
import SwiftUI

struct ControlledStageView: View {
    let controller: LyricsController
    let artwork: CGImage?
    let isBackdropPlaying: Bool
    let lyricsConfiguration: LyricsConfiguration
    let backdropConfiguration: BackdropConfiguration
    let sampleAudioEnergy: @MainActor () -> BackdropAudioEnergy
    let onTapLine: (Double) -> Void

    var body: some View {
        MelismaStage(
            controller: controller,
            configuration: lyricsConfiguration,
            stageConfiguration: MelismaStageConfiguration(
                backdrop: backdropConfiguration,
                backdropFrameStride: 2,
                isPlaying: isBackdropPlaying
            ),
            artwork: artwork,
            audioEnergyProvider: sampleAudioEnergy
        )
        .onLineTap { event in
            onTapLine(event.seekTime)
        }
        .ignoresSafeArea()
    }
}
```

控制器模式适合正式播放器宿主，具备三项声明式模式不提供的能力：

- 零父视图失效：高频或周期性的 `synchronize(time:playing:rate:seek:motion:)` 不会令 SwiftUI 重算 `body`。
- 变速与跳转动效：可传入任意正数 `rate`（如 `0.75`、`1.25`、`2.0`），并按场景选择 `.immediate`、`.cascade` 或 `.preview` 跳转动效。
- 独立背景播放态：`stageConfiguration.isPlaying` 不再被歌词时钟覆盖，可在歌词暂停时保持背景微动，或在特定省电模式下单独冻结背景。

## 原生 AppKit 与 UIKit 集成

需要直接嵌入 AppKit 或 UIKit 视图层级时，使用 `MelismaStageView`。在 macOS 上它继承自 `NSView`（且 `isFlipped == true`，坐标系原点位于左上角）；在 iOS 上它继承自 `UIView`（且 `layerClass == CAMetalLayer.self`）。

| 成员 | 类型 | 说明 |
| --- | --- | --- |
| `lyricsView` | `LyricsView`（只读） | 内嵌歌词表面；可通过 `attach(controller:)` 绑定控制器，或直接调用 `install`、`synchronize`、`clear` 及设置回调 |
| `stageConfiguration` | `MelismaStageConfiguration` | 控制背景外观、帧步长、背景播放态与 `lyricsFrame` |
| `artwork` | `CGImage?` | 当前封面图；更换时按 `backdrop.crossfadeDuration` 平滑过渡 |
| `isPlaying` | `Bool` | 读写 `stageConfiguration.isPlaying` 并同步通知 `BackdropRenderPass` |
| `audioEnergy` | `BackdropAudioEnergy` | 直接写入当前帧的四频段音频能量（默认 `.zero`） |
| `audioEnergyProvider` | `(@MainActor () -> BackdropAudioEnergy)?` | 绑定到 `lyricsView.willRenderFrame`，仅在背景未启用「减少动态效果」时按渲染帧在主线程采样并写入 `audioEnergy` |
| `reduceMotionOverride` | `Bool?` | 默认 `nil`，跟随系统「减少动态效果」设置并同时作用于内嵌歌词与背景 pass；可在主执行器上覆盖 |
| `releaseRenderingResources()` | `()` | 解绑合成目标、停止显示链接并释放歌词与背景的全部 GPU 资源 |

以下示例展示在 macOS / iOS 原生视图控制器中托管 `MelismaStageView` 的标准流程：

```swift
import CoreGraphics
import MelismaBackground
import MelismaKit
import MelismaStage
#if os(macOS)
import AppKit
typealias PlatformViewController = NSViewController
#else
import UIKit
typealias PlatformViewController = UIViewController
#endif

@MainActor
final class StageHostViewController: PlatformViewController {
    let stageView = MelismaStageView(frame: .zero)
    let controller = LyricsController()

    override func loadView() {
        view = stageView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        stageView.lyricsView.attach(controller: controller)
        stageView.lyricsView.onLineTap = { [weak self] event in
            self?.controller.synchronize(
                time: event.seekTime,
                playing: true,
                seek: true,
                motion: .cascade
            )
        }
        stageView.stageConfiguration = MelismaStageConfiguration(
            backdrop: .standard,
            backdropFrameStride: 2,
            isPlaying: true
        )
    }

    func tearDown() {
        stageView.lyricsView.detach(controller: controller)
        stageView.releaseRenderingResources()
    }
}
```

## 布局与性能参数

`MelismaStageConfiguration` 遵循 `Equatable` 与 `Sendable`，包含四个配置项：

| 属性 | 类型 | 默认值 | 约束与作用 |
| --- | --- | --- | --- |
| `backdrop` | `BackdropConfiguration` | `.standard` | 控制背景饱和度、压暗、柔光抬升、模糊尺度、折痕强度、流动速度、音频响应与封面淡入时长 |
| `backdropFrameStride` | `Int` | `2` | 背景每 `n` 帧重绘一次；小于 `1` 会被钳制为 `1` |
| `isPlaying` | `Bool` | `true` | 控制流体背景运行或松弛暂停；声明式 `MelismaStage` 中会被 `isPlaying` 参数覆盖 |
| `lyricsFrame` | `CGRect?` | `nil` | 歌词区域在舞台左上角点坐标系中的矩形；`nil` 表示铺满整个舞台 |

### 用 lyricsFrame 限制歌词区域

设置 `lyricsFrame` 后，背景依然绘制在整个舞台尺寸（`stage.bounds`）上，而内嵌 `lyricsView` 的 `frame` 会定位到 `lyricsFrame`，并保持 `compositeCanvasSize = stage.bounds.size`。以下行为全部自动约束在 `lyricsFrame` 内：

- 文本换行宽度、水平边距与焦点行纵向锚点计算。
- macOS 指针悬停/点击/滚轮命中检测（`hitTest`）与 iOS 触摸命中检测（`point(inside:with:)`）。
- GPU 裁剪矩形（`MTLScissorRect`），即使尾奏向上滑出也不会越界遮挡顶部控件。
- 顶部与底部边缘羽化（`configuration.effects.topEdgeFadeFraction` 与 `bottomEdgeFadeFraction`），羽化深度按 `lyricsFrame.height` 计算并紧贴该矩形的上下边界。

无论在 iOS 还是 macOS 上，`lyricsFrame` 始终使用**左上角为原点**的舞台点坐标（`MelismaStageView` 在 macOS 上重写了 `isFlipped = true`）。

在 SwiftUI 中，将舞台铺满屏幕（忽略安全区）并通过 `GeometryReader` 扣除安全区和上下控制栏高度，可确保背景全屏延伸、歌词严格停留在可视内容区内：

```swift
import CoreGraphics
import MelismaBackground
import MelismaKit
import MelismaStage
import SwiftUI

struct SafeAreaStageLayoutView: View {
    let controller: LyricsController
    let artwork: CGImage?
    let isPlaying: Bool

    private let headerHeight: CGFloat = 68
    private let footerHeight: CGFloat = 112

    var body: some View {
        GeometryReader { proxy in
            let safeTop = proxy.safeAreaInsets.top
            let safeBottom = proxy.safeAreaInsets.bottom
            let safeLeading = proxy.safeAreaInsets.leading
            let safeTrailing = proxy.safeAreaInsets.trailing
            let fullWidth = proxy.size.width + safeLeading + safeTrailing
            let fullHeight = proxy.size.height + safeTop + safeBottom

            let lyricsRect = CGRect(
                x: safeLeading,
                y: safeTop + headerHeight,
                width: max(0, fullWidth - safeLeading - safeTrailing),
                height: max(0, fullHeight - safeTop - safeBottom - headerHeight - footerHeight)
            )

            ZStack {
                MelismaStage(
                    controller: controller,
                    stageConfiguration: MelismaStageConfiguration(
                        backdropFrameStride: 2,
                        isPlaying: isPlaying,
                        lyricsFrame: lyricsRect
                    ),
                    artwork: artwork
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: headerHeight)
                        .overlay { Text("歌曲标题").foregroundStyle(.white) }

                    // 歌词区的透明占位必须关闭命中测试，否则会拦截下层舞台的点击与滚动
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)

                    Color.clear
                        .frame(height: footerHeight)
                        .overlay { Text("播放控制栏").foregroundStyle(.white) }
                }
            }
        }
    }
}
```

对于宽屏双栏与窄屏单栏动态切换的复杂页面，也可为歌词占位视图挂接 `anchorPreference(key:value: .bounds)`，再在外层 `.backgroundPreferenceValue(...)` 的全屏 `GeometryReader` 中通过 `canvas[anchor]` 取出精确的 `lyricsFrame`，避免手动累加多层边距。

### 帧步长 backdropFrameStride

`BackdropRenderPass` 将流体模拟输出缓存到私有 `.rgba16Float` 纹理中，保留完整浮点渐变避免色带，中间帧仅执行一次全屏采样转换（sRGB 到线性扩展 sRGB）即可提交到共享 drawable：

- `backdropFrameStride = 2`（默认）：60 Hz 显示屏下歌词以 60 fps 渲染、背景以 30 fps 重绘；120 Hz ProMotion 下歌词以 120 fps 渲染、背景以 60 fps 重绘。
- `backdropFrameStride = 1`：关闭背景缓存复用，每帧都执行完整的流体背景多通道渲染，使背景与歌词保持同帧率。

即便将步长调大，更换封面时的淡入过渡结束帧以及 `isPlaying = false` 后的最终静止帧都会强制刷入缓存，不会在屏幕上残留半透明的过渡中间态。当歌词与背景同时处于静止状态时，`CADisplayLink` 会自动停止，空闲功耗降为零。

### 无刷新音频响应 audioEnergyProvider

不要将音频分析器高频输出的电平写入 `@State` 或 `@Observable` 属性再传给视图，否则每次音量采样都会触发 SwiftUI 重新求值。通过 `audioEnergyProvider` 传入一个 `@MainActor () -> BackdropAudioEnergy` 闭包，舞台会在每帧开始前由 `lyricsView.willRenderFrame` 直接拉取最新能量值：

```swift
@MainActor
final class AudioEnergyMeter {
    private var latest = BackdropAudioEnergy.zero

    func update(_ energy: BackdropAudioEnergy) {
        latest = energy
    }

    func current() -> BackdropAudioEnergy {
        latest
    }
}

// 传入 MelismaStage，不触及 SwiftUI 依赖图
MelismaStage(
    controller: controller,
    artwork: artwork,
    audioEnergyProvider: { meter.current() }
)
```

## iOS 上 Plus Lighter 看起来不生效

**现象**：歌词叠在动态背景上，已经设置 `surfaceBlendMode = .plusLighter`，或给视图加了 `.blendMode(.plusLighter)`，iPhone 上却和 `.normal` 看不出区别。文字像一层半透明的白色，没有透出背景的颜色。

**解决方法**：在 iOS / iPadOS 上改用 `MelismaStage`，把背景和歌词画在同一张画布上。背景和歌词分属两个 Metal 图层时，混合由系统完成，真机上可能看不出效果。

### 确认当前由谁混合

配置字段相同，执行混合的一方随接入方式变化：

| 接入方式 | 混合由谁完成 | iOS 建议 |
| --- | --- | --- |
| `MelismaStage` / `MelismaStageView` | MelismaKit 的片元着色器，直接读取同一纹理中的背景像素 | 推荐 |
| `ZStack` 中叠放背景与 `LyricsPlayer` | SwiftUI `.blendMode(...)`，最终由系统合成两个图层 | 可能无效，需要真机确认 |
| 直接使用 `LyricsView`，`defersSurfaceBlendToHost = false` | 只在歌词自己的透明画布内绘制，**读不到下方其他视图的像素** | 不能用来与下层背景混合 |
| 直接使用 `LyricsView`，`defersSurfaceBlendToHost = true` | MelismaKit 不处理，由宿主自行混合 | 与 `ZStack` 相同 |

`defersSurfaceBlendToHost` 只决定由谁负责混合。独立的 `LyricsView` 设为 `false` 后，仍然读不到背景像素。

### 改用 MelismaStage

#### 在新页面中使用

`surfaceBlendMode` 默认就是 `.plusLighter`，不需要额外设置：

```swift
MelismaStage(controller: controller, artwork: artwork)
    .ignoresSafeArea()
```

不要给 `MelismaStage` 外层再加 `.blendMode(.plusLighter)`，否则整个舞台会与更下层的内容再混合一次。

#### 迁移已有的双图层页面

如果背景铺满整页，歌词只占其中一部分，可以保留原来的页面结构：把背景换成全屏舞台，在原来放歌词的位置留一个占位视图，再用它的位置设置 `lyricsFrame`。

```swift
import MelismaBackground
import MelismaKit
import MelismaStage
import SwiftUI

struct PlayerPage: View {
    let controller: LyricsController
    let artwork: CGImage?
    let isPlaying: Bool
    let showsLyrics: Bool

    @State private var lyricsFrame: CGRect?

    private var configuration: LyricsConfiguration {
        var value = LyricsConfiguration()
        value.appearance.compositing.surfaceBlendMode = .plusLighter
        // 离开歌词页时只隐藏文字，背景继续运行
        if !showsLyrics { value.appearance.contentOpacity = 0 }
        // 共享画布不受页面遮罩影响，边缘淡出交给 MelismaKit
        value.effects.topEdgeFadeFraction = 0.06
        value.effects.bottomEdgeFadeFraction = 0.12
        return value
    }

    var body: some View {
        ZStack {
            MelismaStage(
                controller: controller,
                configuration: configuration,
                stageConfiguration: MelismaStageConfiguration(
                    isPlaying: isPlaying,
                    lyricsFrame: lyricsFrame
                ),
                artwork: artwork
            )
            .ignoresSafeArea()
            .allowsHitTesting(showsLyrics)

            VStack(spacing: 0) {
                Color.clear.frame(height: 68) // 歌曲信息

                Color.clear // 歌词占位，触摸交给下方舞台
                    .allowsHitTesting(false)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { frame in
                        lyricsFrame = frame
                    }

                Color.clear.frame(height: 112) // 播放控制
            }
        }
    }
}
```

示例使用 `.global` 坐标，前提是舞台从窗口左上角开始铺满。舞台只占窗口一部分时，要先把占位区域换算到舞台自身的坐标。

原来加在歌词视图上的效果需要逐项迁移：

| 原来的做法 | 迁移后 |
| --- | --- |
| 歌词外层 `.blendMode(.plusLighter)` | 删除，由舞台处理 |
| 歌词外层 `.mask(...)` 渐变 | 改用 `topEdgeFadeFraction` 与 `bottomEdgeFadeFraction` |
| 歌词页 `.opacity(...)` 过渡 | 改为更新 `configuration.appearance.contentOpacity` |
| 歌词页 `.offset(...)` | 更新 `lyricsFrame` |
| 歌词页 `.scaleEffect(...)`、`.blur(...)` | 对舞台中的歌词无效，需要改用其他转场 |
| 背景与歌词之间的压暗层、毛玻璃 | 无法再插入两者之间，改用 `BackdropConfiguration` 调整背景 |
| 隐藏歌词页时暂停 `LyricsView` | 保持 `automaticDisplayUpdates = true`。歌词视图同时驱动背景，暂停后背景也会停止 |
| 歌词页自行接收触摸 | 歌词上方不能有拦截触摸的视图，占位视图使用 `.allowsHitTesting(false)` |

> **滚动时不要改变歌词区域的大小。** 在 MelismaKit 1.2.0 中，iOS 上 `lyricsFrame` 的宽或高变化会中断拖动或惯性滚动。如果控制栏会在滚动时自动收起，请保持 `lyricsFrame` 不变，让控制栏盖在歌词上方，并加大底部淡出的高度。

#### 使用自定义背景时

`MelismaStage` 只支持 `MelismaBackground` 的封面流体背景，没有公开接口把自定义 Metal 背景、视频或渐变接入同一画布。需要保留自定义背景时，有两种做法：

- 把 `surfaceBlendMode` 设为 `.normal`，再用色板和 `contentOpacity` 调整层次。混合效果不受设备影响。
- 继续使用 `.blendMode(.plusLighter)`，并在目标真机上确认效果。混合不生效时，文字也必须清晰可读。

### 在真机上验证 Plus Lighter

是否生效需要用肉眼在真机屏幕上确认。

#### 选择测试画面

在显示空间中，不透明度为 `α` 的白色文字叠在亮度为 `c` 的背景通道上：

- `.normal`：`α + (1 - α) × c`
- `.plusLighter`：`min(1, α + c)`

截断前，两者只相差 `α × c`。以 `α = 0.25` 为例：

| 背景通道亮度 `c` | `.normal` | `.plusLighter` | 相差 |
| --- | --- | --- | --- |
| `0`（黑） | `0.25` | `0.25` | `0` |
| `0.2` | `0.40` | `0.45` | `0.05` |
| `0.5` | `0.625` | `0.75` | `0.125` |
| `0.8` | `0.85` | `1.00` | `0.15` |

测试时：

- 使用明亮、饱和的封面，并关闭背景上的压暗层。背景越暗，差别越小；在纯黑背景上，两种模式完全相同。
- 观察未唱到的半透明文字。已唱到的文字接近纯白，看不出差别。

#### 切换两种模式

下面的页面每 2 秒切换一次模式，并在右上角显示当前模式。文字亮度随标签变化，说明混合已生效；始终没有变化，则没有生效。检查自己的页面时，把 `MelismaStage` 换成原有的背景与歌词视图。

```swift
import MelismaKit
import MelismaStage
import SwiftUI

struct BlendModeCheck: View {
    let controller: LyricsController
    let artwork: CGImage?

    @State private var usesPlusLighter = true

    private var configuration: LyricsConfiguration {
        var value = LyricsConfiguration()
        // 两种模式使用同一套亮色墨水，避免把配色变化误认为混合变化
        value.appearance.palette = .dark
        value.appearance.compositing.surfaceBlendMode = usesPlusLighter ? .plusLighter : .normal
        return value
    }

    var body: some View {
        MelismaStage(controller: controller, configuration: configuration, artwork: artwork)
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                Text(usesPlusLighter ? "PLUS" : "NORMAL")
                    .padding()
                    .background(.black)
                    .foregroundStyle(.yellow)
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    usesPlusLighter.toggle()
                }
            }
    }
}
```

#### 不能代替真机的结果

- **模拟器**：双图层混合可能在模拟器上正常，在真机上却看不出来。`MelismaStage` 在模拟器上读不到背景像素，只有近似效果。
- **App 内截图**：`drawHierarchy(in:afterScreenUpdates:)` 会重新合成画面。在 MeloX 的排查中，同一台 iPhone 的 App 内截图测到了两种模式的亮度差异，屏幕上却看不出区别。
- **`snapshotImage()`**：只导出歌词层，不包含 `MelismaStage` 的背景和混合结果。
- **图层属性**：只能确认混合模式已经设置，不能确认屏幕上的效果。

### 设备要求

读取背景像素需要 Apple GPU family 7，即 A14、M1 或更新的芯片。在模拟器和更早的设备上，`.plusLighter` 改用近似的线性加色，其他混合模式按 `.normal` 绘制。歌词仍会显示，但颜色与新设备不同。支持 A12、A13 机型时，请在对应真机上检查文字是否清晰。

### 仍然看不出效果

依次检查：

1. 测试设备是真机，芯片为 A14 / M1 或更新。
2. 背景和歌词由同一个 `MelismaStage` 或 `MelismaStageView` 绘制。
3. `appearance.compositing.surfaceBlendMode` 为 `.plusLighter`，并且没有设置 `channelBlend`。任一 `channelBlend` 通道非 `nil` 时，表面混合会退回 `.normal`。
4. 原生接入时，`stageView.lyricsView.defersSurfaceBlendToHost` 为 `false`（默认值）。设为 `true` 会关闭画布内混合。
5. 歌词使用亮色墨水：`palette = nil` 或 `.dark`。浅色背景请改用 `.plusDarker` 与深色墨水，见[混合模式选用建议](CONFIGURATION.md#混合模式选用建议)。
6. 测试封面足够明亮，对比的是未唱到的文字。

### 同一画布的混合原理

`MelismaStage` 每帧先把背景画进纹理，再在同一纹理上画歌词。着色器直接读取歌词下方的背景颜色并计算结果，不经过系统的图层合成。

混合在显示空间（gamma）中进行：先把背景和墨水从线性值转到显示空间，相加并限制到 `1`，再转回线性值写入画布。直接在线性空间相加时，饱和背景的暗色通道会过快变亮，结果发灰。自行编写 Metal 混合时同样需要做这次转换。

### MeloX 的实测记录

MeloX 接入 MelismaKit 1.2.0 时遇到了这个问题。播放页的背景和歌词各有一个 `CAMetalLayer`，歌词外层使用 SwiftUI `.blendMode(.plusLighter)`。在 iPhone 16 上逐项切换 `.plusLighter` 与 `.normal`，用肉眼对比屏幕：

| 尝试 | 屏幕上的结果 |
| --- | --- |
| 保持原样 | 没有区别 |
| 关闭可见画布裁切（`visibleCanvasRect = nil`） | 没有区别 |
| 换回 16 位画布（`prefersCompactDrawable = false`） | 没有区别 |
| 移除外层渐变遮罩 | 没有区别 |
| 以上三项同时应用 | 没有区别 |
| 改用 `MelismaStageView`，在同一画布内混合 | Plus Lighter 生效 |

图层树显示，混合模式已经设置到歌词外层的图层上，可以排除漏写参数。系统合成阶段的具体原因尚未查明，其他机型和系统版本也没有测试，因此不能推断 `.blendMode(.plusLighter)` 在 iOS 上一律无效。

## 生命周期与平台差异

`MelismaStage` 与 `MelismaStageView` 在不同场景与平台上的默认行为如下：

- 自动浅色墨水：当 `configuration.appearance.palette == nil` 且 `surfaceBlendMode == .plusLighter` 时，`LyricsView` 在共享舞台上会自动选用深色主题的浅色墨水，即使 macOS 窗口处于浅色外观（Aqua）也能在动态背景上保持可读性。若在浅色动态背景上改用 `surfaceBlendMode = .plusDarker`，需显式设置 `appearance.palette = .light` 以搭配深色墨水；更多组合建议见[混合模式选用建议](CONFIGURATION.md#混合模式选用建议)。
- 纯音乐曲目：调用 `controller.clear(...)` 或声明式传入 `document: nil` 后，歌词层清空但共享合成目标保持连接，舞台会继续渲染动态背景并采样 `audioEnergyProvider`，直到背景暂停并静止后才停止显示链接。
- 窗口移除与隐藏：`MelismaStageView` 在 macOS `viewDidMoveToWindow()` 与 iOS `didMoveToWindow()` 检测到 `window == nil` 时均会释放 `BackdropRenderPass` 中间纹理；macOS 上内嵌 `LyricsView` 还会自动监听窗口遮挡（`didChangeOcclusionStateNotification`）、最小化与 `viewDidHide`，隐藏时先等待 GPU 队列空闲再暂停渲染。
- 减少动态效果与低电量模式：SwiftUI `MelismaStage` 会将 `@Environment(\.accessibilityReduceMotion)` 同时转发到歌词与背景，原生 `MelismaStageView` 自动监听系统设置并支持 `reduceMotionOverride`（背景可通过 `stageConfiguration.backdrop.reduceMotionBehavior` 独立选择 `.system` / `.forceReduced` / `.ignore`）。系统低电量模式时，内嵌歌词按 `configuration.performance.lowPowerMode` 自动降级模糊、辉光与帧率，背景动效策略不变，但共享画布的刷新率也受歌词上限约束。
- iOS 场景前后台：内嵌 `LyricsView` 自动监听 `UIScene.didEnterBackgroundNotification`、`willEnterForegroundNotification` 与 `didActivateNotification`。进入后台前会调用 `waitUntilIdle()` 排空在途命令缓冲区再暂停队列，防止后台提交 Metal 工作导致系统终止进程。
- 资源释放：SwiftUI 的 `MelismaStage` 会在 `dismantleNSView` / `dismantleUIView` 中自动解绑控制器并调用 `releaseRenderingResources()`。原生托管 `MelismaStageView` 的视图控制器在销毁或移除视图时必须手动调用 `stageView.releaseRenderingResources()`。

## 常见问题排查

| 现象 | 常见原因 | 修复方式 |
| --- | --- | --- |
| iOS 真机上 `.plusLighter` 与 `.normal` 看不出区别 | 背景与歌词是两个独立图层，或测试背景过暗 | 改用 `MelismaStage` 在同一画布内混合，见 [iOS 上 Plus Lighter 看起来不生效](#ios-上-plus-lighter-看起来不生效) |
| iOS 上滚动歌词时突然停住 | 滚动过程中改变了 `lyricsFrame` 的宽或高 | 滚动期间保持 `lyricsFrame` 大小不变，用覆盖层和底部淡出处理控制栏 |
| 顶部状态栏或底部安全区出现黑边 | `MelismaStage` 未添加 `.ignoresSafeArea()`，背景被裁剪在安全区内 | 在 `MelismaStage` 上应用 `.ignoresSafeArea()`，同时通过 `lyricsFrame` 将歌词约束在安全区内部 |
| 歌词完全不显示，或点击位置与文字错位 | `lyricsFrame` 超出舞台边界、宽高为 0，或在 macOS 原生代码中按左下角原点计算 `y` 坐标 | 确认 `lyricsFrame` 在 `0...stage.bounds` 范围内，且始终使用左上角为原点的舞台点坐标 |
| 歌词无法点击或手势无法滚动 | 覆盖在 `MelismaStage` 上方的透明容器（如 `VStack` 中间占位 `Color.clear`）吞掉了命中事件 | 给覆盖在歌词区域上方的非交互占位层添加 `.allowsHitTesting(false)` |
| 流体背景被纯色盖住，或切回 `ZStack` 后背景不可见 | 给原生 `lyricsView` 设置了不透明 `backgroundColor` / `layer.backgroundColor`；或在将同一份 `LyricsConfiguration` 复用到 `ZStack`（`MelismaBackdropView` + `LyricsPlayer`）时保留了非 `nil` 的 `appearance.backdropColor` | 保持 `appearance.backdropColor = nil`（实时 `MelismaStage` 渲染本身以 `loadAction = .load` 忽略该项，仅本地 `snapshotImage()` 会使用它），并确保 `lyricsView` 与上层占位视图背景透明 |
| 原生页面关闭后 GPU 内存未下降 | 未在页面退出时调用 `stageView.releaseRenderingResources()`，导致字形图集与背景缓存纹理滞留 | 在视图控制器销毁前调用 `stageView.lyricsView.detach(controller:)` 与 `stageView.releaseRenderingResources()` |
| 修改 `stageConfiguration.isPlaying` 无法独立控制背景 | 使用了声明式 `MelismaStage(document:time:isPlaying:...)`，其 `init` 会用 `isPlaying` 覆盖 `stageConfiguration.isPlaying` | 改用控制器入口 `MelismaStage(controller:stageConfiguration:...)` 分别驱动歌词时钟和背景状态 |
