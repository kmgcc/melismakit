[简体中文](CONFIGURATION.md) | [English](en/CONFIGURATION.md)

# 配置参考

`LyricsConfiguration` 是 `Sendable`、`Codable` 值类型，用于配置 `LyricsPlayer`、`MelismaStage` 和 `LyricsView` 的字体、排版、外观、动画、效果、内容、行为和性能。构建默认实例后修改所需字段，再整体传入视图或赋给 `LyricsView.configuration`。

所有时长单位为秒，布局尺寸与半径单位为点（pt）。可选字段为 `nil` 时由组件按当前视口或平台规则解析；数值超出有效范围或为非有限值（`NaN` / `infinity`）时在渲染前自动钳位或回退到默认值。歌词模块接入与生命周期说明见[歌词组件指南](./LYRICS.md)。

```swift
import MelismaKit

var config = LyricsConfiguration()
config.typography.fontWeight = .semibold
config.content.preferredTranslationLanguage = "zh-Hans"
config.layout.focusPosition = 0.35
config.behavior.interaction.browseResumeDelay = 3
config.performance.fpsCap = 60
```

## 1. 字体 `typography`

结构体类型：`LyricsConfiguration.Typography`。

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `fontFamily` | `String?` | `nil` | 主歌词字体族名；`nil`、空字符串或 `"system-ui"` 使用系统字体（SF Pro） |
| `cjkFontFamily` | `String?` | `nil` | 主歌词 CJK 字体族名；`nil` 委托系统脚本回退链，不硬编码区域字体名单 |
| `fontSize` | `Double?` | `nil` | 主歌词字号（pt）；显式值钳位至 `10...160`。为 `nil` 时按视口宽度解析：宽度 `<= 500` 为 `30`，`500 < 宽度 < 900` 为 `36`，`>= 900` 为 `44`（无效宽度按 `760` 处理得 `36`） |
| `fontWeight` | `LyricsFontWeight?` | `nil` | 主歌词字重；`nil` 在 macOS 解析为 `.semibold`，在 iOS 解析为 `.bold` |
| `secondaryFontFamily` | `String?` | `nil` | 翻译与罗马音副行字体族名；`nil` 跟随主歌词字体设置 |
| `secondaryFontSize` | `Double?` | `nil` | 副行字号（pt）；显式值钳位至 `8...120`。为 `nil` 时取 `max(8, 主字号 × 0.55)` |
| `secondaryFontWeight` | `LyricsFontWeight?` | `nil` | 副行字重；`nil` 在 macOS 解析为 `.regular`，在 iOS 解析为 `.semibold` |
| `backgroundFontFamily` | `String?` | `nil` | 伴唱行字体族名；`nil` 跟随主歌词字体设置 |
| `backgroundFontSize` | `Double?` | `nil` | 伴唱行字号（pt）；显式值钳位至 `8...120`。为 `nil` 时取 `max(10, 主字号 × 0.7)` |
| `backgroundFontWeight` | `LyricsFontWeight?` | `nil` | 伴唱行字重；`nil` 跟随 `resolvedFontWeight` |

`LyricsFontWeight` 枚举提供 `.ultraLight`（100）、`.thin`（200）、`.light`（300）、`.regular`（400）、`.medium`（500）、`.semibold`（600）、`.bold`（700）、`.heavy`（800）、`.black`（900）和 `.css(Double)`（钳位至 `100...900`，非有限值回退为 `400`）。可变字体会直接应用 OpenType `wght` 轴，静态字体则在同族正常字宽成员中选取最接近的字重档位。

`LyricsConfiguration` 还提供三个只读解析属性：`resolvedFontWeight`、`resolvedSecondaryFontWeight` 和 `resolvedBackgroundFontWeight`，均返回 `LyricsFontWeight`。

## 2. 排版 `layout`

