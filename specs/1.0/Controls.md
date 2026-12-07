# MelismaKit 1.0 Controls Specification (`MelismaControls`)

> 状态：Draft（待审阅，基于已定稿的 `MASTER.md` 编写）  
> 上层基准：`specs/1.0/MASTER.md`、`specs/1.0/Model.md`  
> 适用范围：独立原生播放控件模块 `MelismaControls` 1.0 的产品范围、公开 API 契约、纯 Core Animation 跨平台渲染架构、弹簧求解、交互状态机、跨平台安全混合模式方案、辅助功能、宿主迁移核查表与验收标准。

---

## 1. 模块定位与依赖边界

### 1.1 1.0 收敛范围

`MelismaControls` 1.0 聚焦交付经过真实播放器长期打磨的高品质**播控三件套**：

1. **播放 / 暂停形变按钮**：`PlayPauseButton`（SwiftUI） / `PlayPauseButtonView`（AppKit / UIKit）
2. **上一首 / 下一首三箭头接力按钮**：`SkipButton`（SwiftUI） / `SkipButtonView`（AppKit / UIKit）
3. **三键横向组合容器**：`TransportControls`（SwiftUI） / `TransportControlsView`（AppKit / UIKit）

视觉与业务边界约束：
- **默认纯符号无底衬**：控件仅绘制居中矢量符号，背景完全透明，不内置圆形底衬、悬浮胶囊、阴影或液态玻璃外框；外层材质与容器形态由宿主自由包裹。
- **纯状态驱动、零业务耦合**：控件仅接收外部状态（`isPlaying`、`isEnabled`、`canSkipPrevious`、`canSkipNext`）并派发交互事件回调，不持有播放器状态、不绑定队列模型、不依赖任何音频引擎或系统媒体框架。
- **1.1+ 增量边界**：弹性进度滑块、音量滑块、专辑封面容器、无缝文字跑马灯等控件不纳入 1.0 公开 API，待充分打磨后以纯增量方式加入后续次版本。

### 1.2 Target 与依赖约束

| 属性 | 约定 |
|---|---|
| Public Product | `.library(name: "MelismaControls", targets: ["MelismaControls"])` |
| 支持平台 | macOS 15+、iOS 18+ / iPadOS 18+ |
| 系统框架依赖 | `Foundation`、`CoreGraphics`、`QuartzCore`、`AppKit`（macOS）/ `UIKit`（iOS）、`SwiftUI`（`#if canImport(SwiftUI)`）、`CoreImage`（仅 macOS 原生 `CIFilter` 路径可选） |
| 包内依赖 | **无**（不依赖 `MelismaKit`、`MelismaModel`、`MelismaTTML`、`MelismaFormats`、`MelismaBackground`） |
| 第三方依赖 | **零依赖**（彻底剥离宿主 `MotionKit` 等外部动效库） |

> 硬边界：任何仅需要播控三件套的 Apple 平台 App，都可以单独引入 `MelismaControls`，不拉入歌词渲染、Metal 背景或格式解析代码。

---

## 2. 公开 API 精确定义

严格遵循 `MASTER.md` 2.5 节 1.0 全家桶统一命名规范（无冗余 `Melisma` 前缀；SwiftUI 视图不带 `View` 后缀；AppKit / UIKit 原生视图带 `*View` 后缀；配置结构体带 `*Configuration` 后缀）。

### 2.1 公开符号总览

| 分层 | 公开符号 |
|---|---|
| SwiftUI 视图 | `PlayPauseButton`、`SkipButton`、`TransportControls` |
| AppKit / UIKit 原生视图 | `PlayPauseButtonView`、`SkipButtonView`、`TransportControlsView` |
| 核心配置与样式 | `ControlConfiguration`、`ControlMetrics`、`ControlStyle`、`ControlMotionConfiguration`、`ControlSpringParameters` |
| 辅助值类型 | `SkipDirection`、`ControlColor`、`ControlBlendMode`、`ControlHapticFeedback`、`ControlReduceMotionBehavior`、`ControlAccessibilityLabels` |

### 2.2 方向与几何度量（`SkipDirection`、`ControlMetrics`）

```swift
public enum SkipDirection: String, CaseIterable, Hashable, Codable, Sendable {
    case previous
    case next
}

/// 播控按钮几何度量。点击热区与符号绘制舞台分离，确保小尺寸符号仍具备舒适热区。
public struct ControlMetrics: Equatable, Hashable, Sendable {
    /// 单个按钮的正方形交互热区边长（pt）。有效值 > 0。
    public var hitSize: CGFloat
    /// 播放 / 暂停符号的正方形绘制舞台边长（pt）。有效值 > 0。
    public var playSymbolSize: CGFloat
    /// 上一首 / 下一首三箭头接力舞台的正方形边长（pt）。
    /// 因单箭头仅占 134×134 viewBox 的约 60%，该值通常大于 `playSymbolSize`。有效值 > 0。
    public var skipSymbolSize: CGFloat
    /// `TransportControls` 中相邻按钮的水平间距（pt）。有效值 >= 0。
    public var spacing: CGFloat
    /// 按下后向外拖拽的取消容差（pt），默认 `8`。有效值 >= 0。
    public var hitSlop: CGFloat

    public init(
        hitSize: CGFloat,
        playSymbolSize: CGFloat,
        skipSymbolSize: CGFloat,
        spacing: CGFloat = 12,
        hitSlop: CGFloat = 8
    )

    /// 平台自适应默认尺寸：
    /// - macOS：36 pt 热区 / 20 pt 播放 / 35 pt 切歌 / 12 pt 间距
    /// - iOS / iPadOS：44 pt 热区（符合 Apple HIG 最小触控目标）/ 22 pt 播放 / 38 pt 切歌 / 16 pt 间距
    public static var regular: ControlMetrics { ... }

    /// 紧凑桌面工具栏 / 迷你栏尺寸：26 pt 热区 / 18 pt 播放 / 28 pt 切歌 / 12 pt 间距。
    public static let compact = ControlMetrics(
        hitSize: 26,
        playSymbolSize: 18,
        skipSymbolSize: 28,
        spacing: 12,
        hitSlop: 8
    )

    /// 大尺寸全屏 / 主控台尺寸：48 pt 热区 / 26 pt 播放 / 46 pt 切歌 / 20 pt 间距。
    public static let large = ControlMetrics(
        hitSize: 48,
        playSymbolSize: 26,
        skipSymbolSize: 46,
        spacing: 20,
        hitSlop: 8
    )

    /// 按比例缩放全部尺寸字段（`hitSlop` 保持不小于 `4 pt`）。
    public func scaled(by factor: CGFloat) -> ControlMetrics
}
```

边界处理：
- 构造器与属性赋值对非有限值（`NaN` / `±∞`）回退到 `.regular` 对应字段；`hitSize`、`playSymbolSize`、`skipSymbolSize` 钳制下界为 `1 pt`；`spacing` 与 `hitSlop` 钳制下界为 `0 pt`。
- `ControlMetrics` 仅表达几何数值，渲染器严禁基于预设名（如 `.compact`）编写特化分支。

### 2.3 跨平台动态颜色与混合模式（`ControlColor`、`ControlBlendMode`）

