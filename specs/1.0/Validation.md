# MelismaKit 1.0 Validation & Acceptance Specification

> 状态：Draft（覆盖 1.0 全模块自动化测试、静态门禁、性能对照基线、跨平台与三方宿主验收、以及正式发布门禁）  
> 上层基准：`specs/1.0/MASTER.md` 及全部 6 份模块 Spec

---

## 1. 静态架构门禁（自动化脚本 + CI 强制执行）

在 `script/check-architecture.sh` 中脚本化落地，任何 PR 与 RC 发布前必须全绿：

| 检查项 | 门禁规则 |
|---|---|
| **零宿主泄漏符号** | `Sources/` 与公开文档中零出现 `KMGCCC_`、`currentPlayer`、`coverBlur`、`fullscreenAppleStyleMode`、`fullscreenLyricDodgeMode`、`LDDC` |
| **纯 Foundation 边界** | `Sources/MelismaModel/`、`Sources/MelismaTTML/`、`Sources/MelismaFormats/` 仅允许 `import Foundation`、`import MelismaModel`、`import MelismaTTML`（禁止 AppKit / UIKit / SwiftUI / CoreText / QuartzCore / Metal） |
| **模块独立性** | `Sources/MelismaBackground/` 与 `Sources/MelismaControls/` 零包内跨模块 import，零音频框架（`AVFoundation` / `MediaPlayer` / `MusicKit`）import，零 `MotionKit` 等第三方依赖 |
| **TTML 单一实现** | 全仓仅在 `Sources/MelismaTTML/` 存在唯一 `struct TTMLDecoder` 定义 |
| **零私有编译器/滤镜依赖** | 全仓禁止 `@_exported import`；`Sources/MelismaControls/` 禁止 `"plusL"`、`"plusD"`、`"destOut"` 等未公开 `CAFilter` 字符串 |
| **Package 公开产物纯净** | `swift package dump-package` 输出的 `products` 严格且仅包含 5 个库：`MelismaModel`、`MelismaKit`、`MelismaFormats`、`MelismaBackground`、`MelismaControls`（零 `.executable` 暴露） |
| **零临时调试输出** | `Sources/` 生产代码零裸 `print(` 调用 |

---

## 2. 跨模块编译与导出验证矩阵

以独立下游测试 Package（非根包内部 target）在 **macOS 15+** 与 **iOS 18+ Simulator**、**Swift 5 与 Swift 6 语言模式**、**`-warnings-as-errors`** 下验证以下 6 种独立接入场景全部编译并运行通过：

1. 仅引入 `MelismaModel`（验证纯数据结构构造与 `Codable` / `Hashable`）。
2. 仅引入 `MelismaKit`（验证不额外写 `import MelismaModel` 即可直接构造 `LyricsDocument`、`LyricRange`、调用 `TTMLDecoder`、渲染 `LyricsView` 与 `LyricsPlayer`）。
3. 仅引入 `MelismaFormats`（验证零 UI 框架依赖下完成 8 格式解析、修复、清洗与导出）。
4. 同时引入 `MelismaKit` + `MelismaFormats`（验证 `LyricsParser.parse(...)` 结果零转换直接传入 `LyricsView.install(document:)`，零类型二义性，支持 `extension LyricsDocument`）。
5. 同时引入 `MelismaModel` + `MelismaKit` + `MelismaFormats`（三者并存零冲突）。
6. 单独引入 `MelismaBackground` / 单独引入 `MelismaControls`（验证零额外依赖独立可用）。

---

## 3. 分模块自动化单元测试矩阵

### 3.1 `MelismaModelTests` & `MelismaTTMLTests`
- **`LyricRange` 三态**：未闭合（`end == nil`）、显式零时长（`end == start`）、正常闭合（`end > start`）、非法/倒挂（`NaN`、`±Infinity`、负值、`end < start`）。
- **时长语义**：`mediaDuration` / `lastKnownLyricTime` / `reliableLyricEndTime`（覆盖末行含更晚伴唱、末行未闭合、空文档、全非法时间）。
- **单一文本事实源**：`LyricTextLayer` `.plain` 与 `.timed` 的 `text`/`words`/`isWordTimed` 一致性与 `Codable` 往返。
- **逐行/逐字与标题**：单文档逐行/逐字混排、`hasEffectiveWordTiming` 单 span 判定、`resolvedTitle` 冲突优先级、`LyricsDiagnostic` 编解码。
- **TTML 安全与异步**：超限字节数（`.inputTooLarge`）、超深嵌套（`.nestingTooDeep`）、`DOCTYPE`/XXE（`.externalEntitiesDisallowed`）、`decodeAsync` 中途取消抛出 `CancellationError`、`<body dur>` 映射 `mediaDuration`；完整承接原 `DecoderTests` 与 `DecoderRobustnessTests`。

