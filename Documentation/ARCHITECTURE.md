[简体中文](ARCHITECTURE.md) | [English](en/ARCHITECTURE.md)

# 架构

MelismaKit 是面向 macOS、iOS 和 iPadOS 的原生音乐界面工具包。核心歌词引擎把 TTML 歌词折叠成每帧一份不可变的绘制快照，交给一条共享的 Metal 管线绘制，同时把音频播放与时钟控制权保留给宿主。本文说明模块划分、数据流、渲染管线及关键状态契约。

## 1. 模块与产物

| Target / Product | 职责 |
|---|---|
| `MelismaModel` | TTML 对应的纯值模型（行、词、Ruby、翻译、罗马音、范围） |
| `MelismaTTML` | 内部目标，TTML 解码 |
| `MelismaKit` | 计时预处理、时间线、Core Text 排版、字形图集、Metal 渲染、动效、交互与公共 API |
| `MelismaBackground` | 独立的流动背景视图与可复用的 `BackdropRenderPass` |
| `MelismaStage` | 背景与歌词共享一个 `CAMetalLayer` 与一条命令流的合体舞台（支持声明式与控制器两种入口） |
| `MelismaFormats` | LRC / YRC / QRC / Lyricify / TTML 等格式的解析、修复、清洗、合并、导出与一步转换（`LyricsConverter`） |
| `MelismaControls` | 播放控制按钮 |
| `MelismaKitDemo` | macOS AppKit 示例应用，覆盖逐字、逐行、辉光、对唱/Ruby、伴唱样本 |
| `MelismaKitProbe` | 确定性渲染探针，输出帧耗时、缓存统计与离线截图 |
| `MelismaKitBench` | 装载与稳态帧耗时基准 CLI，支持 JSON 输出与语料库校验 |
| `MelismaKitBenchCore` | Bench / Probe 共用的基准测量与合成 TTML 生成器 |
| `MelismaKitParity` | 多轮渲染结果的像素一致性诊断工具 |
| `MelismaKitTests` | 覆盖 macOS 与 iOS 的 XCTest 单元与回归测试 |

依赖方向以 [Package.swift](../Package.swift) 为准。`MelismaKit`（含 SwiftUI）与 `MelismaFormats` 分别依赖 `MelismaModel` 和内部目标 `MelismaTTML`，二者互不依赖。`MelismaBackground` 与 `MelismaControls` 可独立使用。`MelismaStage` 只组合 `MelismaKit` 与 `MelismaBackground`。`script/check-architecture.sh --strict` 校验依赖、公开产物与测试入口。

### 1.x 兼容边界

公开产物仅限 `Package.swift` 中六个 `.library` 产品；`MelismaTTML`、Demo、Probe、Bench、Parity、Playground、测试、Fixtures 和 `specs/` 不属于第三方接入契约。1.x 以公开声明的 Swift 源码兼容为目标，不承诺二进制 ABI、逐帧像素或诊断指标稳定。完整范围、废弃流程、版本规则和发布步骤见 [API 稳定性与发布规范](API_STABILITY.md)。

## 2. 源码组织与数据流

`Sources/MelismaKit/` 按职责分为 `Configuration/`、`Timeline/`、`Motion/`、`Layout/`、`Rendering/`、`View/`、`SwiftUI/` 与 `Shaders/`。渲染侧的核心文件是 `GlyphCache.swift`、`GlyphAtlas.swift`、`LyricsScene.swift`、`LyricsRenderSnapshot.swift`、`LyricsMetalSurface.swift`、`RowBlurPool.swift`、`LyricsMetalRenderer.swift` 与 `MetalRenderQueue.swift`。

```text
TTML Data
  │
  ├─ TTMLDecoder
  │    ├─ XML 树与命名空间解析
  │    ├─ 时间解析（AMLL 绝对时间 / W3C 相对时间）
  │    ├─ 对唱、伴唱、Ruby、翻译、罗马音与元数据
  │    └─ LyricsDocument（Equatable, Codable, Sendable 值模型）
  │
  ├─ TimingPolicy
  │    └─ PreparedGroup / PreparedLine（提前量、重叠修正、短间隙桥接）
  │
  ├─ LyricsTimeline + LyricsClock
  │    └─ 播放集合、高亮集合、滚动焦点、间奏与预测时钟
  │
  ├─ TextLayoutEngine（Core Text）
  │    └─ 行、词、字形、Ruby、翻译、罗马音的几何与换行
  │
  └─ LyricsScene（GroupNode → LineNode → WordNode → GlyphNode）
       └─ LyricsRenderSnapshot（不可变绘制实例）
            ├─ GlyphAtlas 的 `.r8Unorm` 掩膜页
            └─ LyricsMetalRenderer → MetalRenderQueue（独立渲染队列）
```

### 解码与值模型

`TTMLDecoder` 为 `Sendable` 值类型。默认使用 `.absolute` 将 `begin` / `end` 按媒体绝对时间解析；`.w3cRelative` 支持父子相对时间。产物 `LyricsDocument` 及其子类型全部为值类型，可安全跨线程传递并在多个 `LyricsView` 间共享。