结构体类型：`LyricsConfiguration.Layout`。

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `focusPosition` | `Double?` | `nil` | 焦点行在视口中的相对纵向位置，钳位至 `0...1`；`nil` 解析为 `0.32` |
| `focusAnchor` | `LyricsFocusAnchor` | `.top` | 焦点行对齐到 `focusPosition` 的锚点，可选 `.top`、`.center`、`.bottom` |
| `focusOffset` | `Double` | `64.0` | 在焦点和滚动几何计算后叠加的固定纵向偏移（pt），正值使内容上移；非有限值回退为 `64.0` |
| `horizontalPadding` | `Double?` | `nil` | 左右内边距（pt），下限 `0`；`nil` 时宽度 `<= 500` 为 `20.0`，否则取 `max(10, 主字号)` |
| `horizontalAlignment` | `LyricsHorizontalAlignment` | `.left` | 每个折行分别左对齐、居中或右对齐（`.left` / `.center` / `.right`）。按物理边定位，不改变从右至左文字的书写方向或逐字时间。主行、译文、音译和伴唱共用规则；逐字音译和 Ruby 随所属词移动。含对唱的文档优先保留原有演唱者左右位置。 |
| `lineWrapping` | `LyricsLineWrapping` | `.automatic` | 换行策略：`.automatic` 在宽度 `<= 500` pt 使用自然换行、宽视口使用均衡换行；另可选 `.natural`、`.balanced` |
| `hidesPassedLines` | `Bool` | `false` | 播放过程中隐藏已经唱完的歌词行 |
| `alwaysPostpositionsBackground` | `Bool` | `true` | 始终将伴唱行排在主句下方 |
| `interludeDotScale` | `Double` | `1.5` | 三点间奏指示器的相对直径倍率，钳位至 `0.2...3.0` |

## 3. 外观 `appearance`

结构体类型：`LyricsConfiguration.Appearance` 与 `LyricsCompositing`、`LyricsChannelBlend`。

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `palette` | `LyricsPalette?` | `nil` | 语义色板；`nil` 时按窗口明暗模式在 `.dark` 与 `.light` 间切换。当视图嵌入外部共享画布（如 `MelismaStage`）且 `surfaceBlendMode == .plusLighter` 时，即使处于浅色窗口也使用 `.dark` 亮色墨水以保持加色可见性 |
| `backdropColor` | `LyricsColor?` | `nil` | 歌词画布内部的底色；`nil` 保持透明 |
| `contentOpacity` | `Double` | `0.8` | 歌词整体不透明度倍率，钳位至 `0...1` |
| `inactiveRowOpacity` | `Double` | `0.8` | 播放期间非焦点行的不透明度倍率，钳位至 `0...1`；`compositing.isOpaqueSurface` 为 `true` 时行级透明保持 `1`，改由前景墨水层次区分焦点 |
| `compositing.renderPass` | `LyricsRenderPass` | `.all` | 渲染通道选择：`.all` 为单表面完整输出；`.base` 用于分层底通道并关闭强调辉光；`.highlight` 用于分层高亮通道并隐藏间奏点 |
| `compositing.isOpaqueSurface` | `Bool` | `false` | 声明歌词绘制在不透明宿主表面之上，关闭行级不透明度衰减并改用前景墨水颜色过渡 |
| `compositing.surfaceBlendMode` | `LyricsBlendMode` | `.plusLighter` | 表面级混合模式。在 SwiftUI `LyricsPlayer` 中映射为外层 `.blendMode(...)`；在 `MelismaStage` 中由 Metal 管线直接与背景像素混合。独立的 `LyricsView` 读不到下方视图的像素，`defersSurfaceBlendToHost == false` 时只在自身透明画布内绘制（`channelBlend` 任一通道非 `nil` 时该项回退为 `.normal`） |
| `compositing.channelBlend.inactive` | `LyricsBlendMode?` | `nil` | 非激活墨水通道混合模式 |
| `compositing.channelBlend.current` | `LyricsBlendMode?` | `nil` | 当前行基础墨水通道混合模式 |
| `compositing.channelBlend.highlight` | `LyricsBlendMode?` | `nil` | 逐字高亮墨水通道混合模式 |

`LyricsBlendMode` 支持 10 种混合模式：`.normal`、`.plusLighter`、`.plusDarker`、`.screen`、`.overlay`、`.lighten`、`.darken`、`.multiply`、`.colorDodge`、`.saturation`。在 Metal 共享画布中，除 `.normal` 外的混合模式需要 GPU 支持 framebuffer fetch，不同呈现路径的实际混合结果应在真机或目标窗口上核对。

#### 混合模式选用建议

为了贴近 Apple Music 的通透叠色观感，建议按宿主背景明暗选择混合模式并匹配对应的墨水色板：

