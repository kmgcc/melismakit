[简体中文](CHANGELOG.md) | [English](Documentation/en/CHANGELOG.md)

# 变更记录

本项目的版本记录从 `0.2.0` 开始。格式参考 Keep a Changelog，版本号遵循语义化版本。

## [Unreleased]

### 新增

- 低电量模式默认关闭歌词行模糊与长音辉光，刷新率上限为 60 Hz；可在 `performance.lowPowerMode` 单独调整，不改变原配置。
- 开启「减少动态效果」时，歌词可原地淡出、换行再淡入；流体背景保留封面过渡，静止时不再采样音频或持续绘制。
- 歌词通过 `layout.horizontalAlignment` 可按折行左对齐、居中或右对齐。默认外观与对唱分列不变，Playground 可实时切换。

### 修复

- 修复 Xcode 构建整个包时，内部像素对比工具 `MelismaKitParity` 在 macOS 上入口冲突、在 iOS 上缺少入口的问题。六个公开库的接入方式不变。
- 在歌词行的圆角高亮框内，上下均分文字排版留白；不改变焦点锚点、命中区域或前奏间奏的占位。

### 变更

- iOS 主歌词和伴唱的默认字重从 `.semibold` 调整为 `.bold`，翻译和罗马音副行从 `.regular` 调整为 `.semibold`。macOS 默认字重不变；显式设置的字重仍然优先。

### 歌词格式

- 新增 `LyricsImporter`，支持明文 KRC、SPL、SRT 和 WebVTT。原有格式与错误枚举保持不变。支持 KRC 翻译与逐词音译、SPL 延迟首词和 WebVTT 行内时间戳；不解包受保护的二进制 KRC。

## [1.3.0] - 2026-12-28

### 新增

- **跨行括号转背景人声**：开启 `inferBracketBackground` 后，左右括号分处相邻两行的歌词会合并为一条背景行，挂到所伴随的主行下，并保留逐字时间与两行译文。该选项仍默认关闭。
- **三行歌词合并**：同一时间戳的原文、音译、译文三行会合并为一句，后两行顺序不限。仅用于中文、日文、韩文原文，普通的多人同唱保持原样。`LyricsCleanReport.foldedRomanizationLineCount` 记录合并的音译行数。
- **平台声明清理**：移除制作人员时，一并移除“本歌词由…AI生成”“歌词仅供参考”“10亿现金激励，千亿流量扶持！”“本歌曲来自〖网易音乐人〗”一类的声明，以及只写联系邮箱的行。
- **自定义清理规则**：`LyricsCreditRules` 可增加或排除制作人员关键词，并添加自定义声明文字与正则。通过 `LyricsCleanOptions.creditRules` 与 `LyricsTrackMergeOptions.creditRules` 设置。
- **`content` 结果枚举**：`LyricsPipelineResult` 与 `LyricsConversionResult` 新增 `content`，区分歌词、纯音乐占位和空结果，避免漏判占位歌词。原有的 `isInstrumentalPlaceholder` 保留。
- **隐私清单与 DocC / SPI 就绪**：六个公开模块均附带 `PrivacyInfo.xcprivacy`（声明不追踪、不采集数据、不调用 Required Reason API）与 `.docc` 文档目录，并在根目录提供 `.spi.yml` 以便 Swift Package Index 收录与构建文档。
- **确定性解析模糊测试与供应链静态检查**：在 `MelismaFormatsTests` 与 `MelismaTTMLTests` 中新增跨 8 种格式与 XML 变异的确定性模糊测试；`script/check-architecture.sh --strict` 同步校验零第三方依赖、零网络框架导入、Required Reason API、`PrivacyInfo.xcprivacy`、`.spi.yml` 与 GitHub Actions commit SHA 锁定。
- **单页官网与品牌图标**：新增基于 GitHub Pages 的静态单页项目主页与自动部署工作流，并将网页与应用图标更新为单字母 `M` 标识。

### 变更