为同时满足「纯 AppKit / UIKit 零 SwiftUI 依赖」与「浅色 / 深色 / 高对比度外观切换自动重解析」，定义轻量跨平台颜色值类型 `ControlColor`：

```swift
public struct ControlColor: Equatable, Hashable, Sendable {
    // 语义动态色（随系统浅深色与高对比度自动更新）
    public static let primary: ControlColor     // NSColor.labelColor / UIColor.label
    public static let secondary: ControlColor   // NSColor.secondaryLabelColor / UIColor.secondaryLabel
    public static let tertiary: ControlColor    // NSColor.tertiaryLabelColor / UIColor.tertiaryLabel

    // 显式色彩空间值
    public static func srgb(
        red: Double, green: Double, blue: Double, alpha: Double = 1
    ) -> ControlColor
    public static func displayP3(
        red: Double, green: Double, blue: Double, alpha: Double = 1
    ) -> ControlColor
    public static func white(_ white: Double = 1, alpha: Double = 1) -> ControlColor

    // 显式浅/深色自适应对
    public static func dynamic(light: ControlColor, dark: ControlColor) -> ControlColor

    // 平台与 SwiftUI 桥接构造器
    #if os(macOS)
    public init(_ nsColor: NSColor)
    #elseif os(iOS)
    public init(_ uiColor: UIColor)
    #endif

    #if canImport(SwiftUI)
    public init(_ color: Color)
    #endif
}
```

```swift
/// 与 SwiftUI `BlendMode` 对齐的通用混合模式枚举。
/// 跨平台生效边界与安全实现规则见第 5 节。
public enum ControlBlendMode: String, CaseIterable, Hashable, Codable, Sendable {
    case normal
    case plusLighter
    case plusDarker
    case multiply
    case screen
    case overlay
    case darken
    case lighten
    case colorDodge
    case colorBurn
    case softLight
    case hardLight
    case difference
    case exclusion
    case hue
    case saturation
    case color
    case luminosity
}
```

### 2.4 样式、动效与顶层配置（`ControlStyle`、`ControlMotionConfiguration`、`ControlConfiguration`）

```swift
public enum ControlHapticFeedback: String, CaseIterable, Hashable, Codable, Sendable {
    /// 平台默认：iOS 触发轻触感（`.light`），macOS 默认关闭（`.none`）。
    case automatic
    case none
    case light
    case medium
    case selection
}

public enum ControlReduceMotionBehavior: String, CaseIterable, Hashable, Codable, Sendable {
    /// 跟随系统无障碍设置（macOS `accessibilityDisplayShouldReduceMotion` / iOS `isReduceMotionEnabled` / SwiftUI `accessibilityReduceMotion`）。
    case system
    /// 强制启用减弱动态效果（无弹簧跳入与三箭头接力，改用短阻尼淡入淡出）。
    case forceReduced
    /// 忽略系统减弱动态效果（仅用于特定演示/对比场景，默认不推荐）。
    case ignore
}

/// 面向感知语义的弹簧参数，对齐 `MASTER.md` 3.3 节。
public struct ControlSpringParameters: Equatable, Hashable, Codable, Sendable {
    /// 感知时长（秒），钳制范围 `[0.05, 2.0]`。
    public var duration: Double
    /// 感知弹性系数，钳制范围 `[-0.5, 0.6]`（防止极端果冻感破坏打断重定向）。
    public var bounce: Double

    public init(duration: Double, bounce: Double = 0)
}

public struct ControlMotionConfiguration: Equatable, Hashable, Sendable {
    /// 按下压缩弹簧（Play/Pause 与 Skip 共用）。
    public var press: ControlSpringParameters
    /// 滑出取消回弹弹簧。
    public var cancel: ControlSpringParameters
    /// Play/Pause 旧图标退出弹簧。
    public var symbolExit: ControlSpringParameters
    /// Play/Pause 新图标弹入弹簧。
    public var symbolEnter: ControlSpringParameters
    /// Skip 按钮松手整体缩放回弹弹簧。
    public var skipRelease: ControlSpringParameters
    /// Skip 三箭头接力主曲线弹簧（按 120 Hz 采样提交至 Render Server）。
    public var skipRelay: ControlSpringParameters

    /// Play/Pause 按下目标缩放比，有效范围 `[0.2, 1.0]`。
    public var playPausePressScale: CGFloat
    /// Skip 按下目标缩放比，有效范围 `[0.2, 1.0]`。
    public var skipPressScale: CGFloat
    /// 按下目标不透明度，有效范围 `[0.2, 1.0]`。
    public var pressOpacity: CGFloat
    /// Play/Pause 旧图标退出到新图标进场的交接延迟（秒），有效范围 `[0, 0.15]`，默认 `0.04`。
    public var symbolHandoffDelay: TimeInterval
    /// 松手提交 Core Animation 事务后延迟触发业务回调的窗口（秒），有效范围 `[0, 0.05]`，默认 `0.016`。
    /// 设为 `0` 时在松手当前 RunLoop 同步派发回调。
    public var actionCommitDelay: TimeInterval
    /// 减弱动态效果解析策略，默认 `.system`。
    public var reduceMotionBehavior: ControlReduceMotionBehavior

    /// 1.0 标准默认配置（候选参数与人工审美冻结流程见第 6.3 节）。
    public static let standard: ControlMotionConfiguration
}

public struct ControlAccessibilityLabels: Equatable, Hashable, Sendable {
    public var play: String
    public var pause: String
    public var previous: String
    public var next: String

    public init(
        play: String = "Play",
        pause: String = "Pause",
        previous: String = "Previous Track",
        next: String = "Next Track"
    )

    public static let `default` = ControlAccessibilityLabels()
}

public struct ControlStyle: Equatable, Hashable, Sendable {
    /// 启用态符号颜色，默认 `.primary`。
    public var tintColor: ControlColor
    /// 禁用态符号颜色，默认 `.tertiary`。
    public var disabledColor: ControlColor
    /// 颜色变化过渡时长（秒），默认 `0.35`（设为 `0` 则瞬切）。
    public var colorTransitionDuration: TimeInterval
    /// 混合模式，默认 `.normal`；禁用态自动回退 `.normal`。
    public var blendMode: ControlBlendMode
    /// 触感反馈策略，默认 `.automatic`。
    public var hapticFeedback: ControlHapticFeedback

    public init(
        tintColor: ControlColor = .primary,
        disabledColor: ControlColor = .tertiary,
        colorTransitionDuration: TimeInterval = 0.35,
        blendMode: ControlBlendMode = .normal,
        hapticFeedback: ControlHapticFeedback = .automatic
    )

    public static let standard = ControlStyle()
}

/// `MelismaControls` 顶层完整配置。
public struct ControlConfiguration: Equatable, Hashable, Sendable {
    public var metrics: ControlMetrics
    public var style: ControlStyle
    public var motion: ControlMotionConfiguration
    public var accessibilityLabels: ControlAccessibilityLabels

    public init(
        metrics: ControlMetrics = .regular,
        style: ControlStyle = .standard,
        motion: ControlMotionConfiguration = .standard,
        accessibilityLabels: ControlAccessibilityLabels = .default
    )

    public static var standard: ControlConfiguration { ControlConfiguration() }
    public static var compact: ControlConfiguration { ControlConfiguration(metrics: .compact) }
}
```

