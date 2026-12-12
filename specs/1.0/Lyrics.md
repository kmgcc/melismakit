# MelismaKit 1.0 Lyrics Specification (`MelismaKit`)

> 状态：Draft（基于 `MASTER.md` 与 `Model.md` v2 编写）  
> 上层基准：`specs/1.0/MASTER.md`、`specs/1.0/Model.md`  
> 适用范围：`MelismaKit` 核心歌词渲染模块 1.0 的公开 API、0.5.x 参数全面审计与处置、8 组配置体系与增量更新机制、默认值确定方案、声明式 SwiftUI 与原生双层接口、播放时钟与时间线阶段语义、长时间纯音乐尾奏自动隐藏、通用分层合成原语、跨平台交互一致化、内部职责拆分，以及 Muci / MeloX 无损迁移映射。

---

## 1. 模块定位与依赖边界

| 属性 | 约定 |
|---|---|
| Public Product | `.library(name: "MelismaKit", targets: ["MelismaKit"])`（原 `MelismaKitSwiftUI` 合并入本模块） |
| 支持平台 | macOS 15+、iOS 18+ / iPadOS 18+ |
| 包内依赖 | `MelismaModel`（公开）、`MelismaTTML`（内部共享），通过 `ModelExports.swift` 以 `public import` + 显式 `public typealias` 透出 |
| 系统框架依赖 | `Foundation`、`CoreGraphics`、`CoreText`、`QuartzCore`、`NaturalLanguage`、`SwiftUI`，以及 macOS `AppKit` + `CoreImage` / iOS `UIKit` + `Accelerate` |
| 不依赖 | `MelismaFormats`、`MelismaBackground`、`MelismaControls` 及任何音频框架 |

---

## 2. 0.5.x 公开 API 与配置参数全面审计

1.0 不简单把旧字段套一层壳，而是逐项审查 0.5.x 的全部公开字段与视图成员，彻底清除死参数、宿主特化参数、重复参数与内部泄漏：

### 2.1 删除或私有化的项

| 0.5.x 符号 | 类别 | 1.0 处置方案 |
|---|---|---|
| `coverBlurThemeColor` | 死字段（0.5 已不生效） | **删除** |
| `fullscreenAppleStyleMode` | 死字段（0.5 已不生效） | **删除** |
| `LyricsSurfaceStyle`（`.window / .artisticFullscreen / .coverBlurLight / .coverBlurDark / .appleStyle / .coreReference`） | Muci 皮肤与内部对照枚举 | **删除**；其真实渲染效果拆解为正交原语 `appearance.compositing`（`isOpaqueSurface`、`surfaceBlendMode`、`renderPass`） |
| `coverBlurProfile` / `coverBlurGenericMode` / `fullscreenLyricDodgeMode` | Muci 皮肤特化开关 | **删除**；等价表达由 `appearance.compositing` 组合完成 |
| `coverBlurSuppressEmphasisGlow` | 与 `glow` 重复的开关 | **删除**；双层合成的 `.base` 通道默认不发射重音辉光（也可直接设 `effects.isGlowEnabled = false`） |
| `LyricsProfile`（`.currentPlayer` / `.upstream`） | 宿主命名且隐式捆绑 4 种无关行为 | **删除**；拆分为正交显式配置：`behavior.timing.advanceStrategy`、`behavior.interaction.browseResumeDelay: Double?`（`nil` 不自动回位）、`behavior.timing.preservesCompletedParallelHighlight`，并统一间奏呼吸节拍 |
| `KMGCCC_PARITY_DEBUG` / `KMGCCC_LYRICS_HALT` / `KMGCCC_LYRICS_HALT_AFTER` / `KMGCCC_BAKE_RADIUS_K` / `KMGCCC_BAKE_SNAPSHOT_SCALE` | 宿主调试环境变量 | **彻底删除**（性能与像素对照参数改由内部测试构造器注入） |
| `LyricsView.diagnosticTimings` | 仅测试用的公开属性 | **降级为 `internal`**（测试通过 `@testable import` 读取） |
| `MelismaKitViewRepresentable` | 过薄的命令式 SwiftUI 壳 | **替换为**声明式 `LyricsPlayer` + `LyricsController` |
| `fontWeight: Double`（`-1...1` → `weight * 500 + 400`） | 反直觉历史映射 | **替换为**标准语义 `LyricsFontWeight`（系统枚举 + `.css(Double)`） |

### 2.2 重构保留的通用能力

| 0.5.x 符号 | 1.0 归属与重构 |
|---|---|
| `coverBlurRenderLayer`（`.full / .base / .highlight`） | `appearance.compositing.renderPass: LyricsRenderPass`（`.all / .base / .highlight`） |
| `coverBlurHideActiveMainLine` | `appearance.compositing.hidesActiveMainLine: Bool` |
| `blendMode` + `channelBlend` | `appearance.compositing.surfaceBlendMode`（显式标注 macOS 图层混合语义）+ `appearance.compositing.channelBlend`（双端软件预乘通道混合） |
| `timing.trackOffset` / `globalAdvance` / `seekOffset` | 保留各自独立语义并厘清命名：`behavior.timing.trackOffset`、`behavior.timing.visualAdvance`、`behavior.timing.seekOffset` |
| `onSeek: (Double) -> Void` | 升级为富上下文 `onLineTap: (LyricsLineTapEvent) -> Void` |
| `contextMenuItems: () -> [MenuItem]` | 升级为带行上下文的 `contextMenuProvider: (LyricsMenuContext) -> [MelismaPlatformMenuItem]` |
| `bottomText`（硬编码 `white(alpha: 0.3)`） | `content.footerText` + 走 `appearance.palette.footer` 语义色 |

---

## 3. 配置体系设计（`LyricsConfiguration`）

`LyricsConfiguration` 为 `Equatable, Sendable` 值类型，组织为 **8 个正交分组**，除 `behavior` 内聚 3 个小节（`timing` / `interaction` / `outro`）外严格控制在两层以内。所有数值字段在渲染入口统一执行有限性与范围钳制，杜绝 `NaN` 或越界引发异常。

