# MelismaKit 1.0 Master Specification

> 状态：Approved（已定稿，作为后续模块 Spec 与实施计划的上层基准）  
> 目标版本：`1.0.0`（开发分支：`develop/1.0`，保持 `main` 停留在 `v0.5.2`）  
> 适用范围：MelismaKit 1.0 总体定位、模块与导出边界、统一命名规范、配置与默认效果契约、数据边界、原生实现策略、性能与宿主验收标准。  
> 本文刻意停留在总体架构与契约层，不提前锁死具体字段清单、默认数值或底层实现细节；各模块细化内容由后续 7 份专题 Spec 与 `PLAN.md` 承载。

---

## 1. 产品定位与核心原则

### 1.1 定位

**MelismaKit 1.0 — Native Music UI Toolkit for Apple Platforms.**

MelismaKit 从单一的原生歌词渲染组件升级为面向 **macOS 15+**、**iOS 18+ / iPadOS 18+** 的原生音乐界面组件库：以高帧率原生歌词渲染为核心，配套共享歌词数据模型、多格式歌词处理、原生 Metal 丝绸流体背景与原生播放控件，全部收拢在同一个 Swift Package 中按需引入。

### 1.2 核心原则

1. **宿主无关性**：MelismaKit 只提供通用能力与正交原语，不为 Muci、MeloX 或任何特定播放器的皮肤、窗口模式、音源策略写特化分支或保留宿主前缀符号。
2. **默认即精致**：不调整任何参数即可获得成熟、自然、可直接交付的视觉与动画效果；高级自定义能力渐进暴露，不构成普通接入者的心智负担。
3. **去特化但不削弱能力**：剥离宿主命名时，完整保留复杂视觉皮肤依赖的高级渲染能力（分层输出、混合模式、独立通道、不透明合成等），将其抽象为通用图形原语。
4. **原生质感优先**：对高帧率歌词渲染、Metal 背景与复杂形变/弹性播控动画，坚持原生底层实现（Core Text / Core Animation / Metal / AppKit / UIKit），外层提供简洁的 SwiftUI 封装。
5. **避免过度设计**：不为假想中的未来需求引入抽象层、协议或冗余小模块；充分复用已在宿主中验证过的算法、动画与解析能力。
6. **可测量的性能与视觉基线**：以同设备、同配置、可复现的基准测量代替空泛承诺，不以表面指标牺牲视觉，也不以视觉为由容忍明显资源浪费。
7. **人工审美最终验收**：默认参数、动画质感、背景观感与控件交互最终由维护者在 Playground 中亲自验收后冻结。

---

## 2. Package 产品、模块边界与共享数据模型

### 2.1 公开 Library Products

1.0 采用**单仓库、单 Swift Package、按需引入 Product** 的组织方式。原 `MelismaKitSwiftUI` 合并进 `MelismaKit`；所有带界面视图的模块统一同时提供原生 AppKit / UIKit 视图与声明式 SwiftUI 视图。

结合 SwiftPM 最小原型验证结果（见 2.2），1.0 对外暴露 **5 个职责清晰、互不强耦合的 Library Products**：

