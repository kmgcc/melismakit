# 变更记录

本项目的版本记录从 `0.2.0` 开始。格式参考 Keep a Changelog，版本号遵循语义化版本。

## [Unreleased]

### 新增

- `LyricsView` 新增 `visibleCanvasRect: CGRect?`（单位为点，视图坐标，默认 `nil`，行为不变）。视图大于宿主遮罩时，可只为可见矩形分配 `CAMetalLayer` drawable。排版、滚动、边缘羽化、进退场与命中测试仍按完整 `bounds` 计算；矩形逐帧变化时按步长扩大、静止后再收缩，不会逐帧重新分配。
- `LyricsView` 新增 `prefersCompactDrawable: Bool`（默认 `false`，画面不变）。开启后歌词 drawable 从 `.rgba16Float` 改为抖动后的 `.bgra8Unorm`（Display P3），占用减半；混合、模糊与辉光仍以 16 位浮点计算。iOS 模拟器等不支持在渲染 pass 内读取画布的环境会保持 16 位。
- `MelismaKit` 新增 `LyricsConfiguration.Motion.compactsInterludeSlot`（默认关闭）。Playground 将两项间奏设置合并为「间奏布局」三段式胶囊选择器，可选「下推后句」「上移前句」（默认）和「紧凑跟随」。紧凑模式下，句间三点最多占一行主歌词的高度，后续歌词同步上移填补多余留白。
- `MelismaControls` 支持键盘媒体键、控制中心、耳机线控等外部用户操作的按键反馈动画：
  - 新增 `ControlMotionConfiguration.animatesExternalStateChanges`（默认 `true`），SwiftUI `PlayPauseButton` / `TransportControls` 在外部变更 `isPlaying` 时默认播放形变交接动画，设为 `false` 可关闭。
  - 新增 `ControlStyle.showsExternalPressHighlight`（默认 `false`），与鼠标/触控按压高亮 `showsPressHighlight`（默认 `false`）解耦；外部反馈默认只播放按键本体动画，不闪烁圆形高亮层。
  - 新增 `ControlFeedbackEvent` 与 SwiftUI `.controlFeedback(_:)` 修饰符，以及原生 `PlayPauseButtonView.triggerPressFeedback(includesHighlight:)`、`SkipButtonView.triggerPressFeedback(includesHighlight:)` 与 `TransportControlsView.triggerFeedback(_:includesHighlight:)`；曲目自然播完自动切歌时不发送事件即可保持无切歌动画。

### 变更

- `LyricsView.releaseRenderingResources()` 现在同时释放图层持有的 drawable，画面随即变为透明；再次显示或恢复更新时自动恢复画布尺寸并补一帧。此前图层会一直保留屏幕大小的 drawable，需要宿主自行缩小 `drawableSize` 并提交透明帧；原有的宿主处理可以移除，保留也不影响恢复。`MelismaStage` 的共享画布不受影响。

- `MelismaBackground` 的宽幅高斯模糊由 `MPSImageGaussianBlur` 计算 pass 改为两次绘制 pass，画面与原来相差不超过 1/255。每帧都有计算 pass 时，驱动会额外常驻约 40 MB 缓冲；背景运行期间不再占用这部分内存。

### 修复

- `LyricsView` 设置 `visibleCanvasRect` 后调用 `releaseRenderingResources()`，裁切画布不再偶发残留数张 drawable。画布尺寸变化时，若上一帧尚未上屏，它会被提交到 Metal 回调线程上无人提交的隐式事务，图层因此一直被持有；现在先等上一帧完成再切换为随事务呈现，帧率与画面不变。

## [1.1.1] - 2026-12-16

### 修复

- 同行混排拉丁与 CJK 字体时，各字体 run 共享同一条基线，数字与汉字不再上下错位；主行、翻译、音译、Ruby 注音与逐字强调同步修正。

## [1.1.0] - 2026-12-15

### 新增