```swift
public struct LyricsConfiguration: Equatable, Sendable {
    public var typography = Typography()
    public var layout = Layout()
    public var appearance = Appearance()
    public var motion = Motion()
    public var effects = Effects()
    public var content = Content()
    public var behavior = Behavior()
    public var performance = Performance()

    public init() {}
}
```

### 3.1 分组完整契约（作用、单位、有效范围与增量脏标记）

脏标记分 4 级（按最小影响面更新）：
- `visual`：仅更新图层颜色、不透明度、模糊、混合或帧率上限，**不重排、不重建时间线**；
- `timeline`：重建内部 `TimingPolicy` 呈现时间线，**不重排字形**（除非影响换行）；
- `layout`：标记 `layoutDirty = true`，按帧预算增量重排文本；
- `cache`：调整缓存预算，必要时收缩超出部分。

#### 1. `Typography`（常用）

```swift
public enum LyricsFontWeight: Equatable, Hashable, Sendable {
    case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black
    /// 精确 CSS 权重，内部钳制至 `100...900`。
    case css(Double)
}

public struct Typography: Equatable, Sendable {
    /// 主拉丁字体家族；`nil` 使用系统字体（SF Pro）。
    public var fontFamily: String? = nil
    /// 可选 CJK 字体家族；`nil` 由系统按文字脚本自动回退，不硬编码地区字体。
    public var cjkFontFamily: String? = nil
    /// 主歌词字号（pt）；`nil` 时按视口宽度自适应（紧凑屏 / 平板 / 桌面）。有效范围 `10...160`。
    public var fontSize: Double? = nil
    /// 主歌词字重；`nil` 时按平台视觉习惯自适应（iOS 偏 Bold，macOS 偏 Semibold）。
    public var fontWeight: LyricsFontWeight? = nil
    /// 翻译/罗马音副行字体家族；`nil` 跟随系统/主字体。
    public var secondaryFontFamily: String? = nil
    /// 副行字号（pt）；`nil` 时按主字号的 `0.55` 倍推导。有效范围 `8...120`。
    public var secondaryFontSize: Double? = nil
    /// 副行字重；`nil` 时按平台自适应。
    public var secondaryFontWeight: LyricsFontWeight? = nil
}
```
> 影响级：`layout`。

#### 2. `Layout`（常用）

```swift
public enum LyricsFocusAnchor: String, CaseIterable, Hashable, Codable, Sendable {
    case top, center, bottom
}

public enum LyricsLineWrapping: String, CaseIterable, Hashable, Codable, Sendable {
    /// `<= 500pt` 自然换行，更宽画面均衡断行（含防孤字/孤词护栏）。
    case automatic, natural, balanced
}

public struct Layout: Equatable, Sendable {
    /// 焦点参考线在视口高度中的相对位置（`0...1`）；`nil` 时按视口尺寸自适应。
    public var focusPosition: Double? = nil
    /// 焦点行贴合参考线的垂直锚点。
    public var focusAnchor: LyricsFocusAnchor = .center
    /// 叠加在焦点几何后的固定点偏移（pt），不触发二次弹簧。
    public var focusOffset: Double = 0
    /// 左右水平内边距（pt）；`nil` 时在宽度 `<= 500pt` 使用 `20pt`，更宽使用 `max(10, resolvedFontSize)`。钳制 `>= 0`。
    public var horizontalPadding: Double? = nil
    public var lineWrapping: LyricsLineWrapping = .automatic
    /// 播放期间隐藏已过去的行。
    public var hidesPassedLines: Bool = false
    /// 伴唱行始终排在主行之后（不前置）。
    public var alwaysPostpositionsBackground: Bool = false
    /// 间奏三点指示器相对直径倍率，钳制 `0.2...3.0`。
    public var interludeDotScale: Double = 1.25
}
```
> 影响级：`horizontalPadding` / `lineWrapping` → `layout`；其余 → `visual`。

#### 3. `Appearance`（常用色板 + 高级合成）

```swift
public struct LyricsColor: Equatable, Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double
    public var usesDisplayP3: Bool
    public init(_ red: Double, _ green: Double, _ blue: Double, alpha: Double = 1, displayP3: Bool = false)
    public static let white: Self
    public static let black: Self
    public static let clear: Self
}

public struct LyricsPalette: Equatable, Hashable, Sendable {
    public var mainActive: LyricsColor
    public var mainInactive: LyricsColor
    public var lineTimingInactive: LyricsColor? // nil 时沿用 mainInactive
    public var secondary: LyricsColor           // 翻译与罗马音副行统一色
    public var lineTimingSecondary: LyricsColor? // nil 时沿用 secondary
    public var backgroundActive: LyricsColor
    public var backgroundInactive: LyricsColor
    public var backgroundKaraoke: LyricsColor
    public var emphasisGlow: LyricsColor
    public var footer: LyricsColor
    public var backgroundBaseOpacity: Double
    public var backgroundKaraokeOpacity: Double

    /// 深色/浅色系统开箱色板预设（纯值组合）。
    public static let dark: Self
    public static let light: Self
}

public enum LyricsRenderPass: String, CaseIterable, Hashable, Codable, Sendable {
    /// 常规单层完整输出。
    case all
    /// 双层合成底通道（用于承载非高亮或底墨层，默认抑制重音辉光）。
    case base
    /// 双层合成高亮通道（叠加于背景/模糊层之上）。
    case highlight
}

public enum LyricsBlendMode: String, CaseIterable, Hashable, Codable, Sendable {
    case normal, plusLighter, plusDarker
}

public struct LyricsChannelBlend: Equatable, Hashable, Sendable {
    public var inactive: LyricsBlendMode?
    public var current: LyricsBlendMode?
    public var highlight: LyricsBlendMode?
    public init(inactive: LyricsBlendMode? = nil, current: LyricsBlendMode? = nil, highlight: LyricsBlendMode? = nil)
}

/// 高级合成原语（常规界面保持默认值即可）。
public struct LyricsCompositing: Equatable, Hashable, Sendable {
    public var renderPass: LyricsRenderPass = .all
    /// 指示歌词合成在宿主不透明表面上（逐字高亮采用前景 alpha 过渡而非整词底色淡出）。
    public var isOpaqueSurface: Bool = false
    /// 行级表面混合模式。`LyricsView` 单独使用时由 Metal 加法管线原生实现；SwiftUI 宿主（`LyricsPlayer`）把混合交给图层栈，`MelismaStage` 则在共享画布上直接叠加（若需双端一致的逐通道效果请使用 `channelBlend`）。
    public var surfaceBlendMode: LyricsBlendMode = .normal
    /// 字形内部墨水通道预乘混合（macOS 与 iOS 双端均生效）。
    public var channelBlend = LyricsChannelBlend()
    /// 在 `.base` 通道中隐藏当前活跃主行，交由独立 `.highlight` 表面绘制。
    public var hidesActiveMainLine: Bool = false
}

public struct Appearance: Equatable, Sendable {
    /// `nil` 时自动跟随当前视图外观（深色用 `.dark`，浅色用 `.light`），保证浅/深背景开箱可读。
    public var palette: LyricsPalette? = nil
    /// 可选底层背景色（合成在歌词墨水之后）；`nil` 为透明。
    public var backdropColor: LyricsColor? = nil
    /// 歌词整体不透明度倍率（不改变遮罩 alpha），钳制 `0...1`。
    public var contentOpacity: Double = 0.8
    /// 非焦点行播放态不透明度倍率，钳制 `0...1`。
    public var inactiveRowOpacity: Double = 0.8
    /// 高级合成原语。
    public var compositing = LyricsCompositing()
}
```
> 影响级：`visual`（仅当 `compositing.isOpaqueSurface` 改变且影响字形预渲染通道时刷新缓存，不重排文本）。

