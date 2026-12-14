# 配置参考 · 1.0

`LyricsConfiguration` 是值类型。先创建默认值，只修改关心的字段，再传给 `LyricsPlayer`、`MelismaStage` 或赋给 `LyricsView.configuration`。以下是初始化默认值，时长单位为秒，布局单位为点。`nil` 表示交给组件解析，具体含义见各项。旧项目请先读[迁移表](../MIGRATION.md)。

```swift
import MelismaKit

var style = LyricsConfiguration()
style.typography.fontWeight = .semibold
style.content.preferredTranslationLanguage = "zh-Hans"
style.layout.focusPosition = 0.35
style.behavior.interaction.browseResumeDelay = 3
style.performance.fpsCap = 60
```

## 1. 字体 `typography`

| 字段 | 默认值 | 行为 |
|---|---|---|
| `fontFamily`、`cjkFontFamily` | `nil` | 主行字体与 CJK 回退字体；不开硬编码字体名单 |
| `fontSize` | `nil` | 宽度 ≤ 500 时 30，500 < 宽度 < 900 时 36，其余 44；显式值限制在 10…160 |
| `fontWeight` | `nil` | 解析为 `.semibold` |
| `secondaryFontFamily`、`secondaryFontSize`、`secondaryFontWeight` | `nil` | 翻译与罗马音；字号默认 `max(8, 主字号 × 0.55)`，字重 `.regular` |
| `backgroundFontFamily`、`backgroundFontSize`、`backgroundFontWeight` | `nil` | 伴唱；字号默认 `max(10, 主字号 × 0.7)`，字重跟随主行 |

`LyricsFontWeight` 支持 `.ultraLight` 至 `.black` 的语义字重和 `.css(100...900)` 范围内的数值，如 `.css(550)`。静态字体只能落在已有字重档位。

## 2. 排版 `layout`

| 字段 | 默认值 | 行为 |
|---|---|---|
| `focusPosition` / `focusAnchor` / `focusOffset` | `nil` / `.top` / `64` | 相对位置默认 0.32，锚点支持 `.top`、`.center`、`.bottom`，偏移为点 |
| `horizontalPadding` | `nil` | 宽度 ≤ 500 时 20，否则取主字号与 10 中较大值 |
| `lineWrapping` | `.automatic` | 紧凑宽度按自然换行，宽屏按均衡换行；可选 `.natural` / `.balanced` |
| `hidesPassedLines` | `false` | 播放时隐藏已过行 |
| `alwaysPostpositionsBackground` | `true` | 伴唱置于主句之后 |
| `interludeDotScale` | `1.5` | 间奏点缩放 |

## 3. 外观 `appearance`

| 字段 | 默认值 | 行为 |
|---|---|---|
| `palette` | `nil` | 自适应；可固定为 `LyricsPalette.dark` / `.light` 后调整 |
| `backdropColor` | `nil` | 默认透明，非空时指定底色；不是 Stage 封面 |
| `contentOpacity` / `inactiveRowOpacity` | `0.8` / `0.8` | 整体与非焦点行不透明度 |
| `compositing.renderPass` | `.all` | `.base` / `.highlight` 用于分层；单视图保留 `.all` |
| `compositing.isOpaqueSurface` | `false` | 不透明表面的合成偏好 |
| `compositing.surfaceBlendMode` | `.plusLighter` | 表面混合；普通透明叠加可用 `.normal` |
| `compositing.channelBlend` | 三通道均 `nil` | `inactive`、`current`、`highlight` 为独立通道设置。并非所有呈现路径都支持背景取样，不要用截图代替真机混合验证 |

`LyricsColor` 用 RGBA 分量创建，如 `LyricsColor(1, 0.9, 0.7, alpha: 0.8, displayP3: true)`。色板有 `mainActive`、`mainInactive`、`lineTimingInactive`、`secondary`、`lineTimingSecondary`、`backgroundActive`、`backgroundInactive`、`backgroundKaraoke`、`emphasisGlow`、`footer` 和 `backgroundBaseOpacity`、`backgroundKaraokeOpacity`。

## 4. 动画 `motion`

| 字段 | 默认值 | 行为 |
|---|---|---|
| `isSpringEnabled` / `springDuration` / `springBounce` | `true` / `0.5` / `0.6` | 位置弹簧、基础时长和回弹 |
| `dynamicSpringDuration` / `customPositionSpring` | `true` / `nil` | 按相邻乐句节奏调整；显式物理参数会接管 |
| `resizeSpring` | 质量 1，阻尼 22，刚度 120，`isSoft: true` | 尺寸改变时的重排 |
| `clickStagger` / `backgroundTransition` | `0.04` / `0.35` | 点击级联的逐行间隔与伴唱过渡 |
| `focusesInterludeSlot` | `true` | 间奏点占据焦点位 |
| `exitFade` / `exitFadeDelay` / `exitBlurDelay` | `0.15` / `0.08` / `0.2` | 单行退出时高亮淡出时长、淡出延迟与模糊延迟 |
| `outroExitDuration` | `1.2` | 长尾奏整体上移的弹簧时长（0.2…1.5），不是末行的额外停留时间 |
| `catchUpMinimum` / `catchUpMaximum` | `0.12` / `0.28` | 扫亮退场补齐的时长范围 |

原生 `LyricsView.reduceMotionOverride` 默认 `nil`，跟随系统“减少动态效果”。仅在宿主已解析无障碍偏好时才覆盖。不要为了还原演示效果在生产中强制关闭。

