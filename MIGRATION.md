# 从 0.5.2 升级到 1.0

这是一次源码不兼容的主版本升级。请先在独立分支迁移，保留原始歌词文件。旧的 SwiftPM 规则 `from: "0.5.2"` 不会自动升级到 1.0。完成迁移后，将版本规则改为 `from: "1.0.0"`。使用固定提交的项目需要手动更新依赖。最低要求：Swift 6.1 工具链、macOS 15 或 iOS / iPadOS 18，歌词显示需要 Metal。

## 1. 依赖和视图

删除 SwiftPM/Xcode 中的 `MelismaKitSwiftUI` 产物及源文件里的同名 import。只显示 TTML 歌词时只链接并导入 `MelismaKit`。`MelismaFormats` 负责其他歌词格式，`MelismaStage` 提供背景与歌词同画布的视图，均按需链接。不要添加内部目标 `MelismaTTML`。

原先传给 `MelismaKitViewRepresentable(view:)` 的原生视图，改用以下任一方式：

- 已有 SwiftUI 播放状态：`LyricsPlayer(document: document, time: seconds, isPlaying: isPlaying)`。
- 进度回调频繁，或需要显式控制 Seek 动画：长期持有 `LyricsController`，使用 `LyricsPlayer(controller: controller)`。切歌时 `install`，每次采样时 `synchronize`，不必让父级 SwiftUI 每帧刷新。
- AppKit / UIKit：继续挂载 `LyricsView(frame:)`；可以直接调用原生视图的方法，或通过 `view.attach(controller:)` 接入控制器。不要同时用两条路径提交时钟。

```swift
import MelismaKit
import SwiftUI

struct PlayerPanel: View {
    let controller: LyricsController
    let seek: (Double) -> Void

    var body: some View {
        LyricsPlayer(controller: controller)
            .onLineTap { event in seek(event.seekTime) }
    }
}
```

同一份文档可多处共享；同时显示的两个视图请使用两个控制器。完整示例见[歌词渲染指南](Documentation/LYRICS.md)、[播放器时钟与交互集成](Documentation/PLAYBACK_INTEGRATION.md)和[独立 Swift 6 客户端](Examples/ConsumerSmoke)。

## 2. 播放和回调

| 0.5.2 | 1.0 |
|---|---|
| `view.onSeek = { seconds in … }` | `view.onLineTap = { event in … }`；由宿主对 `event.seekTime` 执行 Seek，随后确认真实落点 |
| `event.text`、`event.sourceTime`（长按） | `event.group.main.text`、`event.seekTime`（含跳转偏移）；未偏移原始时间用 `event.group.main.range.start` |
| `view.contextMenuItems` | 原生 `view.contextMenuProvider` 接收 `LyricsMenuContext`；SwiftUI 用 `.contextMenuItems { context in … }`。点击空白处时 `context.group` 为 `nil` |
| `synchronize(time:playing:seek:motion:hostTime:)` | 加入 `rate:`（默认 1），倍速播放时每次采样和跳转都传入；旧的具名函数引用要更新 |
| `load`、`install` | 可在 `time:` 前加入音频总时长 `mediaDuration:`，迟到时再用 `setMediaDuration(_:)` |
| `diagnosticTimings` | 不再公开。用户数据读取 `document`，诊断显示用 `lastFrame` / `onFrame` |
| `LyricsError.invalidTTML` | `TTMLDecodingError`；异步请求同时处理任务取消；格式管线单独处理 `LyricsFormatError` |

```swift
// AppKit / UIKit。player 是宿主自己的播放引擎。
lyrics.onLineTap = { event in player.seek(to: event.seekTime) }
// 等播放器确认跳转后：
lyrics.synchronize(time: actualSeconds, playing: isPlaying,
                   rate: currentRate, seek: true, motion: .cascade)
```

## 3. 文档与本地缓存

| 0.5.2 | 1.0 |
|---|---|
| `LyricLine.id`、`LyricWord.id`、`LyricGroup.id` | `sourceID: String?`。来源可缺失或重复；不要强制解包或用作唯一 UI 键 |
| `LyricWord.obscene` | `isObscene` |
| `LyricsDocument.title` | 可选；显示用 `resolvedTitle` 或宿主回退标题 |
| `duration` | `mediaDuration` 可选，指音频时长；末句时间用 `lastKnownLyricTime`，判断尾奏用 `reliableLyricEndTime`。估算的末句标记 `isEndEstimated` |
| `TTMLTimingMode`、`timingMode` | `LyricsTimingMode`、`declaredTimingMode`（可选）以及计算所得 `effectiveTimingMode` |
| `diagnostics: [String]` | `[LyricsDiagnostic]`，读取 `severity`、`code`、`message`、`groupIndex` |

如果缓存了旧版 Codable 文档，请给缓存加 schema 版本，升级时从原始歌词重新解码；只保存了旧 JSON 的应用，应先用旧模型读取并按上表转换，不能直接删除唯一数据源。不要将 `LyricsFrame`、探针计数或图集状态作为持久化格式。

## 4. 样式与配置迁移表