- 新增公共类型 `LyricsCueSheet`（`MelismaKit`）：可在任意线程同步构造的不可变、`Sendable`、`Equatable`、`Hashable` 歌词时间表。它复用原生渲染器的时间预处理、间奏标记和尾奏资格，提供显示组 `groups`、同索引原文 `sourceGroups`、间奏 `interludes`、有效媒体时长 `mediaDuration`、尾奏资格区间 `outroRange`，以及忽略视觉提前量的跳转时间 `seekTime(forGroup:)`。不创建视图、播放时钟或渲染资源。
- 时间表与 `LyricsView` 使用同一个 `LyricsConfiguration` 的时间与尾奏配置，不新增重复配置体系；`Documentation/LYRICS.md` 补充构造、显示时间与原始时间、跳转时间、间奏与尾奏、静态时间表与实时状态边界以及自定义渲染示例。
- 独立消费者工程新增 `LyricsCueSheet` 的 Swift 6 编译检查、后台构造测试和实际调用测试；`script/verify.sh` 在 macOS 与 iOS 模式运行消费者测试。

### 修复

- 源主行起点为 NaN 或无穷大时，`LyricsView.seekTime(forGroup:)` 不再返回错误的跳转目标，改为返回 `nil`；对应的点击、长按和菜单事件不再生成。

## [1.0.0] - 2026-12-14

### 1.0 核心架构与接口变更

- 破坏性变更：移除 `MelismaKitSwiftUI`。SwiftUI、AppKit、UIKit 共用 `MelismaKit`，原挂载层由 `LyricsPlayer` 和 `LyricsController` 替代。点击回调改用 `onLineTap`，长按事件使用 `group` 与 `seekTime`。
- 文档采用可选 `sourceID`、结构化诊断及独立的音频时长，配置划分为八组。TTML 解码错误类型改为 `TTMLDecodingError`。
- 公开库共六个：`MelismaKit`、`MelismaModel`、`MelismaFormats`、`MelismaBackground`、`MelismaControls` 和 `MelismaStage`。多格式管线提供解析、修复、清洗、合并与导出。`MelismaTTML` 为内部共享目标。
- 倍速播放请在每次 `synchronize` 时提供 `rate:`。补全音频时长可用 `setMediaDuration(_:)`。控制器重新挂载时恢复最近状态；同时显示多个画面请分别持有控制器。

### 修复与验证

- iOS 和 iPadOS 交由原生 `UIScrollView` 管理歌词拖动、惯性与上下边缘回弹。Metal 画布保持固定，手指离开后等惯性和回弹结束再开始计算恢复跟随的等待时间。
- iOS Playground 的 Now Playing 页可直接调整歌词参数和返回完整工作区。流动背景铺满屏幕，控件保留在安全区域内。
- 切换歌词视图时保留播放位置和倍速。暂停时拖动进度条可跳到新位置，切歌和跳转会结束 iOS 滚动惯性。音频时长晚到时，会重新计算没有结束时间的末句。
- 改善副轨时间与声部保留，补充格式转换时的信息损失提示。取消异步解析任务时，解析与清洗流程也会检查取消状态。
- 无歌词时 Stage 仍能更新背景。暂停时更换封面，淡入淡出会绘制到最后一帧。
- 字形绘制移出缓存锁，超长文本按图集容量调整掩膜分辨率。新增双端独立 Swift 6 客户端编译检查。

### 歌词动效与时序

- 新增默认开启的上下边缘透明度羽化。`effects.topEdgeFadeFraction` 和 `effects.bottomEdgeFadeFraction` 分别默认为歌词视图高度的 8% 和 14%，可独立调节至 0–50%。设为 0 关闭对应一边。
- 逐字上浮、强调和辉光随本行切换节奏调整。新增 `effects.groupsEmphasisByWord`，关闭后可按歌词原始时间片精确强调长音。
- 伴唱展开跟随主行的延迟和弹簧，进退场缩放幅度加大。
- 新增 `behavior.timing.backgroundYieldsToNextLine`，默认允许伴唱用完空档，在下一句切入时让位。伴唱退场向主歌词收拢，淡出先于收拢结束，缩放跟随主行弹簧。
- 缩放、焦点亮度和位移共用逐行弹簧节奏。自适应弹簧同时考虑停顿和相邻切行间隔，快句小幅提速并减少回弹，非焦点行默认缩放为 0.98。

- 强调辉光改用连续衰减曲线，保留发光强度和扩散两个参数，Playground 可实时预览曲线。共用画布上的亮色辉光按背景亮度减弱，再以 Plus Lighter 合成。