#### 4. `Motion`（弹簧与过渡）

```swift
public struct SpringParameters: Equatable, Hashable, Sendable {
    public var mass: Double
    public var damping: Double
    public var stiffness: Double
    public var isSoft: Bool
    public init(mass: Double = 1, damping: Double = 10, stiffness: Double = 100, isSoft: Bool = false)
    public static func position(duration: Double, bounce: Double) -> Self
    public static func nonBouncyPosition(from parameters: Self) -> Self
}

public struct Motion: Equatable, Sendable {
    public var isSpringEnabled: Bool = true
    /// 位置弹簧感知基准时长（秒），钳制 `0.2...1.5`。
    public var springDuration: Double = 0.50
    /// 位置弹簧弹性系数，钳制 `-0.25...3.25`。
    public var springBounce: Double = 0.55
    /// 按相邻行停顿间隔动态缩放位置弹簧时长与阻尼。
    public var dynamicSpringDuration: Bool = true
    /// 高级：底层物理弹簧覆盖；非 `nil` 时接管 `springDuration`/`springBounce` 且不参与动态缩放。
    public var customPositionSpring: SpringParameters? = nil
    /// 尺寸变化重排弹簧（默认临界阻尼，防缩放晃动）。
    public var resizeSpring = SpringParameters(mass: 1, damping: 22, stiffness: 120, isSoft: true)
    /// 点击跳转双向级联逐行启动间隔（秒），钳制 `0...0.25`。
    public var clickStagger: Double = 0.055
    /// 伴唱行展开/收缩过渡时长（秒），钳制 `0.05...1.5`。
    public var backgroundTransition: Double = 0.35
    /// 歌中间奏期间将已唱完的上一行推出焦点，由间奏点占据主焦点位。
    public var focusesInterludeSlot: Bool = true
    /// 行退场高亮淡出时长（秒），钳制 `0...1.5`。
    public var exitFade: Double = 0.15
    /// 从行退场到高亮开始淡出的延迟（秒），钳制 `0...2`。
    public var exitFadeDelay: Double = 0.08
    /// 从行退场到开始模糊的延迟（秒），钳制 `0...2`。
    public var exitBlurDelay: Double = 0.2
    /// 尾奏整体上移退场的弹簧时长（秒），钳制 `0.2...1.5`；即末行结束后歌词移出视口的用时。
    public var outroExitDuration: Double = 0.50
    /// 行尾高亮补齐最短/最长时长（秒）。
    public var catchUpMinimum: Double = 0.12
    public var catchUpMaximum: Double = 0.28
}
```
> 影响级：`visual`。

#### 5. `Effects`（高亮、模糊、重音与辉光）

```swift
public enum LyricsHighlightMode: String, CaseIterable, Hashable, Codable, Sendable {
    case smooth, discrete
}

public struct Effects: Equatable, Sendable {
    public var highlightMode: LyricsHighlightMode = .smooth
    /// 逐字扫亮边缘柔化宽度（主字号倍数），钳制 `0.05...2.0`。
    public var wordFadeWidth: Double = 0.5
    /// 强制按行级计时呈现（忽略逐字扫亮）。
    public var forcesLineTiming: Bool = false
    /// 非焦点行景深模糊。
    public var isBlurEnabled: Bool = true
    /// 基础模糊半径（pt），钳制 `0...20`。
    public var blurRadius: Double = 1.25
    public var blurRowStep: Double = 1.25
    /// 远行最大模糊半径上限（pt），钳制 `>= blurRadius`。
    public var maxBlurRadius: Double = 4.5
    /// 模糊渐入/渐出过渡时长（秒），钳制 `0...2.0`。
    public var blurTransition: Double = 0.42
    /// 复用稳定行的局部模糊纹理。关闭后每帧重新滤波。
    public var bakesSettledBlur: Bool = true
    /// 播放时缩小非焦点行。
    public var isInactiveRowScaleEnabled: Bool = true
    /// 非焦点行相对焦点行的大小，钳制 `0.80...1.0`；`1.0` 时两行同高。
    public var inactiveRowScale: Double = 0.97
    /// 长音节重音缩放与上浮。
    public var isEmphasisEnabled: Bool = true
    /// 长音节重音辉光。
    public var isGlowEnabled: Bool = true
    /// 辉光半径倍率，钳制 `0...3.0`。
    public var glowRadiusScale: Double = 1.0
    public var glowSourceRadius: Double = 2
    public var glowReach: Double = 150
    public var glowExposure: Double = 2.6
}
```
> 影响级：`wordFadeWidth` / `isEmphasisEnabled` → `layout`；其余 → `visual`。

#### 6. `Content`（副行、语言、遮蔽与页脚）

