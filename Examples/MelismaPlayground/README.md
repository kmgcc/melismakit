[简体中文](README.md) | [English](README.en.md)

# MelismaPlayground

面向 MelismaKit 1.x 六个公开模块（`MelismaModel`、`MelismaKit`、`MelismaFormats`、`MelismaBackground`、`MelismaControls`、`MelismaStage`）的跨平台 SwiftUI 实时调参与视觉验证应用，支持 macOS 15+、iOS 18+ 与 iPadOS 18+。

## 界面本地化

界面使用 Apple 原生 String Catalog（`Resources/Localizable.xcstrings`），内置简体中文与英文词条，随系统语言切换；默认演示曲目也会按系统语言选择。

调试时可在 Xcode Scheme 的 **Run → Arguments → Arguments Passed On Launch** 中加入参数强制指定语言：

- 英文：`-AppleLanguages (en)`
- 简体中文：`-AppleLanguages (zh-Hans)`

## 水平对齐

在 **歌词 → 布局 → 水平对齐** 切换左、中、右。选单人歌词，缩窄预览并打开译文，可对比长句的每个折行和短译文的位置。对唱文档保持原来的左右声部。

## 五个功能页面

1. **歌词（Lyrics）** — 实时调节 `LyricsConfiguration` 全部 8 组公开参数，包含候选预设对比、JSON 存取、仅输出差异项的 Swift 代码生成、视口尺寸模拟、表面混合模式（`Normal` / `Plus Lighter` / `Plus Darker` / 透明）、右键或长按行菜单（含译文/罗马音开关）、本地歌词/音频/封面导入，以及尾奏验证区（快速跳转、动态 `mediaDuration` 与实时尾奏状态）。
2. **格式（Formats）** — 默认自动识别；可手动指定 12 种输入（TTML、LRC、LRC-A2、YRC、QRC、LYS、LYL、LQE、明文 KRC、SPL、SRT、WebVTT），每种都有可运行的示例。SPL、仅含行时间的 KRC 在文本有歧义时请手动指定。导出仍为 TTML、LRC、LRC-A2 三种。另提供交互式修复/清洗开关、`isOpen` / `isEndEstimated` 审计检查器、无损/有损导出诊断，并可直接把转换结果送入歌词页播放。
3. **播控（Controls）** — `TransportControls`、`PlayPauseButton` 与 `SkipButton` 交互舞台，支持 `ControlMetrics`、`ControlBlendMode`、着色与外部媒体反馈测试、减弱动态效果覆写、100 ms 快速反转压力测试与 80 ms 主线程卡顿模拟。
4. **背景（Background）** — `MelismaBackdropView` 实时调色分级、4 组对比度封面预设（含纯白封面）、本地封面导入，以及四频段 `BackdropAudioEnergy` 测试（经 `audioEnergyProvider` 每帧采样）。
5. **正在播放（Now Playing）** — 组合 `MelismaStage` 单画布背景与歌词（或独立 `LyricsPlayer(controller:)`）、`TransportControls`、实时歌词参数面板、长按歌词预览卡片与 `onOutroStateChange` 尾奏呈现。

## 间奏布局

在歌词参数面板展开 **动效与弹簧 → 间奏布局**，通过三段胶囊选择器切换。在带译文的换行歌词后重播较长的纯音乐间奏，可以对比三种布局：

- **下推后句**：前句留在原位，间奏三点将后续歌词向下推开。
- **上移前句**：前句上移离开焦点槽位，后续歌词停在原位。
- **紧凑跟随**（默认）：三点最多占用一行普通主歌词高度，后续歌词同步上移填补多余留白。

胶囊选择器会同时更新 `focusesInterludeSlot` 与 `compactsInterludeSlot`。对应的 Swift 与 JSON 参数见 [配置参考](../../Documentation/CONFIGURATION.md#间奏布局)。

## 性能 HUD

点击左侧栏（页面列表下方）的 **Performance HUD** 开关，可在歌词舞台右下角叠加毛玻璃面板。

面板直接读取公开的 `LyricsFrame` 遥测流，展示帧率、CPU 耗时（末帧 / 均值 / P95 / 峰值）、GPU 整帧耗时、歌词绘制调用、字形图集与缓存占用/未命中、排版次数、可见与活跃行数、时间轴阶段、跟随状态与内容不透明度。景深模糊、稳定行复用、强调辉光、非焦点缩放、表面混合、渲染倍率、帧率上限、overscan 与尾奏自动隐藏等指标只在对应开关开启时显示。

## 测试歌曲文件夹格式

可通过 **导入 → 导入测试歌曲文件夹…**（或在 macOS 启动参数中传入 `--songs-dir <path>`）导入本地测试目录，每首曲目一个子目录：

```text
<TestSongsRoot>/
  01_Artist - Song A/
    audio.mp3          # .mp3 / .m4a / .flac / .wav / .aac / .aiff
    cover.jpg          # .jpg / .png / .webp / .heic
    lyrics.ttml        # .ttml / .lrc / .yrc / .qrc / .lys / .lyl / .lqe
  02_Artist - Song B/
    ...
```

## 打开与构建

在 Xcode 中打开 `MelismaPlayground.xcodeproj`，选择 `MelismaPlayground` Scheme 并在 **My Mac** 或任意 **iOS / iPadOS 18+ Simulator** 上运行。

命令行构建验证：

```bash
xcodebuild build \
  -project Examples/MelismaPlayground/MelismaPlayground.xcodeproj \
  -scheme MelismaPlayground \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO

xcodebuild build \
  -project Examples/MelismaPlayground/MelismaPlayground.xcodeproj \
  -scheme MelismaPlayground \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO
```