### 2.5 AppKit / UIKit 原生视图接口

三个原生视图均标记 `@MainActor`，在 macOS 继承 `NSView`、在 iOS 继承 `UIView`，通过平台别名保持完全一致的公开成员：

```swift
#if os(macOS)
public typealias ControlPlatformView = NSView
#elseif os(iOS)
public typealias ControlPlatformView = UIView
#endif
```

#### `PlayPauseButtonView`

```swift
@MainActor
public final class PlayPauseButtonView: ControlPlatformView {
    /// 当前播放状态（外部真相源）。`true` 显示暂停双竖条，`false` 显示播放三角。
    /// 直接赋值等价于 `setPlaying(newValue, animated: false)`（但在本地动效保护期内遵循第 4.2 节仲裁规则）。
    public var isPlaying: Bool { get set }

    /// 显式控制是否以动效同步外部状态变化（例如宿主希望远端/快捷键切换也播放交接动效）。
    public func setPlaying(_ isPlaying: Bool, animated: Bool)

    public var isEnabled: Bool { get set }
    public var configuration: ControlConfiguration { get set }
    public var onToggle: (() -> Void)?

    public init(
        isPlaying: Bool = false,
        isEnabled: Bool = true,
        configuration: ControlConfiguration = .standard,
        onToggle: (() -> Void)? = nil
    )

    /// 返回 `CGSize(width: configuration.metrics.hitSize, height: configuration.metrics.hitSize)`。
    public override var intrinsicContentSize: CGSize { get }
}
```

#### `SkipButtonView`

```swift
@MainActor
public final class SkipButtonView: ControlPlatformView {
    public var direction: SkipDirection { get set }
    public var isEnabled: Bool { get set }
    public var configuration: ControlConfiguration { get set }
    public var onTrigger: (() -> Void)?

    public init(
        direction: SkipDirection,
        isEnabled: Bool = true,
        configuration: ControlConfiguration = .standard,
        onTrigger: (() -> Void)? = nil
    )

    /// 供宿主在外部触发切歌（如快捷键）时按需主动播放一次接力动画；不触发 `onTrigger` 回调。
    public func triggerRelayAnimation()

    public override var intrinsicContentSize: CGSize { get }
}
```

#### `TransportControlsView`

```swift
@MainActor
public final class TransportControlsView: ControlPlatformView {
    public var isPlaying: Bool { get set }
    public func setPlaying(_ isPlaying: Bool, animated: Bool)

    /// 总启用开关。
    public var isEnabled: Bool { get set }
    /// 上一首按钮独立可用状态（最终生效为 `isEnabled && canSkipPrevious`）。
    public var canSkipPrevious: Bool { get set }
    /// 下一首按钮独立可用状态（最终生效为 `isEnabled && canSkipNext`）。
    public var canSkipNext: Bool { get set }

    public var configuration: ControlConfiguration { get set }

    public var onPrevious: (() -> Void)?
    public var onPlayPause: (() -> Void)?
    public var onNext: (() -> Void)?

    public init(
        isPlaying: Bool = false,
        isEnabled: Bool = true,
        canSkipPrevious: Bool = true,
        canSkipNext: Bool = true,
        configuration: ControlConfiguration = .standard,
        onPrevious: (() -> Void)? = nil,
        onPlayPause: (() -> Void)? = nil,
        onNext: (() -> Void)? = nil
    )

    /// 宽度 = `hitSize * 3 + spacing * 2`，高度 = `hitSize`。
    public override var intrinsicContentSize: CGSize { get }
}
```

### 2.6 SwiftUI 声明式视图接口（`#if canImport(SwiftUI)`）

SwiftUI 视图层**严禁持有任何动画 `@State`、计时器或 `Task.sleep` 驱动视觉状态**，仅作为原生视图的极薄桥接，自动读取环境中的 `\.isEnabled` 与 `\.accessibilityReduceMotion`：

```swift
#if canImport(SwiftUI)
@MainActor
public struct PlayPauseButton: View {
    public init(
        isPlaying: Bool,
        isEnabled: Bool = true,
        configuration: ControlConfiguration = .standard,
        action: @escaping () -> Void
    )
}

@MainActor
public struct SkipButton: View {
    public init(
        direction: SkipDirection,
        isEnabled: Bool = true,
        configuration: ControlConfiguration = .standard,
        action: @escaping () -> Void
    )
}

@MainActor
public struct TransportControls: View {
    public init(
        isPlaying: Bool,
        isEnabled: Bool = true,
        canSkipPrevious: Bool = true,
        canSkipNext: Bool = true,
        configuration: ControlConfiguration = .standard,
        onPrevious: @escaping () -> Void,
        onPlayPause: @escaping () -> Void,
        onNext: @escaping () -> Void
    )
}
#endif
```

SwiftUI 桥接更新最小化原则（对齐 `MASTER.md` 3.3 & 8.2）：
- `updateNSView` / `updateUIView` 仅在字段实际变更时同步到原生视图（`configuration != old`、`isPlaying != old`、`isEnabled != old`），同时把最新闭包更新到 `Coordinator` / 视图属性，绝不重建 `CALayer` 或打断进行中的 Core Animation。
- 实际启用状态为 `explicitIsEnabled && environmentIsEnabled`，天然兼容 SwiftUI 标准 `.disabled(...)` 修饰器。
- 颜色变更是否启用过渡动画由 `context.transaction.animation != nil && !context.transaction.disablesAnimations` 决定。

---

## 3. 共享核心与纯 Core Animation 渲染架构

### 3.1 源码组织

```text
Sources/MelismaControls/
├── Configuration/
│   ├── ControlMetrics.swift             // 几何度量与合法化钳制
│   ├── ControlColor.swift               // 跨平台动态颜色与 CGColor 解析
│   ├── ControlStyle.swift               // 样式、混合模式与触感枚举
│   ├── ControlMotionConfiguration.swift // 弹簧参数与动效配置
│   └── ControlConfiguration.swift       // 顶层配置与辅助功能文案
├── Core/
│   ├── ControlSymbols.swift             // 纯 CoreGraphics CGPath（Play / Pause / SkipArrow）
│   ├── ControlSpring.swift              // 解析二阶阻尼弹簧求解器 + CASpringAnimation 构建
│   ├── ControlPressStateMachine.swift   // 纯值/确定性按压与 8pt slop 取消状态机（可独立单测）
│   └── ControlPlayPauseSyncState.swift  // Play/Pause 本地交接与外部真相源仲裁状态机（可独立单测）
├── Views/
│   ├── ControlButtonBaseView.swift      // 跨平台 NSView/UIView 按压手势、DPI、外观、触感与无障碍基类
│   ├── PlayPauseButtonView.swift        // 双 CAShapeLayer + beginTime 40ms 交接实现
│   ├── SkipButtonView.swift             // 三 CAShapeLayer 120 Hz 关键帧接力实现
│   └── TransportControlsView.swift      // 三键原生容器视图
└── SwiftUI/
    └── ControlsSwiftUI.swift            // #if canImport(SwiftUI) 零动画 @State 薄桥接
```