| Public Product | 平台与依赖 | 职责边界 |
|---|---|---|
| `MelismaModel` | macOS 15+ / iOS 18+<br>仅依赖 `Foundation` | 共享歌词数据模型（`LyricsDocument`、`LyricGroup`、`LyricLine`、`LyricWord`、`LyricRange`、`RubySyllable`、`LyricTextLayer`、`LyricsDiagnostic` 等 `Equatable, Hashable, Codable, Sendable` 值类型）、媒体时长/歌词时间语义与三态区间约定 |
| `MelismaKit` | macOS 15+ / iOS 18+<br>依赖 `MelismaModel` + 内部共享 `MelismaTTML` + 系统框架（Core Text / QuartzCore / Core Image / Accelerate / SwiftUI） | 原生歌词渲染引擎、时钟与时间线、AppKit / UIKit `LyricsView`、声明式 SwiftUI `LyricsPlayer` 与 `LyricsController`，开箱支持 TTML 解码 |
| `MelismaFormats` | macOS 15+ / iOS 18+<br>仅依赖 `Foundation`、`MelismaModel` 与内部共享 `MelismaTTML`（**零 UI / 渲染依赖**） | 歌词格式自动识别、多格式解析（TTML / LRC / LRC-A2 / YRC / QRC / LQE / LYS / LYL）、修复、清洗/推断、副轨合并与导出（1.0 优先 TTML / LRC / LRC-A2）及有损转换诊断 |
| `MelismaBackground` | macOS 15+ / iOS 18+<br>依赖 Metal / MetalKit / MPS / SwiftUI（**不依赖 `MelismaKit`**） | 原生 Metal **丝绸流体背景（Fluid Backdrop）**，支持封面输入、自定义色板、音频能量响应、切歌过渡与自动休眠，提供 AppKit / UIKit 与 SwiftUI 视图 |
| `MelismaControls` | macOS 15+ / iOS 18+<br>依赖 AppKit / UIKit / QuartzCore / SwiftUI（**零第三方依赖，不依赖 `MelismaKit` 与音频框架**） | 1.0 聚焦独立可组合的原生**播控三件套**（播放/暂停形变按钮、上一首/下一首接力动画按钮及三键组合容器）；纯状态驱动、默认纯符号无底衬 |

### 2.2 共享数据模型导出与 TTML 单一实现契约

经 Swift 6.4.2（Swift 5 / Swift 6 语言模式 + `-warnings-as-errors`）最小 SwiftPM 原型实测：

- **禁止依赖非正式的 `@_exported import`**。
- 单纯使用 `public import MelismaModel`（SE-0409）只能让类型合法出现在函数签名中，调用方仅 `import MelismaKit` 时无法直接命名或构造 `LyricsDocument`。
- **采用正式稳定的组合方案**：
  1. `MelismaModel` 独立为纯 `Foundation` 的公开 `.library` Product，供只需要歌词数据结构的工程（编辑器、CLI、工具）零负担独立引入。
  2. `MelismaKit` 与 `MelismaFormats` 内部使用 `public import MelismaModel`，并对核心模型类型提供显式 `public typealias`（如 `public typealias LyricsDocument = MelismaModel.LyricsDocument`）。
  3. 实测验证以下四种调用场景全部 0 error / 0 warning、类型完全同一、支持 `extension` 与点语法：
     - 仅引入并 `import MelismaKit`；
     - 仅引入并 `import MelismaFormats`；
     - 同时 `import MelismaKit` + `import MelismaFormats`（无需额外交代 `import MelismaModel`）；
     - 同时 `import MelismaModel` + `MelismaKit` + `MelismaFormats`。
- **TTML 解码器单一实现（已定案）**：全局只维护**唯一一份** TTML 解码实现，放置于内部纯 `Foundation` 共享 target（如 `MelismaTTML`，不作为公开 Product 暴露），由 `MelismaKit` 与 `MelismaFormats` 共同复用并透出。既保证只引入 `MelismaKit` 即可开箱解码 TTML，也保证 `MelismaFormats` 零 UI 依赖且全局零重复实现。

### 2.3 内部工具与 SwiftPM Product 边界

- 内部基准与诊断工具（`MelismaKitProbe`、`MelismaKitBench`、`MelismaKitParity`、`MelismaKitBenchCore`）仅保留为 `Package.swift` 中的 `executableTarget` / 内部 `target`，**不加入 `products` 列表**。
- 实测验证：移出 `products` 后，`swift package dump-package` 仅含显式声明的 Library Products，外部依赖包无法引用这些内部可执行产物（SwiftPM 直接拒绝），而仓库本地 `swift run` 依然正常工作。
- 跨平台 `MelismaPlayground` 采用仓库内**独立 Xcode 示例工程**（支持 macOS / iOS / iPadOS），通过本地包依赖接入根 Package，避免将示例 App 工程混入公开库产物。

