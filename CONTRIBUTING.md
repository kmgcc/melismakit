[简体中文](#贡献指南) | [English](#contributing)

# 贡献指南

MelismaKit 仍处于早期发展阶段，面向 macOS 15+、iOS 18+ 与 iPadOS 18+ 提供六个公开模块。

你可以用**中文或英文**提交 Issue、分享使用体验或提交 Pull Request。无论是修一个小问题、补一条解析边界测试、修正文档错漏，还是改进排版、Metal 渲染与动效，都非常感谢你的帮助。开始前建议先读 [AGENTS.md](AGENTS.md)、[API 稳定性与发布规范](Documentation/API_STABILITY.md) 和 [行为准则](CODE_OF_CONDUCT.md)。

## 首次参与贡献

如果是第一次向 MelismaKit 提交贡献，可以按下面的步骤上手：

1. **挑选切入点**：可以先看带 `good first issue` 或 `help wanted` 标签的 Issue，也可以从文档纠错、示例改进，或为真实歌词样本补充合成测试用例入手。
2. **Fork 并创建分支**：从最新 `main` 切出独立分支（如 `fix/lrc-empty-tag` 或 `docs/update-stage-guide`）。
3. **本地运行最小检查**：改动完成后运行 `bash script/verify.sh macos`（仅改文档时可先跑 `python3 script/check_docs.py`）。
4. **提交 PR**：按模板如实填写改动内容、验证命令与未覆盖边界即可，不需要自行把提交历史压成单条。

如果不确定某个方案是否符合项目范围，先开一个 Issue 讨论可以省去返工。

## 范围与模块

| 模块 | 负责内容 |
|---|---|
| `MelismaModel` | 格式无关的歌词值模型与时间语义 |
| `MelismaKit` | 歌词计时、Core Text 排版、Metal 渲染、交互及 SwiftUI/AppKit/UIKit 入口 |
| `MelismaFormats` | 8 种格式的检测、解析、修复、清洗、合并、导出与 `LyricsConverter` |
| `MelismaBackground` | 封面驱动的流动背景与 `BackdropRenderPass` |
| `MelismaControls` | 播放/暂停形变按钮、切歌动画与 `TransportControls` |
| `MelismaStage` | 背景与歌词共享画布的单画布舞台 |

音频播放、曲库与元数据、歌词搜索抓取、封面提取、账号、宿主应用设置和网络协议不在组件范围内。`MelismaTTML` 是内部目标；Demo、Probe、Bench、Parity、Playground 与 `specs/` 属于开发和验证工具。LRC、YRC、QRC、LYS、LYL、LQE、TTML 等已支持格式的改动请在 `MelismaFormats` 内完成。

## 开发环境

- macOS 15+ 与 Xcode 16.3+（Swift 6.1+ 工具链，包含 iOS 18+ Simulator）
- 只依赖 Apple 系统框架，不新增第三方包依赖

```sh
git clone https://github.com/kmgcc/melismakit.git
cd melismakit
swift package dump-package
swift build --configuration debug -Xswiftc -warnings-as-errors
swift test --configuration debug
bash script/check-architecture.sh --strict
python3 script/check_docs.py
swift build --package-path Examples/ConsumerSmoke --configuration release -Xswiftc -warnings-as-errors
```

iOS 构建、模拟器测试、Probe、Bench 和性能门禁的完整命令见 [测试指南](Documentation/TESTING.md)。涉及渲染、动效、布局、解析或公共 API 的改动，需要按对应章节执行验证。

## 分支、提交与 PR

- 不在 `main` 上直接开发。从最新 `main` 创建独立分支，使用 `feat/`、`fix/`、`refactor/`、`docs/`、`perf/`、`ci/` 或 `chore/` 前缀；并行开发优先用独立 Git worktree。
- 开发分支可以保留迭代提交，不要求事先整理成完美历史；合并时由维护者 Squash Merge，使 `main` 上每个逻辑任务保留一条有意义的提交。
- 提交信息和 PR 标题遵循 Conventional Commits（如 `fix(formats): ...`、`docs: ...`），破坏性变更使用 `!` 或 `BREAKING CHANGE:` 说明。一个 PR 聚焦一个逻辑任务，跨模块的大型改动可以拆成多个独立 PR。
- 推送前检查 `git status`、分支与远端；不要覆盖他人的未提交修改。不要强推共享分支、重写已公开历史、删除或移动正式版本标签；需要清理历史时先与维护者确认风险与方案。
- 本地验证与 GitHub Actions CI 是可组合的验证路径。合并不强制等待远程 CI，但必须完成与改动匹配的验证，并在 PR 中写明实际验证的 Commit SHA、环境、命令、测试数量/失败/跳过与未覆盖范围。
- 主动触发或推送触发的 CI 需要跟踪到终态：真实失败要读日志修复并重测；Runner 容量或网络等基础设施取消可切换到等价本地验证并注明阻塞，不能把 `cancelled` 或缺失检查写成通过。
- PR 使用仓库模板说明公开 API、跨平台影响、性能/视觉证据、实际执行的验证和未验证边界。行为或视觉改动附同输入的前后截图或录屏；性能改动附同环境基准前后数据。
- 合并前更新分支并解决冲突；合并后删除开发分支。外部贡献者不需要重写整个仓库历史，也不需要在 PR 前自行压缩全部提交。

## 公共 API 与版本

1.x 的目标是 Swift 源码兼容：不删除或重命名公开符号，不改变参数标签、类型或已文档化的默认行为。新增带默认值的可选参数、新类型和新配置通常属于 MINOR；破坏性变更只进入新的 MAJOR，并提供迁移说明和迁移示例。兼容范围、废弃流程和发布步骤以 [API 稳定性与发布规范](Documentation/API_STABILITY.md) 为准。

修改公共 API 前检查：

- macOS、iOS、iPadOS 及 Swift 工具链/系统版本要求；
- 默认配置与可观察行为变化；
- 六个公开产物是否都通过构建与测试；
- `Examples/ConsumerSmoke` 这类独立消费者工程是否仍能编译；
- Muci、MeloX 等已知接入项目是否可能受影响；
- 文档、示例、`CHANGELOG.md` / `Documentation/en/CHANGELOG.md`、公开 API DocC 注释与行为是否同步。

新增公开 API 写清单位、默认值、线程约束和平台可用性。内部目标、诊断字段与 Bench/Probe 输出不属于第三方接入契约。

## 测试与验证

本地与 CI 调用同一套底层检查，统一入口为 `script/verify.sh`；报告写入 `.local/verify/`，记录 Commit SHA、macOS/Xcode/Swift 与目标平台、命令、测试数量/失败/跳过和未覆盖范围：

```sh
bash script/verify.sh macos   # Debug 严格构建与测试、语料、架构、文档、API 兼容性、macOS 消费者
bash script/verify.sh ios     # 六个公开产物 iOS 构建、iOS 模拟器测试、iOS 消费者
bash script/verify.sh release # Release 严格构建、性能门禁与确定性渲染探针（需要 Metal）
bash script/verify.sh all     # 完整本地验证
```

不要为了通过检查而删除测试、弱化断言、关闭警告或跳过检查。触及 iOS/UIKit、共享排版、Metal、模糊、辉光或触控路径时，按 [测试指南](Documentation/TESTING.md) 运行模拟器测试。

性能改动请附同环境前后基准数据与复现命令；视觉改动请附同输入的前后截图或录屏，并写明是否完成了真机验收。

## 代码审查清单

提交和审阅 PR 时，会重点检查以下几类问题：

- **公开 API 与兼容性**：1.x 保持源码兼容，新增接口写清单位、默认值、线程约束与平台可用性，并同步更新 `.docc` 目录和 `Examples/ConsumerSmoke`。
- **GPU 与 Metal 生命周期**：确认 drawable 回收、模糊纹理池上限、窗口隐藏/进后台暂停提交、`waitUntilIdle()` 与 `releaseRenderingResources()` 没有资源泄漏或后台提交风险。
- **线程安全**：UI 视图状态严格留在 `@MainActor`，渲染队列消费不可变快照，异步解析响应 `Task.checkCancellation()`。
- **渲染与排版性能**：播放期不触发 SwiftUI 父视图高频重绘，热路径不做同步 I/O 或多余离屏分配。
- **歌词解析与时序正确性**：不破坏 `isOpen` / `isEndEstimated` 语义、重叠修复与多语种换行；解析器改动补充边界或模糊测试，确保畸形输入不会崩溃。
- **隐私、依赖与供应链**：不引入第三方依赖或网络框架，不新增未声明的 Required Reason API，保持 `PrivacyInfo.xcprivacy` 与 `.github/workflows/` 的 commit SHA 锁定。

## AI 辅助贡献

可以使用 AI 编码工具协助开发，但提交的代码与人工编写的代码执行同一套质量门槛：

- 提交者需要真正理解 PR 中的每一处改动、设计取舍与潜在边界条件；
- 必须按范围完成本地验证并如实报告结果与未验证边界，不能把未验证的批量生成内容直接提 PR；
- 不得为了通过检查而删除测试、弱化断言或绕过静态门禁。

## 文档与文案

- 项目以中文为主要维护语言和默认入口，并长期同步维护英文文档（`README.en.md`、`Documentation/en/*.md`（含 `Documentation/en/CHANGELOG.md`）、`Examples/MelismaPlayground/README.en.md`，以及双语合编的 `CONTRIBUTING.md`、`SECURITY.md`、`CODE_OF_CONDUCT.md`）。
- 新增或修改公开功能、API、配置项或指南时，必须同步更新对应的中英文文档、`CHANGELOG.md` 与 `Documentation/en/CHANGELOG.md`，并确保公开 API 的英文 DocC 注释准确、易读。
- 先改现有专题，再考虑新增文件；内部计划、审计流水和临时验证记录不要放进 `Documentation/`。
- 对外描述只写已经实现并有验证依据的能力，保持平实、自然的语气，不用未经验证的加速倍数、“始终 120 Hz”或夸张宣传词；已知限制和未验证边界如实写清。
- 文档链接使用相对路径；改动后运行 `python3 script/check_docs.py`。Issue 表单和 PR 模板保持双语并覆盖六个公开模块。

## 许可证与归属

本项目以 **AGPL-3.0-only** 分发，完整条款见 [LICENSE](LICENSE)。不要擅自修改许可证或删除 `LICENSE`、`NOTICE`、README 与文档中的版权、上游归属和修改声明。AMLL 的归属与修改说明集中在 [NOTICE](NOTICE)、README 和文档中，源码不重复添加逐文件头注释。涉及安全问题的报告请按 [SECURITY.md](SECURITY.md) 私下提交。

## 发布

发布由维护者执行，步骤包括双语 CHANGELOG 与隐私/SPI 元数据预检（`script/check_release.py --dry-run`）、候选版本验证、annotated tag（推荐 `git tag -s` 签名标签）与双语 GitHub Release。已发布标签不可移动；完整流程、失败处理与 Swift Package Index 条件见 [API 稳定性与发布规范](Documentation/API_STABILITY.md)。

---

# Contributing

MelismaKit is still in its early stages, providing six public modules for macOS 15+, iOS 18+, and iPadOS 18+.

Issues, feedback, and pull requests are welcome in **English or Chinese**. Whether you are fixing a small bug, adding a parser edge-case test, clarifying documentation, or improving layout, Metal rendering, or motion, thank you for taking the time to help. Before starting, please read [AGENTS.md](AGENTS.md), the [API Stability and Release Policy](Documentation/en/API_STABILITY.md), and the [Code of Conduct](CODE_OF_CONDUCT.md#code-of-conduct).

## First-Time Contributors

New to MelismaKit? Here is a straightforward way to start:

1. **Pick a focused task**: Check issues labeled `good first issue` or `help wanted`, fix a doc inaccuracy, improve `MelismaPlayground`, or add a synthetic test case for a lyric parsing edge case.
2. **Fork and branch**: Branch from the latest `main` (for example `fix/lrc-empty-tag` or `docs/clarify-stage-frame`).
3. **Run local checks**: Run `bash script/verify.sh macos` (or `python3 script/check_docs.py` for doc-only edits).
4. **Open a PR**: Fill out the PR template honestly with what you verified and any unverified boundaries. You do not need to squash commits yourself—maintainers squash-merge.

If you are unsure whether an idea fits the library scope, opening an issue first helps avoid wasted effort.

## Scope and Products

| Product | Responsibilities |
|---|---|
| `MelismaModel` | Format-agnostic lyric value types and timing semantics |
| `MelismaKit` | Lyric timing, Core Text layout, Metal rendering, interaction, and SwiftUI / AppKit / UIKit entry points |
| `MelismaFormats` | Auto-detection, parsing, repair, cleaning, side-track merging, export, and `LyricsConverter` across 8 formats |
| `MelismaBackground` | Artwork-driven fluid backdrop and reusable `BackdropRenderPass` |
| `MelismaControls` | Morphing play/pause button, skip relay controls, and `TransportControls` |
| `MelismaStage` | Single-canvas stage sharing one Metal layer between backdrop and lyrics |

Audio playback, music libraries and metadata, lyric scraping/fetching, artwork extraction, user accounts, host app preferences, and network protocols are out of scope. `MelismaTTML` is an internal target; Demo, Probe, Bench, Parity, Playground, and `specs/` are development and verification tools. Changes to supported formats (`TTML`, `LRC`, `LRC-A2`, `YRC`, `QRC`, `LYS`, `LYL`, `LQE`) belong in `MelismaFormats`.

## Development Environment

- macOS 15+ and Xcode 16.3+ (Swift 6.1+ toolchain with an iOS 18+ Simulator)
- Apple system frameworks only; do not add third-party package dependencies

```sh
git clone https://github.com/kmgcc/melismakit.git
cd melismakit
swift package dump-package
swift build --configuration debug -Xswiftc -warnings-as-errors
swift test --configuration debug
bash script/check-architecture.sh --strict
python3 script/check_docs.py
swift build --package-path Examples/ConsumerSmoke --configuration release -Xswiftc -warnings-as-errors
```

See the [Testing Guide](Documentation/en/TESTING.md) for iOS builds, simulator tests, Probe, Bench, and performance gates.

## Branches, Commits, and Pull Requests

- Do not develop directly on `main`. Branch from the latest `main` using `feat/`, `fix/`, `refactor/`, `docs/`, `perf/`, `ci/`, or `chore/` prefixes; use separate Git worktrees for parallel work.
- Iterative commits on a feature branch are fine—maintainers squash-merge PRs so `main` keeps one meaningful commit per logical task.
- Follow Conventional Commits for commit messages and PR titles (for example, `fix(formats): ...` or `docs: ...`). Mark breaking changes with `!` or `BREAKING CHANGE:`.
- Check `git status`, your current branch, and remote state before pushing. Never overwrite others' uncommitted edits, force-push shared branches, rewrite published history, or move/delete release tags.
- Local verification and GitHub Actions CI are composable paths: complete scope-appropriate verification and record the Commit SHA, environment, commands, test counts/failures/skips, and uncovered boundaries in the PR. Attach same-input before/after screenshots or recordings for visual changes, and same-environment before/after benchmark numbers for performance changes.

## Public API and Versioning

1.x targets Swift source compatibility: do not remove or rename public symbols, or change parameter labels, types, or documented defaults. Full SemVer, deprecation, and release rules live in the [API Stability and Release Policy](Documentation/en/API_STABILITY.md).

Before changing any public API, check:

- macOS, iOS, iPadOS, and Swift toolchain / OS version requirements;
- default configuration values and observable behavior;
- builds and tests across all six public products and `Examples/ConsumerSmoke`;
- potential impact on known adopters such as Muci and MeloX;
- synchronization across Chinese and English docs, `CHANGELOG.md` / `Documentation/en/CHANGELOG.md`, examples, and public English DocC comments.

## Testing and Verification

Local verification and CI share `script/verify.sh`:

```sh
bash script/verify.sh macos   # Debug strict build & tests, fixtures, architecture, docs, API compat, macOS consumer
bash script/verify.sh ios     # iOS builds for all 6 products, iOS Simulator tests, iOS consumer
bash script/verify.sh release # Release strict build, benchmark gate, deterministic render probe (requires Metal)
bash script/verify.sh all     # Complete local verification
```

Never delete tests, weaken assertions, suppress warnings, or skip checks to make verification pass.

## Code Review Checklist

Pull requests are reviewed with particular attention to:

- **Public API & compatibility**: Source compatibility across 1.x, documented units/defaults/threading/platform behavior, updated `.docc` catalogs, and `Examples/ConsumerSmoke`.
- **GPU & Metal lifecycle**: Drawable reclamation, blur pool caps, pausing work when hidden or backgrounded, `waitUntilIdle()`, and `releaseRenderingResources()` teardown.
- **Thread safety**: `@MainActor` isolation for view state, immutable snapshots on the render queue, `Sendable` value models, and cooperative `Task.checkCancellation()`.
- **Rendering & layout performance**: No high-frequency SwiftUI parent invalidations during playback, bounded viewport layout, and no blocking I/O or unnecessary offscreen allocations on frame hot paths.
- **Lyric parsing & timing correctness**: Preserving `isOpen` / `isEndEstimated` semantics, overlap repair, multilingual wrapping, and crash-free handling of malformed inputs (with targeted or fuzz tests).
- **Privacy, dependencies & supply chain**: Zero third-party dependencies or networking frameworks, no undeclared Required Reason APIs, accurate `PrivacyInfo.xcprivacy`, and commit-SHA-pinned workflow actions.

## AI-Assisted Contributions

AI coding tools are welcome, subject to the exact same bar as hand-written code:

- The author must understand every changed line, design trade-off, and edge case;
- All required local checks must be run and reported truthfully, including unverified boundaries—never submit unverified bulk-generated changes;
- Never disable tests, loosen assertions, or bypass static checks to turn CI green.

## Documentation and Copy

- Simplified Chinese is the primary maintenance language and default GitHub entry point, while English documentation (`README.en.md`, `Documentation/en/*.md` including `Documentation/en/CHANGELOG.md`, `Examples/MelismaPlayground/README.en.md`, and the bilingual root community files `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`) is maintained in parallel.
- Whenever you add or change a public feature, API, configuration option, or guide, update both Chinese and English docs, both changelogs, and public English DocC comments.
- Use relative links inside Markdown files and run `python3 script/check_docs.py` to verify links, anchors, and bilingual parity.

## License, Security, and Releases

Distributed under **AGPL-3.0-only**; see [LICENSE](LICENSE) and [NOTICE](NOTICE). Report security issues privately per [SECURITY.md](SECURITY.md#security-policy). Releases validate both changelogs via `script/check_release.py` and publish bilingual GitHub Release Notes; see [API Stability and Release Policy](Documentation/en/API_STABILITY.md).

## Documentation Entry Points

- [README (ZH)](README.md) / [README (EN)](README.en.md)
- [快速开始](Documentation/GETTING_STARTED.md) / [Getting Started](Documentation/en/GETTING_STARTED.md)
- [文档索引](Documentation/README.md) / [Documentation Index](Documentation/en/README.md)
- [测试指南](Documentation/TESTING.md) / [Testing Guide](Documentation/en/TESTING.md)
- [LICENSE](LICENSE) / [NOTICE](NOTICE)