设计要点：将 `ControlSpring`、`ControlSymbols`、`ControlPressStateMachine` 与 `ControlPlayPauseSyncState` 抽离为不依赖窗口/屏幕的纯逻辑单元，使其可在 `swift test` 中 100% 确定性覆盖。

### 3.2 统一坐标系与共享 `CGPath` 矢量符号

1. **坐标系彻底对齐**：
   - iOS `UIView` 原生为左上角原点（y 轴向下）。
   - macOS `ControlButtonBaseView` 与 `TransportControlsView` 统一覆写 `override var isFlipped: Bool { true }`，并使内部 `CALayer` 几何与 `CGPath` 坐标完全采用左上角原点。
   - 结果：macOS 与 iOS **100% 共用同一套 `CGPath` 构造代码与变换矩阵**，无任何 `#if os(macOS)` 坐标翻转补丁。
2. **三套精密矢量轮廓（直接基于 CoreGraphics `CGMutablePath`）**：
   - **Play 三角**（viewBox `38 × 38`）：带圆润左侧边与圆角的实心播放三角，等比居中映射至 `playSymbolSize` 正方形舞台。
   - **Pause 双竖条**（viewBox `38 × 38`）：两条圆角竖胶囊，与 Play 三角共用同一 `38 × 38` 视觉锚定基准。
   - **Skip 箭头**（viewBox `134 × 134`）：单份正向箭头轮廓，通过 `mirrored: Bool` 水平镜像复用于 `previous` 与 `next`。
     - **包围盒视觉居中校正**：原始箭头在 134 坐标系中横向位于 `29.0 ... 68.5677`（中心 `48.785`，镜像中心 `85.215`）。映射时以箭头自身包围盒中心（而非 viewBox 中心 `67`）对齐舞台中心，消除上一首/下一首双箭头左右视觉偏心。
     - **关键几何常量**：
       - 轨道间距：`lane = stageSize * (40.0 / 134.0)`
       - 三个箭头的缩放锚点（占舞台宽度的比例）：
         - `next`：Standby 平底边 `0.35236`、Gliding 中心 `0.5`、Exiting 尖端 `0.64764`
         - `previous`：Standby 平底边 `0.64764`、Gliding 中心 `0.5`、Exiting 尖端 `0.35236`
3. **高分屏锐度保障**：
   - 每个自建 `CALayer` / `CAShapeLayer` 必须显式同步屏幕缩放倍率 `contentsScale`：
     - macOS：在 `viewDidMoveToWindow()` 与 `viewDidChangeBackingProperties()` 读取 `window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2`；
     - iOS：在 `didMoveToWindow()` 与 `registerForTraitChanges([UITraitDisplayScale.self])` 读取 `traitCollection.displayScale`（兜底 `2`）。

### 3.3 零依赖解析弹簧求解器（`ControlSpring`）

剥离 `MotionKit` 与 `SwiftUI.Spring`，用纯数学解析解实现与 Apple `CASpringAnimation(perceptualDuration:bounce:)` 一致的弹簧参数转换与采样：

1. **感知参数 → 物理参数（`mass = 1`）**：
   - 设周期特征参数 $\omega_0 = \frac{2\pi}{\text{duration}}$，刚度 $k = \omega_0^2$。
   - 阻尼比 $\zeta$ 按 Apple 感知弹性定义映射：
     - 当 `bounce >= 0`（欠阻尼 / 临界阻尼）：$\zeta = 1 - \text{bounce}$；
     - 当 `bounce < 0`（过阻尼）：$\zeta = \frac{1}{1 + \text{bounce}}$（`bounce` 已钳制在 `[-0.5, 0.6]`，保证分母安全）。
   - 阻尼系数 $c = 2 \zeta \omega_0$。
2. **闭式解析归一化位移 $f(t)$（起点 `0` → 目标 `1`，支持初始速度 $v_0$）**：
   - **欠阻尼** ($\zeta < 1$)：$\omega_d = \omega_0 \sqrt{1 - \zeta^2}$，$f(t) = 1 - e^{-\zeta \omega_0 t}\left(\cos(\omega_d t) + \frac{\zeta \omega_0 - v_0}{\omega_d}\sin(\omega_d t)\right)$
   - **临界阻尼** ($\zeta = 1$)：$f(t) = 1 - e^{-\omega_0 t}\left(1 + (\omega_0 - v_0) t\right)$
   - **过阻尼** ($\zeta > 1$)：使用双特征根 $r_{1,2} = -\omega_0(\zeta \mp \sqrt{\zeta^2 - 1})$ 精确闭式解。
3. **两种提交路径**：
   - **单属性弹性动画**（`transform.scale`、`opacity`）：直接构建系统 `CASpringAnimation(perceptualDuration:bounce:)`，填入 `fromValue`（来自 `layer.presentation()`）、`toValue`、`initialVelocity`（经速度钳制），`duration = settlingDuration`，`isRemovedOnCompletion = true`。
   - **三箭头路径接力动画**（`CAShapeLayer.path` + `opacity`）：使用解析求解器以 **120 Hz** 离线采样 `steps = max(2, Int((duration * 120).rounded(.up)))` 帧（末帧强制收敛为 `pose(1)`），生成线性插值 `CAKeyframeAnimation` 一次提交给 Render Server。
4. **速度与时长安全上限**：
   - 归一化初始速度钳制在 `[-6.0, 6.0]`（防止高频连点叠加动量引起过度果冻弹跳）。
   - `settlingDuration` 钳制在 `[0.05, 2.0]` 秒，确保单次采样帧数恒定有界（最多 240 帧），内存与 CPU 峰值极低且可控。

### 3.4 `PlayPauseButtonView` 纯 Core Animation 架构

彻底淘汰旧实现中 SwiftUI `withAnimation` + `Task.sleep(40ms)` 的交接机制，完全下沉到 `CALayer` 树：

```text
PlayPauseButtonView.layer (transparent, isOpaque = false)
└── stageLayer: CALayer (bounds = playSymbolSize × playSymbolSize, centered in hitSize)
    ├── playLayer: CAShapeLayer  (anchorPoint = (0.5, 0.5), path = playCGPath)
    └── pauseLayer: CAShapeLayer (anchorPoint = (0.5, 0.5), path = pauseCGPath)
```

各阶段 Core Animation 事务（全部包裹在 `CATransaction.setDisableActions(true)` 中先更新 Model Layer，再挂载显式动画）：

| 阶段 | Active（当前可见）Layer | Inactive（待进入）Layer |
|---|---|---|
| **静止态** | `scale = 1`, `opacity = 1` | `scale = 0.001`, `opacity = 0` |
| **按下（Press）** | `CASpringAnimation(press)`: 从 `presentation()` → `scale = playPausePressScale`, `opacity = pressOpacity` | 立即移除残留动画并保持隐藏（`scale = 0.001`, `opacity = 0`） |
| **滑出取消（Cancel）** | `CASpringAnimation(cancel)`: 从 `presentation()` → `scale = 1`, `opacity = 1` | 保持隐藏 |
| **松手切换（Release，完整动效）** | **旧图标**：立即启动 `CASpringAnimation(symbolExit)`，从 `presentation()` → `scale = 0.001`, `opacity = 0` | **新图标**：同一事务内启动 `CASpringAnimation(symbolEnter)`，`fromValue: scale = 0.05, opacity = 0` → `toValue: scale = 1, opacity = 1`，设置 **`beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + symbolHandoffDelay`**（默认 `+0.04s`）及 **`fillMode = .backwards`** |
| **松手切换（Release，Reduce Motion）** | 短阻尼淡出：`opacity: presentation -> 0`（`duration ≈ 0.16s, bounce = 0`），`scale` 归位 `1` | 无延迟直接淡入：`opacity: 0 -> 1`（`duration ≈ 0.16s, bounce = 0`），`scale = 1` |