```swift
public enum LyricsObscenityFilter: String, CaseIterable, Hashable, Codable, Sendable {
    case disabled, full, partial
}

public struct Content: Equatable, Sendable {
    public var showsTranslation: Bool = true
    public var showsRomanization: Bool = true
    public var showsRuby: Bool = true
    /// 优先翻译语言（BCP-47，如 `"zh-Hans"`、`"en"`）；`nil` 时按 `Locale.preferredLanguages` 自动匹配，若无匹配则选首条可用译文。
    public var preferredTranslationLanguage: String? = nil
    /// 优先罗马音语言；`nil` 时保留全部可用罗马音层。
    public var preferredRomanizationLanguage: String? = nil
    public var obscenityFilter: LyricsObscenityFilter = .disabled
    public var obscenityMaskCharacter: String = "*"
    /// 歌词底部附加文本；空字符串或 `nil` 时隐藏。颜色读取 `appearance.palette.footer`。
    public var footerText: String? = nil
}
```
> 影响级：`footerText` → `visual`；其余 → `layout`（切换 `showsTranslation` / `showsRomanization` / `showsRuby` 触发平滑重排动画）。

#### 7. `Behavior`（计时、交互与尾奏自动隐藏）

```swift
public enum LyricsAdvanceStrategy: String, CaseIterable, Hashable, Codable, Sendable {
    /// 自适应反向扫描提前（默认，平滑近切换并保护重叠行）。
    case adaptive
    /// 保守前置提前（贴近上游 AMLL 原始行为）。
    case conservative
}

public struct TimingBehavior: Equatable, Sendable {
    /// 是否启用内部提前量预处理；关闭后按源时间轴呈现（不关闭 `bridgeShortGap`）。
    public var isLeadInEnabled: Bool = true
    public var advanceStrategy: LyricsAdvanceStrategy = .adaptive
    /// 单曲静态校准偏移（秒，钳制 `-20...20`）；正值延迟歌词，负值提前。
    public var trackOffset: Double = 0
    /// 全局视觉提前量（秒，钳制 `-5...5`）；仅作用于展示时间线，不叠加进点击跳转回传。
    public var visualAdvance: Double = 0
    /// 仅作用于点击跳转回传时间的单曲偏移（秒）。
    public var seekOffset: Double = 0
    /// 相邻近切换行提前量（秒），钳制 `0...2.0`。
    public var leadIn: Double = 0.6
    /// 判定“近切换”的行间间隙阈值（秒），钳制 `0...1.0`。
    public var nearSwitchGap: Double = 0.16
    /// 短间隙桥接上限（秒，钳制 `0...3.5`）；即使 `isLeadInEnabled == false` 也生效，避免行间短呼吸闪灰。
    public var bridgeShortGap: Double = 0
    /// 并行前景行结束后保留高亮直至整组结束。
    public var preservesCompletedParallelHighlight: Bool = true
    /// 词间空隙有界前向预测上限（秒），钳制 `0...0.5`。
    public var highlightAnticipation: Double = 0.12
}

public struct InteractionBehavior: Equatable, Sendable {
    /// 手动滚动停止后自动恢复跟随的延时（秒）；`nil` 表示不自动恢复，需由宿主或点击恢复。
    public var browseResumeDelay: Double? = 4.0
    /// macOS 指针移出后恢复非焦点模糊的延迟（秒），钳制 `0...5.0`。
    public var pointerExitDelay: Double = 0.1
    /// macOS 鼠标悬停行显示背景高亮。
    public var showsHoverBackground: Bool = false
    /// 点击/按压歌词行时显示圆角按压反馈；`nil` 时按平台自适应（iOS `true`，macOS `false`）。
    public var showsTapHighlight: Bool? = nil
}

public struct OutroBehavior: Equatable, Sendable {
    /// 检测到长时间无歌词尾奏时自动退场（整体上移并淡出）歌词呈现。
    public var autoHide: Bool = true
    /// 触发尾奏自动退场所需的最小无歌词尾奏时长（秒），钳制 `>= 0`。
    public var minimumDuration: Double = 10.0
    /// 末行唱完后的额外停留时间（秒），钳制 `>= 0`；默认 `0` 表示末行高亮落定即开始退场。
    public var hideDelay: Double = 0.0
    /// 退场不透明度曲线时长（秒），钳制 `0.05...5.0`；减弱动态时即为整个退场时长。
    public var fadeDuration: Double = 0.8
}

public struct Behavior: Equatable, Sendable {
    public var timing = TimingBehavior()
    public var interaction = InteractionBehavior()
    public var outro = OutroBehavior()
}
```
> 影响级：`timing` → `timeline`；`interaction` / `outro` → `visual`（修改 `outro` 参数即时重算当前尾奏状态，不重载文档）。

#### 8. `Performance`（高级性能预算）

```swift
public struct Performance: Equatable, Sendable {
    /// 字形位图缓存字节预算，钳制 `512 KB ... 64 MB`。
    public var cacheBudgetBytes: Int = 6 * 1024 * 1024
    /// 视口外预渲染范围（pt），钳制 `0...1200`。
    public var overscan: Double = 300
    /// 相对屏幕 backing scale 的栅格倍率，钳制 `0.35...1.0`。
    public var renderScale: Double = 1.0
    /// 帧率上限（Hz）；`0` 跟随设备原生刷新率（含 120 Hz ProMotion）。
    public var fpsCap: Int = 0
}
```
> 影响级：`cacheBudgetBytes` → `cache`；其余 → `visual`。

---

## 4. 默认效果契约与默认值确定调研

遵循 `MASTER.md` 3.2 节，下表汇总了 Muci（macOS 窗口 / 全屏）、MeloX（iOS 实机调优）与当前 0.5 库的真实参数，并提出 **1.0 初始候选默认值**（**非最终冻结值，须在 Playground 中由维护者对比验收后冻结**）：

