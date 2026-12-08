# MelismaKit 1.0 Implementation Plan

> 状态：Draft（待最终集中审阅后正式开工）  
> 上层基准：`MASTER.md`、`Model.md`、`Lyrics.md`、`Formats.md`、`Background.md`、`Controls.md`、`Playground.md`、`Validation.md`  
> 目标分支：`develop/1.0`（`main` 保持在干净的 `v0.5.2` / `ccd1362`）

---

## 1. 实际开发起点与代码资产处置总览

### 1.1 当前仓库起点（`develop/1.0`）

- **`main` 分支**：停留在 `ccd1362`（`v0.5.2` 维护线），保护现有 `from: "0.5.x"` 下游接入方不被破坏。
- **`develop/1.0` 分支**：
  - 基线提交 `362c19a` 已完整归档本地已通过测试的 `MelismaBackground` 丝绸流体背景（20/20 测试通过、`.standard` 默认值已固化）以及 10 个歌词调优文件（188/188 测试通过）；
  - 后续提交承载本套 9 份完整 `specs/1.0/` 设计与计划文档。

### 1.2 现有代码的复用、迁移、重构与删除清单

| 类别 | 目标 / 文件 | 处置策略 |
|---|---|---|
| **直接复用与打磨** | `Sources/MelismaBackground/*`、`Tests/MelismaBackgroundTests/*` | 保留全部 3-Pass Metal 管线、6 套丝绸构图与已固化 `.standard` 默认参数；按 `Background.md` 统一命名、补齐 `BackdropPalette` / `BackdropSource` / `BackdropController` 与测试 |
| **拆分重构** | `Sources/MelismaKit/{LyricsView,TextLayout,Motion,Timeline,TimingPolicy,Platform}.swift`（原 `LayerRenderer` 已由 `Rendering/` 下的 Metal 管线取代） | `Document` 核心模型迁入 `Sources/MelismaModel/`；`TTMLDecoder` 迁入 `Sources/MelismaTTML/`；渲染引擎按 `Lyrics.md` 第 8 节拆分为 `Configuration/`、`Timeline/`、`Motion/`、`Layout/`、`Rendering/`、`View/`、`SwiftUI/` |
| **从宿主审查迁移** | Muci 多格式解析器与 LRC 转换清洗服务 | 按 `Formats.md` 第 6 节审查后迁移至 `Sources/MelismaFormats/`，重构为直出 `MelismaModel.LyricsDocument`，补录 `NOTICE` 中 AMLL `packages/lyric` 声明，预编译全部热路径正则 |
| **从宿主审查迁移** | Muci 播控三件套（`AnimatedMediaControlButtons` / `MediaControlSymbolShapes`） | 按 `Controls.md` 迁移至 `Sources/MelismaControls/`，将 `PlayPause` 一并下沉为纯 Core Animation，剥离 `MotionKit` 依赖 |
| **新建** | `Sources/MelismaModel/`、`Sources/MelismaTTML/`、`Sources/MelismaFormats/`、`Sources/MelismaControls/`、`Examples/MelismaPlayground/`、`script/check-architecture.sh` | 按对应 Spec 全新落地 |
| **彻底删除** | `Sources/MelismaKitSwiftUI/`（并入 `MelismaKit`）、`Sources/MelismaKitDemo/`（由 `MelismaPlayground` 取代）、`Package.swift` 中 4 个 CLI 的 `.executable` product 导出、0.5 死字段 / 宿主特化字段 / `KMGCCC_*` 环境变量 | 随对应阶段干净移除，不留兼容垫片 |

---

## 2. 分阶段实施路线与任务依赖图