> 关键收益：旧图标退场与新图标 40ms 延迟进场在**同一个 `CATransaction`** 里一次性交给 Render Server。即便 16ms 后宿主切歌或音频初始化将主线程阻塞 100ms，整个 Play↔Pause 交接依然以满帧顺滑完成。

### 3.5 `SkipButtonView` 三箭头 120 Hz 接力架构

```text
SkipButtonView.layer (transparent, isOpaque = false)
└── containerLayer: CALayer (bounds = skipSymbolSize × skipSymbolSize, centered in hitSize)
    ├── arrows[0]: CAShapeLayer (Standby — 从平底边缩放长出)
    ├── arrows[1]: CAShapeLayer (Gliding — 从 homeLane 平移至 awayLane)
    └── arrows[2]: CAShapeLayer (Exiting — 前 35% 进度向尖端缩隐)
```

- **按压/取消/松手整体缩放**：作用于 `containerLayer` 的 `transform.scale` 与 `opacity`，与子层三箭头接力完全正交，互不覆盖。
- **接力位姿函数 `pose(p)`**（`p = 0` 为起点，`p = 1` 为静止终态；允许欠阻尼过冲 `p > 1`）：
  - `home = isNext ? -lane / 2 : lane / 2`，`away = -home`
  - `exit = clamp(p / 0.35, 0, 1)`
  - Standby：`x = back * size + home`，`scale = max(0.001, p)`，`opacity = clamp(p * 3, 0, 1)`
  - Gliding：`x = size / 2 + home + p * (away - home)`，`scale = 1`，`opacity = 1`
  - Exiting：`x = tip * size + away`，`scale = max(0.001, 1 - exit)`，`opacity = 1 - exit`
- **几何连续性不变量**：`pose(0)` 可见两箭头位置与尺寸和 `pose(1)` 完全重合（仅角色轮转），确保连续点击时每次接力都从上一轮静止态无缝起跑。
- **矢量路径关键帧**：每帧通过对 `basePath` 施加围绕各自锚点的 `CGAffineTransform` 生成 `CGPath` 提交给 `CAKeyframeAnimation(keyPath: "path")`，保证任意缩放与 Retina 倍率下均为矢量锐利边缘，无位图拉伸模糊。

### 3.6 16ms 动作提交延迟（`actionCommitDelay`）

- 松手确认触发后，控件**先完成本轮 `CATransaction` 提交**，随后按 `motion.actionCommitDelay`（默认 `0.016s`，约一帧）调度业务回调（`onToggle` / `onTrigger`）。
- 若 `actionCommitDelay <= 0`，则在事务提交后立即同步调用回调。
- 调度句柄（`DispatchWorkItem` / 可取消 token）由按钮自身持有：
  - 若在 16ms 窗口内发生连续下一次松手触发，前一次尚未执行的回调不会丢失（对于 `SkipButton`，连续快点 3 次应触发 3 次下一首；对于 `PlayPauseButton`，每次有效松手均对应一次 `onToggle`）；
  - 若视图被销毁（`deinit`），弱引用 `weak self` 阻止野指针调用；若按钮在等待期间离窗或被显式禁用，取消未触发的待执行回调，防止“已禁用却延迟触发”。

---

## 4. 交互状态机规范

### 4.1 共享指针 / 触控按压与 8pt Slop 取消状态机

所有按钮共用同一确定性状态机 `ControlPressStateMachine`：

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> pressing: pointerDown(point in bounds, isEnabled == true)
    pressing --> pressing: pointerMoved(point in bounds.insetBy(-hitSlop))
    pressing --> cancelledOutOfBounds: pointerMoved(point outside slopBounds)
    cancelledOutOfBounds --> cancelledOutOfBounds: pointerMoved(any point, session stays dead)
    pressing --> idle: pointerUp -> commitAction()
    cancelledOutOfBounds --> idle: pointerUp -> no-op
    pressing --> idle: systemCancel / disabled / detached -> cancelPress()
    cancelledOutOfBounds --> idle: systemCancel / disabled / detached