- **统一 `GlyphAtlas` 计时接口**：`GlyphAtlas.drain(budget:)` 改用 `CACurrentMediaTime()` 替代 `ProcessInfo.processInfo.systemUptime`，与模块内其余计时路径保持一致并移除直接的 Required Reason API 调用。
- **默认保留延长音**：`fixOverlaps` 不再截短格式自带、延续到下一行的词尾，只处理行内重叠和估算的结尾。需要旧行为时设置 `LyricsRepairOptions.clipAuthoredTails = true`。
- **声部标签更少误删**：“主唱：…”“歌手甲：…”“和声：…”位于歌词之间时予以保留；位于片头、片尾，或与其他制作人员行相连时仍会移除。
- **按文本长度估算结尾**：没有结束时间的末行由固定 4 秒改为 2.5–8 秒，末词由固定 0.5 秒改为按音节估算、最长 3 秒，`fallbackLastWordDuration` 成为最短时长。间奏前的行也改按字数估算含空格的中日韩歌词，不再过早结束。

### 修复

- **附加轨道不再影响主歌词**：译文或音译无法解析时略去该轨道，并记入 `LyricsPipelineResult.skippedSideTracks`，不再抛出错误。
- **单词行保留逐字标记**：逐字 LRC 中只有一个词的行，以及括号拆出的单词伴唱，现在会逐字扫亮。没有明确结尾的行和逐行歌词不变。
- **异常时间戳不再使整首不可读**：晚于 100 小时的时间视为损坏，只丢弃对应的行，并计入 `LyricsRepairReport.droppedImplausibleLineCount`。导出极大的时间时不再写成 0。
- **同时开始的词不再丢失扫亮**：行内下一个词与当前词同时开始或更早开始时，`fixOverlaps` 不再把当前词截成零长度，而是保留原时长；部分重叠照旧裁剪。

## [1.2.0] - 2026-12-23

### 新增

- **可见区域按需画布**：视图超出遮罩范围时，支持只按可见矩形分配渲染画布，排版、滚动与交互仍基于完整视图；矩形变化时按步长扩容、静止后收缩，避免逐帧重建。
- **外部媒体控制反馈**：播放控件支持响应键盘媒体键、控制中心和耳机线控等外部操作的形变动画；外部按压高亮与指针高亮解耦且默认关闭，自然播完自动切歌不触发切歌动画。
- **间奏三档布局（默认「紧凑跟随」）**：Playground 提供「下推后句」「上移前句」「紧凑跟随」切换，默认最多保留一行主歌词高度，后续歌词同步上移填补多余留白，也可通过配置切回旧布局。

### 变更

- **歌词默认采用 8 位紧凑画布**：输出改为带抖动的 8 位 Display P3 格式，画布占用减半；内部混合、模糊与辉光仍保持 16 位浮点精度，也可切回 16 位输出（不支持片元回读的环境自动保持 16 位）。
- **背景模糊改用绘制管线**：流动背景的宽幅高斯模糊从计算 pass 改为两次绘制 pass，画质差异不超过 1/255，省去驱动为持续计算 pass 保留的约 40 MB 常驻缓冲。
- **释放资源时同步回收画布**：释放渲染资源时会一并释放歌词图层持有的画布（画面变为透明），恢复显示时自动重建并补一帧；共享画布舞台不受影响。

### 修复

- **消除背景渐变色带**：背景渲染与共享缓存改为 16 位浮点管线，并对整数输出格式改用 64×64 蓝噪声抖动，消除暗部色带并抑制颗粒感。
- **修复裁切画布释放后偶发残留**：切换画布尺寸前先等待上一帧完成，避免未上屏帧滞留在后台回调线程的隐式事务中导致图层无法回收。
- **验证脚本与测试稳定性**：修复验证脚本在 UTF-8 环境下失败步骤无法输出报告的问题，并稳定 3 个受排版时间预算影响的歌词测试。

### 文档

- 补充深色动态背景、浅色动态背景与纯色表面下的叠色混合模式选用建议。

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

[Unreleased]: https://github.com/kmgcc/melismakit/compare/v1.3.0...HEAD
[1.3.0]: https://github.com/kmgcc/melismakit/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/kmgcc/melismakit/compare/v1.1.1...v1.2.0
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