### 2.4 模块依赖图

```mermaid
flowchart TB
    Model["MelismaModel (Pure Foundation)"]
    TTML["MelismaTTML (Internal Pure Foundation)"]
    Lyrics["MelismaKit (Lyrics Engine + AppKit/UIKit + SwiftUI)"]
    Formats["MelismaFormats (Parsers / Repair / Clean / Export)"]
    Background["MelismaBackground (Metal Fluid Backdrop + SwiftUI)"]
    Controls["MelismaControls (Transport Controls + SwiftUI)"]
    Playground["MelismaPlayground (Standalone Cross-Platform Example App)"]

    TTML --> Model
    Lyrics --> Model
    Lyrics --> TTML
    Formats --> Model
    Formats --> TTML
    Playground --> Model
    Playground --> Lyrics
    Playground --> Formats
    Playground --> Background
    Playground --> Controls
```

> 约束：`MelismaFormats`、`MelismaBackground`、`MelismaControls` 之间**互不依赖**，且均**不依赖 `MelismaKit` 渲染引擎**。

### 2.5 1.0 全家桶统一命名规范

1.0 不背负 0.5 兼容包袱，跨模块采用统一、简短、符合 Apple 原生框架习惯的命名规则：

- **去冗余前缀**：全库类型名不再重复冠以 `Melisma*` 前缀（Swift 模块本身即命名空间）。
- **SwiftUI 视图**：直接采用简洁领域名词，**不带 `View` 后缀**（对标 `Map`、`Chart`、`VideoPlayer`、`Button`），写进 SwiftUI `body` 自然直观。
- **AppKit / UIKit 原生视图**：统一采用 **`*View` 后缀**（对标 `MKMapView`、`MTKView`），一眼区分原生视图层。
- **配置结构体**：统一采用 Apple 标准 **`*Configuration` 后缀**；SwiftUI 构造参数名保持简洁。

| 模块 | SwiftUI 视图 | AppKit / UIKit 原生视图 | 核心控制 / 辅助类型 | 配置类型 |
|---|---|---|---|---|
| `MelismaModel` | — | — | `LyricsDocument`、`LyricGroup`、`LyricLine`、`LyricWord`、`LyricRange` | — |
| `MelismaKit` | `LyricsPlayer` | `LyricsView` | `LyricsController`、`TTMLDecoder` | `LyricsConfiguration` |
| `MelismaBackground` | `FluidBackdrop` | `FluidBackdropView` | `AudioEnergy` | `BackdropConfiguration` |
| `MelismaControls` | `TransportControls`<br>`PlayPauseButton`<br>`SkipButton` | `TransportControlsView`<br>`PlayPauseButtonView`<br>`SkipButtonView` | `ControlMetrics`、`ControlStyle` | `ControlConfiguration` |
| `MelismaFormats` | — | — | `LyricsParser`、`LyricsExporter`、`LyricsPipeline` | `LyricsRepairOptions`、`LyricsCleanOptions` |

### 2.6 1.0 明确不做（Non-Goals）

- **不做播放器业务**：不包含音频解码、`AVAudioEngine`、`MusicKit`、播放队列、资料库、持久化或网络歌词抓取。
- **不做 0.5 兼容垫片**：1.0 为清晰的主版本重构，不保留废弃转发属性与历史兼容开关。
- **不实现 Mesh Gradient**：`MelismaBackground` 专注打磨已实现的丝绸流体风格（Fluid Backdrop），Mesh Gradient **不纳入 1.0，也不作为 1.1 或未来版本的既定路线图**。
- **`MelismaControls` 1.0 不强塞滑块与跑马灯**：弹性进度条、音量滑块、专辑封面组件与文字跑马灯留作 `1.1+` 纯增量模块能力，避免未充分打磨的控件提前锁死 1.0 公开 API。
- **不混入无关大迁移**：Swift 6 严格并发全量迁移、评估下探系统版本（macOS 14 / iOS 17）、以及 ESLRC / ASS 等增量格式单独规划，不与 1.0 API 重构绑定。