| 维度 | Muci 实测值（macOS） | MeloX 实测值（iOS） | 1.0 初始候选默认策略 | 归类 |
|---|---|---|---|---|
| 字体与字重 | 英文 + 中文独立、主重 Semibold/Bold | 系统 SF Pro、`fontWeight = Bold`、译文 Medium/Semibold | `fontFamily = nil`（系统字体）、`cjkFontFamily = nil`（系统自动回退）；iOS 主重 `.bold`/副重 `.medium`，macOS 主重 `.semibold`/副重 `.regular` | 平台自适应 |
| 字号与边距 | 窗口 26–32pt、全屏 44–54pt | iOS 紧凑宽度 ~28–34pt，左右 `20–24pt` | `fontSize == nil` 时响应式：`width <= 500` → `30pt`、`500..<900` → `36pt`、`>= 900` → `44pt`；`horizontalPadding` 自动 `20pt` / `fontSize` | 尺寸自适应 |
| 焦点位置与锚点 | 窗口 `0.27` / 全屏 `.top` | iOS `.top` + `0.075`（配合顶部遮罩）或默认 `.center` | 默认 `focusAnchor = .center`、`focusPosition = 0.32`（安全适配无顶部遮罩的任意容器） | 通用默认值 |
| 位置弹簧 | `duration = 0.50`, `bounce = 0.75`, `dynamic = true` | `duration = 0.50`, `bounce = 0.34`, `dynamic = true` | 候选区间 `duration = 0.50`、`bounce = 0.50–0.65`、`dynamic = true`（在 Playground 并排对比 `0.35 / 0.55 / 0.75` 后由维护者拍板） | 需人工验收 |
| 间奏表现 | `focusInterludeSlot = true`, `dotScale = 1.45–1.6` | `focusInterludeSlot = true`, `dotScale = 2.25` | `focusesInterludeSlot = true`，`interludeDotScale = 1.35`（Playground 验收确认） | 需人工验收 |
| 景深模糊 | `radius = 2.25`, `max = 4.5`, `transition = 0.45` | 4 级模糊阶梯 | `blurRadius = 1.25`, `maxBlurRadius = 4.5`, `blurRowStep = 1.25`, `blurTransition = 0.42`；半径逐行递增，每行独立做可分离高斯 | 通用默认值 |
| 短间隙桥接 | `0`（开 lead-in） | `1.8`（关 lead-in） | `isLeadInEnabled = true`、`bridgeShortGap = 0`（独立可调） | 通用默认值 |
| 尾奏自动隐藏 | 新能力 | 新能力 | `autoHide = true`, `minimumDuration = 10`, `hideDelay = 0`（末行落定即退场）, `fadeDuration = 0.8`；上移为临界阻尼弹簧，时长取 `motion.outroExitDuration = 0.50` | 需人工验收 |
| 浅/深色可读性 | 宿主喂 `ThemeStore` | 宿主喂前景色 alpha | `appearance.palette == nil` 时自动按当前视图 `effectiveAppearance` / `userInterfaceStyle` 选用 `.dark` 或 `.light` 色板 | 通用默认值 |

---

## 5. 时间线阶段语义与长时间纯音乐尾奏自动隐藏

### 5.1 清晰的时间线阶段（取代模糊的 `endOfSong`）

```swift
public enum LyricsPlaybackPhase: String, Equatable, Hashable, Codable, Sendable {
    /// 无歌词文档或无有效歌词行。
    case empty
    /// 歌曲前奏（早于第一句歌词）。
    case intro
    /// 歌词正在演唱中（包含行间短呼吸或桥接区间）。
    case active
    /// 歌曲中间的较长无歌词间奏（显示三点呼吸）。
    case interlude
    /// 所有有效歌词已演唱完毕，但未进入或未启用长尾奏隐藏。
    case lyricsEnded
    /// 处于满足 `minimumDuration` 的长时间无歌词尾奏区间内（含保留期与淡出/隐藏）。
    case outro
    /// 媒体已播放至或超过已知的 `mediaDuration`。
    case mediaEnded
}

public struct LyricsTimelineSnapshot: Equatable, Hashable, Codable, Sendable {
    public var time: Double = 0
    public var phase: LyricsPlaybackPhase = .empty
    public var playing: Set<Int> = []
    public var highlighted: Set<Int> = []
    public var focus: Int = 0
    public var interlude: LyricInterlude?
}
```

### 5.2 尾奏可见性状态与边缘触发事件

```swift
public enum LyricsOutroVisibility: String, Equatable, Hashable, Sendable {
    /// 歌词正常可见（不在长尾奏，或仍在 `hideDelay` 额外停留期内）。
    case visible
    /// 歌词正在整体上移出视口，不透明度随行程收束。
    case fadingOut
    /// 退场已完成，歌词内容透明隐藏（文档与图层保留，背景/控件不受影响）。
    case hidden
    /// 尾奏期间用户手动滚动或浏览歌词，临时平滑恢复可见。
    case revealedByUser
}

public struct LyricsOutroState: Equatable, Hashable, Sendable {
    public var phase: LyricsPlaybackPhase
    public var visibility: LyricsOutroVisibility
    /// 若当前文档判定存在有效长尾奏，提供源时间区间 `reliableLyricEndTime ..< mediaDuration`。
    public var outroRange: LyricRange?
}
```

### 5.3 尾奏检测与状态机精确契约

1. **纯粹源时间判定（零视觉偏移污染）**：
   - `effectiveMediaDuration = hostMediaDurationOverride ?? document.mediaDuration`；
   - `lyricEnd = document.reliableLyricEndTime`（已涵盖所有主行、对唱与伴唱的最大可靠闭合结束时间）；
   - **前置守卫**：以下任一条件不成立时，绝不触发尾奏隐藏（保持 `.visible`）：
     - `config.behavior.outro.autoHide == true`
     - `!document.isEmpty`
     - `effectiveMediaDuration != nil && effectiveMediaDuration!.isFinite && effectiveMediaDuration! > 0`
     - `lyricEnd != nil`（若最后一句是 `end == nil` 的未闭合 LRC 行，`reliableLyricEndTime` 为 `nil`，安全跳过）
     - `outroDuration = effectiveMediaDuration! - lyricEnd! >= config.behavior.outro.minimumDuration`
   - 上述计算**严禁使用** `visualAdvance`、`leadIn`、`bridgeShortGap`、布局高度或弹簧时长。
2. **动态补充媒体总时长**：
   - `LyricsView.setMediaDuration(_ duration: Double?)` 与 `LyricsController.setMediaDuration(_ duration: Double?)` 允许宿主在音频加载完成后随时补充或修正总时长，立即重算尾奏资格与状态，**不重载文档、不触发排版、不打断当前动画**。