### 计时预处理与时间线

`TimingPolicy` 在不改写源文档时间的前提下生成渲染用的 `PreparedGroup`：

- 处理行首/词首提前量与相邻行近切换；
- 修正异常重叠与时间倒流；
- 计算并行前景与伴唱的有效时间区间及行尾补齐终点；
- 在配置 `behavior.timing.bridgeShortGap` 时桥接短行间空隙（上限 3.5 秒，即使 `isLeadInEnabled == false` 亦生效），避免相邻行间出现空焦点闪烁。

`LyricsTimeline` 基于预处理结果输出 `playing`、`highlighted`、`focus`、`interlude` 与 `phase`。`LyricsClock` 在两次宿主采样间按单调 `hostTime` 插值预测，确保播放进度连续推进，同时在暂停与 Seek 时保持精确。

`LyricsCueSheet` 直接复用 `TimingPolicy`、`LyricsTimeline` 与 `OutroController` 的同一套判定，提供不创建视图、时钟或渲染资源的只读时间快照；播放焦点、间奏动画与退场仍只由 `LyricsView` 维护。

### Core Text 排版

`TextLayoutEngine` 负责跨平台文本测量与换行：

- 字体解析与字体度量按 key 缓存；
- 独立解析拉丁与 CJK 字体和字重（`typography.fontFamily` 为 `nil` 时按系统策略选择）；
- 按 `lineWrapping`（`.automatic` / `.natural` / `.balanced`）与 `horizontalPadding` 进行换行，紧凑宽度优先自然排布，宽屏优先均衡断行；
- 统一处理 Ruby 注音、翻译、罗马音、长词、RTL 与 Emoji / 组合字符；
- 仅在视口与 `overscan` 范围内物化字形，尺寸变化时按帧预算增量重排。

## 3. 跨平台渲染管线

`Platform.swift` 定义了 `MelismaPlatformView`（macOS `NSView` / iOS `UIView`）与 `MelismaPlatformMenuItem`（macOS `NSMenuItem` / iOS `UIMenuElement`），让上层状态机与排版逻辑完全共享。场景模型与平台无关，按歌词结构组织：

```text
GroupNode
  ├─ main LineNode
  │    └─ WordNode
  │         └─ GlyphNode（每帧产出一份 GlyphVisual）
  └─ background LineNode（可选）
```

两个平台共用同一套着色器与渲染器：

| 渲染环节 | 实现 |
|---|---|
| 字形绘制 | Core Text 光栅化成 8 位单通道掩膜，按行装箱进 `.r8Unorm` 图集；按连续的图集页分批实例化绘制 |
| 逐字扫亮与墨水 | 片元着色器按 `smoothstep`（平滑）或 `step`（离散）解析合成两层墨色，并对歌词视口上下边缘应用独立不透明度羽化；颜色在构建实例时从 sRGB / Display P3 转到线性扩展 sRGB |
| 非焦点行景深模糊 | 逐行裁出字形和滤波边缘，复用稳定行结果，其他行做可分离高斯；半径大时降到 1/2 或 1/4 分辨率计算，合成时双线性放大，所有行在同一画布通道合成 |
| 长音重音辉光 | 局部多尺度滤波重建光晕，随后合成到画布 |
| 悬停底板与间奏三点 | 解析 SDF（圆角矩形、圆形），与歌词同一条命令流结束 |
| 平台交互 | macOS：鼠标悬停去模糊、滚轮浏览、右键菜单、浮层指针抑制；iOS：原生 `UIScrollView` 惯性滚动与回弹、点击圆角反馈、`UIContextMenuInteraction` / `onLongPress` |

## 4. 动效状态机

