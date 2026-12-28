[简体中文](CONTROLS.md) | [English](en/CONTROLS.md)

# MelismaControls

`MelismaControls` 是面向 macOS 15+、iOS 18+ 与 iPadOS 18+ 媒体播放器的纯矢量播控组件模块，提供播放/暂停形变按钮、三箭头接力切歌按钮和三键横向播控条。所有矢量路径与弹簧动效基于 Core Graphics 与 Core Animation `CAShapeLayer` 构建，不依赖 SwiftUI `@State` 动画驱动，也不依赖 Metal 或 `MelismaKit` 中的其他模块。

## 安装与导入

在 `Package.swift` 中添加 `MelismaKit` 仓库依赖，并在目标中仅引入 `MelismaControls` 产品：

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "YourPlayerApp",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0"),
    ],
    targets: [
        .target(
            name: "YourPlayerApp",
            dependencies: [
                .product(name: "MelismaControls", package: "melismakit"),
            ]
        ),
    ]
)
```

在代码文件顶部导入模块：

```swift
import MelismaControls
```

`MelismaControls` 仅链接系统框架（Foundation、CoreGraphics、QuartzCore，以及对应平台的 AppKit / UIKit / CoreImage / SwiftUI），不编译 Metal 着色器，可在 iOS 模拟器与无独显环境下直接运行。

## SwiftUI 最小示例

### 组合播控条

`TransportControls` 将上一曲、播放/暂停与下一曲封装为横向 `HStack`，并按 `configuration.metrics` 固定整体尺寸为 `hitSize * 3 + spacing * 2` x `hitSize`。

```swift
import MelismaControls
import SwiftUI

struct PlayerBarView: View {
    @State private var isPlaying = false
    @State private var trackIndex = 0
    private let trackCount = 5

    var body: some View {
        TransportControls(
            isPlaying: isPlaying,
            canSkipPrevious: trackIndex > 0,
            canSkipNext: trackIndex + 1 < trackCount,
            onPrevious: {
                trackIndex = max(0, trackIndex - 1)
            },
            onPlayPause: {
                isPlaying.toggle()
            },
            onNext: {
                trackIndex = min(trackCount - 1, trackIndex + 1)
            }
        )
    }
}
```

### 独立使用 PlayPauseButton 与 SkipButton

需要自定义布局（例如在按钮之间插入进度条或独立悬浮播放键）时，可单独使用 `PlayPauseButton` 和 `SkipButton`：

```swift
import MelismaControls
import SwiftUI

struct CustomTransportView: View {
    @State private var isPlaying = false

    var body: some View {
        HStack(spacing: 24) {
            SkipButton(direction: .previous) {
                // 切回上一曲
            }

            PlayPauseButton(isPlaying: isPlaying) {
                isPlaying.toggle()
            }

            SkipButton(direction: .next) {
                // 切到下一曲
            }
        }
    }
}
```

## 原生 AppKit 与 UIKit 集成

三个核心原生视图类 `PlayPauseButtonView`、`SkipButtonView` 和 `TransportControlsView` 继承自 `ControlPlatformView`（在 macOS 上为 `NSView`，在 iOS / iPadOS 上为 `UIView`），均标注 `@MainActor`，并通过 `intrinsicContentSize` 上报推荐尺寸。三者不支持 Storyboard / XIB 解档（`init?(coder:)` 已标记 `@available(*, unavailable)`）。

### macOS AppKit 示例

```swift
#if os(macOS)
import AppKit
import MelismaControls