---

## 3. 默认参数与配置设计契约

让普通开发者“几乎不改配置就能获得精致效果”，同时为高级定制保留充分自由，是 MelismaKit 1.0 最核心的产品契约。

### 3.1 默认效果契约

每个组件都必须提供完整、可直接上架的默认配置，而不是等待宿主补齐的半成品。默认效果必须满足：

- 歌词具备自然的逐字高亮、滚动节奏、弹簧回弹、长音重音表现、景深模糊与间奏动画。
- 字体、字号、字重、行距、水平边距与焦点位置具有清晰舒适的视觉层级。
- 具备良好的多语言字体回退能力，**不硬编码中文语言偏好（如 `"zh-Hans"`）或中文地区字体（如 `"PingFang SC"`）**。
- 合理适配浅色、深色及自定义背景，保证主行、副行、伴唱与底部文本的可读性。
- 根据实际可用空间自适应紧凑移动端、iPad 分屏、桌面窗口与全屏环境，不机械套用单一参数。
- 默认交互符合所在平台习惯（macOS 悬停/滚轮/右键，iOS / iPadOS 触控拖拽/惯性甩动/按压反馈/长按）。
- 默认性能配置（缓存、帧率、渲染倍率、休眠）适合长期日常使用，不要求宿主额外手工调优。
- **不依赖任何特定宿主提供的额外配置或外部覆盖即可正常工作**。

### 3.2 默认参数的确定流程

不得直接照搬旧库默认值，也不得凭空猜测新参数。默认参数必须在后续设计与实现阶段按以下 6 步确定（歌词、背景、播控均适用）：

1. 调查 Muci 与 MeloX 实际在线使用的歌词配置、动画参数与平台适配策略。
2. 提取其中经过真实听歌场景验证的优秀参数（例如 `MelismaBackground` 已调优固化的 `.standard` 视觉参数）。
3. 对照 Apple Music、AMLL 与 MelismaKit 当前实际视觉表现。
4. 明确区分三类值：**通用默认值**、**平台/尺寸自适应值**、**宿主自身的艺术化皮肤配置**。
5. 在 `MelismaPlayground` 中提供候选配置，进行实时对比与微调。
6. **由维护者亲自完成视觉验收并确认后，方可冻结 1.0 最终默认值。**

### 3.3 配置 API 设计原则

- **去宿主特化**：彻底移除 `LyricsSurfaceStyle` 皮肤枚举、8 个 `coverBlur*` / `fullscreen*` 开关（含死字段）、`LyricsProfile.currentPlayer` / `.upstream` 以及源码内所有 `KMGCCC_*` 调试环境变量；将其背后的分层输出、混合模式、通道混合、不透明合成等能力重构为正交的通用图形与行为原语。
- **结构清晰、渐进式组织**：以 `typography`、`layout`、`appearance`、`motion`、`effects`、`content`、`behavior`、`performance` 作为当前分组设计参考（具体分组数量与边界在 `Lyrics.md` 按实际语义定型，不为形式统一强行凑数）。
- **克制嵌套与命名**：避免过深嵌套、晦涩命名（如 `-1...1` 映射 CSS 字重）以及多个参数共同控制同一种行为；对外弹簧参数优先以感知时长 `duration` + 弹性 `bounce` 表达，物理参数仅作可选底层覆盖。
- **完整契约与边界处理**：每个参数明确记录作用、单位、默认值与有效范围；对非法值（如 NaN、负数、越界）、冲突配置及平台不支持能力给出确定且有文档说明的处理策略（钳制、优先级规则或显式平台隔离）。
- **常用与高级分层**：在文档与 Playground 中明确区分“常用外观/交互参数”与“高级渲染/合成/性能参数”。
- **按影响范围最小更新**：修改配置后仅触发必要更新（如改颜色、透明度或混合模式不得触发重新解析文档或全量文本重排）。
- **默认配置优先于预设数量**：1.0 集中打磨一套优秀的默认配置，不急于堆砌大量风格预设；若确有高价值预设，必须只是公开配置值的纯组合，渲染引擎内部严禁对预设名称编写特殊分支。

