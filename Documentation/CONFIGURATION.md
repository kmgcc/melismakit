# 配置参考

`LyricsConfiguration` 是 `Equatable, Sendable` 值类型。赋值给 `LyricsView.configuration` 后，视图会按变更内容最小化地决定是否需要重新排版；仅修改颜色、透明度、混合模式、模糊或帧率上限时直接沿用现有文本布局。

## 1. 顶层配置

### 文本与字体

部分字体与交互默认值针对 macOS 和 iOS / iPadOS 做了平台适配，其余字段双端一致。使用 `LyricsConfiguration.systemFontName`（`"system-ui"`）可选用系统字体（SF Pro）。

| 属性 | 类型 | macOS 默认值 | iOS / iPadOS 默认值 | 说明 |
|---|---|---|---|---|
| `fontName` | `String` | `"Helvetica Neue"` | `"system-ui"` | 拉丁主字体家族名 |
| `fontNameCJK` | `String?` | `nil` | `"PingFang SC"` | 中日韩字体家族；`nil` 回退到系统字体 |
| `fontSize` | `Double` | `38` | `38` | 主歌词字号（point） |
| `fontWeight` | `Double` | `0.4` | `0.6` | 主歌词字重，范围 `-1...1`（映射到 CSS 权重 `fontWeight * 500 + 400`，`0.6` 为 Bold） |
| `translationFontName` | `String` | `"Helvetica Neue"` | `"system-ui"` | 拉丁翻译字体家族；为 `"system-ui"` 时 CJK 翻译沿用 `fontNameCJK` |
| `translationFontWeight` | `Double` | `0` | `0.2` | 翻译字重（`0.2` 为 Medium） |
| `translationFontSize` | `Double?` | `nil` | `nil` | 翻译字号；`nil` 时按主字号的 `0.55` 倍推导 |

### 内容与交互

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `showTranslation` | `Bool` | `true` | 显示翻译副行 |
| `showRomanization` | `Bool` | `true` | 显示罗马音副行 |
| `showRuby` | `Bool` | `true` | 显示日文 Ruby 注音 |
| `translationLanguage` | `String` | `"zh-Hans"` | 优先选择的翻译语言 |
| `romanizationLanguage` | `String` | `""` | 优先选择的罗马音语言；空字符串保留全部语言 |
| `obscenity` | `ObscenityMode` | `.disabled` | 敏感词遮蔽模式 |
| `maskCharacter` | `String` | `"*"` | 遮蔽使用的替换字符 |
| `lineTimingOnly` | `Bool` | `false` | 强制按行级计时呈现（忽略离散逐字高亮） |
| `preserveCompletedHighlight` | `Bool` | `true` | 并行前景行结束后保留高亮直至整组结束 |
| `alwaysPostpositionBackground` | `Bool` | `false` | 伴唱行始终排在主行之后 |
| `hoverBackground` | `Bool` | `false` | 鼠标悬停行显示背景高亮（macOS） |
| `tapHighlight` | `Bool` | macOS `false` / iOS `true` | 按下/点击歌词行时显示半透明圆角背景反馈 |
| `bottomText` | `String` | `""` | 歌词底部附加的单行文本；为空时隐藏 |

### 布局

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `horizontalPadding` | `Double?` | `nil` | 左右水平内边距（point）；`nil` 时在宽度 `<= 500pt` 下使用 `20pt`，更宽时使用 `max(10, fontSize)` |
| `lineWrapping` | `LyricsLineWrapping` | `.automatic` | 换行策略：`.automatic` 在紧凑宽度（`<= 500pt`）使用自然排版，在更宽画面使用均衡断行 |
| `alignPosition` | `Double` | `0.35` | 焦点行在视图高度中的相对位置（参考线位置，`0` 为顶部，`1` 为底部） |
| `alignOffset` | `Double` | `0` | 叠加在焦点几何后的固定偏移（point），不触发二次弹簧 |
| `alignAnchor` | `LyricAlignment` | `.center` | 焦点行贴合参考线的垂直锚点（`.top` / `.center` / `.bottom`） |
| `wordFadeWidth` | `Double` | `0.5` | 逐字扫亮边缘的柔化宽度 |
| `overscan` | `Double` | `300` | 视口外保留的布局与图层预渲染范围（point） |
| `hidePassedLines` | `Bool` | `false` | 播放时隐藏已经过去的行 |
| `interludeDotScale` | `Double` | `1.15` | 间奏三点指示器的相对直径倍率 |