- 提前切行时，上一行的逐字上浮、强调缩放和横向展开继续按原词时间播放，高亮和辉光独立淡出。
- 合并歌词整体偏移和视觉提前量。0.5.2 调用请改用 `behavior.timing.trackOffset = 旧 trackOffset - 旧 globalAdvance`；开发中间版的 `visualAdvance` 在对应分组解码时折入偏移。
- 回跳到已唱过的歌词时，目标行先向下移动，下方各行按 `motion.clickStagger` 依次跟随。
- 逐字扫亮的渐变边缘对齐首字和末字，修正首字起亮偏迟的问题。新增 `behavior.timing.highlightAdvance`，默认 0 秒，仅调整连续扫亮的时间。

- 高亮淡出和模糊随歌词退场开始。可分别用 `motion.exitFadeDelay` 和 `motion.exitBlurDelay` 推迟起点，默认分别为 `0.08 s` 和 `0.2 s`。
- 长尾奏默认阈值 `behavior.outro.minimumDuration = 8` 秒。末行结束后默认额外停留 `behavior.outro.hideDelay = 1.8` 秒；上移弹簧 `motion.outroExitDuration` 默认 `1.2` 秒，淡出 `behavior.outro.fadeDuration` 默认 `0.8` 秒。

### 新增

- `LyricsConverter` 便利入口：支持 `String` 与 `Data` 同步/异步一步转换歌词格式，默认采用 `.standard` 预设（做结构与时序修复，不删减原始文本），并完整保留识别格式、管线报告与有损导出诊断。
- `MelismaStage` 声明式入口：`MelismaStage(document:time:isPlaying:mediaDuration:artwork:...)` 无需手动持有 `LyricsController` 即可在同一 Metal 画布渲染背景与歌词，且 `isPlaying` 同步驱动背景启停；`MelismaStageConfiguration` 补充 `Sendable` 一致性。
- `MelismaStage` 产物：流动背景与歌词共享一个 `CAMetalLayer` 与一条命令流。背景默认 1:2 重绘（60 fps 歌词对应 30 fps 背景，120 fps 对应 60 fps），`backdropFrameStride` 可调。
- `MelismaBackground.BackdropRenderPass`：把流动背景编码进外部命令缓冲与目标纹理，并复用缓存结果。
- `LyricsFrame` 增加 `gpuMilliseconds`、`drawCalls`、`glyphAtlasBytes`、`glyphAtlasPages`，可直接观察 GPU 耗时与图集占用。
- Playground 歌词页改用 `MelismaStage`，纯色背景仍走独立 `LyricsView`；顶部可切换背景帧率，HUD 增加 GPU 耗时、绘制调用与字形图集。

### 渲染与性能

- 渲染层换成单条 Metal 管线：字形掩膜进 `.r8Unorm` 图集实例化绘制，逐字扫光在着色器里解析合成，重音辉光通过多尺度滤波重建反平方衰减，可调整光源半径、扩散距离和曝光。
- 非焦点行的景深模糊逐行独立计算：半径大时降到 1/2 或 1/4 分辨率做可分离高斯（1/4 路径按 1/2、1/4 逐级降采样），取样点钳制在该行已写区域内，宽半径不再出现条纹。
- 新增 `effects.blurRowStep`（逐行模糊增量）、`effects.glowExposure`（发光强度）、`effects.glowRadiusScale`（扩散） 和 `effects.inactiveRowScale`（非焦点行缩小至焦点行的比例，`1.0` 时同高）；`maxBlurRadius` 上限提高到 64，`wordFadeWidth` 默认改为 `1.0`。
- 表面混色在线性光之外另按显示空间求值，与 Core Animation 的图层混色同构。
- 主线程负责时钟、弹簧、增量排版和场景快照；`nextDrawable()`、图集上传与命令编码都在独立渲染队列完成，GPU 落后时丢弃过时快照。
- `LyricsView` 底层改为透明底 `CAMetalLayer`，`snapshotImage(scale:)` 同步离屏导出歌词层与显式设置的底色，包含模糊与辉光，不含 Stage 背景。

### 移除