3. **退场与恢复时序**：
   - 正常播放越过 `lyricEnd`：进入 `phase = .outro`、`visibility = .visible`；默认 `hideDelay = 0`，末行高亮落定的这一帧即开始退场，可配置额外停留；
   - 到达 `exitStart = lyricEnd + hideDelay`：进入 `visibility = .fadingOut`，歌词内容层沿临界阻尼弹簧整体上移出视口；弹簧时长取 `motion.outroExitDuration`（默认 `0.5 s`，钳制 `0.2...1.5`），换算为自然频率 `ω = 4.74 / 时长`，即该时长内走完 95% 行程，先加速再减速、不过冲；不透明度在行程前半段保持 `1`，后半段随行程收束到 `0`。位移时长与 `outro.fadeDuration` 解耦，调大淡出时长不会把上移拖慢；
   - `fadeDuration` 负责减弱动态（无位移）时的纯淡出曲线，以及 `.hidden` 状态的收尾时刻；
   - 退场完成：进入 `visibility = .hidden`；待收敛后若暂停或无其他动画，照常停帧休眠；
   - **减弱动态（Reduce Motion）**：只淡出、不位移，时长 `min(0.25, fadeDuration)`；
   - **手动滚动/浏览恢复**：处于 `.fadingOut` 或 `.hidden` 时用户滚动/拖拽歌词，立即平滑淡入恢复并切至 `visibility = .revealedByUser`，位移弹簧回落到原位；手动浏览按 `browseResumeDelay` 结束后，若播放时间仍处于 `>= exitStart` 且 `autoHide == true`，重新退场回 `.hidden`；
   - **Seek 行为**：
     - Seek 回 `< lyricEnd`（或 `< exitStart`）→ 立即平滑淡入恢复 `.visible`；
     - 直接 Seek 进 `>= exitStart + fadeDuration` → `seek: true` 时直接进入 `.hidden`（无闪烁）；Seek 进 `[exitStart, exitStart + fadeDuration)` → 位移按该时刻弹簧的解析进度定位，不透明度随之收束，无闪烁；
   - **暂停 / 恢复 / 连续 Seek / 实时改配置**：
     - 暂停在 `.fadingOut` 中时允许当前淡出自然完成或定格一致（不闪烁跳回 `1.0`）；
     - 实时把 `outro.autoHide` 改为 `false` → 立即平滑淡入恢复 `.visible`；
     - `install(document:)` 切歌 / `clear()` → 彻底重置尾奏状态机，绝不影响下一首歌的入场动画。
4. **事件触发规则**：
   - `onOutroStateChange: ((LyricsOutroState) -> Void)?` **仅在 `LyricsOutroState` 发生实质变化时触发**（`newState != lastReportedState`），绝不每帧回调。

---

## 6. 双层公开接口：`LyricsView`（原生）+ `LyricsPlayer` / `LyricsController`（SwiftUI）

### 6.1 富上下文交互事件

```swift
public struct LyricsLineTapEvent: Equatable, Sendable {
    public var groupIndex: Int
    public var sourceID: String?
    public var group: LyricGroup
    /// 已应用 `behavior.timing.seekOffset` 的目标源媒体时间（秒）。
    public var seekTime: Double
}

public struct LyricsLongPressEvent: Equatable, Sendable {
    public var groupIndex: Int
    public var sourceID: String?
    public var group: LyricGroup
    public var seekTime: Double
}

public enum LyricsScrollPhase: String, Equatable, Hashable, Sendable {
    case began, changed, ended
}

public struct LyricsScrollEvent: Equatable, Sendable {
    public var phase: LyricsScrollPhase
    public var delta: Double
    public var offset: Double
}

public struct LyricsMenuContext: Equatable, Sendable {
    /// 点击在具体歌词行上时非 `nil`；点击在行间空白处时为 `nil`。
    public var groupIndex: Int?
    public var sourceID: String?
    public var group: LyricGroup?
    public var seekTime: Double?
}
```

### 6.2 AppKit / UIKit 原生视图：`LyricsView`

```swift
@MainActor
public final class LyricsView: MelismaPlatformView {
    public var configuration: LyricsConfiguration

    // 交互与状态回调
    public var onLineTap: ((LyricsLineTapEvent) -> Void)?
    public var onLongPress: ((LyricsLongPressEvent) -> Void)?
    public var onUserScroll: ((LyricsScrollEvent) -> Void)?
    public var onOutroStateChange: ((LyricsOutroState) -> Void)?
    public var onFrame: ((LyricsFrame) -> Void)?

    // 上下文菜单
    public var copyLyricsMenuTitle: String
    public var contextMenuProvider: ((LyricsMenuContext) -> [MelismaPlatformMenuItem])?

    // 只读状态
    public private(set) var document: LyricsDocument?
    public private(set) var mediaDuration: Double?
    public private(set) var lastFrame: LyricsFrame?
    public private(set) var outroState: LyricsOutroState
    public var isDisplayUpdateRunning: Bool { get }
    public var isFollowing: Bool { get }

    // 渲染开关
    public var automaticDisplayUpdates: Bool

    // 文档与时间同步
    public func load(ttml data: Data, mediaDuration: Double? = nil, time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime()) throws
    public func install(document: LyricsDocument, mediaDuration: Double? = nil, time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime())
    public func clear(time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime())
    public func setMediaDuration(_ duration: Double?)
    @discardableResult
    public func synchronize(time: Double, playing: Bool, seek: Bool = false, motion: LyricsSeekMotion = .immediate, hostTime: Double = CACurrentMediaTime()) -> Double

    // 交互与生命周期控制
    public func followCurrentLyrics()
    public func prepareWakeEntryAnimation()
    public func scroll(by delta: Double, hostTime: Double = CACurrentMediaTime())
    public func pruneTransientCaches()
    public func releaseRenderingResources()

    // 命中测试与离屏渲染
    public func groupIndex(at point: CGPoint) -> Int?
    public func seekTime(forGroup index: Int) -> Double?
    public func snapshotImage(scale: Double = 2) -> CGImage?
    @discardableResult
    public func render(at hostTime: Double) -> LyricsFrame

    // macOS 指针交互治理（#if os(macOS)）
    #if os(macOS)
    public private(set) var isPointerInteractionSuppressed: Bool
    public func setPointerInside(_ inside: Bool, hostTime: Double = CACurrentMediaTime())
    public func setPointerInteractionSuppressed(_ suppressed: Bool, hostTime: Double = CACurrentMediaTime())
    #endif
}
```