**如何选择 `alignAnchor`（与 `alignPosition` 配合）**

`alignPosition` 决定视口中焦点参考线的高度，`alignAnchor` 决定焦点行的哪一条边贴在这条参考线上：

- **`.top`（顶部对齐）**：焦点行的顶边固定在参考线上，多行折行、译文或背景歌词展开时统一向下延伸。适合**大字号全屏布局**或**参考线靠上**（如 `alignPosition = 0.18`–`0.25`）的页面，可保证顶部留白与首行基线始终齐整，长句也不会往上顶入顶部遮罩。
- **`.center`（居中对齐，默认）**：焦点行的垂直中心对齐到参考线上，行高变化时向上下两侧均匀扩展。适合**窗口面板、移动播放页**或**参考线偏中**（如 `alignPosition = 0.28`–`0.45`）的布局，长短句都能落在视觉中央。
- **`.bottom`（底部对齐）**：焦点行的底边固定在参考线上，行高增加时向上延伸。适合**底部字幕条**或焦点贴近下沿的布局。

### 外观与动效开关

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `surface` | `LyricsSurfaceStyle` | `.window` | 表面合成风格 |
| `palette` | `LyricsPalette` | 见第 2 节 | 语义色调色板 |
| `backdropColor` | `LyricsColor?` | `nil` | 可选背景底色，合成在歌词通道之后 |
| `blendOpacity` | `Double` | `1` | 歌词通道整体透明度倍率（不影响遮罩 alpha） |
| `inactiveRowOpacity` | `Double` | `0.8` | 播放期间非焦点行的透明度倍率；使用 `.plusLighter` 等混合模式时可适当调低以拉出层次 |
| `blendMode` | `LyricsBlendMode` | `.automatic` | 整体墨水混合模式 |
| `channelBlend` | `LyricsChannelBlendConfiguration` | 全 `nil` | 按 `inactive` / `current` / `highlight` 通道单独覆盖混合模式 |
| `highlightMode` | `HighlightMode` | `.smooth` | `.smooth` 平滑扫亮或 `.discrete` 离散逐字 |
| `emphasis` | `Bool` | `true` | 长音节重音缩放与上浮 |
| `glow` | `Bool` | `true` | 长音节重音辉光 |
| `glowRadiusScale` | `Double` | `1` | 辉光半径倍率 |
| `glowSourceRadius` | `Double` | `2` | 有限光源半径，单位 pt，范围 `0.5...18` |
| `glowReach` | `Double` | `150` | 反平方余光的渐隐距离，单位 pt，范围 `16...200` |
| `glowExposure` | `Double` | `2.60` | 辉光强度，范围 `0...6` |
| `blur` | `Bool` | `true` | 非焦点行景深模糊 |
| `effects.blurRowStep` | `Double` | `1.25` | 每远离焦点一行增加的模糊半径，单位 pt |
| `bakesSettledBlur` | `Bool` | `true` | 稳定行复用已滤波的 GPU 纹理。关闭后每帧重算，便于对照画面和性能 |
| `effects.isInactiveRowScaleEnabled` | `Bool` | `true` | 播放时缩小非焦点行，焦点行保持原始字号；只改变字号，不影响非焦点行的明暗 |
| `effects.inactiveRowScale` | `Double` | `0.97` | 非焦点行相对焦点行的大小，范围 `0.80...1.0`；`1.0` 时两行同高 |
| `spring` | `Bool` | `true` | 使用弹簧滚动；关闭时直接定位 |

### 位置弹簧