@MainActor
final class TransportBarController: NSViewController {
    private let transportView = TransportControlsView(
        isPlaying: false,
        configuration: .standard
    )

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 60))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        transportView.translatesAutoresizingMaskIntoConstraints = false
        transportView.onPrevious = { [weak self] in
            self?.handlePrevious()
        }
        transportView.onPlayPause = { [weak self] in
            self?.handlePlayPause()
        }
        transportView.onNext = { [weak self] in
            self?.handleNext()
        }

        view.addSubview(transportView)
        NSLayoutConstraint.activate([
            transportView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            transportView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    /// 供播放器内核或空格键快捷键调用，带形变动画同步外部状态。
    func syncPlaybackState(isPlaying: Bool) {
        transportView.setPlaying(isPlaying, animated: true)
    }

    private func handlePrevious() {
        // 请求播放器切回上一曲
    }

    private func handlePlayPause() {
        // 向播放器发出切换指令，再由播放器状态回调更新 transportView.setPlaying(_:animated:)
        let nextState = !transportView.isPlaying
        transportView.setPlaying(nextState, animated: false)
    }

    private func handleNext() {
        // 请求播放器切到下一曲
    }
}
#endif
```

### iOS 与 iPadOS UIKit 示例

```swift
#if os(iOS)
import MelismaControls
import UIKit

@MainActor
final class PlayerControlsViewController: UIViewController {
    private let previousButton = SkipButtonView(direction: .previous)
    private let playPauseButton = PlayPauseButtonView(isPlaying: false)
    private let nextButton = SkipButtonView(direction: .next)

    override func viewDidLoad() {
        super.viewDidLoad()

        previousButton.onTrigger = { [weak self] in
            self?.skipPrevious()
        }
        playPauseButton.onToggle = { [weak self] in
            self?.togglePlayback()
        }
        nextButton.onTrigger = { [weak self] in
            self?.skipNext()
        }

        let stack = UIStackView(arrangedSubviews: [
            previousButton,
            playPauseButton,
            nextButton,
        ])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = ControlMetrics.regular.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    /// 外部键盘快捷键触发切歌时，可播放一次按键回弹与三箭头接力反馈（不触发 `onTrigger`）。
    /// 自动播完切歌时不要调用，以保持无切歌动画。
    func playNextFeedback() {
        nextButton.triggerPressFeedback()
    }

    func updateFromPlayer(isPlaying: Bool, animated: Bool) {
        playPauseButton.setPlaying(isPlaying, animated: animated)
    }

    private func skipPrevious() {}
    private func togglePlayback() {
        playPauseButton.setPlaying(!playPauseButton.isPlaying, animated: false)
    }
    private func skipNext() {}
}
#endif
```

### `isPlaying` 与 `setPlaying(_:animated:)` 行为差异

1. 直接写入 `view.isPlaying = newValue` 等价于调用 `view.setPlaying(newValue, animated: false)`，在非本地点击动画窗口内会立即切换图标。
2. 当播放状态因外部事件（例如耳机线控、键盘空格、曲目自然结束）变化时，调用 `view.setPlaying(newValue, animated: true)` 可触发完整的播放/暂停交接动画。
3. 读取 `view.isPlaying` 返回的是外部传入的真值，而非本地点击后的乐观展示状态。
4. 清理方面，SwiftUI 包装器会在视图拆卸时通过 `dismantleNSView` / `dismantleUIView` 自动调用内部清理流程 `prepareForDismantle()`（该方法为模块内部接口，不向外部暴露）。原生 AppKit / UIKit 视图在移出窗口、`isEnabled` 置为 `false` 以及 `deinit` 时会自动取消进行中的按压与挂起的延时回调；业务侧应在闭包中使用 `[weak self]`，或在提前释放前将 `onToggle` / `onTrigger` / `onPrevious` / `onPlayPause` / `onNext` 置为 `nil`。

## 常见使用场景

### 尺寸预设与自定义几何

`ControlMetrics` 将交互热区（`hitSize`）与绘制舞台（`playSymbolSize`、`skipSymbolSize`）解耦。单个切歌箭头仅占其 `134 x 134` 矢量视口约 60% 宽度，因此 `skipSymbolSize` 通常大于 `playSymbolSize`，且可以大于 `hitSize`（视图与图层均设置 `masksToBounds = false`）。

```swift
import MelismaControls
import SwiftUI

// 1. 使用内置配置预设
let standardConfig = ControlConfiguration.standard
let compactConfig = ControlConfiguration.compact

// 2. 使用大号指标预设（适合全屏歌词舞台或控制台）
let largeConfig = ControlConfiguration(metrics: .large)

// 3. 按比例整体缩放现有指标（hitSlop 最低保留 4 pt）
let scaledConfig = ControlConfiguration(metrics: ControlMetrics.regular.scaled(by: 1.25))

// 4. 完全自定义几何
let customConfig = ControlConfiguration(
    metrics: ControlMetrics(
        hitSize: 40,
        playSymbolSize: 22,
        skipSymbolSize: 38,
        spacing: 14,
        hitSlop: 10
    )
)
```

### 颜色、深浅色外观与颜色过渡动画

`ControlColor` 支持系统语义色、显式 sRGB / Display P3 色值、明暗外观成对色，以及从 `NSColor`、`UIColor`、`SwiftUI.Color` 桥接：

```swift
import MelismaControls
import SwiftUI

let semanticTint: ControlColor = .primary          // 随浅色/深色与高对比度自动解析
let srgbTint: ControlColor = .srgb(red: 0.95, green: 0.25, blue: 0.35, alpha: 1)
let p3Tint: ControlColor = .displayP3(red: 1.0, green: 0.2, blue: 0.3)
let achromaticTint: ControlColor = .white(1.0, alpha: 0.9)
let adaptiveTint: ControlColor = .dynamic(
    light: .srgb(red: 0.12, green: 0.12, blue: 0.14),
    dark: .white(0.96)
)
let bridgedTint = ControlColor(Color.accentColor)
```

在 SwiftUI 中，当 `tintColor`、`disabledColor` 或 `disabledOpacity` 在动画事务（如 `withAnimation` 或 `.animation(_:value:)`）内变化时，底层 `CAShapeLayer` 会执行时长为 `style.colorTransitionDuration`（默认 `0.35` s）、曲线为 `.easeInEaseOut` 的 `CABasicAnimation(keyPath: "fillColor")`：

```swift
struct AlbumTintedTransport: View {
    @State private var isPlaying = false
    @State private var accent = ControlColor.white(0.92)

    var body: some View {
        let config = ControlConfiguration(
            style: ControlStyle(
                tintColor: accent,
                colorTransitionDuration: 0.4
            )
        )

        TransportControls(
            isPlaying: isPlaying,
            configuration: config,
            onPrevious: {},
            onPlayPause: { isPlaying.toggle() },
            onNext: {}
        )
        .onTapGesture(count: 2) {
            withAnimation(.easeInOut(duration: 0.4)) {
                accent = .displayP3(red: 0.98, green: 0.42, blue: 0.30)
            }
        }
    }
}
```

在原生 AppKit / UIKit 中，直接修改 `view.configuration`、切换 `isEnabled` 或系统深浅色外观变更时，填充色会立即更新，不附带颜色过渡动画。

### 混合模式

`ControlStyle.blendMode` 默认为 `.normal`（以兼容纯色工具栏、浅/深色背景与原生 UIKit 视图，1.x 不改变该默认值），同时 `ControlBlendMode` 提供与 SwiftUI `BlendMode` 对齐的 18 种混合模式，禁用状态下所有平台均回退为 `.normal`。

当播控条叠加在动态封面、流动背景或毛玻璃表面上时，若希望视觉效果更贴近 Apple Music 的通透叠色观感，建议按背景明暗显式选用 `.plusLighter` 或 `.plusDarker` 并匹配前景色：

- **深色背景**：使用亮色 `tintColor` 搭配 `.plusLighter`（提亮叠色）。
- **浅色明亮背景**：使用深色 `tintColor` 搭配 `.plusDarker`（压暗叠色；注意原生 AppKit 视图会因缺少公开 `CIFilter` 而回退 `.normal`）。
- **纯色不透明表面**：保持默认 `.normal`，通过 `tintColor` 与透明度控制层次。

```swift
// 深色动态背景
let darkBackdropConfig = ControlConfiguration(
    style: ControlStyle(
        tintColor: .white(0.85),
        blendMode: .plusLighter
    )
)

// 浅色动态背景（SwiftUI 路径）
let lightBackdropConfig = ControlConfiguration(
    style: ControlStyle(
        tintColor: .srgb(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.72),
        blendMode: .plusDarker
    )
)
```

控件不会画进 `MelismaStage` 的画布，混合由系统在图层之间完成。在 iOS 上把控件叠加到 Metal 动态背景时，`.plusLighter` 可能看不出效果，需要在真机上用肉眼确认：

1. 使用 SwiftUI 包装视图。原生 UIKit 控件不会应用 `blendMode`。
2. 在真机上换一张明亮的封面，给 `tintColor` 设置半透明白色（如 `.white(1, alpha: 0.5)`），来回切换 `.plusLighter` 与 `.normal`。纯白图标在两种模式下都接近白色，看不出区别。
3. 切换前后没有变化时，改用 `.normal`，并通过 `tintColor` 的透明度调整层次。

模拟器和 App 内截图不能代替真机屏幕，原因见 [在真机上验证 Plus Lighter](STAGE.md#在真机上验证-plus-lighter)。

不同容器层的实现机制不同：

1. SwiftUI 视图（`PlayPauseButton`、`SkipButton`、`TransportControls`）：全部 18 种模式直接通过公开的 `.blendMode(_:)` 修饰符施加在视图上，同时关闭底层原生 `CALayer.compositingFilter`，避免二次混合。
2. 原生 macOS AppKit 视图：除 `.normal` 和 `.plusDarker` 外的 16 种模式，会映射为对应的公开 `CIFilter` 并写入内部舞台图层的 `compositingFilter`（例如 `.plusLighter` 对应 `"CIAdditionCompositing"`，`.overlay` 对应 `"CIOverlayBlendMode"`）。`.plusDarker` 没有公开 `CIFilter` 对等项，在原生 AppKit 视图上回退为 `.normal`。
3. 原生 iOS / iPadOS UIKit 视图：从不触碰 `CALayer.compositingFilter`。如需在动态背景上获得混合透光效果，请将原生控件放入 `UIVisualEffectView`（搭配 `UIVibrancyEffect`）的 `contentView`，或改用 SwiftUI 包装视图。

### 按压高亮、外部操作反馈与触觉反馈

`ControlStyle.showsPressHighlight`（默认 `false`）控制鼠标/触控按压时的圆形底纹高亮；`ControlStyle.showsExternalPressHighlight`（默认 `false`）控制外部操作反馈（键盘媒体键、控制中心、耳机线控或主动调用 `triggerPressFeedback` / `.controlFeedback(_:)`）是否同时脉冲该圆形高亮。两个开关相互独立，均默认为 `false`：开启任意一个时，按钮会在符号舞台后方插入同级圆形 `CALayer`（直径等于 `metrics.hitSize`，填充色为当前解析填充色的 `10%` 透明度），不随符号缩放或箭头接力而变形。按下时以按压弹簧渐显，抬起或取消时以 `duration * 1.65`、无回弹（`bounce = 0`）的临界阻尼弹簧淡出，避免回弹闪屏；外部触发的脉冲使用单段 `CAKeyframeAnimation` 完成渐显与临界阻尼淡出。

对于键盘媒体键、控制中心等非点击按钮的用户操作：

- **播放/暂停状态变化**：`ControlMotionConfiguration.animatesExternalStateChanges` 默认为 `true`。SwiftUI `PlayPauseButton` 与 `TransportControls` 在外部修改 `isPlaying` 时默认执行播放/暂停交接动画（除非事务设置 `disablesAnimations = true`）；将其设为 `false` 可恢复立即无动画切换。原生 `PlayPauseButtonView` 仍通过 `setPlaying(_:animated:)` 显式控制动画。
- **用户主动切歌与手动反馈**：使用 `ControlFeedbackEvent` 与 SwiftUI `.controlFeedback(_:)` 修饰符，或在原生视图上调用 `PlayPauseButtonView.triggerPressFeedback(includesHighlight:)`、`SkipButtonView.triggerPressFeedback(includesHighlight:)`、`TransportControlsView.triggerFeedback(_:includesHighlight:)`。切歌按钮会播放容器按压回弹脉冲与三箭头接力动画，但不触发 `onTrigger` / `onPrevious` / `onNext`。曲目自然播完自动切歌时不要发送反馈事件，即可避免播放多余的切歌流动画。

```swift
struct RemoteAwareTransport: View {
    @State private var isPlaying = false
    @State private var feedback: ControlFeedbackEvent?

    var body: some View {
        TransportControls(
            isPlaying: isPlaying,
            onPrevious: { /* 上一曲 */ },
            onPlayPause: { isPlaying.toggle() },
            onNext: { /* 下一曲 */ }
        )
        .controlFeedback(feedback)
    }

    /// 键盘媒体键或系统控制中心触发“下一曲”
    func handleRemoteNext() {
        feedback = .next()
    }

    /// 曲目自然结束自动切歌：不要更新 `feedback`
    func handleAutoAdvance() {
        // 仅更新曲目数据与歌词
    }
}
```

`ControlStyle.hapticFeedback` 默认为 `.automatic`（iOS 解析为 `.light`，macOS 解析为 `.none`）。按下瞬间在 iOS 上会调用生成器 `prepare()` 预热，松手提交动作时触发对应反馈：

```swift
let tactileConfig = ControlConfiguration(
    style: ControlStyle(
        tintColor: .primary,
        hapticFeedback: .medium,
        showsPressHighlight: true
    )
)
```

在 macOS 上，显式指定 `.light` 或 `.selection` 会触发 `NSHapticFeedbackManager` 的 `.alignment` 反馈，`.medium` 会触发 `.levelChange` 反馈（需配备力度触控板且系统开启触觉反馈）。

### 动效参数与减弱动态效果

`ControlMotionConfiguration` 控制按压缩放比例、交接延迟、动作提交延迟及各阶段弹簧参数。调整整体弹性节奏时，可使用 `ControlMotionConfiguration.tuned(playPause:skipRelease:skipRelay:)` 按比例联动衍生参数：

```swift
let snappyMotion = ControlMotionConfiguration.tuned(
    playPause: ControlSpringParameters(duration: 0.36, bounce: 0.25),
    skipRelease: ControlSpringParameters(duration: 0.48, bounce: 0.28),
    skipRelay: ControlSpringParameters(duration: 0.40, bounce: 0.30)
)

let config = ControlConfiguration(motion: snappyMotion)
```

`ControlMotionConfiguration.reduceMotionBehavior` 控制减弱动态效果的判定策略：

- `.system`（默认）：跟随系统辅助功能设置（macOS 监听 `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification`，iOS 监听 `UIAccessibility.reduceMotionStatusDidChangeNotification`），并在 SwiftUI 中同时合并 `@Environment(\.accessibilityReduceMotion)`（两者任一为 `true` 即生效）。
- `.forceReduced`：强制启用减弱动态模式。
- `.ignore`：忽略系统设置，始终运行完整弹簧与三箭头接力动画。

减弱动态生效时的具体变化：

1. 按压缩放统一收敛为 `0.85`，按压透明度收敛为 `0.90`，按压/取消弹簧转为无回弹（`bounce = 0`）且时长限制在 `[0.12, 0.20]` s。
2. 播放/暂停切换跳过 `symbolHandoffDelay` 停顿与 `0.05` 缩放入场，改为 `0.16` s 无回弹交叉淡化。
3. 切歌按钮松手时跳过三箭头路径接力动画，仅保留克制的容器缩放回弹；主动调用 `SkipButtonView.triggerRelayAnimation()` 也会直接返回。

### 禁用状态与局部可用性

`TransportControls` 与 `TransportControlsView` 同时支持总开关 `isEnabled` 与局部切歌开关 `canSkipPrevious` / `canSkipNext`：

- 上一曲实际可用状态为 `effectiveEnabled && canSkipPrevious`。
- 播放/暂停实际可用状态为 `effectiveEnabled`。
- 下一曲实际可用状态为 `effectiveEnabled && canSkipNext`。
- 在 SwiftUI 中，上述视图还会读取 `@Environment(\.isEnabled)`，并与构造参数 `isEnabled` 取逻辑与（`isEnabled && environmentIsEnabled`），因此外层 `.disabled(true)` 会自动生效。

禁用态配色规则：若设置了 `style.disabledColor`，直接使用该颜色；若 `disabledColor == nil`（默认），保留 `tintColor` 并将其 alpha 乘以 `style.disabledOpacity`（默认 `0.35`）。同时，禁用后会立即取消正在进行的按压与待执行的延时回调，混合模式回退为 `.normal`。

### 无障碍与本地化标签

`ControlAccessibilityLabels` 的默认值为英文字符串（`"Play"`、`"Pause"`、`"Previous Track"`、`"Next Track"`）。面向中文或多语言应用，请传入本地化文本：

```swift
let localizedLabels = ControlAccessibilityLabels(
    play: String(localized: "播放"),
    pause: String(localized: "暂停"),
    previous: String(localized: "上一曲"),
    next: String(localized: "下一曲")
)

let config = ControlConfiguration(accessibilityLabels: localizedLabels)
```

`PlayPauseButtonView` 会根据当前展示状态（`displayedIsPlaying`）切换 VoiceOver 标签（播放中播报 `pause`，暂停中播报 `play`），并支持通过 VoiceOver 激活（macOS `accessibilityPerformPress()`、iOS `accessibilityActivate()`）触发切态与回调。`TransportControlsView` 自身关闭无障碍元素标记，将三个子按钮独立暴露给旁白逐一聚焦。

## 公开 API 与配置参考

### 视图与平台类型

| 类型 | 适用框架 | 构造签名 / 关键成员 |
| --- | --- | --- |
| `ControlPlatformView` | AppKit / UIKit | 类型别名：macOS 为 `NSView`，iOS / iPadOS 为 `UIView` |
| `PlayPauseButton` | SwiftUI | `init(isPlaying: Bool, isEnabled: Bool = true, configuration: ControlConfiguration = .standard, action: @escaping () -> Void)` |
| `SkipButton` | SwiftUI | `init(direction: SkipDirection, isEnabled: Bool = true, configuration: ControlConfiguration = .standard, action: @escaping () -> Void)` |
| `TransportControls` | SwiftUI | `init(isPlaying: Bool, isEnabled: Bool = true, canSkipPrevious: Bool = true, canSkipNext: Bool = true, configuration: ControlConfiguration = .standard, onPrevious: @escaping () -> Void, onPlayPause: @escaping () -> Void, onNext: @escaping () -> Void)` |
| `PlayPauseButtonView` | AppKit / UIKit | `init(isPlaying: Bool = false, isEnabled: Bool = true, configuration: ControlConfiguration = .standard, onToggle: (() -> Void)? = nil)`；属性 `isPlaying`、`isEnabled`、`configuration`、`onToggle`；方法 `setPlaying(_:animated:)`、`triggerPressFeedback(includesHighlight:)` |
| `SkipButtonView` | AppKit / UIKit | `init(direction: SkipDirection, isEnabled: Bool = true, configuration: ControlConfiguration = .standard, onTrigger: (() -> Void)? = nil)`；属性 `direction`、`isEnabled`、`configuration`、`onTrigger`；方法 `triggerRelayAnimation()`、`triggerPressFeedback(includesHighlight:)` |
| `TransportControlsView` | AppKit / UIKit | `init(isPlaying: Bool = false, isEnabled: Bool = true, canSkipPrevious: Bool = true, canSkipNext: Bool = true, configuration: ControlConfiguration = .standard, onPrevious: (() -> Void)? = nil, onPlayPause: (() -> Void)? = nil, onNext: (() -> Void)? = nil)`；属性 `isPlaying`、`isEnabled`、`canSkipPrevious`、`canSkipNext`、`configuration`、`onPrevious`、`onPlayPause`、`onNext`；方法 `setPlaying(_:animated:)`、`triggerFeedback(_:includesHighlight:)` |
| `ControlFeedbackEvent` / `.controlFeedback(_:)` | SwiftUI / 通用 | `ControlFeedbackEvent(_ action: Action, id: UUID = UUID())` 及 `.previous(id:)`、`.playPause(id:)`、`.next(id:)`；SwiftUI 修饰符 `View.controlFeedback(_ event: ControlFeedbackEvent?)` |

### ControlConfiguration 与 ControlAccessibilityLabels

| 类型 / 成员 | 类型 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `ControlConfiguration.metrics` | `ControlMetrics` | `.regular` | 按钮热区、符号舞台与间距配置 |
| `ControlConfiguration.style` | `ControlStyle` | `.standard` | 颜色、混合模式、按压高亮与触觉配置 |
| `ControlConfiguration.motion` | `ControlMotionConfiguration` | `.standard` | 弹簧参数、缩放与减弱动态策略 |
| `ControlConfiguration.accessibilityLabels` | `ControlAccessibilityLabels` | `.default` | VoiceOver 标签文本 |
| `ControlConfiguration.standard` | `ControlConfiguration` | — | 默认配置预设（`metrics: .regular`） |
| `ControlConfiguration.compact` | `ControlConfiguration` | — | 紧凑栏预设（`metrics: .compact`） |
| `ControlAccessibilityLabels.play` | `String` | `"Play"` | 暂停状态下的播放按钮标签 |
| `ControlAccessibilityLabels.pause` | `String` | `"Pause"` | 播放状态下的暂停按钮标签 |
| `ControlAccessibilityLabels.previous` | `String` | `"Previous Track"` | 上一曲按钮标签 |
| `ControlAccessibilityLabels.next` | `String` | `"Next Track"` | 下一曲按钮标签 |

### ControlMetrics 与 SkipDirection

`SkipDirection` 为枚举，包含 `.previous` 与 `.next` 两个成员。

| 成员 | 类型 | 构造默认值 | 钳制范围（非有限值回退） | 说明 |
| --- | --- | --- | --- | --- |
| `hitSize` | `CGFloat` | 无（必填） | `>= 1`（回退平台默认值） | 正方形交互热区边长（pt） |
| `playSymbolSize` | `CGFloat` | 无（必填） | `>= 1`（回退平台默认值） | 播放/暂停符号舞台边长（pt） |
| `skipSymbolSize` | `CGFloat` | 无（必填） | `>= 1`（回退平台默认值） | 三箭头接力舞台边长（pt） |
| `spacing` | `CGFloat` | `12` | `>= 0`（回退平台默认值） | `TransportControls` 相邻按钮间距（pt） |
| `hitSlop` | `CGFloat` | `8` | `>= 0`（回退 `8`） | 按下后拖出热区仍不取消的容差边距（pt） |
| `scaled(by:)` | `(CGFloat) -> ControlMetrics` | — | 负系数钳制为 `0`，非有限值返回原值 | 缩放几何字段，`hitSlop` 最低保持 `4` pt |

内置 `ControlMetrics` 预设数值对照（单位：pt）：

| 预设 | `hitSize` | `playSymbolSize` | `skipSymbolSize` | `spacing` | `hitSlop` |
| --- | --- | --- | --- | --- | --- |
| `.regular`（macOS） | `36` | `20` | `35` | `12` | `8` |
| `.regular`（iOS / iPadOS） | `44` | `22` | `38` | `16` | `8` |
| `.compact` | `26` | `18` | `28` | `12` | `8` |
| `.large` | `48` | `26` | `46` | `20` | `8` |

### ControlStyle、ControlColor、ControlBlendMode 与 ControlHapticFeedback

| `ControlStyle` 成员 | 类型 | 默认值 | 钳制范围 | 说明 |
| --- | --- | --- | --- | --- |
| `tintColor` | `ControlColor` | `.primary` | — | 启用态符号填充色 |
| `disabledColor` | `ControlColor?` | `nil` | — | 禁用态显式颜色；为 `nil` 时复用 `tintColor` 乘 `disabledOpacity` |
| `disabledOpacity` | `Double` | `0.35` | `[0, 1]`（非有限值回退 `0.35`） | `disabledColor == nil` 时禁用态透明度系数 |
| `colorTransitionDuration` | `TimeInterval` | `0.35` | `>= 0`（非有限值回退 `0.35`） | SwiftUI 动画事务下的颜色过渡时长（秒） |
| `blendMode` | `ControlBlendMode` | `.normal` | — | 启用态混合模式（禁用态强制 `.normal`） |
| `hapticFeedback` | `ControlHapticFeedback` | `.automatic` | — | 动作提交时的触觉反馈策略 |
| `showsPressHighlight` | `Bool` | `false` | — | 是否在鼠标/触控按下时显示 `10%` 透明度的圆形底纹 |
| `showsExternalPressHighlight` | `Bool` | `false`（非 `init` 参数，可读写） | — | 是否在外部操作反馈（媒体键、控制中心、`triggerPressFeedback` 等）时脉冲圆形底纹 |

`ControlColor` 公开构造与静态成员：

| 成员 | 签名 / 类型 | 参数默认值与范围 |
| --- | --- | --- |
| `.primary` / `.secondary` / `.tertiary` | `ControlColor` | 映射到系统标签色（macOS `NSColor.*LabelColor`，iOS `UIColor.*Label`） |
| `.srgb(red:green:blue:alpha:)` | `(Double, Double, Double, Double) -> ControlColor` | `alpha = 1`，`alpha` 钳制至 `[0, 1]`；RGB 非有限值回退 `0` |
| `.displayP3(red:green:blue:alpha:)` | `(Double, Double, Double, Double) -> ControlColor` | `alpha = 1`，`alpha` 钳制至 `[0, 1]`；RGB 非有限值回退 `0` |
| `.white(_:alpha:)` | `(Double, Double) -> ControlColor` | `white = 1`，`alpha = 1`；生成等量 RGB 的 sRGB 灰阶色 |
| `.dynamic(light:dark:)` | `(ControlColor, ControlColor) -> ControlColor` | 按当前浅色或深色外观递归解析 |
| `init(_ nsColor: NSColor)` | macOS 构造器 | 在视图 `effectiveAppearance` 下解析 |
| `init(_ uiColor: UIColor)` | iOS / iPadOS 构造器 | 在视图 `traitCollection` 下解析 |
| `init(_ color: Color)` | SwiftUI 桥接构造器 | 转为平台动态颜色后按当前外观解析 |

`ControlBlendMode` 枚举包含 18 个成员：`.normal`、`.plusLighter`、`.plusDarker`、`.multiply`、`.screen`、`.overlay`、`.darken`、`.lighten`、`.colorDodge`、`.colorBurn`、`.softLight`、`.hardLight`、`.difference`、`.exclusion`、`.hue`、`.saturation`、`.color`、`.luminosity`。

`ControlHapticFeedback` 枚举包含 5 个成员：`.automatic`、`.none`、`.light`、`.medium`、`.selection`。

### ControlMotionConfiguration、ControlSpringParameters 与 ControlReduceMotionBehavior

`ControlSpringParameters` 遵循 `Equatable`、`Hashable`、`Codable`、`Sendable`：

| 成员 | 类型 | 默认值 | 钳制范围（非有限值回退） | 说明 |
| --- | --- | --- | --- | --- |
| `duration` | `Double` | 无（必填） | `[0.05, 2.0]`（回退 `0.3`） | 感知弹簧时长（秒） |
| `bounce` | `Double` | `0` | `[-0.5, 0.6]`（回退 `0`） | 感知回弹系数，负值为过阻尼，正值为欠阻尼 |

`ControlMotionConfiguration` 成员：

| 成员 | 类型 | 默认值 | 钳制范围 | 说明 |
| --- | --- | --- | --- | --- |
| `press` | `ControlSpringParameters` | `duration: 0.19, bounce: 0.12` | 见上表 | 播放/暂停与切歌共用的按压压缩弹簧 |
| `cancel` | `ControlSpringParameters` | `duration: 0.40, bounce: 0.24` | 见上表 | 拖出取消后恢复原位的弹簧 |
| `skipPress` | `ControlSpringParameters?` | `nil`（非 `init` 参数，可读写） | 见上表 | 切歌按钮独立按压弹簧，为 `nil` 时继承 `press` |
| `skipCancel` | `ControlSpringParameters?` | `nil`（非 `init` 参数，可读写） | 见上表 | 切歌按钮独立取消弹簧，为 `nil` 时继承 `cancel` |
| `symbolExit` | `ControlSpringParameters` | `duration: 0.19, bounce: 0.12` | 见上表 | 播放/暂停退场符号的缩放与淡出弹簧 |
| `symbolEnter` | `ControlSpringParameters` | `duration: 0.45, bounce: 0.40` | 见上表 | 播放/暂停入场符号的缩放与淡入弹簧 |
| `skipRelease` | `ControlSpringParameters` | `duration: 0.60, bounce: 0.40` | 见上表 | 切歌松手后的容器缩放回弹弹簧 |
| `skipRelay` | `ControlSpringParameters` | `duration: 0.48, bounce: 0.45` | 见上表 | 三箭头接力路径以 120 Hz 采样的主弹簧曲线 |
| `playPausePressScale` | `CGFloat` | `0.56` | `[0.2, 1.0]` | 播放/暂停按下时的目标缩放比例 |
| `skipPressScale` | `CGFloat` | `0.84` | `[0.2, 1.0]` | 切歌按下时的目标缩放比例 |
| `pressOpacity` | `CGFloat` | `0.88` | `[0.2, 1.0]` | 按下时的目标不透明度 |
| `symbolHandoffDelay` | `TimeInterval` | `0.04` | `[0, 0.15]` | 播放/暂停退场与入场之间的错峰延迟（秒） |
| `actionCommitDelay` | `TimeInterval` | `0.016` | `[0, 0.05]` | 动画提交后延迟执行业务回调的时长（秒）；设为 `0` 则在当前 RunLoop 同步执行 |
| `reduceMotionBehavior` | `ControlReduceMotionBehavior` | `.system` | `.system` / `.forceReduced` / `.ignore` | 减弱动态效果策略 |
| `animatesExternalStateChanges` | `Bool` | `true`（非 `init` 参数，可读写） | — | SwiftUI `PlayPauseButton` 在外部变更 `isPlaying` 时是否默认播放形变交接动画 |
| `tuned(playPause:skipRelease:skipRelay:)` | 静态方法 | 各取 `.standard` 对应默认值 | 按比例缩放并受上表钳制 | 生成比例协调的弹簧组合，必要时自动填充 `skipPress` / `skipCancel` |

## 生命周期与性能机制

### Render Server 离主线程执行

- **播放/暂停单事务交接**：松手切态时，退场符号的缩放/淡出与入场符号的延时缩放/淡入（设置 `beginTime = currentTime + symbolHandoffDelay` 与 `fillMode = .backwards`）在同一次 `CATransaction` 内提交给 Core Animation Render Server。动画一旦提交，即使主线程因音频解码器初始化或 UI 刷新发生短时阻塞，交接动画仍以显示刷新率继续推进。
- **切歌 120 Hz 预采样路径动画**：`SkipButtonView` 内部维护 `[standby, gliding, exiting]` 三个 `CAShapeLayer`，按 `skipRelay` 解析弹簧在 120 Hz 采样网格上生成 `CAKeyframeAnimation(keyPath: "path")` 与 `opacity` 关键帧。在进度 `0` 与 `1` 处可见的两个箭头几何重合，连续快点时重启接力不会跳帧或错位。
- **独立按压容器**：切歌按钮的按压与松手回弹作用在父层 `containerLayer` 上，与三个子箭头的路径动画解耦；快速点按未完全压到底时，松手回弹会按剩余行程计算向内初速度脉冲，保证手感连贯。

### 快速连点与状态对账

- **乐观切换与保护窗口**：点击播放/暂停后，视图立刻乐观切换到目标图标并开启本地动画保护窗口；窗口内到达的外部 `isPlaying` 写入仅更新外部真值，不打断正在播放的弹簧。
- **40 ms 交接中断处理**：若用户在 `symbolHandoffDelay` 期间再次按下按钮（此时入场图层仍因 `.backwards` 保持不可见），视图会直接从可见状态平滑衔接按压动画，不会闪回到 `0.05` 极小尺寸。
- **自动对账回滚**：本地动画结算计时器到期后，若宿主未采纳此次切换（例如网络流加载失败或业务回调未更新 `isPlaying`），视图会以 `0.16` s 无回弹交叉淡化自动回滚到外部真值。
- **16 ms 动作延迟提交**：`actionCommitDelay` 默认为 `0.016` s，让 Core Animation 事务先冲刷到 Render Server 再执行 `onToggle` / `onTrigger`，减少音频会话启动对首帧动画的抢占。若业务要求同步触发（例如单元测试或严格时序控制），可将其设为 `0`。

### 中断与拆卸清理

- 视图移出窗口（macOS `viewWillMove(toWindow: nil)`、iOS `didMoveToWindow()` 且 `window == nil`）或 `isEnabled` 变为 `false` 时，立即取消当前按压状态及所有尚未触发的延时动作回调。
- macOS 窗口失去焦点（`NSWindow.didResignKeyNotification`）时自动取消未释放的按压，防止按钮卡在缩小态。
- SwiftUI 包装视图在 `dismantleNSView` / `dismantleUIView` 中自动调用内部 `prepareForDismantle()`，清空高亮层、闭包、计时器、挂起回调和图层动画。

## 平台差异

| 维度 | macOS 15+ | iOS / iPadOS 18+ |
| --- | --- | --- |
| 原生基类（`ControlPlatformView`） | `NSView`（`isFlipped = true`，`isOpaque = false`） | `UIView`（`isOpaque = false`，`isExclusiveTouch = true`） |
| `.regular` 默认指标 | `36 / 20 / 35 / 12` pt | `44 / 22 / 38 / 16` pt |
| 指针与触控交互 | `mouseDown` / `mouseDragged` / `mouseUp`；`acceptsFirstMouse` 返回 `true`（非活跃窗口可直接点按）；无悬停底纹；窗口失焦取消按压 | 单指 `touchesBegan` / `Moved` / `Ended` / `Cancelled`；接入 `UIPointerInteraction`，iPadOS 外接鼠标/触控板悬停时提供系统 `.highlight` 指针效果 |
| 混合模式（原生视图） | 16 种模式映射到 `CALayer.compositingFilter` 的公开 `CIFilter`；`.plusDarker` 回退 `.normal` | 不使用 `CALayer.compositingFilter`；需配合 `UIVisualEffectView` vibrancy 或改用 SwiftUI 视图 |
| 混合模式（SwiftUI 视图） | 全部 18 种模式通过 `.blendMode(_:)` 生效 | 全部 18 种模式通过 `.blendMode(_:)` 生效 |
| 触觉反馈（`.automatic`） | 解析为 `.none`；显式配置时调用 `NSHapticFeedbackManager` | 解析为 `.light`；调用 `UIImpactFeedbackGenerator` / `UISelectionFeedbackGenerator` 并在按下时预热 |
| 外观与缩放因子更新 | 重写 `viewDidChangeEffectiveAppearance()` 与 `viewDidChangeBackingProperties()` | 注册 `UITraitUserInterfaceStyle`、`UITraitAccessibilityContrast`、`UITraitDisplayScale` 变化回调 |
| 语义色解析 | `NSColor.labelColor` / `secondaryLabelColor` / `tertiaryLabelColor` | `UIColor.label` / `secondaryLabel` / `tertiaryLabel` |

## 常见错误与排查

### 外层 `.frame` 小于 `metrics.hitSize`

**现象**：在 SwiftUI 中对 `PlayPauseButton`、`SkipButton` 或 `TransportControls` 追加了更小的 `.frame(width:height:)` 后，按钮视觉中心偏移、被父容器裁切，或点击热区与图标不重合。

**原因**：SwiftUI 包装视图内部已根据 `configuration.metrics.hitSize` 固定自身尺寸，外部强行压缩尺寸不会缩放矢量路径。

**处理**：通过 `ControlMetrics`（如 `.compact` 或自定义 `ControlMetrics(hitSize:playSymbolSize:skipSymbolSize:)`）调整按钮尺寸，不要用外层 `.frame` 缩小控件。

### 混合模式在原生视图上不生效

**现象**：在原生 AppKit 中设置 `.plusDarker`，或在原生 UIKit 中设置任意非 `.normal` 混合模式后，图标仍按普通模式绘制。

**原因**：macOS 公开 Core Image 滤镜中不存在 `.plusDarker` 对应项，因此回退为 `.normal`；iOS 原生 `UIView` 刻意不设置 `CALayer.compositingFilter` 以避免私有滤镜依赖与离屏渲染问题。

**处理**：在 macOS 原生视图上改用 `.multiply`、`.darken` 或改用 SwiftUI 视图；在 iOS 原生视图上将控件放入 `UIVisualEffectView(effect: UIVibrancyEffect(...))` 的 `contentView`，或改用 SwiftUI 包装视图。

### VoiceOver 朗读英文默认标签

**现象**：中文界面开启旁白后，播控按钮仍朗读 `"Play"`、`"Pause"`、`"Previous Track"`、`"Next Track"`。

**原因**：`ControlAccessibilityLabels.default` 使用英文静态默认值，模块不内置本地化 `.strings` 资源包。

**处理**：在构造 `ControlConfiguration` 时显式传入本地化后的 `ControlAccessibilityLabels`。

### `onToggle` / `onPlayPause` 中重复翻转状态

**现象**：点击一次播放/暂停按钮后，图标先切换成功，约半秒后又淡回原状态，或播放器状态连跳两次。

**原因**：常见于两种情况：一是回调中同时修改了状态变量又手动调用了播放器的切换方法导致双重翻转；二是回调发送异步命令后播放器未更新传入视图的 `isPlaying`，触发了对账回滚。另外，原生视图 `playPauseButton.isPlaying` 返回的是外部真值，在点击后且尚未写回前仍是旧值。

**处理**：将 `onToggle` / `onPlayPause` 仅连接到单一的播放器切换入口，由播放器状态源单向写回 `isPlaying`（SwiftUI 绑定新值，原生视图调用 `setPlaying(_:animated: false)` 即可吸收至正在进行的本地动画中）。

### 更改 `tintColor` 后没有颜色过渡动画

**现象**：修改 `configuration.style.tintColor` 后颜色瞬间跳变，未按 `colorTransitionDuration` 渐变。

**原因**：SwiftUI 包装器仅在 `context.transaction.animation != nil && !context.transaction.disablesAnimations` 时启用 `fillColor` 动画；原生 AppKit / UIKit 视图赋值 `configuration` 时固定使用非动画更新。

**处理**：在 SwiftUI 中将驱动 `tintColor` 的状态变更包裹在 `withAnimation { ... }` 中，并确认 `colorTransitionDuration > 0`。

### SwiftUI 中外部变更 `isPlaying` 是否播放形变动画

**行为**：`ControlMotionConfiguration.animatesExternalStateChanges` 默认为 `true`。当键盘空格、媒体键或系统控制中心等外部事件修改 `@State var isPlaying` 时，`PlayPauseButton` 与 `TransportControls` 会默认播放形变交接动画；本地鼠标/触控点击后的状态写回会被保护窗口吸收，不会重复动画。

**关闭方式**：若希望外部变更立即无动画切换，将 `configuration.motion.animatesExternalStateChanges` 设为 `false`，或在单次更新时通过 SwiftUI `Transaction` 设置 `disablesAnimations = true`。若需要在外部切歌时播放回弹与三箭头接力动画，请配合 `.controlFeedback(.previous())` / `.controlFeedback(.next())` 使用；曲目自然播完自动切歌时不更新该事件即可。