### 3.2 `MelismaFormatsTests`
- 覆盖 `Formats.md` 7.1 节全部 7 组测试套件：`EncodingAndDetectionTests`、`ParsersFidelityTests`（8 种格式，含 `LYL` 补齐）、`RepairTests`（含末行 `mediaDuration == nil` 保留 `end == nil` 与 `[offset:]` 幂等）、`CleanAndInferTests`（含防误伤回归护栏）、`TrackMergerTests`、`ExporterAndDiagnosticsTests`、`PipelineIntegrationTests`。

### 3.3 `MelismaKitTests`
- 完整迁移并保持既有 188 项渲染、布局、动效、增量安装、iOS 模糊阶梯与行为回归测试全部通过。
- **新增 1.0 专项测试**：
  - **运行时身份稳定性**：无 `sourceID` 重复解析身份一致、配置修改与重排不重置正在进行的动画；
  - **配置增量更新与钳制**：改颜色/模糊/尾奏零排版增量、非法/NaN 参数安全钳制、浅/深色默认自动选板；
  - **长时间纯音乐尾奏自动隐藏全矩阵**：
    1. 长尾奏（如 45s >= 10s）：末句高亮落定即进 `.fadingOut`（默认 `hideDelay = 0`）→ 上移弹簧按 `motion.outroExitDuration`（默认 `0.5s`）移出视口、随后进 `.hidden`；配置 `hideDelay` 时按额外停留延后；
    2. 短尾奏（如 5s < 10s）：保持 `.lyricsEnded` + `.visible`，绝不触发淡出；
    3. 阈值边界（`9.99s` 不触发、`10.00s` 触发）；
    4. 最后一句含更晚结束的伴唱/对唱：没有后续歌词时保留最后的伴唱或独立对唱，按实际结束时间起算；
    5. 末行未闭合（`end == nil`）或 `mediaDuration == nil` 或空文档：绝不误触发；
    6. 动态补充 `setMediaDuration(_:)`：加载后补充足够长总时长立即重算生效，不重载文档不重排；
    7. 尾奏 `.hidden` / `.fadingOut` 中用户手动滚动：平滑恢复 `.revealedByUser`，浏览结束后按播放态重新淡出；
    8. Seek 回歌词区：平滑恢复 `.visible`；直接 Seek 进尾奏隐藏段：直接定位 `.hidden` 无闪烁；
    9. 暂停/恢复、连续 Seek、实时关闭 `outro.autoHide`：无状态跳变或闪烁；
    10. 切歌 `install(document:)` / `clear()`：完整重置尾奏状态，不影响新歌入场动画；
    11. 歌词整体偏移 / `bridgeShortGap` / `leadIn` 绝不污染尾奏长度判定；
    12. `onOutroStateChange` 仅状态切换时边缘触发，绝不每帧重复回调；
  - **跨平台交互**：macOS `onUserScroll` 完整 `.began / .changed / .ended`、macOS 与 iOS 双端 `onLongPress`、`contextMenuProvider` 行上下文 vs 空白处；
  - **SwiftUI 零重绘**：`LyricsController.synchronize` 推送 100 次时间样本，宿主 `body` 重算计数增量为 `0`。

### 3.4 `MelismaBackgroundTests` & `MelismaControlsTests`
- `MelismaBackgroundTests`：既有 20 项测试 + `BackdropPalette` 渲染与可读性、`artwork ↔ palette` crossfade、`BackdropController` 零重绘、`pauseWhenIdle == false` vs `true`、非法参数钳制。
- `MelismaControlsTests`：共享 `CGPath` 几何居中、`ControlSpring` 解析采样精度与收敛、8pt slop 滑出取消状态机、PlayPause 40ms 交接与连点反转、Skip 三箭头接力中断接续、Reduce Motion 与辅助功能标签。

---

## 4. 性能基线采集与对照协议

### 4.1 重构前基线锁定（实施 Phase 0 必须先完成并存档）

在动第一行重构代码前，基于 `develop/1.0` 初始提交 `362c19a` 采集并记录基线报告（存档于本机验证目录，记录硬件、芯片、OS 版本、屏幕刷新率、构建配置 `-c release`）：