日常调优优先调节 `springDuration` 与 `springBounce`。当 `motion.dynamicSpringDuration` 为 `true`（默认）时，组件会按当前活跃行的实际折行数微调弹簧时长（单行更轻快，多行更从容）。需要完全控制物理参数时再设置 `positionSpring`。

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `springDuration` | `Double` | `0.55` | 位置弹簧基准时长（秒） |
| `springBounce` | `Double` | `0.75` | 位置弹簧弹性系数 |
| `positionSpring` | `SpringParameters?` | `nil` | 底层弹簧参数覆盖；非 `nil` 时优先于前两项且不参与动态时长缩放 |

### 性能

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `cacheBudgetBytes` | `Int` | `6 * 1024 * 1024` | 字形缓存字节预算（默认 6 MB） |
| `renderScale` | `Double` | `1` | 相对屏幕 backing scale 的渲染比例，建议范围 `0.35...1` |
| `fpsCap` | `Int` | `0` | `CADisplayLink` 帧率上限；`0` 跟随设备原生刷新率 |

### 封面模糊与全屏合成

用于全屏封面模糊或双层歌词合成场景；常规窗口界面保持默认值即可。

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `coverBlurProfile` | `LyricsCoverBlurProfile` | `.lighter` | 封面模糊明暗通道 |
| `coverBlurRenderLayer` | `LyricsRenderLayer` | `.full` | 单层完整输出或拆分为 `.base` / `.highlight` 两层 |
| `coverBlurHideActiveMainLine` | `Bool` | `false` | `.base` 层隐藏当前主行，交由 `.highlight` 层绘制 |
| `coverBlurSuppressEmphasisGlow` | `Bool` | `false` | 封面模糊模式下关闭重音辉光 |
| `coverBlurGenericMode` | `Bool` | `false` | 启用通用封面模糊合成路径 |
| `fullscreenLyricDodgeMode` | `Bool` | `false` | 全屏避让实色合成模式 |
| `fullscreenAppleStyleMode` | `Bool` | `false` | 早期全屏模式的兼容字段（当前由 `surface` 控制） |
| `coverBlurThemeColor` | `LyricsColor?` | `nil` | 早期封面模糊的兼容字段（当前由 `surface` 与 `coverBlurProfile` 控制） |

## 2. 调色板

`LyricsPalette` 默认提供一套中性深色主题。颜色分量为 `0...1`，`LyricsColor` 支持 Display P3：

```swift
LyricsColor(0.95, 0.98, 1.0, alpha: 1, displayP3: true)
```

| 属性 | 默认值 | 用途 |
|---|---|---|
| `mainActive` | 白色 | 当前行与已点亮文字 |
| `mainInactive` | `0.42, 0.44, 0.49` | 非活跃主歌词 |
| `lineTimingInactive` | `0.42, 0.44, 0.49` | 行级计时文档中的非活跃文字 |
| `translation` | `0.48, 0.50, 0.55` | 翻译副行 |
| `lineTimingSubInactive` | `0.48, 0.50, 0.55` | 行级计时文档中的非活跃副行 |
| `backgroundActive` | `0.84, 0.84, 0.84` | 活跃伴唱行 |
| `backgroundInactive` | `0.38, 0.40, 0.44` | 非活跃伴唱行 |
| `backgroundKaraoke` | `0.90, 0.91, 0.93` | 伴唱逐字扫亮颜色 |
| `emphasisGlow` | 白色 | 重音辉光颜色 |
| `backgroundBaseOpacity` | `0.38` | 伴唱基础透明度 |
| `backgroundKaraokeOpacity` | `0.84` | 伴唱扫亮透明度 |

## 3. 动画配置（`LyricsMotionConfiguration`）

通过 `configuration.motion` 访问：