| 宿主背景 | 推荐 `surfaceBlendMode` | 推荐 `palette` / `isOpaqueSurface` | 说明 |
|---|---|---|---|
| 深色动态封面 / 毛玻璃（默认） | `.plusLighter` | `palette = nil` 或 `.dark`；`isOpaqueSurface = false` | 亮色墨水随背景提亮叠色；在 `MelismaStage` 中若 `palette == nil` 即使浅色窗口也会自动采用 `.dark` 亮色墨水 |
| 浅色动态封面 / 明亮半透明背景 | `.plusDarker` | `palette = .light`；`isOpaqueSurface = false` | 深色墨水自然压暗背景，避免浅色底上 `.plusLighter` 泛白丢失对比度；须搭配深色墨水，亮色墨水在 `.plusDarker` 下几乎不可见 |
| 纯色不透明卡片 / 常规窗口底色 | `.normal` | 按明暗选 `.dark` 或 `.light`；`isOpaqueSurface = true` | 关闭行级不透明度衰减，改由色板前景色透明度区分焦点层次，避免灰底叠灰 |

> 默认保持 `surfaceBlendMode = .plusLighter` 是为了适配歌词最常见的深色动态背景，无需额外配置即可直接显示；浅色或纯色场景由宿主按上表显式覆盖即可，无需改动默认配置。

##### 让 Plus Lighter 生效

除了设置 `surfaceBlendMode`，歌词还要能读到背景像素：

- **iOS / iPadOS**：使用 `MelismaStage`，把背景和歌词画在同一张画布上。用 `ZStack` 叠加两个视图时，真机上可能与 `.normal` 看不出区别。
- **独立的 `LyricsView`**：读不到下方视图的像素，无法与背景混合。
- **设备**：完整效果需要 A14、M1 或更新的芯片；模拟器和更早的设备只有近似效果。

##### 判断 Plus Lighter 是否生效

需要在真机上用肉眼确认：

1. 选一张明亮、饱和的封面。背景越暗，两种模式越接近，纯黑背景上完全相同。
2. 在同一画面来回切换 `.plusLighter` 与 `.normal`，其他参数保持不变。
3. 观察未唱到的半透明文字。生效时，文字会透出背景颜色并变亮；未生效时，切换前后没有变化。