```mermaid
flowchart TB
    P0["Phase 0: 性能基线锁定 & 静态门禁脚本"]
    P1["Phase 1: MelismaModel + MelismaTTML + Package 骨架"]
    P2["Phase 2: MelismaKit 歌词引擎重构 + 尾奏隐藏 + SwiftUI"]
    P3["Phase 3: MelismaFormats 四层管线迁移与测试"]
    P4["Phase 4: MelismaPlayground 基础工程 + Human Gate #1"]
    P5A["Phase 5A: MelismaBackground 1.0 收口"]
    P5B["Phase 5B: MelismaControls 播控三件套"]
    P6["Phase 6: 完整 Playground 联调 + Human Gate #2 (冻结默认值)"]
    P7["Phase 7: Muci & MeloX 宿主实装验证 + 性能对照"]
    P8["Phase 8: Beta/RC、双语文档、MIGRATION 与 1.0.0 发布"]

    P0 --> P1
    P1 --> P2
    P1 --> P3
    P1 --> P5A
    P1 --> P5B
    P2 --> P4
    P3 --> P4
    P4 --> P6
    P5A --> P6
    P5B --> P6
    P6 --> P7
    P7 --> P8
```

> **并行开发规则**：Phase 1 合入 `develop/1.0` 后，`Phase 2 (Lyrics)`、`Phase 3 (Formats)`、`Phase 5A (Background)`、`Phase 5B (Controls)` **彼此零文件冲突**；如需多 Agent 并行推进，必须为每条任务线建立独立分支 + 独立 `git worktree`（如 `feat/1.0-lyrics`、`feat/1.0-formats`、`feat/1.0-background`、`feat/1.0-controls`），各线测试通过后再依次合回 `develop/1.0`，禁止多 Agent 同时写入同一工作目录。

---

## 3. 各阶段详细任务、目录与验收要求

### Phase 0：重构前基线锁定与静态门禁前置

- **目标**：在修改任何源码前锁定可复现基线，并落地自动化架构红线脚本。
- **任务**：
  1. 在 `develop/1.0` 基线 `362c19a` 上运行 `swift run -c release MelismaKitBench --scale 120`、`MelismaKitProbe` 与 `MelismaKitParity`，将基线数据与测试硬件/系统环境存档（不提交临时大截图，仅留存结构化基线摘要）。
  2. 编写 `script/check-architecture.sh`（覆盖 `Validation.md` 第 1 节全部 7 项静态规则，初期按已落地模块渐进开启，Phase 5 后全量严格模式）。
- **提交与验收**：`chore: add architecture check script and record 1.0 baseline`。

---

### Phase 1：`MelismaModel` + `MelismaTTML` + `Package.swift` 骨架

- **目标**：建立全库唯一的纯 `Foundation` 数据模型与 TTML 解码基础层，解锁所有上层模块开发。
- **涉及目录 / 文件**：
  - `Package.swift`：更新为 5 个公开 `.library` Products（`MelismaModel`、`MelismaKit`、`MelismaFormats`、`MelismaBackground`、`MelismaControls`），移除 `MelismaKitSwiftUI` 与 4 个 CLI 的 `.executable` product（保留内部 `executableTarget`）。
  - `Sources/MelismaModel/`：`LyricRange.swift`、`LyricWord.swift`、`LyricTextLayer.swift`、`LyricLine.swift`、`LyricGroup.swift`、`LyricsDocument.swift`、`LyricsDiagnostic.swift`、`LyricsMetadataKey.swift`。
  - `Sources/MelismaTTML/`：`TTMLDecoder.swift`、`TTMLTimingProfile.swift`、`TTMLDecoderOptions.swift`、`TTMLDecodingError.swift`（加入体积/嵌套深度/XXE 防护与 `decodeAsync` 取消检查、`<body dur>` 写入 `mediaDuration`）。
  - `Sources/MelismaKit/ModelExports.swift`（以 `public import` + `public typealias` 透出）。
  - `Tests/MelismaModelTests/`、`Tests/MelismaTTMLTests/`。
- **测试与验收**：
  - `MelismaModelTests` 全绿（三态 `LyricRange`、`mediaDuration` / `reliableLyricEndTime`、`LyricTextLayer` 单一事实源、便利构造器与 `Codable` / `Hashable`）；
  - `MelismaTTMLTests` 全绿（原 `DecoderTests` + `DecoderRobustnessTests` + 安全边界 + 取消测试）；
  - `Sources/MelismaModel/` 与 `Sources/MelismaTTML/` 静态检查纯 `Foundation`。