| 属性 | 默认值 | 说明 |
|---|---|---|
| `blurRadius` | `1.25` | 邻近非焦点行的基础模糊半径 |
| `maximumBlurRadius` | `4.5` | 远离焦点行的最大模糊半径上限 |
| `blurTransition` | `0.42` | 模糊渐入/渐出过渡时长（秒） |
| `pointerExitDelay` | `0.1` | 指针移出后恢复模糊的延迟（秒，macOS） |
| `browseResumeDelay` | `4.0` | 手动滚动停止后恢复自动跟随与模糊的等待时长（秒） |
| `dynamicSpringDuration` | `true` | 按当前活跃行折行数动态调节滚动弹簧时长 |
| `focusInterludeSlot` | `true` | 间奏期间将已唱完的上一行向上推离焦点，让间奏点占据主焦点位（贴近 iOS Apple Music 风格） |
| `clickStagger` | `0.04` | 点击跳转时逐行级联启动间隔（秒） |
| `backgroundTransition` | `0.35` | 伴唱行展开/收缩时长（秒） |
| `resizeSpring` | `SpringParameters(mass: 1, damping: 22, stiffness: 120, soft: true)` | 尺寸变化重排时使用的临界阻尼弹簧 |
| `exitFade` | `0.15` | 行退场高亮淡出时长（秒） |
| `exitFadeDelay` | `0.08` | 从歌词开始退场到高亮开始淡出的延迟（秒，`0...2`） |
| `exitBlurDelay` | `0.2` | 从歌词开始退场到开始模糊的延迟（秒，`0...2`） |
| `catchUpMinimum` | `0.12` | 行尾高亮补齐最短时长（秒） |
| `catchUpMaximum` | `0.28` | 行尾高亮补齐最长时长（秒） |
| `highlightAnticipation` | `0.12` | 词间标注空隙内的有界前向预测上限（秒） |

`SpringParameters` 支持自定义 `mass`、`damping`、`stiffness`、`soft`（抑制过冲），并提供 `.position`、`.scale`、`.background`、`.nonBouncyPosition(from:)` 与 `.position(duration:bounce:)` 辅助构造。

## 4. 计时配置（`LyricsTimingConfiguration`）

通过 `configuration.timing` 访问：

| 属性 | 默认值 | 说明 |
|---|---|---|
| `enabled` | `true` | 是否启用计时预处理；关闭后按原始时间轴呈现 |
| `trackOffset` | `0` | 展示时间校正（秒）；正值延迟歌词，负值提前 |
| `seekOffset` | `0` | 仅应用于 `onSeek` 回传时间的校正（秒） |
| `globalAdvance` | `0` | 从 `trackOffset` 中扣除的全局提前量；新接入建议只使用 `trackOffset` |
| `leadIn` | `0.6` | 相邻行切换提前量（秒） |
| `nearSwitchGap` | `0.16` | 判定“近切换”的间隙阈值（秒） |
| `bridgeShortGap` | `0` | 桥接短行间空隙的最大阈值（秒，上限 `3.5s`）；将上一行结束延长至下一行开始，即使 `enabled == false` 也生效，用于避免相邻行之间出现短暂空焦点闪烁 |

## 5. 通道混合（`LyricsChannelBlendConfiguration`）

```swift
configuration.channelBlend = .init(
    inactive: .normal,
    current: .normal,
    highlight: .plusLighter
)
```

- 全部为 `nil` 时沿用 `surface` 预设。
- 任一字段非 `nil` 时，其余 `nil` 通道使用 `.normal`。
- `LyricsBlendMode` 可选：`.automatic`、`.normal`、`.plusLighter`、`.plusDarker`。

## 6. 枚举与事件类型

### `LyricsSurfaceStyle`

| 值 | 说明 |
|---|---|
| `.window` | 默认透明表面，适合常规窗口与页面 |
| `.artisticFullscreen` | 实色全屏表面 |
| `.appleStyle` | Apple 风格全屏表面 |
| `.coverBlurLight` / `.coverBlurDark` | 封面模糊亮色/暗色合成表面 |
| `.coreReference` | 上游行为对照参考表面 |

### `LyricsProfile`