```

核心不变量：
1. **按下入口判定**：仅当 `isEnabled == true` 且落点位于 `bounds` 内才进入 `pressing`。
2. **8pt Slop 容差与单向取消**：进入 `pressing` 后，指针/手指只要未移出 `bounds.insetBy(dx: -hitSlop, dy: -hitSlop)`（默认四边各外扩 `8 pt`），保持按压态；一旦越界，**立即**触发 `cancelPress()` 弹回动画并进入 `cancelledOutOfBounds`。在同一次按下会话结束前，即使再拖回按钮内部也不得恢复 `pressing`，松手绝不触发业务回调。
3. **平台事件映射**：
   - **macOS (`NSView`)**：覆写 `mouseDown(with:)`、`mouseDragged(with:)`、`mouseUp(with:)`；同时监听窗口失活/离窗，确保未收到 `mouseUp` 时自动取消按压态。不拦截右键（`rightMouseDown` 交由上层上下文菜单处理）。
   - **iOS (`UIView`)**：`isExclusiveTouch = true`，在 `touchesBegan` 锁定单个 `activeTouch`（忽略并发多指干扰），在 `touchesMoved` / `touchesEnded` / `touchesCancelled` 仅响应同一 `activeTouch`。
   - **冲突与系统手势**：在 `UIScrollView` 或可拖拽面板内，`touchesCancelled` 到来时立即执行 `cancelPress()`，无粘滞残留。

### 4.2 `PlayPauseButton` 连点打断、快速反转与外部状态仲裁

这是纯 Core Animation 改造中最容易出视觉瑕疵的边界场景，必须以显式状态机 `ControlPlayPauseSyncState` 严格约束：

```text
状态字段：
- displayedIsPlaying: Bool          // 当前界面呈现（或正在切入）的逻辑状态
- externalIsPlaying: Bool           // 最近一次由宿主写入的真相源状态
- activeGeneration: UInt64          // 每次本地交互递增，用于作废过期定时器
- isLocallyAnimating: Bool          // 是否处于本地交接保护窗口内
- isPressing: Bool                  // 当前是否被手指/鼠标按住
```

关键边界场景处理契约：

| 场景 | 必须遵守的行为 |
|---|---|
| **场景 A：正常点击松手** | `displayedIsPlaying.toggle()`；`activeGeneration += 1`；`isLocallyAnimating = true`；同一 `CATransaction` 驱动旧层退场 + 新层 `beginTime + 40ms` 弹入；计划在 `handoffDelay + enter.settlingDuration` 后结束保护窗口并校验与 `externalIsPlaying` 一致性。 |
| **场景 B：40ms 交接空窗期内再次按下** | **最易闪烁场景**。此时新层挂着 `beginTime = future` + `fillMode = .backwards`（视觉为 `scale = 0.05, opacity = 0`），旧层正快速缩隐。再次按下时：先递增 `activeGeneration` 取消旧收尾任务；查询两个 layer 的 `presentation()` 有效透明度，直接移除两层全部动画，强制隐藏旧层（`scale = 0.001, opacity = 0`），将当前逻辑目标层（`displayedIsPlaying` 对应层）从**当前可见的 `presentation()` 值（若尚在延迟未现身则从 `max(currentScale, 0.35)` / `opacity = pressOpacity` 平滑过渡）**直接用 `press` 弹簧过渡至按压态。严禁遗留 `fillMode = .backwards` 动画导致图标“凭空跳回 0.05”。 |
| **场景 C：极速连点反转（如 120ms 内点两次）** | 第二次松手再次翻转 `displayedIsPlaying`。此时第一次的“新层”刚弹到半程（例如 `scale = 0.72`），本次直接成为“旧层”，从其真实 `presentation()`（`0.72`）平滑退场，不会突跳回 `1.0` 再缩；新目标层从 `0.05` 经 40ms 交接弹入。速度钳制保证连点 5 次不出现失控振幅。 |
| **场景 D：宿主正常回写 `isPlaying`** | 点击后约 16ms 回调 `onToggle()`，宿主异步更新 `isPlaying` 为新值：因为 `externalIsPlaying == displayedIsPlaying`，保护窗口内完全不打断进行中的弹入动画。 |
| **场景 E：宿主拒绝切换（如无曲目/播放失败）** | `isPlaying` 在回调后未变化，或被宿主立刻设回原值。在本地动效保护窗口结束时，检测到 `displayedIsPlaying != externalIsPlaying`，自动以一次干净的无延迟回正（或短淡变）同步回宿主真相源 `externalIsPlaying`，绝不出现图标与真实播放状态永久相反。 |
| **场景 F：静置态外部状态变更（媒体键 / Control Center）** | `!isPressing && !isLocallyAnimating` 时，若 `externalIsPlaying != displayedIsPlaying`：`isPlaying = newValue` 立即无动画切换两层模型状态（先移除可能残余的动画键），`setPlaying(newValue, animated: true)` 则执行标准交接动效。 |
| **场景 G：按住期间外部状态变更** | 仅更新 `externalIsPlaying`，不中断用户当前按压反馈；若随后取消按压，在弹回时同步到最新 `externalIsPlaying`。 |

### 4.3 `SkipButton` 高频连点接力与中断接续

- **接力动画进行中再次按下**：`containerLayer` 的按压缩放动画从 `containerLayer.presentation()` 采样当前缩放与不透明度，直接平滑压缩，**不清除**子层正在播放的 3 箭头接力关键帧。
- **高频连点松手（如每秒连点 4～6 次快速切歌）**：
  - `containerLayer` 从 `presentation()` 接续弹回 `scale = 1, opacity = 1`（初始速度钳制，无过冲失控）；
  - 三个 `CAShapeLayer` 在同一 `CATransaction` 中原子替换 `"relay.path"` 与 `"relay.opacity"` 关键帧，模型层设为 `pose(1)`，新关键帧从 `pose(0)` 起跑（几何上与 `pose(1)` 恒等）。
  - 结果：任何频率的连点都不会导致箭头消失、错位、停在半路或方向反转。
- **尺寸变化（窗口缩放 / 分屏）**：`layout()` / `layoutSubviews()` 中仅当 `bounds.size` 实际变化时重算 `basePath` 与 `stageLayer` 几何；若此时有进行中的接力动画，移除旧尺寸路径关键帧并归位到新尺寸的 `pose(1)`，防止旧尺寸坐标路径在新尺寸画布上错位。

---

## 5. 跨平台安全的混合模式方案

> **硬安全红线**：严禁在 iOS 平台使用 `CALayer.compositingFilter`、私有 `CAFilter` 类或任何未公开滤镜字符串（如 `"plusL"`、`"plusD"`、`"destOut"`）。同时避免在公开 API 上制造“接受参数却静默失效”的陷阱。

### 5.1 分层平台能力矩阵

| 使用路径 | 平台 | 混合模式实现机制 | 公开 API 合规性 | 行为契约 |
|---|---|---|---|---|
| **SwiftUI 视图**<br>(`PlayPauseButton` / `SkipButton` / `TransportControls`) | macOS 15+ & iOS 18+ | 在 SwiftUI 桥接外层应用系统公开修饰器 `.blendMode(isEnabled ? style.blendMode.swiftUIBlendMode : .normal)`；底层原生视图保持 `isOpaque = false`、透明背景。 | **100% 公开 API** | 全部 18 种 `ControlBlendMode` 语义一致；禁用态自动回退 `.normal`。 |
| **原生 AppKit 视图**<br>(`*View`) | macOS 15+ | 仅将拥有 Apple 公开 `CIFilter` 对应项的模式映射至 `CALayer.compositingFilter`（详见 5.2）。 | **100% 公开 API**（零未公开字符串） | 支持 16 种公开 `CIFilter` 模式；`.plusDarker` 无公开 `CIFilter` 对应项，回退 `.normal` 并通过文档引导改用 `NSVisualEffectView` vibrancy 或 SwiftUI 包装层。 |
| **原生 UIKit 视图**<br>(`*View`) | iOS 18+ | **不写 `CALayer.compositingFilter`**。透明底 + 动态色原生适配 `UIVisualEffectView(effect: UIVibrancyEffect(...))`。 | **100% 公开 API** | 文档明确说明：原生 UIKit 视图上 `style.blendMode` 不执行离屏 `compositingFilter`，推荐放入 `UIVibrancyEffect` 容器或使用 SwiftUI 视图层的 `.blendMode`。 |

### 5.2 macOS 原生 `CALayer.compositingFilter` 公开 `CIFilter` 映射表

在 macOS 纯 AppKit 路径下，`ControlBlendMode` 仅允许使用以下 Apple 官方文档化 `CIFilter` 名称，**不得出现 `"plusL"` / `"plusD"` / `"destOut"` 等私有字符串**：

| `ControlBlendMode` | macOS 原生公开 `CIFilter` 名称 | 说明 |
|---|---|---|
| `.normal` | `nil` | 默认源覆盖，零离屏开销 |
| `.plusLighter` | `"CIAdditionCompositing"` | 公开线性相加混合 |
| `.plusDarker` | `nil`（文档标注回退 `.normal`） | 无公开 `CIFilter` 对应项；需精确效果时走 SwiftUI `.blendMode(.plusDarker)` 或 `NSVisualEffectView` |
| `.multiply` / `.screen` / `.overlay` / `.darken` / `.lighten` / `.colorDodge` / `.colorBurn` / `.softLight` / `.hardLight` / `.difference` / `.exclusion` / `.hue` / `.saturation` / `.color` / `.luminosity` | 对应标准 `"CI*BlendMode"` 滤镜 | 全部为 CoreImage 公开标准滤镜 |

### 5.3 SwiftUI + `NSViewRepresentable` / `UIViewRepresentable` 合成实测验证项

在 Apple 平台上，SwiftUI `.blendMode(.plusLighter)` 作用在 `NSViewRepresentable` / `UIViewRepresentable` 上并与下层 `MTKView`（如 `FluidBackdrop`）叠加时，macOS `NSHostingView` 与 iOS `_UIHostingView` 的跨层合成行为存在版本细节差异。本 Spec 明确将其列为 **实现期首轮 Playground 实机验证项**：
- 在 macOS 15+ 与 iOS 18+ 实机上，将 `TransportControls` 置于 `FluidBackdrop` 之上测试 `.plusLighter`、`.plusDarker`、`.screen`、`.overlay`；
- 若 macOS 侧实测确认 SwiftUI `.blendMode` 无法穿透 `NSViewRepresentable` 与下层 `MTKView` 混合，则 macOS 桥接层对已支持子集优先下传给原生视图的公开 `CIFilter`（并保持 iOS 侧严格只走 SwiftUI 公开 `.blendMode`），绝不引入私有滤镜字符串。

---

## 6. 辅助功能、平台习惯与默认参数策略

### 6.1 辅助功能（VoiceOver、键盘与减弱动态效果）

1. **VoiceOver / 朗读与激活**：
   - `PlayPauseButtonView` 与 `SkipButtonView` 均配置为独立无障碍按钮元素（AppKit：`setAccessibilityElement(true)` + `.button` role + `accessibilityPerformPress()`；UIKit：`isAccessibilityElement = true` + `.button` trait + `accessibilityActivate()`）。
   - `TransportControlsView` 作为无障碍容器（自身非叶子元素），按阅读顺序暴露三个子按钮，支持 VoiceOver 逐个聚焦。
   - 标签读取 `configuration.accessibilityLabels`（`play` / `pause` 随 `isPlaying` 实时更新），启用状态同步反映到 `isAccessibilityEnabled`（macOS）与 `.notEnabled` trait（iOS）。
   - 无障碍激活（VoiceOver 双击 / macOS 键盘 Space 激活）直接触发释放切换/接力动画与回调，无需经过按压态。
2. **减弱动态效果（Reduce Motion）**：
   - 原生层主动监听系统设置变化：
     - macOS：`NSWorkspace.accessibilityDisplayOptionsDidChangeNotification`
     - iOS：`UIAccessibility.reduceMotionStatusDidChangeNotification`
   - SwiftUI 层同时结合 `@Environment(\.accessibilityReduceMotion)` 与 `configuration.motion.reduceMotionBehavior`。
   - 生效时自动应用以下确定降级规则：
     - 按压缩放收敛为 `0.85`、不透明度 `0.90`，弹簧 `bounce` 归零；
     - `PlayPauseButton` 跳过 40ms 空窗与 0.05 弹跳进场，改为约 `0.16s` 直接交叉淡入淡出；
     - `SkipButton` 跳过三箭头路径接力动画，保留柔和的阻尼按压/回弹反馈。

### 6.2 平台原生交互习惯

- **macOS**：
  - 紧凑工具栏支持 `26 pt` 热区，标准/全屏支持 `36 pt` 及以上；
  - 默认关闭触控板震动（`hapticFeedback == .automatic` 解析为 `.none`），宿主可按需显式开启 `NSHapticFeedbackManager`；
  - 遵循 `effectiveAppearance` 变化（浅色/深色/高对比度切换实时重绘 `fillColor`，无动画跳变）。
- **iOS / iPadOS**：
  - 默认 `.regular` 提供 `44 × 44 pt` 热区，开箱满足 Apple HIG 触控尺寸；
  - 默认轻触感反馈（`hapticFeedback == .automatic` 解析为 `UIImpactFeedbackGenerator(style: .light)`），在松手触发时给出一击轻微反馈，按压前调用 `prepare()` 降低延迟；
  - iPadOS 支持 `UIPointerInteraction`（仅提供克制的默认悬停高亮区域，不擅自加背景底衬破坏“默认纯符号无底衬”契约）；
  - 遵循 `registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self, UITraitDisplayScale.self])` 实时响应外观与屏幕倍率变化。

### 6.3 默认参数候选与冻结流程（对齐 `MASTER.md` 3.2 节）

按照 `MASTER.md` 3.2 节六步法与 5.3 节「交互弹簧弹性克制（严防过度果冻感破坏打断重定向）」要求，1.0 默认动效参数将在 `MelismaPlayground` 的 `Controls` 页面提供两组候选方案做 A/B 实机手感与连点打断对比，由维护者最终拍板冻结：

| 参数 | 候选 A（现网宿主已验证手感） | 候选 B（克制弹性、强打断收敛） | 说明 |
|---|---|---|---|
| `press` | `duration: 0.18, bounce: 0.00` | `duration: 0.16, bounce: 0.00` | 按下干脆无回弹 |
| `cancel` | `duration: 0.40, bounce: 0.16` | `duration: 0.34, bounce: 0.12` | 滑出取消轻柔回位 |
| `symbolExit` | `duration: 0.18, bounce: 0.00` | `duration: 0.16, bounce: 0.00` | 旧符号极速退出 |
| `symbolEnter` | `duration: 0.40, bounce: 0.40` | `duration: 0.38, bounce: 0.28` | 新符号弹入（重点对比连点果冻感） |
| `skipRelease` | `duration: 0.40, bounce: 0.40` | `duration: 0.36, bounce: 0.28` | 切歌松手缩放回弹 |
| `skipRelay` | `duration: 0.58, bounce: 0.40` | `duration: 0.54, bounce: 0.32` | 三箭头接力窗口与过冲幅度 |
| `playPausePressScale` | `0.48` | `0.56` | 按下压缩深度 |
| `skipPressScale` | `0.62` | `0.68` | 切歌按下压缩深度 |
| `pressOpacity` | `0.88` | `0.88` | 按下微降不透明度 |
| `symbolHandoffDelay` | `0.04 s` | `0.04 s` | Play↔Pause 交接空窗 |
| `actionCommitDelay` | `0.016 s` | `0.016 s` | 渲染事务先行窗口 |

---

## 7. 宿主现有播控按钮迁移核查表

面向已有自研播控按钮（如 Muci 现有窗口迷你播放器、全屏迷你播放器与声明式皮肤组件）迁入 `MelismaControls` 1.0 的逐项核查：

### 7.1 类型与参数映射

| 宿主既有概念 | `MelismaControls` 1.0 对应接口 | 迁移注意项 |
|---|---|---|
| 组合播控视图（`PlaybackTransportControls`） | `TransportControls`（SwiftUI）或 `TransportControlsView`（AppKit） | 宿主仍可保留极薄包装，用于注入业务层 `PlaybackCoordinator` / 主题色 / 本地化提示 |
| 独立播放按钮（`AnimatedPlayPauseButton`） | `PlayPauseButton` / `PlayPauseButtonView` | 由 SwiftUI 动画升级为纯 Core Animation 双层交接，起播抗卡顿能力提升 |
| 独立切歌按钮（`AnimatedSkipButton`） | `SkipButton` / `SkipButtonView` | `Direction` 替换为 `SkipDirection` |
| 尺寸配置（`windowMiniPlayer` / `fullscreenMiniPlayer(scale:)`） | `ControlMetrics.compact` / `ControlMetrics.regular.scaled(by: scale)` 或自定义 `ControlMetrics(...)` | 皮肤节点按 `size` / `symbolSize` / `navSymbolSize` 构造时直接填入自定义 `ControlMetrics` |
| 业务状态 `isEnabled` + `hasTrack` | `isEnabled: isControlEnabled`、`canSkipPrevious: hasTrack`、`canSkipNext: hasTrack` | 去除了 `hasTrack` 业务字段，且额外获得首尾曲独立禁用能力 |
| 颜色与混合模式（`color`、`disabledColor`、`blendMode`） | `ControlStyle(tintColor: ControlColor(color), disabledColor: ControlColor(disabledColor), blendMode: ...)` | 核查浅/深色切换与主题换色时过渡动画是否保持 0.35s 平滑 |
| 宿主 `MotionKit` 动效令牌覆盖 | 将宿主自定义令牌的 `duration` / `bounce` 映射为 `ControlMotionConfiguration` | 剥离对 `MotionKit` 的编译依赖；皮肤节点的自定义 `motion` 调参保持完全等价 |
| 宿主 `.help(...)` / 本地化无障碍文案 | 传入 `ControlAccessibilityLabels`（中文/多语本地化文案）与外层 `.help(...)` | 确认 VoiceOver 朗读与悬停提示不退化 |

### 7.2 迁移完成必检清单

- [ ] 窗口迷你播放器：热区 `26 pt`、Play `18 pt`、Skip `28 pt` 视觉与对齐无偏移。
- [ ] 全屏缩放迷你播放器：随窗口 `scale` 连续变化时，图标清晰无糊边、三箭头接力无错位。
- [ ] 声明式皮肤场景（单按钮组件与三键组合组件）：自定义 `size`、`symbolSize`、`spacing`、`color`、`disabledColor`、`blendMode` 与自定义动效参数全部等价生效。
- [ ] 切歌压力测试：快速连点下一首、快速反转播放/暂停、同时触发高耗时音频切流与歌词加载，动画全程不冻帧、不闪烁、不状态倒挂。
- [ ] 删除宿主重复的符号路径与按钮渲染源码后，全工程无残留重复实现。

---

## 8. 单元测试、静态门禁与交互验收标准

### 8.1 自动化单元测试（`MelismaControlsTests`）

| 测试分组 | 核心断言 |
|---|---|
| **弹簧求解器 (`ControlSpringTests`)** | 欠阻尼/临界阻尼/过阻尼三分支解析解边界精确（$f(0) = 0$、终态收敛 $|f(T) - 1| < 10^{-3}$）；与 `CASpringAnimation(perceptualDuration:bounce:)` 结算时长一致性校验；非法 `NaN`/负数/越界参数安全钳制；速度钳制防过冲失控。 |
| **矢量路径与几何 (`ControlSymbolsTests`)** | Play / Pause / Skip 路径非空、有限且位于目标舞台边界内；`SkipDirection.previous` 与 `.next` 包围盒严格水平对称居中（消除左右偏心）；不同 `stageSize` 与 `scale` 变换无 `NaN` 坐标。 |
| **三箭头接力位姿 (`SkipRelayPoseTests`)** | `pose(0)` 与 `pose(1)` 可见两箭头几何坐标与缩放严格重合；`p > 1` 过冲时 Standby 尖端与 Gliding 平底边保持几何贴合、Exiting 稳定保持隐藏（`opacity == 0`）；`p < 0` 负值下不出现非法负缩放或越界透明度。 |
| **按压与 8pt Slop 状态机 (`ControlPressStateMachineTests`)** | 热区内按下进入 `pressing`；`<= 8 pt` 容差内移动保持按压；`> 8 pt` 立即取消并进入 `cancelledOutOfBounds`；取消后拖回热区不恢复按压、松手不触发回调；禁用或离窗强制取消不触发回调。 |
| **Play/Pause 仲裁状态机 (`ControlPlayPauseSyncStateTests`)** | 正常点击乐观切换 + 宿主同值回写不打断动画；40ms 空窗期内二次按下正确作废旧交接世代；极速连点多次反转不丢状态；宿主拒绝切换时保护窗口结束后自动回正至真相源；静置态外部更新立即同步。 |
| **配置边界与视图基础 (`ControlViewTests`)** | `ControlMetrics` 非法值钳制与 `scaled(by:)`；`TransportControlsView.intrinsicContentSize` 计算正确（`3 * hitSize + 2 * spacing`）；`isEnabled` 与 `canSkipPrevious` / `canSkipNext` 组合启用逻辑；Reduce Motion 降级参数生效；视图创建与销毁无循环引用泄漏。 |

### 8.2 静态架构门禁（纳入 `Validation.md` 自动化脚本）

- `Sources/MelismaControls/` 中**零** `import MelismaKit`、`import MelismaModel`、`import MelismaTTML`、`import MelismaFormats`、`import MelismaBackground`、`import AVFoundation`、`import MediaPlayer`、`import MotionKit`。
- `Sources/MelismaControls/` 中**零**私有 `CAFilter` 引用，且全局不得出现 `"plusL"`、`"plusD"`、`"destOut"` 等未公开 Core Animation 滤镜字符串。
- 公开符号中**零**宿主泄漏命名（无 `KMGCCC_*`、`Muci*`、`windowMiniPlayer`、`fullscreenMiniPlayer` 等）。
- 静置无交互时，进程内不创建任何 `Timer` 或 `CADisplayLink`。

### 8.3 Playground `Controls` 页与实机人工验收标准

1. **视觉与动效手感（Mac + iPhone + iPad 实机，含 120 Hz ProMotion）**：
   - 在 `MelismaPlayground` 的 `Controls` 页完成候选 A / 候选 B 弹簧参数的 A/B 对比并确认冻结 1.0 默认值。
   - 验证 Play↔Pause 40ms 交接顺滑自然、无双图标重影或闪现；Skip 三箭头接力首尾衔接无缝、边缘锐利无像素糊边。
2. **极端交互压测**：
   - 连续高速点击 Skip（≥ 5 次/秒）与狂点 Play/Pause（含 40ms 内双击反转），无跳帧、无卡死、无永久错态。
   - **主线程卡顿模拟测试**：在 `action` 回调中故意注入 `80ms` 主线程同步阻塞（模拟重切歌场景），确认按钮交接动画与三箭头接力在 Render Server 上依然流畅不冻住。
   - 按下后向外拖过 8pt 取消线再拖回松手，确认不触发回调且无粘滞。
3. **叠加与适配验收**：
   - 置于 `FluidBackdrop` 之上，在浅色/深色/高饱和封面下验证 `.normal`、`.plusLighter`、`.screen`、`.overlay` 等混合模式观感与可用性（同步落实 5.3 节 macOS / iOS 实测结论）。
   - 开启系统 **Reduce Motion** 验证平滑淡变降级；开启 **VoiceOver** 验证三键独立朗读、状态同步与双击激活；在 iPhone 实机确认 44pt 触控热区与轻触感反馈自然克制。