- **滚动弹簧**：默认按 `springDuration`、`springBounce` 与相邻主句的停顿和切行间隔调节时长（`motion.dynamicSpringDuration`）。每行的缩放和焦点亮度跟随位移弹簧。可通过 `customPositionSpring` 接管物理参数。
- **重音与辉光**：长音节按时间包络驱动上浮、缩放与辉光，退场时归零恢复恒等变换。
- **间奏呼吸**：`LyricsTimeline.interludeLayoutRows` 记录句间占位所对应的行组，三点淡出后仍保留占位到下一句开始。`LyricsView` 在 `motion.focusesInterludeSlot` 开启时默认启用 `motion.compactsInterludeSlot`，占位最多为一行主歌词的高度，两侧相邻行的位移弹簧同步启动。关闭 `compactsInterludeSlot` 则保留原行组高度。每帧根据上组底边与下组顶边的中点定位三点。详见[间奏布局](./CONFIGURATION.md#间奏布局)。
- **双向点击级联**：点击任意歌词行触发 `.cascade` 时，从首个可见行起按 `motion.clickStagger` 逐行跟进，向上跳转与向下跳转均保持连贯。

## 5. 线程模型与状态所有权

| 状态 | 所有者 |
|---|---|
| 文档、布局、图层、动画、滚动交互 | `LyricsView`（`@MainActor`） |
| 媒体时间、播放/暂停、Seek | 宿主应用 |
| 配置快照 | 宿主构造，`LyricsView` 持有当前值 |
| 解码文档缓存 | 宿主按需缓存（`LyricsDocument` 为 `Sendable` 值类型） |

- `LyricsView` 的全部访问在 `@MainActor`；文档、排版、弹簧与交互状态都在主线程，每帧只产出一份不可变快照。
- `TTMLDecoder.decodeAsync` 在独立后台任务中解码，返回 `Sendable` 文档后回到主线程安装。
- 自动播放时由 `GlyphAtlas` 后台任务处理缺失字形；手动步进可用每帧 1.5 ms 的软预算协助处理。单次字形任务不可抢占，这不是主线程硬上限，更不表示布局、纹理上传或 GPU 绘制能在这个时间内完成。
- `MetalRenderQueue` 在独立串行队列上获取 `nextDrawable()`、上传图集、编码命令缓冲并提交，稳态只保留最新待提交快照。窗口变形时同步呈现，释放时等待 GPU 完成。
- `LyricsMetalSurface` 负责图层绑定、截图与生命周期。图集重置会递增代次，旧快照和过期的光栅任务不能复用新页面。
- `BackdropRenderPass` 将主线程提交的封面、配置和能量作为一份输入读取，串行更新状态和纹理。共享画布在自动配色且启用加亮混合时使用白色歌词，显式配色优先。

## 6. 核心渲染契约

以下行为由回归测试持续保护，修改渲染器时需保持一致或同步更新测试：

- **并行前景**：同组并行演唱的前景行在整组结束前保持清晰高亮，顺序行按焦点切换淡出。
- **模糊过渡**：半径在 `effects.blurTransition` 内平滑过渡；悬停（macOS）与手动浏览解除模糊，恢复后平滑重回景深。
- **Seek 与级联**：`seek: true` 立即重算状态并取消旧弹簧；拖动进度条使用 `.immediate`，点击歌词行使用 `.cascade`。
- **遮罩单调性**：空格归入词间隙，遮罩控制点严格维持文本空间顺序，时间微幅抖动不导致高亮回跳。
- **伴唱展开**：高度与缩放由无过冲补间统一驱动，边缘贴合主行变换后的位置。
- **退场补齐与离散模式**：平滑模式在 `catchUpMinimum...catchUpMaximum` 内按实际单词遮罩终点收尾；离散模式跳过补齐，保留退场时刻的点亮状态后淡出。

上述契约由 `BehaviorRegressionTests`、`TimelineTests`、`MotionTests`、`LayoutTests`、`IncrementalInstallationTests`、`OutroControllerTests` 与 `IOSRenderingTests` 共同验证。

## 7. 关键设计取舍与演进

以下是 MelismaKit 架构定型过程中的几项核心取舍，方便维护者和贡献者在评估改动时理解约束来源：

- **从 Core Animation 图层树转向统一 Metal 管线（0.x → 1.0）**：早期版本依赖多层 `CALayer` 与 `CIGaussianBlur` / `vImage` 模糊，macOS 与 iOS 管线分叉大且高分屏合成开销偏高。1.0 改为单通道 `.r8Unorm` 字形图集与单一 Metal 管线，使双端共享着色器、排版与动效状态机。代价是失去无 Metal 环境的 CPU 绘制回退。
- **单画布舞台（`MelismaStage`）**：将 `BackdropRenderPass` 与歌词合成到同一个 `CAMetalLayer` 与命令缓冲中，一方面通过 `backdropFrameStride` 降低背景重绘频率，另一方面允许片元着色器在支持 framebuffer fetch 的 Apple GPU 上直接读取背景像素做显示空间混色，避开 iOS 双图层 `Plus Lighter` 合成失效的问题。代价是背景与歌词之间无法插入任意 SwiftUI 视图。
- **`LyricsController` 不采用 `ObservableObject` / `@Observable`**：播放时间每秒需要多次同步，若将其挂入 SwiftUI 状态树会反复触发父视图重算。控制器将时钟与文档更新直接写入底层 `LyricsView`，把 UI 刷新留给真正需要重绘的低频状态。
- **纯 Foundation 模型与格式层**：`MelismaModel` 与 `MelismaFormats` 刻意不引入 UI、Metal 或媒体框架，确保命令行工具、后台曲库任务和系统扩展可以独立链接。
- **显存与带宽收敛（1.2）**：歌词输出默认切换为带抖动的 8 位 Display P3 drawable（内部混合与模糊仍保持 16 位浮点），流动背景宽幅模糊从计算 pass 改为两次绘制 pass，在不增加明显观感差异的前提下降低常驻显存占用。
- **零第三方依赖与隐私边界**：全包仅链接 Apple 系统框架，不引入外部 SwiftPM 依赖，不发起网络请求或遥测，不直接调用 `ProcessInfo.systemUptime` 等 Required Reason API，六个公开模块均附带 `PrivacyInfo.xcprivacy`，并由 `script/check-architecture.sh --strict` 持续校验。