- **提交粒度**：分 2 个提交（`feat(model): extract MelismaModel and MelismaTTML foundation targets`、`test(model): add model invariants and TTML security tests`）。

---

### Phase 2：`MelismaKit` 核心歌词引擎重构与尾奏自动隐藏

- **目标**：完成核心歌词引擎去宿主化、8 组配置、内部按职责拆文件、长尾奏自动隐藏、跨平台交互统一与声明式 SwiftUI `LyricsPlayer` / `LyricsController`。
- **涉及目录 / 文件**：
  - 按 `Lyrics.md` 第 8 节重构 `Sources/MelismaKit/` 全部子目录（`Configuration/`、`Timeline/`、`Motion/`、`Layout/`、`Rendering/`、`View/`、`SwiftUI/`）；
  - 彻底删除 `Sources/MelismaKitSwiftUI/`、全部 0.5 死字段/宿主字段与 `KMGCCC_*` 环境变量；
  - 同步适配 `Sources/MelismaKitBenchCore/`、`MelismaKitBench/`、`MelismaKitProbe/`、`MelismaKitParity/` 到新公开 API；
  - 迁移并扩展 `Tests/MelismaKitTests/`。
- **关键子任务拆分（按顺序逐提交落地）**：
  1. `Configuration` & `LyricsPalette` 重构（8 组配置、标准 `LyricsFontWeight`、合法范围钳制、浅/深色自动回退、增量脏标记）；
  2. `Timeline` & `OutroController`（`LyricsPlaybackPhase` 取代 `endOfSong`、内部闭合 `ResolvedRange` 与 `isOpen` 只读兼容、确定性稳定运行时 ID、`OutroController` 状态机、`setMediaDuration`、`onOutroStateChange`）；
  3. 内部文件拆分与去宿主清理（`Layout/`、`Rendering/`、`View/` 按职责与双端拆分，删除 `KMGCCC_*`、`LyricsSurfaceStyle`、`LyricsProfile` 等）；
  4. 跨平台交互一致化（macOS `onUserScroll` 完整三相位 + `onLongPress` + 双端 `onLineTap` 与 `contextMenuProvider`）；
  5. 声明式 SwiftUI `LyricsPlayer` + 零重绘 `LyricsController`。
- **测试与验收**：
  - macOS `swift test --filter MelismaKitTests` + iOS Simulator `xcodebuild test` 全绿；
  - 覆盖 `Validation.md` 3.3 节全部 12 项尾奏用例、运行时 ID 稳定性与 SwiftUI 零父视图重绘测试；
  - 跑一轮 `MelismaKitBench` & `MelismaKitParity`，确认重构后无性能或渲染回退。

---

### Phase 3：`MelismaFormats` 四层管线迁移与测试

- **目标**：落地纯 `Foundation` 的多格式解析、修复、清洗、副轨合并与导出模块。
- **涉及目录 / 文件**：
  - `Sources/MelismaFormats/`（严格按 `Formats.md` 1.3 节目录结构，含 `ModelExports.swift`、`LyricsFormat.swift`、`LyricsTextDecoder.swift`、`LyricsFormatDetector.swift`、`Parsers/`、`Repair/`、`Clean/`、`Merge/`、`Exporters/`、`Pipeline/`）；
  - `Tests/MelismaFormatsTests/`（含跨模块导出编译测试）；
  - `NOTICE`（补录 AMLL `packages/lyric` 归属与修改声明）。
- **前置核查**：按 `Formats.md` 第 6 节逐项完成 Muci 存量代码剥离（去掉 `LDDC` 命名、`ParsedLyrics`、`actor` 单例、硬编码中文语言、预编译全部循环内 `NSRegularExpression`）。
- **测试与验收**：
  - `MelismaFormatsTests` 全部 7 组套件通过（含补齐的 `LYL` 解析、三态 `LyricRange` 末行未闭合保真、`[offset:]` 幂等、防误伤回归护栏、有损导出诊断）；
  - 独立下游 Package 跨模块编译测试（仅 `MelismaKit` / 仅 `MelismaFormats` / 双引 / 三引，Swift 5 & 6 + `-warnings-as-errors`）全绿。