---

## 4. 歌词数据与格式转换契约

### 4.1 三层数据边界

MelismaKit 严格区分以下三类数据，职责不得混淆：

1. **原始歌词与源时间戳**：外部输入的原始文本/字节流及保留原始信息的解析结果。
2. **显式处理后的歌词文档**：经过调用者主动触发的修复、清洗或编辑后产出的 `LyricsDocument`。
3. **渲染呈现时间线**：歌词渲染引擎内部为了滚动提前量、时间补偿、短间隙桥接、间奏窗口等视觉体验派生出的内部呈现状态。

核心硬约束：
- **渲染器严禁反向修改调用者传入的 `LyricsDocument` 原始时间戳与内容**。
- `LyricsView` / `LyricsPlayer` 的点击跳转回传基于源时间与显式 `seekOffset` 计算，不与歌词整体偏移混为一谈。

### 4.2 `MelismaFormats` 四层管线与职责边界

所有格式处理围绕唯一的 `MelismaModel.LyricsDocument` 运行，彻底消除中间私有模型与“先序列化 TTML 再二次解析 XML”的无谓往返：

1. **解析（Parsers）**：字节编码探测 + 内容自动嗅探 + 8 种格式（TTML / LRC 含方括号逐词 / LRC-A2 / YRC / QRC / LYS / LYL / LQE）忠实解析；保留源时间戳、语言、声部及元数据（如 `[offset:]` 仅写入 `metadata` 而不改动原始时间戳），**默认不执行针对特定音乐平台的破坏性清洗规则**。
2. **修复（Repair）**：确定性的时间与结构规范化（可选应用 `[offset:]`、负/倒挂时间修正、重叠裁切、未闭合行结束时间补齐、独立背景行挂靠），保证任何文档都可安全送入渲染器。
3. **清洗与推断（Clean / Infer）**：全部作为显式可选处理器提供（合并后的制作人/版权行清洗、纯音乐占位检测与可选清空、逐行 LRC 长间奏防拉长截断、同时间戳双语行折叠、多歌手/括号角色推断），并提供 `.raw` / `.standard` / `.playback` 等清晰策略组合。
4. **副轨合并与导出（Merge & Export）**：支持独立翻译/罗马音轨容差匹配合并；1.0 优先保证 TTML / LRC / LRC-A2 导出能力，有损转换必须返回结构化诊断说明丢失信息，不要求 1.0 实现全格式无损往返。
- **存量代码迁移前置审查**：从 Muci 迁移现有多格式解析与 LRC 转换代码前，必须逐一核查其来源、许可证兼容性、宿主隐式依赖、边界条件及现有测试覆盖。

---

## 5. 各视觉模块架构与实现策略

### 5.1 `MelismaKit`（歌词渲染与双层接入）

- **双层接入**：同时提供声明式 SwiftUI `LyricsPlayer`（含可选的零父视图重绘 `LyricsController`）与底层 AppKit / UIKit `LyricsView`，共享同一套渲染引擎、时钟与状态机。
- **长时间纯音乐尾奏自动隐藏（1.0 核心能力）**：引擎基于真实媒体总时长（`mediaDuration`）与最后有效歌词可靠结束时间（含主行、末句伴唱与独立对唱）之差，自动识别较长无歌词尾奏；最后一句唱完后歌词整体上移出视口并淡出（不清空文档、不卸载视图、不影响外部背景与播控），支持用户手动浏览/Seek 回歌词区平滑恢复、宿主事后补充 `mediaDuration` 动态重算、以及仅在状态变化时触发的轻量尾奏/可见性事件；当媒体时长未知、最后一句结束时间不可靠或时间数据异常时绝不误触发。
- **明确的时间线阶段语义**：重构原模糊的 `endOfSong`，清晰区分前奏、歌词演唱中、歌中间奏、歌词已结束、长时间无歌词尾奏与媒体播放结束等状态。
- **时钟与回调**：统一使用媒体域秒（`Double`），保留 `LyricsClock` 内部预测与抗反向抖动；点击、长按、上下文菜单等交互回调必须携带完整的行上下文（行索引、行模型、源时间）。
- **跨平台一致**：同一公开 API 在 macOS、iOS、iPadOS 上语义一致，不允许静默失效；平台独有能力（如悬停指针抑制、macOS 图层混合模式）通过类型可用性或明确文档隔离。
- **内部代码结构**：在保持单向数据流与行为不变的前提下，按职责与平台合理拆分巨型单文件（如 `LyricsView`、原 `LayerRenderer`），提升可读性与双端维护性。