### 6.3 声明式 SwiftUI 入口：`LyricsPlayer` + `LyricsController`

提供两种并列入口，兼顾“5 行代码极简接入”与“播放期间父视图树零重绘”：

```swift
/// 零父视图重绘的命令式播放控制器（推荐真实播放器使用）。
@MainActor
public final class LyricsController {
    public private(set) var document: LyricsDocument?
    public private(set) var mediaDuration: Double?
    public private(set) var outroState: LyricsOutroState
    public var isFollowing: Bool { get }

    public init()

    public func load(ttml data: Data, mediaDuration: Double? = nil, time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime()) throws
    public func install(document: LyricsDocument, mediaDuration: Double? = nil, time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime())
    public func clear(time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime())
    public func setMediaDuration(_ duration: Double?)
    @discardableResult
    public func synchronize(time: Double, playing: Bool, seek: Bool = false, motion: LyricsSeekMotion = .immediate, hostTime: Double = CACurrentMediaTime()) -> Double
    public func followCurrentLyrics()
    public func prepareWakeEntryAnimation()
    public func pruneTransientCaches()
}

/// 声明式 SwiftUI 歌词组件（自动管理原生视图生命周期、后台休眠与 dismantle 释放）。
@MainActor
public struct LyricsPlayer: View {
    /// 入口 A（极简声明式）：适合低频同步（1–4 Hz 或状态切换），内部靠 LyricsClock 插值到 120 Hz。
    /// 内部以轻量化存储快速路径跳过未变化的文档比较，绝不每帧对 LyricsDocument 做全量 Hash/Diff。
    public init(
        document: LyricsDocument?,
        time: Double,
        isPlaying: Bool,
        mediaDuration: Double? = nil,
        configuration: LyricsConfiguration = LyricsConfiguration()
    )

    /// 入口 B（零父视图重绘）：播放时间经 `controller.synchronize(...)` 直达底层 `LyricsView`，
    /// SwiftUI 父视图树在播放期间完全零重绘。
    public init(
        controller: LyricsController,
        configuration: LyricsConfiguration = LyricsConfiguration()
    )

    // 链式交互修饰器
    public func onLineTap(_ action: @escaping (LyricsLineTapEvent) -> Void) -> Self
    public func onLongPress(_ action: @escaping (LyricsLongPressEvent) -> Void) -> Self
    public func onUserScroll(_ action: @escaping (LyricsScrollEvent) -> Void) -> Self
    public func onOutroStateChange(_ action: @escaping (LyricsOutroState) -> Void) -> Self
    public func contextMenuItems(copyTitle: String? = nil, _ provider: @escaping (LyricsMenuContext) -> [MelismaPlatformMenuItem]) -> Self
}
```

防重绘硬契约：
- 入口 A 的 `Coordinator` 缓存上一次安装的 `groups` 底层缓冲区地址与长度（类似指针快速路径），时间更新时只调用 `synchronize(time:playing:)`，**O(1) 跳过文档比较与配置重应用**；
- 入口 B 中 `LyricsController` 不采用 `@Published` / `@Observable` 广播帧时间，调用 `synchronize` 零 SwiftUI 状态失效；
- `dismantleNSView` / `dismantleUIView` 自动解绑 `LyricsController` 并调用 `releaseRenderingResources()`。

---

## 7. 跨平台交互一致化契约

| 能力 | macOS（AppKit） | iOS / iPadOS（UIKit） | 1.0 修复项 |
|---|---|---|---|
| `onUserScroll` | 监听 `NSEvent.phase` 与 `momentumPhase` 完整发送 `.began / .changed / .ended`（传统滚轮补齐瞬时起止相位） | `UIPanGestureRecognizer` 发送 `.began / .changed / .ended` | 修复 0.5 macOS 永远只发 `.changed` 的缺陷 |
| `onLongPress` | 挂载 `NSPressGestureRecognizer`（不阻断普通单击与右键菜单），长按歌词行正常回调 `LyricsLongPressEvent` | `UILongPressGestureRecognizer` 回调 `LyricsLongPressEvent`（设置时抑制默认长按菜单避免冲突） | 修复 0.5 macOS 静默不触发的缺陷 |
| `contextMenuProvider` | 右键菜单，带精确 `LyricsMenuContext` | `UIContextMenuInteraction`，带精确 `LyricsMenuContext` | 修复 0.5 无法添加单行菜单项的缺陷 |
| `appearance.compositing.surfaceBlendMode` | Metal 加法管线原生生效（SwiftUI 宿主与 `MelismaStage` 在合成层实现） | 由共享管线在双端生效；逐通道混合请用 `channelBlend` | 双端一致 |
| `setPointerInside` / `setPointerInteractionSuppressed` | `#if os(macOS)` 显式限定 | 不暴露无意义空方法 | 消除跨平台假 API |

---

## 8. 内部代码职责拆分方案

将原 `LyricsView.swift`、`LayerRenderer.swift` 与 `TextLayout.swift` 按清晰职责拆分为子目录，保持逻辑零退化、双端易同步。渲染层在 1.0 中改为 Metal：