---

### Phase 4：`MelismaPlayground` 提前建设 + 人工审美验收 #1（Human Gate #1）

- **目标**：**不等背景与播控收口就提前搭起 Playground**，尽早启动歌词默认参数与尾奏效果的实机人工调优。
- **涉及目录 / 文件**：
  - `Examples/MelismaPlayground/`（跨平台 Xcode 工程，支持 macOS / iOS / iPadOS）；
  - 先行落地 `Lyrics`、`Formats`、`Performance` 3 页 + 全局工具（设备尺寸模拟、预设 JSON 存取、一键复制最小差异 Swift 代码、一键恢复默认、尾奏快捷跳转条与全部内置样本）。
- **Human Gate #1（需要维护者亲自参与）**：
  - 在真实 Mac 与 iPhone / iPad 上试用 `Lyrics` 与 `Formats` 页，重点验收并拍板：
    - 候选默认字体层级、响应式字号/边距、浅/深色自动色板；
    - `springDuration` 与 `springBounce` 候选对比（如 `0.35 / 0.55 / 0.75`）；
    - 间奏三点倍率与槽位切换手感；
    - 长尾奏默认参数（`10s / 2s / 0.8s`）与手动浏览/Seek 恢复表现；
    - 确认任何需要回改 `Lyrics` 默认值或交互曲线的意见。

---

### Phase 5：`MelismaBackground` 1.0 收口 + `MelismaControls` 落地（可并行）

#### Phase 5A：`MelismaBackground` 1.0 收口
- **涉及目录 / 文件**：`Sources/MelismaBackground/`、`Tests/MelismaBackgroundTests/`。
- **任务**：
  1. 统一 1.0 公开命名（`MelismaBackdropView` → `FluidBackdrop`、`BackdropAudioEnergy` → `AudioEnergy`）；
  2. 新增 `BackdropColor`、`BackdropPalette`、`BackdropSource` 及色板纹理生成，支持封面 ↔ 色板 ↔ 色板平滑 crossfade；
  3. 新增零父视图重绘 `BackdropController` 与全字段合法范围钳制；
  4. 补充对应单元测试与 DocC 注释。
- **验收**：既有 20 项 + 新增全部测试在 macOS 与 iOS Simulator 通过。

#### Phase 5B：`MelismaControls` 播控三件套落地
- **涉及目录 / 文件**：`Sources/MelismaControls/`、`Tests/MelismaControlsTests/`（按 `Controls.md` 3.1 节目录结构）。
- **任务**：
  1. 迁移并跨平台化共享 `CGPath` 矢量符号与零依赖解析弹簧 `ControlSpring`；
  2. 实现跨平台按压基类 `ControlButtonView`（8pt slop、取消、辅助功能）、纯 Core Animation `PlayPauseButtonView`（含 40ms `beginTime` 双层交接）、`SkipButtonView`（120 Hz 三箭头接力）、`TransportControlsView`；
  3. 落实 `Controls.md` 第 5 节跨平台安全混合模式（零 iOS 私有 `CAFilter` 字符串）；
  4. 提供零动画 `@State` SwiftUI 薄封装：`PlayPauseButton`、`SkipButton`、`TransportControls`。
- **验收**：`MelismaControlsTests` 全绿，macOS 与 iOS Simulator 编译零警告，静态检查零跨模块与私有滤镜违规。

---

### Phase 6：完整 Playground 联调 + 人工审美验收 #2（Human Gate #2 — 冻结默认值）

- **目标**：补齐 `MelismaPlayground` 剩余 3 页（`Background`、`Controls`、`Now Playing`），移除旧 `Sources/MelismaKitDemo/`，完成全部组件组合验收并**冻结 1.0 默认参数**。
- **Human Gate #2（需要维护者亲自参与）**：
  - 在真实 Mac、iPhone 与 iPad 上走完 `Validation.md` 5.3 节全部 8 项人工审美签字清单：
    - 最终冻结 `LyricsConfiguration()`、`BackdropConfiguration.standard`、`ControlConfiguration()` 全部默认数值；
    - 验收 `Now Playing` 三模块组合（封面/色板切换 + 歌词尾奏隐藏联动 + 播控高频连点零掉帧）；
    - 验收 `Performance` 页父视图零重绘计数器与休眠停帧表现。