### 5.2 `MelismaBackground`（原生 Metal 丝绸流体背景）

- **1.0 范围**：聚焦本地已实现的原生 Metal 丝绸流体背景（Fluid Backdrop），重点打磨视觉质感、丝绸流动动画、封面取色、切歌平滑过渡、音频能量响应与低功耗性能。
- **输入与自定义**：在已有封面输入（`CGImage` / `NSImage` / `UIImage`）、音频能量与动画参数基础上，**补齐自定义色板输入能力**；提供 AppKit / UIKit 与 SwiftUI 一致接口。
- **架构演进克制**：保持接口整洁和自然演进空间即可，**不为假想中的多背景引擎提前设计抽象协议或注册框架**。
- **本地既有成果归档**：当前本地工作树已包含完整的 `Sources/MelismaBackground/` 与 20/20 通过的单元测试及已调优固化的 `.standard` 默认参数，须在 `develop/1.0` 起点先完整归档，再进入 `Background.md` 审视命名统一、自定义色板与 1.0 打磨项。

### 5.3 `MelismaControls`（原生播放控件）

- **1.0 收敛范围**：专注交付已验证高品质的**播控三件套**——播放/暂停形变按钮（`PlayPauseButton` / `PlayPauseButtonView`）、上一首/下一首接力动画按钮（`SkipButton` / `SkipButtonView`）以及三键组合容器（`TransportControls` / `TransportControlsView`）。默认**纯符号无底衬**，由宿主自行决定外框、悬浮背景或玻璃材质。弹性进度条、音量滑块与跑马灯等组件留待 `1.1+` 纯增量补充。
- **纯 Core Animation 原生底层**：所有三件套按钮的矢量图形、按压手势（含容差滑出取消）与动画均下沉至 AppKit / UIKit + Core Animation（`CAShapeLayer` + `CASpringAnimation` / 120 Hz `CAKeyframeAnimation` + `beginTime` 交接），脱离主线程提交至 Render Server，彻底免疫切歌/起播瞬间的卡顿；外层提供零动画 `@State` 的极薄 SwiftUI 桥接。
- **共享核心与零外部依赖**：macOS（统一 `isFlipped = true`）与 iOS 100% 共享 `CGPath` 符号路径、弹簧采样与状态转换逻辑，不维护三套实现，完全剥离第三方依赖且不依赖 `MelismaKit`。
- **交互鲁棒性与跨平台安全**：妥善处理动画进行中的连续点击、快速状态反转与中途接续，无跳帧、突变与闪烁；交互弹簧弹性克制（严防过度果冻感破坏打断重定向）；支持尺寸、着色、触控/触感反馈、指针交互及辅助功能；混合模式按平台安全实现，不在 iOS 依赖私有滤镜字符串。
- **零业务耦合**：控件只接收外部状态并发出交互事件，不持有播放器状态或音频引擎依赖。

---

## 6. `MelismaPlayground` 定位与要求

`MelismaPlayground` 是仓库内独立的跨平台原生示例 App（支持 macOS、iOS、iPadOS），兼具**能力展示、API 教学、模块调试、默认值人工验收与多组件联调**五重职责。界面设计须简洁、克制、符合 Apple 平台原生规范。

### 6.1 六个固定页面