| 值 | 说明 |
|---|---|
| `.currentPlayer` | 默认预设：保留并行前景高亮、间奏前后过渡平滑、按 `browseResumeDelay` 自动恢复跟随 |
| `.upstream` | 贴近上游 AMLL 行为的时间线清理与间奏节奏（手动浏览后不自动回弹） |

### 其他常用枚举与事件结构体

| 类型 | 值 / 字段 | 说明 |
|---|---|---|
| `HighlightMode` | `.smooth` / `.discrete` | 平滑扫亮 / 离散逐字 |
| `LyricAlignment` | `.top` / `.center` / `.bottom` | 焦点行垂直锚点 |
| `LyricsLineWrapping` | `.automatic` / `.natural` / `.balanced` | 自动 / 自然换行 / 均衡断行 |
| `ObscenityMode` | `.disabled` / `.full` / `.partial` | 原样显示 / 全遮蔽 / 部分遮蔽 |
| `LyricsRenderLayer` | `.full` / `.base` / `.highlight` | 单层 / 双层封面模糊输出通道 |
| `LyricsCoverBlurProfile` | `.lighter` / `.darker` | 封面模糊明暗通道 |
| `TTMLTimingProfile` | `.amllAbsolute` / `.w3cRelative` | 媒体绝对时间 / W3C 父子相对时间 |
| `LyricsSeekMotion` | `.immediate` / `.cascade` / `.preview` | 跳转后的图层运动模式 |
| `LyricsScrollEvent` | `phase: LyricsScrollPhase`, `delta: Double`, `offset: Double` | `onUserScroll` 手动滚动事件（`.began` / `.changed` / `.ended`） |
| `LyricsLongPressEvent` | `groupIndex: Int`, `sourceTime: Double`, `text: String` | `onLongPress` 长按歌词行事件 |

## 7. 常用配置组合

### iOS 播放页（Apple Music 风格）

```swift
var configuration = LyricsConfiguration()
configuration.fontName = LyricsConfiguration.systemFontName
configuration.fontNameCJK = "PingFang SC"
configuration.fontSize = 32
configuration.fontWeight = 0.6
configuration.alignPosition = 0.28
configuration.horizontalPadding = 24
configuration.lineWrapping = .natural
configuration.palette.mainActive = .white
configuration.palette.mainInactive = LyricsColor(1, 1, 1, alpha: 0.45)
configuration.palette.translation = LyricsColor(1, 1, 1, alpha: 0.55)
configuration.inactiveRowOpacity = 0.85
configuration.motion.focusInterludeSlot = true
configuration.timing.bridgeShortGap = 0.5
```

### macOS 紧凑窗口面板

```swift
var configuration = LyricsConfiguration()
configuration.fontSize = 26
configuration.alignPosition = 0.30
configuration.showRuby = false
configuration.motion.blurRadius = 1.5
configuration.motion.maximumBlurRadius = 3
configuration.renderScale = 0.85
configuration.fpsCap = 60
```

### 全屏封面模糊

```swift
var configuration = LyricsConfiguration()
configuration.surface = .coverBlurDark
configuration.coverBlurProfile = .darker
configuration.coverBlurRenderLayer = .full
configuration.blendMode = .automatic
configuration.palette.mainActive = .white
configuration.palette.mainInactive = LyricsColor(1, 1, 1, alpha: 0.38)
configuration.fontSize = 54
configuration.alignPosition = 0.42
```

### 省电模式

```swift
var configuration = LyricsConfiguration()
configuration.blur = false
configuration.glow = false
configuration.emphasis = false
configuration.spring = false
configuration.renderScale = 0.7
configuration.fpsCap = 60
configuration.cacheBudgetBytes = 3 * 1024 * 1024
```

## 8. 配置变更与重排

- 修改字体、字号、字重、内容显隐开关、水平内边距、换行策略或 `wordFadeWidth` 会触发文本重排。
- 修改颜色、透明度、混合模式、模糊、辉光、弹簧或帧率上限时直接沿用现有布局。
- 需要同时修改多个字段时，先在局部 `var configuration = lyricsView.configuration` 上改完再一次性赋回，避免触发多次重排。