```text
Sources/MelismaKit/
├── ModelExports.swift
├── Platform.swift
├── Configuration/
│   ├── LyricsConfiguration.swift     // 8 组配置 + 范围钳制 + Diff 级别判定
│   ├── LyricsPalette.swift           // LyricsColor + LyricsPalette (.dark / .light)
│   └── LyricsEvents.swift            // Tap / LongPress / Scroll / Menu / Outro / Frame 事件类型
├── Timeline/
│   ├── LyricsClock.swift             // 媒体时钟预测与抗反向抖动
│   ├── TimingPolicy.swift            // 源文档 -> 内部 ResolvedRange（含 isOpen 只读推演）
│   ├── LyricsTimeline.swift          // LyricsPlaybackPhase + 间奏检测
│   ├── OutroController.swift         // 长尾奏检测、延迟、淡出与用户恢复状态机
│   └── LyricsInteraction.swift       // 手动浏览与自动回位状态机
├── Motion/
│   ├── SpringParameters.swift
│   ├── SpringTrack.swift
│   ├── EmphasisEnvelope.swift
│   └── InterludeMotion.swift
├── Layout/
│   ├── FontResolver.swift            // 跨脚本系统字体与 LyricsFontWeight 解析缓存
│   ├── LineBreaking.swift            // natural / balanced + preventOrphanBreak
│   └── TextLayoutEngine.swift        // Core Text 排版、Ruby、罗马音逐字对齐
├── Rendering/
│   ├── GlyphCache.swift              // 字节预算有界的单通道掩膜缓存
│   ├── GlyphAtlas.swift              // .r8Unorm 图集装箱、后台光栅化与 Blit 上传
│   ├── LyricsScene.swift             // GroupNode / LineNode / WordNode / GlyphNode + GlyphVisual
│   ├── LyricsRenderSnapshot.swift    // 每帧不可变实例快照、场景合成与线性色转换
│   ├── LyricsMetalRenderer.swift     // 清晰行、局部模糊、辉光、SDF 与离屏截图
│   ├── LyricsMetalShaders.swift      // 运行期着色器库与管线状态
│   ├── MetalRenderQueue.swift        // 独立渲染队列、Latest-Frame Drop、三缓冲
│   └── Shaders/LyricsMetal.metal     // 字形、模糊、辉光、SDF 着色器
├── View/
│   ├── LyricsView.swift              // 公共属性、安装/清空/同步与生命周期状态
│   ├── LyricsView+Render.swift       // 帧管线、增量重排、入场与尾奏合成
│   ├── LyricsView+macOS.swift        // AppKit 生命周期、鼠标/滚轮/长按/菜单/快照
│   └── LyricsView+iOS.swift          // UIKit 生命周期、触摸/惯性甩动/长按/菜单/快照
└── SwiftUI/
    ├── LyricsController.swift
    └── LyricsPlayer.swift
```

---

## 9. 宿主迁移映射校验表（Muci & MeloX 100% 无损覆盖）

### 9.1 Muci 逐项映射校验

| Muci 0.5 能力 / 配置 | 1.0 对应 API | 结论 |
|---|---|---|
| 窗口面板透明表面（`surface = .window`） | 默认 `compositing = LyricsCompositing()` | 无损 |
| 艺术化全屏 / 避让实色合成（`artisticFullscreen` / `fullscreenLyricDodgeMode`） | `compositing.isOpaqueSurface = true` + 宿主自定义 `palette` | 无损 |
| Apple 风格全屏 | `compositing.isOpaqueSurface = true` + `layout.focusAnchor = .top` + 宿主 `palette` | 无损 |
| 双层封面模糊（底面 `coverBlurRenderLayer = .base` + 隐藏活跃主行 + 抑制辉光 + `plusLighter/plusDarker`） | `compositing.renderPass = .base`、`compositing.hidesActiveMainLine = true`、`compositing.isOpaqueSurface = true`、`compositing.surfaceBlendMode = .plusLighter / .plusDarker` | 无损 |
| 双层封面模糊（高亮面 `coverBlurRenderLayer = .highlight`） | `compositing.renderPass = .highlight`、`compositing.isOpaqueSurface = true`、`effects.isGlowEnabled = true` | 无损 |
| 单层封面模糊（`coverBlurGenericMode = true`） | `compositing.renderPass = .all`、`compositing.isOpaqueSurface = true`、`compositing.surfaceBlendMode = .plusLighter / .plusDarker` | 无损 |
| 通道混合（`channelBlend`） | `appearance.compositing.channelBlend` | 无损 |
| `cssWeight(100...900)` | `typography.fontWeight = .css(Double(weight))`（直接传原始权重，不再手算 `(w - 400)/500`） | 更简洁 |
| `trackOffset - globalAdvance` + `seekOffset` | `behavior.timing.trackOffset`、`behavior.timing.visualAdvance`、`behavior.timing.seekOffset` | 更清晰 |
| `contextMenuItems`（译文/罗马音开关） | `contextMenuProvider { ctx in ... }`（且额外获得行上下文） | 增强 |
| 多 surface 生命周期（`automaticDisplayUpdates` / `prepareWakeEntryAnimation` / `setPointerInteractionSuppressed` / `pruneTransientCaches` / `releaseRenderingResources`） | 原生 `LyricsView` 完整保留 | 无损 |
| 长尾奏视觉联动（新） | `onOutroStateChange` + `setMediaDuration(_:)` | 新增收益 |

### 9.2 MeloX 逐项映射校验

| MeloX 0.5 接入项 | 1.0 对应 API | 结论 |
|---|---|---|
| 自写 249 行 `MelismaLyricsSurface` 桥接 | 直接使用内置 `LyricsPlayer(controller:configuration:)`（或继续用 `LyricsView`） | 接入代码大幅缩减 |
| `timing.enabled = false` + `bridgeShortGap = 1.8` + `preserveCompletedHighlight = false` | `behavior.timing.isLeadInEnabled = false`、`bridgeShortGap = 1.8`、`preservesCompletedParallelHighlight = false` | 无损 |
| `interludeDotScale = 2.25` + `focusInterludeSlot = true` | `layout.interludeDotScale = 2.25`、`motion.focusesInterludeSlot = true` | 无损 |
| `alignAnchor = .top` + `alignPosition = 0.075` | `layout.focusAnchor = .top`、`layout.focusPosition = 0.075` | 无损 |
| `onUserScroll` 滚动隐藏底部工具栏 | `LyricsPlayer.onUserScroll`（双端完整 `.began/.changed/.ended`） | 增强 |
| `onLongPress` 长按分享歌词 | `LyricsPlayer.onLongPress`（携带完整 `group` 与 `sourceID`，且双端可用） | 增强 |
| `onSeek` + `.cascade` | `LyricsPlayer.onLineTap` + `controller.synchronize(..., seek: true, motion: .cascade)` | 增强 |
| `mediaDuration` 独立变化避免重装整份文档 | `controller.setMediaDuration(duration)`（不再因 `duration` 晚到而重复 `install(document:)`） | 显著优化 |