## 5. 效果 `effects`

| 字段 | 默认值 | 行为 |
|---|---|---|
| `highlightMode` / `wordFadeWidth` | `.smooth` / `1.0` | 连续扫亮或 `.discrete` 分段点亮；渐变宽度 0.05…2 |
| `forcesLineTiming` | `false` | 忽略逐字时序，按行点亮 |
| `isBlurEnabled` / `blurRadius` / `blurRowStep` | `true` / `1.25` / `1.25` | 开关、基础半径、逐行增量 |
| `maxBlurRadius` / `blurTransition` | `4.5` / `0.42` | 最大半径（不低于基础值，上限 64）、过渡时长 |
| `bakesSettledBlur` | `true` | 允许复用稳定行的 Metal 模糊结果，不再使用旧图层烘焙 |
| `isInactiveRowScaleEnabled` / `inactiveRowScale` | `true` / `0.98` | 非焦点行比例 0.8…1 |
| `isEmphasisEnabled` / `groupsEmphasisByWord` | `true` / `true` | 长音强调；关闭后者按独立时间片计算 |
| `isGlowEnabled` / `glowRadiusScale` / `glowExposure` | `true` / `1` / `5` | 辉光开关、扩散、强度 |
| `topEdgeFadeFraction` / `bottomEdgeFadeFraction` | `0.08` / `0.14` | 从歌词视图上下边缘向内的透明度羽化范围（按视图高度占比，各限 0…0.5；设为 0 关闭对应一侧） |

## 6. 内容 `content`

| 字段 | 默认值 | 行为 |
|---|---|---|
| `showsTranslation` / `showsRomanization` / `showsRuby` | 均为 `true` | 翻译、罗马音和 Ruby 注音的独立开关 |
| `preferredTranslationLanguage` / `preferredRomanizationLanguage` | 均为 `nil` | 优先语言，不会生成不存在的副行 |
| `obscenityFilter` / `obscenityMaskCharacter` | `.disabled` / `"*"` | 对被标记的词可选 `.full` / `.partial` |
| `footerText` | `nil` | 宿主提供的页脚 |

若允许用户通过菜单切换副行，监听 `onRowVisibilityChange`，将结果写回宿主保存的配置，避免后续 SwiftUI 刷新覆盖选择。

## 7. 行为 `behavior`

| 字段 | 默认值 | 行为 |
|---|---|---|
| `timing.isLeadInEnabled` / `timing.advanceStrategy` | `true` / `.adaptive` | 预处理行首提前量；也可选 `.conservative` |
| `timing.trackOffset` | `0` | 整体歌词偏移 ±20 秒；正数推迟，负数提前 |
| `timing.highlightAdvance` | `0` | 只微调连续扫亮相位，正数提前，范围 ±2 秒；零表示采用内置校准，不是取消校准 |
| `timing.seekOffset` | `0` | 只调整点击与长按事件的跳转时间，范围 ±20 秒 |
| `timing.leadIn` / `timing.nearSwitchGap` | `0.6` / `0.16` | 提前量与近切换窗口 |
| `timing.bridgeShortGap` | `1` | 短间隙桥接上限 3.5 秒，即使关闭行首提前也生效 |
| `timing.backgroundYieldsToNextLine` / `timing.preservesCompletedParallelHighlight` | 均为 `true` | 伴唱给下一句让位，已唱完的并行前景保持高亮 |
| `timing.highlightAnticipation` | `0.2` | 词间空隙的前向预测上限 |
| `interaction.browseResumeDelay` | `4` | 手动浏览后的跟随恢复时间；`nil` 关闭自动回跟 |
| `interaction.pointerExitDelay` | `0.1` | macOS 指针移出后恢复模糊的延迟 |
| `interaction.showsHoverBackground` / `interaction.showsTapHighlight` | `false` / `nil` | 悬停背景与按压反馈；后者默认 iOS 开，macOS 关 |
| `outro.autoHide` / `outro.minimumDuration` | `true` / `8` | 有可靠歌词结束时间且音频尾奏达到阈值时可自动退场 |
| `outro.hideDelay` / `outro.fadeDuration` | `1.8` / `0.8` | 末行结束后额外停留与淡出时长，和 `motion.outroExitDuration` 分开调整 |

## 8. 性能 `performance`

| 字段 | 默认值 | 行为 |
|---|---|---|
| `cacheBudgetBytes` | `6 × 1024 × 1024` | CPU 字形缓存预算，不是 Metal 纹理或整进程内存上限 |
| `overscan` | `100` | 视口外的额外准备范围 |
| `renderScale` | `1` | 光栅倍率；降低后需检查小字清晰度 |
| `fpsCap` | `0` | 跟随设备能力；可设为 `60` 等上限，不保证稳定达到指定帧率 |

一次修改多个字段时建议先在本地副本完成，再统一赋值。字体、换行、语言等变化可能触发重新排版；正常播放只更新时钟，避免逐帧重装文档。

```swift
var compact = LyricsConfiguration()
compact.typography.fontSize = 24
compact.layout.horizontalPadding = 16
compact.content.showsRomanization = false
compact.effects.isGlowEnabled = false
compact.performance.fpsCap = 60
```

完整类型及参数范围以[配置实现](../Sources/MelismaKit/Configuration/LyricsConfiguration.swift)和[色板](../Sources/MelismaKit/Configuration/LyricsPalette.swift)为准。
