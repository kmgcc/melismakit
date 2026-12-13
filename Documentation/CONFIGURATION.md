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
| `overscan` | `Double` | `100` | 可见区域上、下各自提前准备歌词的距离（pt） |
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
| `isEmphasisEnabled` | `Bool` | `true` | 长音节重音缩放与上浮 |
| `groupsEmphasisByWord` | `Bool` | `true` | 按分词结果整词强调。关闭后独立判断原始时间片，持续至少 1 秒的字或字组才触发强调，不改变换行和扫色 |
| `glow` | `Bool` | `true` | 长音节重音辉光 |
| `glowExposure` | `Double` | `5.00` | 发光强度，范围 `0...6` |
| `glowRadiusScale` | `Double` | `1.00` | 扩散，范围 `0...3`。向下收紧，向上柔化并延伸，0 关闭辉光。 |
| `blur` | `Bool` | `true` | 非焦点行景深模糊 |
| `effects.blurRowStep` | `Double` | `1.25` | 每远离焦点一行增加的模糊半径，单位 pt |
| `bakesSettledBlur` | `Bool` | `true` | 稳定行复用已滤波的 GPU 纹理。关闭后每帧重算，便于对照画面和性能 |
| `effects.isInactiveRowScaleEnabled` | `Bool` | `true` | 播放时缩小非焦点行，焦点行保持原始字号；只改变字号，不影响非焦点行的明暗 |
| `effects.inactiveRowScale` | `Double` | `0.98` | 非焦点行相对焦点行的大小，范围 `0.80...1.0`；`1.0` 时两行同高 |
| `spring` | `Bool` | `true` | 使用弹簧滚动；关闭时直接定位 |

### 辉光曲线

扩散联动光源半径、核心过渡、衰减指数和扩散距离。默认 1× 对应 0.50 pt、3.00、2.60 和 120 pt。旧版 JSON 按实际扩散距离换算，原先独立调节的曲线形状只做近似还原。Swift 调用统一使用 `effects.glowRadiusScale`。

`configuration.glowIntensity(atDistance:)` 返回单个光源在指定距离（pt）的目标光强，供 Playground 绘制预览。渲染器拟合并归一化整条曲线。在支持读取背景的 Metal 共用画布上，亮色辉光先按背景亮度衰减，再以 Plus Lighter 合成，最后绘制歌词。透明图层由宿主混合，无法读取外部背景亮度。

### 位置弹簧

日常调优优先调节 `springDuration` 与 `springBounce`。当 `motion.dynamicSpringDuration` 为 `true`（默认）时，组件会根据主句间的停顿和前后切行间隔调整时长与阻尼。连续快句增加阻尼，时长最低为基准值的 82%，长停顿最高为 120%。仍受 0.2–1.5 秒范围约束。每行的缩放、焦点亮度和位移使用相同的起步时间和弹簧，清晰度从该行起步时开始恢复。需要完全控制物理参数时再设置 `customPositionSpring`。

`behavior.timing.backgroundYieldsToNextLine` 默认开启。附属伴唱可以在主句结束后继续唱，最迟在下一句取得焦点时开始退场，包含提前切行的时间。末句伴唱可以唱完。设为 `false` 后，重叠伴唱可保留本组焦点。独立对唱仍可同时高亮。

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `springDuration` | `Double` | `0.50` | 位置弹簧基准时长（秒） |
| `springBounce` | `Double` | `0.60` | 位置弹簧弹性系数 |
| `customPositionSpring` | `SpringParameters?` | `nil` | 底层弹簧参数覆盖；非 `nil` 时优先于前两项且不参与动态时长缩放 |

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
| `dynamicSpringDuration` | `true` | 按停顿与前后切行间隔调节弹簧时长和阻尼 |
| `focusInterludeSlot` | `true` | 间奏期间将已唱完的上一行向上推离焦点，让间奏点占据主焦点位（贴近 iOS Apple Music 风格） |
| `clickStagger` | `0.04` | 点击跳转时逐行级联启动间隔（秒） |
| `backgroundTransition` | `0.35` | 伴唱过渡基准（秒），展开用时 110% 并跟随较慢的主行弹簧，收拢用时 85%，淡出用时 60% |
| `resizeSpring` | `SpringParameters(mass: 1, damping: 22, stiffness: 120, soft: true)` | 尺寸变化重排时使用的临界阻尼弹簧 |
| `exitFade` | `0.15` | 行退场高亮淡出时长（秒） |
| `exitFadeDelay` | `0.08` | 从歌词开始退场到高亮开始淡出的延迟（秒，`0...2`） |
| `exitBlurDelay` | `0.2` | 从歌词开始退场到开始模糊的延迟（秒，`0...2`） |
| `catchUpMinimum` | `0.12` | 行尾高亮补齐最短时长（秒） |
| `catchUpMaximum` | `0.28` | 行尾高亮补齐最长时长（秒） |

`SpringParameters` 支持自定义 `mass`、`damping`、`stiffness`、`soft`（抑制过冲），并提供 `.position`、`.scale`、`.background`、`.nonBouncyPosition(from:)` 与 `.position(duration:bounce:)` 辅助构造。

## 4. 计时配置（`LyricsConfiguration.TimingBehavior`）

通过 `configuration.behavior.timing` 访问。以下时间均以秒计。

| 属性 | 默认值 | 说明 |
|---|---|---|
| `trackOffset` | `0` | 单曲校正。正值让行与词一起延后，负值提前 |
| `highlightAdvance` | `0` | 只调整主唱和伴唱的连续扫亮，范围为 ±2 秒。正值提前，负值延后 |
| `seekOffset` | `0` | 点击和长按回传原始行起点加此值，最早为 0 |
| `isLeadInEnabled` | `true` | 启用提前切行，关闭后仍可桥接短间隙 |
| `advanceStrategy` | `.adaptive` | 自适应模式会适度提前前两个词，保守模式只提前行 |
| `leadIn` | `0.6` | 紧邻切行最大提前量 |
| `nearSwitchGap` | `0.16` | 判定紧邻切行的间隙阈值 |
| `bridgeShortGap` | `1.0` | 桥接短行间空隙的最大阈值 |
| `highlightAnticipation` | `0.20` | 在词间空隙内适当推进，不整体移动扫亮时间 |
| `preservesCompletedParallelHighlight` | `true` | 同时演唱的句子结束后保留高亮至整组结束 |

预处理先按 `trackOffset` 平移行与词，再计算切行。整体偏移不修改点击落点。旧版 JSON 预设会自动合并两个偏移值。迁移旧 Swift 调用时，使用 `trackOffset = 原整体偏移 - 原视觉提前量`。例如原来延后 0.30 秒并提前 0.10 秒，现在只需填 0.20 秒。

当行已经激活时，`highlightAdvance = 0.10` 让扫亮相对默认效果提前 100 毫秒，不改变切行、上浮、辉光、离散高亮或整行高亮。提前量过大会使首字在激活时已部分亮起。自适应切行时，延后的扫亮会在退场窗口内加速补完，不推迟下一行。

开启自适应弹簧后，每行的逐字上浮、字母错峰与辉光起势采用切行时长变化量的一半，回落和辉光衰减采用完整变化量。换行后仍沿用各自的节奏。关闭弹簧、自适应或设置自定义位置弹簧时，逐字动画恢复原速。

提前切行后，上一行的普通上浮和强调上浮继续按播放时间运动，到末词结束时再一起回落。强调缩放和横向展开也按原节奏完成，高亮和辉光仍按退场配置淡出。暂停会停住上浮，跳转会按新位置重新采样。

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
configuration.behavior.timing.bridgeShortGap = 0.5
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