- 旧的图层树渲染器、实时 `CIGaussianBlur`、静止行模糊烘焙、`shouldRasterize` 防抖与 iOS `vImage` 模糊阶梯。`effects.bakesSettledBlur` 现在控制 Metal 稳定行复用。

## [0.5.2] - 2026-12-06

### 修复

- 副行（翻译与罗马音）在逐字与逐行歌词下统一遵循 `palette.translation`，避免不同歌词来源出现翻译透明度不一致。
- 回退跳转进已播放过的间奏时重置间奏时钟，确保三点呼吸与走动动画正常重放而不停滞。

## [0.5.1] - 2026-12-06

### 新增

- `LyricsTimingConfiguration.bridgeShortGap`：在相邻主歌词之间存在短停顿（可配置上限，最高 3.5 秒）时，延长前一行活跃区间至下一行开始，避免切换前原地缩小模糊，同时不改变逐字时间戳、也不吞并较长停顿与间奏。
- `LyricsMotionConfiguration.focusInterludeSlot`：启用后，歌中间奏会将已唱完的歌词行上推出焦点槽位，由间奏呼吸点占据顶部焦点位置，并在间奏结束至下一行开唱的过渡窗口保持平滑上移无回弹。

## [0.5.0] - 2026-12-06

这个版本把 macOS 与 iOS / iPadOS 合并为同一个跨平台 Swift Package，统一公共渲染核心，并集成面向移动端的渐进模糊、触控交互与渲染性能优化。

### 新增

- **统一支持 macOS 15 与 iOS 18 / iPadOS 18**：同一个 `MelismaKit` 与 `MelismaKitSwiftUI` 产物同时支持双端工程直接接入，不再因同名模块冲突而需要拷贝源码。
- `LyricsConfiguration.systemFontName`（`"system-ui"`）：支持在双端按字重解析系统字体（SF Pro）。
- `LyricsConfiguration.horizontalPadding` 与 `LyricsConfiguration.lineWrapping`（`.automatic` / `.natural` / `.balanced`）：支持显式左右留白与紧凑宽度自然换行。
- `LyricsConfiguration.inactiveRowOpacity` 与 `LyricsConfiguration.tapHighlight`：支持调节非当前行不透明度及点击/长按胶囊高亮反馈。
- `LyricsMotionConfiguration.dynamicSpringDuration` 与 `LyricsMotionConfiguration.browseResumeDelay`：按当前行实际显示行数动态调整位置弹簧时长，并支持配置手动浏览后的自动回位延时。
- `LyricsView.onUserScroll`（`LyricsScrollEvent`）与 `LyricsView.onLongPress`（`LyricsLongPressEvent`）：支持宿主联动手动滚动方向与自定义长按行为。
- iOS 端四档 `vImage` 渐进模糊阶梯（离主线程绘制字形快照并生成模糊阶梯）、规范 `1.0` 缩放对齐的模糊层、活跃行切入分步去模糊与热保留模糊阶梯（退场首帧即可开始虚化）。
- iOS Simulator CI 工作流与 iOS 端渲染/模糊回归测试。

### 变更

- 强调词上浮到达顶点后，在行播放期间温和回落至常规基线，不再滞留至整行结束后才下落；移除强调曲线的 32 点查表抖动。
- 点击跳转改为按方向双向级联，并在异步音频 Seek 产生小幅时间跳变时保留进行中的级联动画。
- 纯白字形在非扫亮边界状态走直绘 `CALayer` 快速路径，减少每帧 GPU 离屏遮罩 pass；行内共享渐变 `CGColor` 数组缓存。
- 仅高度变化（宽度不变）的布局更新不再触发文本重排。

### 修复

- 非当前行因 `LineLayers` 初始 `darkAlpha` 与烘焙状态判定竞态导致的随机明暗不一。
- `GroupLayers.setRasterized` 因初始 `CGFloat.nan` 导致首次光栅化缩放未生效。
- 仅改变可见性渐变（`alpha == 0` 淡入）时 iOS 显示循环被阻断，以及暂停态 Seek 后烘焙任务未完成前过早停止显示循环。

## [0.4.0] - 2026-12-05

这个版本重做了罗马音排版，并让宿主可以在歌词区域扩展右键菜单。

### 新增