| 页面 | 用途 |
|---|---|
| `Lyrics` | 实时调节歌词配置、切换内置/本地样本、对比候选默认配置 |
| `Background` | 调试丝绸流体背景、封面/自定义色板、音频能量与切歌过渡 |
| `Controls` | 测试各播放控件形变动画、连点反转、尺寸、色彩与辅助功能 |
| `Formats` | 导入、自动识别、解析、修复/清洗、预览诊断与导出歌词 |
| `Now Playing` | 组合歌词、背景与控件的完整播放页体验与联动验证 |
| `Performance` | 查看实时帧率、帧耗时、缓存命中与休眠状态统计 |

### 6.2 必须具备的核心能力

1. **实时调参**：调整参数立即生效，尽可能避免重载整首歌曲或中断当前动画。
2. **一键恢复默认值**。
3. **预设管理**：保存、导入、导出配置。
4. **对比模式**：对比不同候选配置以及重构前后的视觉与动画表现。
5. **一键复制 Swift 代码**：自动生成当前配置代码，默认仅输出与库默认值有差异的参数。
6. **真实播放测试**：支持导入本地音频、歌词与封面文件进行完整播放验证。
7. **完备内置样本**：覆盖逐字、逐行、逐行/逐字混合、对唱、伴唱、长音重音、Ruby 注音、多语翻译、罗马音、RTL / Emoji / 长词、歌中间奏、以及**长尾奏 / 短尾奏 / 无明确歌词结束时间**等典型样本，并支持一键跳转至歌词结束前后验收尾奏淡出。
8. **多尺寸预览**：预览不同窗口尺寸、手机/平板尺寸及显示比例。
9. **公开 API 检验原则**：正常演示与交互页面**尽可能只调用公开 API**，以此验证 API 的直观性与完备性；内部性能探针和诊断统计单独隔离。

---

## 7. 版本、分支、兼容性与许可证策略

- **保护 `0.5.x` 现有下游**：SwiftPM 中 `from: "0.5.x"` 等价于 `0.5.x ..< 1.0.0`。因此保持 `main` 上 `0.5.x` 稳定，不发布破坏性 `0.6.0`，现有接入方（如 MeloX）不会在例行更新依赖时被拉坏。
- **1.0 开发起点与分支**：保持 `main`（当前对齐 `origin/main` `ccd1362` / `v0.5.2`）不变；先基于当前本地工作树（含已完成的 `MelismaBackground` 丝绸流体背景及已通过回归测试的歌词调优改动）切出 `develop/1.0` 分支并归档初始基线提交，再进入 1.0 实施。
- **预发布与定稿**：模块验收后发布 `1.0.0-beta.x` / `1.0.0-rc.x`，经三方宿主实装与 Playground 人工审美验收通过并冻结 API 后，正式发布 `1.0.0`。
- **迁移与文档**：1.0 不设 0.5 兼容垫片，随正式版交付 `MIGRATION.md`（`0.5.x → 1.0.0` 对照表与迁移示例）、全量公开符号 DocC 注释以及中英文双语文档。
- **许可证**：仓库统一采用 **`AGPL-3.0-only`**，完整保留 `NOTICE` 中对 AMLL 上游衍生代码的版权与修改声明，并在文档显著位置明确提示。

---

## 8. 性能要求与多方验收体系

### 8.1 可测量的性能基线与对比规则

正式动代码前，在相同设备、系统、样本、分辨率与等效配置下锁定重构前基线，并在重构后逐项对照：

- **首帧加载耗时**（解码 + 首次布局 + 首帧提交）
- **稳态帧耗时及 P95 / P99 帧耗时**
- **实际帧率与掉帧情况**（含 120 Hz ProMotion 场景）
- **CPU 与 GPU 占用**
- **内存占用及长时间连续运行后的变化**（排查泄漏与缓存失控）
- **字形/布局缓存命中率**
- **暂停、隐藏、后台及空闲状态下的资源占用**