下表左列是 `0.5.2` 的 `LyricsConfiguration` 字段；右列是从 `LyricsConfiguration()` 出发的新路径。当前默认值见[配置参考](Documentation/CONFIGURATION.md)。旧版没有统一的八组配置序列化格式；建议迁移用户明确设置的选项，其余采用新默认值。

| 旧字段 | 新路径或处置 |
|---|---|
| `fontName` / `fontNameCJK` / `fontSize` / `fontWeight` | `typography.fontFamily` / `cjkFontFamily` / `fontSize` / `fontWeight`。系统字体用 `nil`；旧浮点字重改为 `.semibold` 等语义值或 `.css(600)`，不要把旧小数直接传给 `.css` |
| `translationFontName` / `translationFontSize` / `translationFontWeight` | `typography.secondaryFontFamily` / `secondaryFontSize` / `secondaryFontWeight`；伴唱可单独配 `backgroundFont…` |
| `alignPosition` / `alignAnchor` / `alignOffset` | `layout.focusPosition` / `focusAnchor` / `focusOffset`，`LyricAlignment` 改为 `LyricsFocusAnchor` |
| `horizontalPadding` / `lineWrapping` / `interludeDotScale` | 移入 `layout`，同名 |
| `hidePassedLines` / `alwaysPostpositionBackground` | `layout.hidesPassedLines` / `layout.alwaysPostpositionsBackground` |
| `palette` / `backdropColor` / `blendOpacity` / `inactiveRowOpacity` | `appearance.palette` / `backdropColor` / `contentOpacity` / `inactiveRowOpacity`。色板可从 `.dark` / `.light` 修改，`translation` → `secondary`，`lineTimingSubInactive` → `lineTimingSecondary`，`LyricsColor.displayP3` → `usesDisplayP3` |
| `blendMode` / `channelBlend` | `appearance.compositing.surfaceBlendMode` / `channelBlend`；旧 `.automatic` 不再可用，默认 `.plusLighter` |
| `profile` / `surface` / `coverBlur*` / `fullscreen*` | 删除宿主特化开关；按需组合 `appearance.compositing.renderPass`（`.all` / `.base` / `.highlight`）、`isOpaqueSurface`、`effects.isGlowEnabled`，主题和布局由宿主控制 |
| `spring` / `springDuration` / `springBounce` / `positionSpring` | `motion.isSpringEnabled` / `springDuration` / `springBounce` / `customPositionSpring`；`SpringParameters.soft` → `isSoft` |
| `motion.focusInterludeSlot` | `motion.focusesInterludeSlot`；`dynamicSpringDuration`、`clickStagger`、`resizeSpring`、`backgroundTransition`、`exitFade`、`catchUpMinimum`、`catchUpMaximum` 留在 `motion` |
| `motion.blurRadius` / `maximumBlurRadius` / `blurTransition` | `effects.blurRadius` / `maxBlurRadius` / `blurTransition` |
| `blur` / `bakeSettledBlur` / `scale` | `effects.isBlurEnabled` / `bakesSettledBlur`（稳定行缓存）/ `isInactiveRowScaleEnabled` |
| `emphasis` / `glow` / `glowRadiusScale` | `effects.isEmphasisEnabled` / `isGlowEnabled` / `glowRadiusScale` |
| `highlightMode` / `wordFadeWidth` / `lineTimingOnly` | `effects.highlightMode` / `wordFadeWidth` / `forcesLineTiming` |
| `showTranslation` / `showRomanization` / `showRuby` | `content.showsTranslation` / `showsRomanization` / `showsRuby` |
| `translationLanguage` / `romanizationLanguage` | `content.preferredTranslationLanguage` / `preferredRomanizationLanguage`，不指定用 `nil` |
| `obscenity` / `maskCharacter` / `bottomText` | `content.obscenityFilter` / `obscenityMaskCharacter` / `footerText` |
| `timing.enabled` / `trackOffset` / `globalAdvance` | `behavior.timing.isLeadInEnabled` 和 `behavior.timing.trackOffset = 旧 trackOffset - 旧 globalAdvance`。开发中间版的 `visualAdvance` 同样折入偏移 |
| `timing.seekOffset` / `leadIn` / `nearSwitchGap` / `bridgeShortGap` | 移至 `behavior.timing`，同名；`motion.highlightAnticipation` 也移至此处 |
| `preserveCompletedHighlight` | `behavior.timing.preservesCompletedParallelHighlight` |
| `hoverBackground` / `tapHighlight` | `behavior.interaction.showsHoverBackground` / `showsTapHighlight` |
| `motion.pointerExitDelay` / `motion.browseResumeDelay` | 移至 `behavior.interaction`，同名；不自动回跟用 `nil` |
| `cacheBudgetBytes` / `overscan` / `renderScale` / `fpsCap` | 移至 `performance`，同名 |

## 5. 迁移验收

至少检查：暂停状态首次打开、异步切歌后旧请求晚到、变速播放与短距离跳转、长尾奏时长迟到、切换全屏后控制器重新挂载、减少动态效果开关、翻译/罗马音显隐，以及没有 Metal 设备时的降级提示。画面不同先比对新默认值，尤其是字号、焦点、扫亮宽度和调色板。