- 位置弹簧优先使用 `springDuration` 与 `springBounce`，默认 `0.55` 与 `0.75`；`positionSpring` 保留为底层覆盖。
- `LyricsView.contextMenuItems`：宿主菜单项追加在右键菜单末尾，歌词列内任意位置都能打开，包括行间空白。
- `LyricsView.copyLyricsMenuTitle`：设置内置“复制歌词”项的标题。
- 切换翻译、罗马音或 Ruby 时，各词从原位置沿重排弹簧移到新位置；新出现的字形淡入，移除的字形原地淡出。

### 变更

- 罗马音音节与字逐个对齐：每个音节从自己那个字的左边起排，只在音节比字宽处拉开间距。换行只按歌词本身计算，开关罗马音保持原有换行；只有被音节撑出列宽的行才重新断行。
- 逐行歌词的罗马音作为整行副行显示，位于翻译之上。

### 修复

- 罗马音在设置了时间偏移时错位到相邻词。
- 跨多个字、或中间带空格的词丢失部分音节。
- 换行后的行首不再残留空白。

## [0.3.0] - 2026-11-02

这个版本把 MelismaKit 正式整理为独立的 macOS 歌词组件，并集中修复了增量安装与对唱间奏的行为。

### 新增

- 完整的接入、配置、架构、测试与贡献文档。
- `CHANGELOG.md`、Issue 模板与 PR 模板。
- 文档中明确区分展示时间偏移（`trackOffset`）与点击 Seek 偏移（`seekOffset`）。

### 变更

- 阶段性路线图、验证日志与行为踩坑记录已移出仓库；可复用的渲染契约并入架构文档，测试方法并入测试指南。
- 文档与示例使用 MelismaKit 的 API 与示例数据。
- README 的安装版本更新为 `0.3.0`。

### 修复

- 增量安装时保留已有歌词图层，切歌与重装过程保持连续画面。
- 对唱间奏标记与主行时间对齐。
- 行退场的高亮补齐在模糊返回前完成，最后一句保持亮度。
- 复用每个布局引擎的词分词器，减少进入重排时 NaturalLanguage 资源的重复初始化。

### 验证

- `swift build`（Debug/Release，warnings-as-errors）
- `swift test`
- `MelismaKitProbe` 真实规模冒烟
- `MelismaKitBench --verify-fixtures`
- `script/bench_gate.py`

## [0.2.2] - 2026-09-23

### 修复

- 将 parity 诊断从歌词渲染循环中移出，每帧路径只保留渲染工作。
- 减少播放期间模糊烘焙造成的卡顿。

## [0.2.1] - 2026-09-22

### 新增

- 静止行模糊烘焙：把静止行的模糊写入位图，render server 每帧直接复用。
- 离屏 bake/live 对照工具 `MelismaKitParity`。

### 性能

- 降低长时间播放时的合成开销，尤其是全屏与多行模糊场景。

## [0.2.0] - 2026-09-12

### 变更

- 包、产品与 target 正式更名为 `MelismaKit` / `MelismaKitSwiftUI`。
- 仓库从宿主项目中的实现抽取为独立 Swift Package，保留解码器、渲染器、测试、Demo 与 Probe。
- 增加独立构建、测试与基准入口。

### 新增

- `MelismaKitDemo` 的逐字、逐行、辉光、对唱/Ruby 与伴唱样本。
- `MelismaKitProbe` 确定性渲染与截图输出。
- 性能基准与合成 TTML 语料库。

### 文档

- 增加接入、许可证与源码溯源说明。
- 明确 AMLL 归属与 AGPL-3.0-only 分发方式。

[Unreleased]: https://github.com/kmgcc/melismakit/compare/v1.1.1...HEAD
[1.1.1]: https://github.com/kmgcc/melismakit/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/kmgcc/melismakit/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/kmgcc/melismakit/compare/v0.5.2...v1.0.0
[0.5.2]: https://github.com/kmgcc/melismakit/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/kmgcc/melismakit/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/kmgcc/melismakit/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/kmgcc/melismakit/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/kmgcc/melismakit/releases/tag/v0.3.0
[0.2.2]: https://github.com/kmgcc/melismakit/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/kmgcc/melismakit/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/kmgcc/melismakit/tree/v0.2.0