**自动化静态架构门禁**（在 `Validation.md` / `PLAN.md` 中脚本化落地并接入 CI）：
- 公开 API 与源码中零宿主泄漏符号（如 `KMGCCC_*`、`currentPlayer`、`coverBlur*`、`fullscreen*`）；
- `MelismaModel`、`MelismaTTML` 与 `MelismaFormats` 零 UI / 渲染框架 `import`（纯 `Foundation`）；
- 全局仅存在唯一一份 `TTMLDecoder` 实现；
- `Package.swift` 的公开 `products` 仅暴露 5 个既定 Library Products，不包含内部 CLI 工具。

设备覆盖要求：除 macOS 与 iOS Simulator 自动化测试外，正式发布前须包含**真实 Mac、iPhone 与 iPad** 的实机验证；若有无法取得的设备或系统组合，须在验收报告中明确记录覆盖限制。

### 8.2 状态更新与休眠契约

- 歌词与背景的高频渲染更新不得主动触发无关 SwiftUI 父视图树刷新。
- 普通时间推进不得重复比较完整 `LyricsDocument`、触发全量排版或重建原生视图。
- 播放暂停后，允许尚未结束的弹簧/淡出等动画自然收敛，且用户仍可正常滚动与交互；待动画收敛、无交互且无渲染需求后，自动停止渲染循环（`CADisplayLink` / `MTKView`）。
- 背景在播放暂停后是否继续柔和流动或自动休眠，支持通过配置控制。
- 视图隐藏、离窗与 App 进入后台时，正确休眠渲染循环并按需释放瞬态渲染资源。

### 8.3 三方宿主正式验收矩阵

| 验收宿主 | 验证重点 | 方式与边界 |
|---|---|---|
| **Muci** | 高级渲染、多视图切换、艺术化皮肤、双层封面模糊合成及现有功能完整无损覆盖 | 建立旧版配置 → 1.0 API 逐项映射表；允许经维护者确认的视觉改进，禁止未经确认改变现有皮肤表现 |
| **MeloX** | 标准歌词接入、iOS 实机性能、触控交互、移动端排版与默认效果 | 在**本地测试分支**独立验证，不要求上游仓库同步发版，不未经确认直接修改上游仓库 |
| **MelismaPlayground** | 极简接入体验、公开 API 完整性、默认值人工审美验收、各模块独立及组合性能 | 覆盖全部 6 个页面及 macOS / iOS / iPadOS 运行验证 |

---

## 9. 后续 Spec 体系与推进纪律

`specs/1.0/` 按以下顺序逐份编写与审阅。**每份 Spec 必须建立在已审定的上层设计之上；如在细化阶段发现前置设计存在问题，应显式提出修订建议并确认，不得在未说明的情况下私自更改已确认决策。**

```text
specs/1.0/
├── MASTER.md        # [当前] 总体定位、模块边界、契约与验收体系
├── Model.md         # 共享数据模型、模块导出细节、时间与元数据语义
├── Lyrics.md        # 歌词引擎 1.0 API、配置结构、SwiftUI 封装、内部拆分与 Muci 映射校验
├── Formats.md       # 多格式解析、修复、清洗、导出、转换诊断与存量代码迁移审查
├── Background.md    # Fluid Backdrop 1.0 API 审视、自定义色板补齐与休眠/性能契约
├── Controls.md      # 原生播放控件清单、Core Animation 共享架构、状态与交互规范
├── Playground.md    # 独立跨平台 Xcode 示例工程结构、6 页交互与对比/导出工具设计
├── Validation.md    # 性能基线采集方案、跨平台回归矩阵、实机与视觉验收清单
└── PLAN.md          # 最终实施计划、分支提交切分、风险与里程碑
```

推进纪律：
1. 本轮先完成并最终确认 `MASTER.md`。
2. 确认后进入 `Model.md`，逐份审阅直至 `Validation.md` 与 `PLAN.md` 全部定稿。
3. 正式开发前先归档本地基线并在 `develop/1.0` 锁定性能基准，随后按 `PLAN.md` 分模块开发、测试与人工视觉验收。