| 指标 | 采集工具 / 方法 | 对比规则 |
|---|---|---|
| 首帧加载耗时 | `MelismaKitBench --scale 120`（cold & warm install） | 1.0 不高于基线 +5% |
| 稳态帧耗时（均值 / P95 / P99） | `MelismaKitBench --scale 120` + `MelismaKitProbe` | 120 Hz 预算（8.33 ms）内，P95/P99 不高于基线 +5% |
| 实际帧率与掉帧 | Instruments Core Animation / Metal System Trace（Mac + 真机 iPhone / iPad） | 稳态贴近原生刷新率（60/120 Hz），切歌与点击级联无明显卡顿 |
| CPU / GPU 占用 | Instruments Time Profiler & Metal Counters（同样本、同分辨率、同配置） | 稳态播放与背景联跑无明显回退 |
| 内存占用与长跑稳定性 | 5 分钟连续播放 + 20 次切歌（Allocations / `footprint`） | 内存平稳收敛，无持续单调增长或纹理/图层泄漏 |
| 字形缓存命中率 | `LyricsFrame.glyphCacheMisses` / `glyphCacheBytes` | 稳态播放命中率维持 >= 99%，严格遵守 `cacheBudgetBytes` |
| 暂停 / 隐藏 / 离窗 / 后台休眠 | 暂停后等待动画收敛（约 2–3 s）检测 `isDisplayUpdateRunning`、`MTKView.isPaused` 与 Instruments CPU 唤醒 | 渲染循环完全停止，CPU/GPU 零持续渲染唤醒 |

### 4.2 设备覆盖矩阵

| 设备类别 | 验证方式 | 备注 |
|---|---|---|
| **真实 Mac（Apple Silicon）** | Playground 实测 + Muci 实装 + Instruments + `MelismaKitBench` / `Parity` | 必须完成 |
| **真实 iPhone（支持 ProMotion 120 Hz 优先）** | Playground 实机运行 + MeloX 本地分支验证 | 必须完成（若设备不在手边须在发布报告显式记录覆盖限制） |
| **真实 iPad（支持分屏/横竖屏）** | Playground 实机运行 | 必须完成（若无实机须显式记录覆盖限制并以 iPad Simulator 兜底） |
| **macOS & iOS Simulator CI** | `swift test` + `xcodebuild test` 全量自动化 | 每次提交必过 |

---

## 5. 三方宿主与人工审美验收清单

### 5.1 Muci（高级宿主全能力验收）
- 完成旧配置 → 1.0 API 逐项映射替换（窗口面板、艺术化全屏、Apple 风格全屏、双层封面模糊底面+高亮面）。
- 接入 `MelismaFormats` 替代旧 `LyricsTTMLConverter` + `LRCConverterService` + `sanitizeTTML`，验证导入/搜索/清洗/存库与零 XML 往返渲染。
- 接入 `MelismaBackground` 与 `MelismaControls` 验证全屏皮肤与播控三件套。
- **视觉红线**：允许维护者明确确认的视觉优化，禁止未经确认改变既有皮肤表现。

### 5.2 MeloX（移动端标准接入验收）
- 在本地独立测试分支（绝不修改上游仓库、不要求上游同步发版）验证 iOS 接入：使用 `LyricsPlayer` / `LyricsController` 替换自写桥接，验证 iOS 120 Hz 流畅度、vImage 4 级渐进模糊、触控惯性、长按分享、滚动藏底栏与窄屏换行。

### 5.3 `MelismaPlayground` 人工审美签字（冻结 1.0 默认值前置门禁）
以下视觉与手感项必须由维护者亲自实机过目并确认后，方可冻结默认参数并打 `1.0.0` Tag：
- [ ] 默认字体层级、中英日混排与无硬编码地区字体回退效果；
- [ ] 默认位置弹簧 `springDuration` 与 `springBounce`（在 `0.35 / 0.55 / 0.75` 等候选间拍板）；
- [ ] 逐字扫亮边缘柔和度、长音重音上浮与辉光、伴唱展开/收缩、对唱分列；
- [ ] 间奏三点呼吸尺寸与间奏槽位切换节奏；
- [ ] 景深模糊半径、过渡时长、浅色/深色/纯白封面下的可读性；
- [ ] 长时间纯音乐尾奏默认阈值（`10s / 2s / 0.8s`）的淡出节奏与手动浏览/Seek 恢复手感；
- [ ] `FluidBackdrop` 封面与自定义色板质感、切歌 crossfade 与暂停舒展；
- [ ] `TransportControls` 三键连点、快速状态反转与中途接续手感。

---

## 6. 发布前文档与卫生检查清单

- [ ] 中英文双语 `README.md` 与全套 `Documentation/`（接入、配置、架构、格式、背景、控件、性能、测试）与代码 100% 同步；
- [ ] `MIGRATION.md` 完成 `0.5.x → 1.0.0` 完整字段与接入迁移指南；
- [ ] 全部公开类型、属性、方法与枚举具备完整 DocC `///` 注释；
- [ ] `CHANGELOG.md` 补齐 `0.5.x` 链接与 `1.0.0` 完整变更说明；
- [ ] `NOTICE` 补录 AMLL `packages/lyric` 引用与修改声明，确认全仓 `AGPL-3.0-only` 合规；
- [ ] 全仓卫生扫描：零本机私有路径、零私有算法/资源来源泄漏、`git diff --check` 无异常；
- [ ] 所有静态门禁、单元测试、性能基线对照与三方验收签字全部归档。