---

### Phase 7：三方宿主实装验证与性能基线对照

- **任务**：
  1. **Muci 实装验证**：
     - 在 Muci 独立联调分支接入 `MelismaKit` 1.0（本地 path 指向 `develop/1.0`）；
     - 按 `Lyrics.md` 9.1 节更新 `NativeLyricsConfigurationMapper` 与 `NativeLyricsSurface`，验证窗口、全屏、艺术化皮肤、双层封面模糊 100% 无损覆盖；
     - 接入 `MelismaFormats` 替换旧 `LyricsTTMLConverter` / `LRCConverterService` / `sanitizeTTML`；
     - 接入 `MelismaBackground` 与 `MelismaControls` 验证全屏与播控表现。
  2. **MeloX 本地分支验证**：
     - 在本地 MeloX 仓库创建独立临时测试分支（**绝不推送、不修改上游仓库**），用 1.0 `LyricsPlayer` / `LyricsController` 替换原自写桥接，验证 iOS 实机/模拟器 120 Hz 流畅度、窄屏换行、长按分享与滚动藏底栏。
  3. **性能对照验收**：
     - 按 `Validation.md` 第 4 节在同设备、同样本、同配置下重跑 `MelismaKitBench`、Instruments 与 5 分钟长跑测试，输出「Phase 0 基线 vs 1.0」对照报告。
- **Human Gate #3（需要维护者亲自参与）**：
  - 亲自实测 Muci 各皮肤与 MeloX 本地测试分支，确认无未经许可的视觉变化，签字放行进入 RC。

---

### Phase 8：Beta / RC、完整双语文档与 `1.0.0` 正式发布

- **任务**：
  1. 打预发布标签 **`v1.0.0-beta.1`** → 收敛细节后打 **`v1.0.0-rc.1`**（冻结全部公开 API 签名）；
  2. 完成发布文档全量更新：
     - 中英文双语 `README.md` 与 `README-EN.md`；
     - `MIGRATION.md`（`0.5.x → 1.0.0` 完整对照表与 SwiftUI / AppKit / UIKit 迁移示例）；
     - 同步更新 `Documentation/`（接入、配置、架构、格式、背景、控件、性能、测试）与全量公开符号 DocC `///` 注释；
     - 更新 `CHANGELOG.md`（补齐 `0.5.x` 对比链接 + 完整 `1.0.0` 变更记录）与 `NOTICE`；
  3. 决定 `specs/1.0/` 处理方式（归档保留或移出公开主干），执行全量静态门禁、跨平台 CI、卫生审计（零私有路径/来源泄漏）；
  4. 经维护者最终确认后将 `develop/1.0` 合并至 `main` 并打 **`v1.0.0`** 正式 Tag 发布。

---

## 4. 人工验收节点总览（维护者介入点）

| 节点 | 时机 | 维护者核心决策 |
|---|---|---|
| **Gate 0（当前）** | 全部 Spec + `PLAN.md` 审阅 | 确认全套 1.0 设计与实施计划，批准正式开工 |
| **Gate #1** | Phase 4 完成（Lyrics + Formats + Playground 基础） | 首轮实机验收歌词默认参数、弹簧手感、间奏与长尾奏隐藏 |
| **Gate #2** | Phase 6 完成（全 6 页 Playground） | 验收背景色板、播控三件套与 Now Playing 组合，**正式冻结 1.0 默认值** |
| **Gate #3** | Phase 7 完成（Muci & MeloX 实装 + 性能对照） | 确认既有皮肤零意外变化、性能达标，批准进入 `1.0.0-rc.1` |
| **Gate #4** | Phase 8 完成（RC + 双语文档 + 迁移指南） | 最终确认发布 `v1.0.0` |