模拟器画面、App 内截图、`snapshotImage()` 和图层属性都不能代替这一步。定时切换的测试代码、已有页面的迁移方法和排查清单见 [iOS 上 Plus Lighter 看起来不生效](STAGE.md#ios-上-plus-lighter-看起来不生效)。

### `LyricsColor` 与 `LyricsPalette`

`LyricsColor` 用平台无关 RGBA 分量初始化：`LyricsColor(_ red: Double, _ green: Double, _ blue: Double, alpha: Double = 1, displayP3: Bool = false)`，公开存储属性为 `red`、`green`、`blue`、`alpha`、`usesDisplayP3`，内置静态常量 `.white`、`.black`、`.clear`。渲染前各分量自动钳位至 `0...1`。

`LyricsPalette()` 无参初始化默认值与 `LyricsPalette.dark` 一致。以下是所有公开字段在内置预设中的取值：

| 字段 | 类型 | `LyricsPalette.dark` 默认值 | `LyricsPalette.light` 默认值 | 说明 |
|---|---|---|---|---|
| `mainActive` | `LyricsColor` | `(1, 1, 1, 1.0)` | `(0.08, 0.09, 0.11, 0.96)` | 主句激活墨水 |
| `mainInactive` | `LyricsColor` | `(1, 1, 1, 0.36)` | `(0.10, 0.11, 0.14, 0.38)` | 主句未激活墨水 |
| `lineTimingInactive` | `LyricsColor?` | `nil` | `nil` | 按行计时文档的主句未激活墨水；`nil` 时回退到 `mainInactive` |
| `secondary` | `LyricsColor` | `(1, 1, 1, 0.37)` | `(0.10, 0.11, 0.14, 0.38)` | 翻译与罗马音副行颜色 |
| `lineTimingSecondary` | `LyricsColor?` | `nil` | `nil` | 按行计时文档中非激活行的副行颜色；`nil` 时回退到 `secondary` |
| `backgroundActive` | `LyricsColor` | `(1, 1, 1, 0.74)` | `(0.10, 0.11, 0.14, 0.72)` | 伴唱行激活颜色 |
| `backgroundInactive` | `LyricsColor` | `(1, 1, 1, 0.38)` | `(0.10, 0.11, 0.14, 0.34)` | 伴唱行未激活颜色 |
| `backgroundKaraoke` | `LyricsColor` | `(1, 1, 1, 0.86)` | `(0.08, 0.09, 0.11, 0.84)` | 伴唱行逐字高亮颜色 |
| `emphasisGlow` | `LyricsColor` | `(1, 1, 1, 1.0)` | `(0.08, 0.09, 0.11, 0.28)` | 长音强调辉光颜色 |
| `footer` | `LyricsColor` | `(1, 1, 1, 0.34)` | `(0.10, 0.11, 0.14, 0.38)` | 底部页脚文本颜色 |
| `backgroundBaseOpacity` | `Double` | `0.36` | `0.34` | 伴唱底层墨水不透明度（钳位至 `0...1`） |
| `backgroundKaraokeOpacity` | `Double` | `0.52` | `0.52` | 伴唱逐字扫亮不透明度（钳位至 `0...1`） |

## 4. 动画 `motion`

结构体类型：`LyricsConfiguration.Motion`。开启系统「减少动态效果」时，位置弹簧、缩放动画和长音位移会自动关闭。

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `isSpringEnabled` | `Bool` | `true` | 位置与缩放弹簧总开关 |
| `springDuration` | `Double` | `0.50` | 位置弹簧感知时长，钳位至 `0.2...1.5` 秒 |
| `springBounce` | `Double` | `0.6` | 位置弹簧回弹系数，钳位至 `-0.25...3.25` |
| `dynamicSpringDuration` | `Bool` | `true` | 按句间停顿与相邻起句间隔自适应调整弹簧时长、阻尼与强调释放节奏 |
| `customPositionSpring` | `SpringParameters?` | `nil` | 底层物理弹簧覆盖值；非 `nil` 时绕过 `springDuration`、`springBounce` 与 `dynamicSpringDuration` |
| `resizeSpring` | `SpringParameters` | `mass: 1, damping: 22, stiffness: 120, isSoft: true` | 窗口尺寸变化或切换副行时的重排弹簧 |
| `clickStagger` | `Double` | `0.04` | `.cascade` 跳转时逐行级联间隔，钳位至 `0...0.25` 秒 |
| `backgroundTransition` | `Double` | `0.35` | 伴唱展开与收起的基准时长，钳位至 `0.05...1.5` 秒 |
| `focusesInterludeSlot` | `Bool` | `true` | 句间间奏时将已唱完的歌词上移，三点占位保留到下一句开始。关闭时上一句留在原位，三点将后续歌词向下推 |
| `compactsInterludeSlot` | `Bool` | `true` | 仅在 `focusesInterludeSlot` 开启时生效。默认最多保留一行主歌词的高度，多余空间由下方歌词同步上移填补；设为 `false` 可保留上一组歌词的完整高度 |
| `exitFade` | `Double` | `0.15` | 歌词行退场高亮淡出时长，钳位至 `0...1.5` 秒 |
| `exitFadeDelay` | `Double` | `0.08` | 行退场开始到高亮开始淡出的延迟，钳位至 `0...2.0` 秒 |
| `exitBlurDelay` | `Double` | `0.2` | 行退场开始到恢复景深模糊的延迟，钳位至 `0...2.0` 秒 |
| `outroExitDuration` | `Double` | `1.2` | 长尾奏期间整段歌词上移退场的弹簧时长，钳位至 `0.2...1.5` 秒 |
| `catchUpMinimum` | `Double` | `0.12` | 行退场时未扫完字词的最小补齐时长，钳位至 `0.01...2.0` 秒 |
| `catchUpMaximum` | `Double` | `0.28` | 行退场补齐的最大时长，钳位至 `catchUpMinimum...2.0` 秒 |
| `reduceMotionFadeDuration` | `Double` | `0.30` | 「减少动态效果」下切换歌词行时的不透明度淡出再淡入总时长，钳位至 `0...1.5` 秒；设为 `0` 立即切换不淡入淡出 |

### 间奏布局

Playground 的「动效与弹簧 → 间奏布局」使用三段式胶囊选择器。点按选项即可同时更新两项配置。

| 档位 | `focusesInterludeSlot` | `compactsInterludeSlot` | 效果 |
|---|---|---|---|
| 下推后句 | `false` | 忽略 | 前句留在原位，三点下推后续歌词 |
| 上移前句 | `true` | `false` | 前句上移，后续歌词不动 |
| 紧凑跟随（默认） | `true` | `true` | 前句上移，后续歌词跟随上移填补多余留白 |

「紧凑跟随」沿用 `layout.focusAnchor`，把三点当作一行没有翻译、注音或伴唱的主歌词。居中对齐时，三点中心落在焦点轴上。顶部或底部对齐时，占位的对应边缘对齐焦点轴。过渡期间三点始终在上下两组歌词的布局边界之间居中。前奏和尾奏不受影响。

macOS、iOS 和 iPadOS 均支持此开关。可在任意线程准备配置，在主执行器上更新视图。旧预设缺少此字段时按默认值 `true` 读取。

### `SpringParameters`

`SpringParameters` 定义物理弹簧参数，构造签名 `SpringParameters(mass: Double = 1, damping: Double = 10, stiffness: Double = 100, isSoft: Bool = false)`。当 `isSoft` 为 `true` 时使用临界阻尼 `2 * sqrt(mass * stiffness)`。

- 内置预设：`.position`（`mass: 0.9, damping: 15, stiffness: 90`）、`.scale`（`mass: 2, damping: 25, stiffness: 100`）、`.background`（`mass: 1, damping: 20, stiffness: 50`）。
- 辅助方法：`SpringParameters.position(duration:bounce:)`、`SpringParameters.positionOverride(duration:bounce:referenceDuration:referenceBounce:)` 与 `SpringParameters.nonBouncyPosition(from:)`。

## 5. 效果 `effects`

结构体类型：`LyricsConfiguration.Effects`。

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `highlightMode` | `LyricsHighlightMode` | `.smooth` | `.smooth` 为连续扫亮，`.discrete` 为按词分段点亮（仅在 `forcesLineTiming == false` 时生效） |
| `wordFadeWidth` | `Double` | `1.0` | 扫亮渐变羽化宽度，为主歌词字号的倍数，钳位至 `0.05...2.0` |
| `topEdgeFadeFraction` | `Double` | `0.08` | 顶部边缘透明度羽化区占视口高度的比例，钳位至 `0...0.5`；设为 `0` 关闭顶部羽化 |
| `bottomEdgeFadeFraction` | `Double` | `0.14` | 底部边缘透明度羽化区占视口高度的比例，钳位至 `0...0.5`；设为 `0` 关闭底部羽化 |
| `forcesLineTiming` | `Bool` | `false` | 强制按行高亮，忽略逐字时间轴 |
| `isBlurEnabled` | `Bool` | `true` | 非焦点行景深模糊总开关 |
| `blurRadius` | `Double` | `1.25` | 邻近非焦点行的基础模糊半径（pt），钳位至 `0...40` |
| `blurRowStep` | `Double` | `1.25` | 远离焦点每递增一行增加的模糊半径（pt），钳位至 `0...8` |
| `maxBlurRadius` | `Double` | `4.5` | 远距行最大模糊半径上限（pt），钳位至 `blurRadius...64` |
| `blurTransition` | `Double` | `0.42` | 模糊淡入与淡出过渡时长，钳位至 `0...2.0` 秒；「减少动态效果」开启时直接按 `0` 处理 |
| `bakesSettledBlur` | `Bool` | `true` | 行输入稳定时在 Metal 中复用已模糊纹理 |
| `isInactiveRowScaleEnabled` | `Bool` | `true` | 播放期间缩小非焦点行；「减少动态效果」开启时自动停用 |
| `inactiveRowScale` | `Double` | `0.98` | 非焦点行缩放比例，钳位至 `0.80...1.0` |
| `isEmphasisEnabled` | `Bool` | `true` | 长音节放大与上浮强调；「减少动态效果」开启时关闭缩放与位移 |
| `groupsEmphasisByWord` | `Bool` | `true` | 将相邻音节按词分组计算强调包络；关闭后按源文档独立时间片计算 |
| `isGlowEnabled` | `Bool` | `true` | 长音节辉光开关；当 `appearance.compositing.renderPass == .base` 时自动抑制 |
| `glowRadiusScale` | `Double` | `1` | 辉光扩散范围系数，钳位至 `0...3` |
| `glowExposure` | `Double` | `5` | 辉光重建后的整体曝光强度，钳位至 `0...6` |

## 6. 内容 `content`

结构体类型：`LyricsConfiguration.Content`。

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `showsTranslation` | `Bool` | `true` | 是否显示翻译副行 |
| `showsRomanization` | `Bool` | `true` | 是否显示罗马音 / 音译层 |
| `showsRuby` | `Bool` | `true` | 是否显示字顶 Ruby 注音 |
| `preferredTranslationLanguage` | `String?` | `nil` | 首选翻译 BCP-47 语言标签；`nil` 时按 `Locale.preferredLanguages` 依次匹配（先全匹配后主语言前缀），无匹配则取文档首层翻译 |
| `preferredRomanizationLanguage` | `String?` | `nil` | 首选罗马音语言标签；`nil` 时直接取文档首层罗马音 |
| `obscenityFilter` | `LyricsObscenityFilter` | `.disabled` | 对标记了 `isObscene` 的词应用遮罩：`.disabled` 关闭、`.full` 全部替换、`.partial` 保留首尾字符 |
| `obscenityMaskCharacter` | `String` | `"*"` | `obscenityFilter` 启用时的替换字符 |
| `footerText` | `String?` | `nil` | 渲染在最后一句歌词下方的页脚文本；`nil` 或纯空白字符串不显示页脚 |

若开启上下文菜单中的翻译或罗马音切换项，应监听 `onRowVisibilityChange` 并将最新 `LyricsRowVisibility` 写回宿主持有的 `configuration.content`，避免后续视图刷新用旧值覆盖用户选择。

## 7. 行为 `behavior`

结构体类型：`LyricsConfiguration.Behavior`，包含 `timing`、`interaction` 和 `outro` 三个子结构。

### 时序 `behavior.timing`

结构体类型：`LyricsConfiguration.TimingBehavior`。

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `isLeadInEnabled` | `Bool` | `true` | 开启行首提前量预处理；关闭后 `bridgeShortGap` 仍然生效 |
| `advanceStrategy` | `LyricsAdvanceStrategy` | `.adaptive` | 提前量计算策略：`.adaptive` 自适应反向扫描避免制造重叠；`.conservative` 保守前向提前 |
| `trackOffset` | `Double` | `0` | 单曲静态时间偏移，钳位至 `-20...20` 秒；正值推迟歌词，负值提前歌词 |
| `highlightAdvance` | `Double` | `0` | 仅调整连续扫亮相位，钳位至 `-2...2` 秒；正值提前采样，相对内置 `-0.100` 秒校准基准生效 |
| `seekOffset` | `Double` | `0` | 仅作用于点击与长按事件返回的 `seekTime`，钳位至 `-20...20` 秒 |
| `leadIn` | `Double` | `0.6` | 近切换行首提前量，钳位至 `0...2.0` 秒 |
| `nearSwitchGap` | `Double` | `0.16` | 判定为近切换的最大句间空隙，钳位至 `0...1.0` 秒 |
| `bridgeShortGap` | `Double` | `1.0` | 桥接短句间空隙的上限，钳位至 `0...3.5` 秒 |
| `backgroundYieldsToNextLine` | `Bool` | `true` | 伴唱在进入下一句视觉提示时让出焦点；关闭则由伴唱完整时长保持所在组焦点 |
| `preservesCompletedParallelHighlight` | `Bool` | `true` | 并行前景行唱完后保持高亮直至该组结束 |
| `highlightAnticipation` | `Double` | `0.20` | 词间空隙内的有界前向预测上限，钳位至 `0...0.5` 秒 |

### 交互 `behavior.interaction`

结构体类型：`LyricsConfiguration.InteractionBehavior`。

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `browseResumeDelay` | `Double?` | `4.0` | 手动滚动停止后自动恢复跟随的等待时长（秒，下限 `0`）；`nil` 关闭自动恢复 |
| `pointerExitDelay` | `Double` | `0.1` | macOS 鼠标移出后恢复非焦点模糊的延迟，钳位至 `0...5.0` 秒 |
| `showsHoverBackground` | `Bool` | `false` | macOS 鼠标悬停行时是否显示圆角底色胶囊 |
| `showsTapHighlight` | `Bool?` | `nil` | 点击或按压行时是否显示高亮反馈；`nil` 在 iOS 解析为 `true`，在 macOS 解析为 `false` |

### 尾奏 `behavior.outro`

结构体类型：`LyricsConfiguration.OutroBehavior`。

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `autoHide` | `Bool` | `true` | 满足长尾奏条件时自动上移并淡出歌词 |
| `minimumDuration` | `Double` | `8.0` | 触发自动退场所需的最小纯音乐尾奏时长（`mediaDuration - reliableLyricEndTime`），下限 `0` 秒 |
| `hideDelay` | `Double` | `1.8` | 末行可靠结束后开始退场前的额外停留时间，下限 `0` 秒 |
| `fadeDuration` | `Double` | `0.8` | 退场不透明度曲线时长，钳位至 `0.05...5.0` 秒；「减少动态效果」下上限收缩为 `min(0.25, fadeDuration)` |

## 8. 性能 `performance`

结构体类型：`LyricsConfiguration.Performance`。

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `cacheBudgetBytes` | `Int` | `6 * 1024 * 1024`（6 MB） | CPU 侧字形位图缓存字节预算，钳位至 `524_288...67_108_864`（512 KB 至 64 MB） |
| `overscan` | `Double` | `100` | 视口上下额外预准备区域（pt），钳位至 `0...1200` |
| `renderScale` | `Double` | `1.0` | 相对屏幕缩放因子的光栅化倍率，钳位至 `0.35...1.0`；修改此项会重置字形图集 |
| `fpsCap` | `Int` | `0` | 帧率上限（Hz）；`0` 跟随屏幕原生刷新率（含 120 Hz ProMotion），正值在显示链路中钳位至 `1...120` |
| `lowPowerMode` | `LyricsLowPowerBehavior` | `.automatic` | 系统低电量模式开启时的渲染期自动降级策略（不修改原始配置，退出后自动恢复），见下表 |

### 低电量模式策略 `LyricsLowPowerBehavior`

`LyricsLowPowerBehavior` 为 `Equatable`、`Hashable`、`Codable`、`Sendable` 值类型，支持 macOS 15+ 与 iOS / iPadOS 18+（在任意线程构建，通过 `LyricsConfiguration.performance.lowPowerMode` 传入视图，由主执行器应用）。内置 `.automatic` 与 `.disabled` 预设：

| 字段 | 类型 | 默认值 | 有效范围与解析规则 |
|---|---|---|---|
| `isEnabled` | `Bool` | `true` | 是否自动响应系统低电量模式（`ProcessInfo.processInfo.isLowPowerModeEnabled` 与 `.NSProcessInfoPowerStateDidChange`） |
| `disablesBlur` | `Bool` | `true` | 低电量模式下关闭非焦点行景深模糊，并允许释放行模糊纹理池 |
| `disablesGlow` | `Bool` | `true` | 低电量模式下关闭长音节强调辉光 |
| `fpsCap` | `Int?` | `60` | 低电量模式下的帧率上限（Hz，正值钳位至 `1...120`）；`nil` 保持 `performance.fpsCap` 不变。若宿主 `performance.fpsCap` 已为更低的非零值，取更严格者 |

## 批量更新与增量刷新

向 `LyricsView.configuration` 赋值时，组件会通过字段差异判断最小重建范围：

- 仅修改 `behavior.timing.highlightAdvance` 只更新扫亮采样相位，不重建时间轴，也不打断正在运行的弹簧。
- 修改 `behavior.timing` 其余字段会重建时间轴；修改 `behavior.outro` 仅重算尾奏资格。
- 修改 `typography`、`layout.horizontalPadding`、`layout.horizontalAlignment`、`layout.lineWrapping`、`effects.wordFadeWidth`、`effects.isEmphasisEnabled`、`effects.groupsEmphasisByWord`、`appearance.compositing.isOpaqueSurface` 或 `content` 中除 `footerText` 外的开关会触发分帧增量重排；修改 `typography` 还会清空文本布局缓存。
- 修改 `performance.renderScale` 会重置 Metal 字形图集，其余颜色或效果开关仅影响后续帧渲染。

需要同时修改多项参数时，先在本地副本完成全部变更再一次性赋值：

```swift
var compact = LyricsConfiguration()
compact.typography.fontSize = 24
compact.layout.horizontalPadding = 16
compact.content.showsRomanization = false
compact.effects.isGlowEnabled = false
compact.performance.fpsCap = 60
```

完整源码定义见以下文件：

- [LyricsConfiguration.swift](../Sources/MelismaKit/Configuration/LyricsConfiguration.swift)
- [LyricsPalette.swift](../Sources/MelismaKit/Configuration/LyricsPalette.swift)
- [Motion.swift](../Sources/MelismaKit/Motion/Motion.swift)
