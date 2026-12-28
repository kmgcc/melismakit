# AGENTS.md

本文件是 MelismaKit 仓库统一的工程规范，适用于所有 Agent 和贡献者。`CLAUDE.md` 等工具专属文件只引用本文件并补充工具差异，不复制规则。项目定位、模块和接入方式见 [README](README.md) 与 [文档索引](Documentation/README.md)。

## 强制规则

### Git 与分支

- 开始任务前检查当前分支、工作树、远端状态和其他正在进行的开发任务；有未提交改动时先判断归属，不得覆盖、回退或整理与当前任务无关的内容。
- 不在 `main` 上直接开发。基于最新目标分支创建 `feat/`、`fix/`、`refactor/`、`docs/`、`perf/`、`ci/` 或 `chore/` 分支。
- 多个 Agent 并行开发时优先使用独立 Git worktree，不共用同一工作树互相覆盖文件。
- 开发分支允许正常的迭代提交；合并用 Squash Merge，使 `main` 保留一条有意义的功能级提交。大型任务可以拆成多个相互独立的 PR。
- 提交信息和 PR 标题遵循 Conventional Commits；格式化、重命名与行为改动尽量分开。
- 禁止未经授权强制推送、重写已公开历史、移动或删除正式版本标签、覆盖他人的未提交修改。正式发布后的修复只能通过新版本完成。
- 推送前检查 `git diff`、`git diff --check` 和未跟踪文件，不提交 `.build`、DerivedData、临时截图、本机路径或密钥。

### 验证与 CI 生命周期责任

- 本地验证与 GitHub Actions CI 是可组合的验证路径，验证本身必须完成，但不强制依赖远程 Runner。按改动范围、环境和资源选择本地、远程或组合；正式发布、重大架构重构与公共 API 变更优先双环境验证，但远程基础设施不可用时不得无条件阻塞交付。
- 本地验证使用统一入口 `bash script/verify.sh macos|ios|release|all`。验证必须记录实际 Commit SHA、macOS/Xcode/Swift 工具链与目标平台、执行命令、测试数量、失败项、跳过项和未覆盖范围；报告写入 `.local/verify/`，不提交到仓库。
- 如果推送、创建 PR 或手动触发远程 CI，必须确认工作流对应最新提交，并持续跟踪到明确终态；真实编译或测试失败必须读日志、定位根因、修复并重新验证，不得仅凭本地通过忽略。Runner 容量、网络、服务不可用等基础设施问题可在有限重试后切换到等价的本地验证，并明确记录阻塞与替代证据。
- `pending`、`cancelled`、`timed out`、缺失或只对应旧提交的检查不得当作通过；因基础设施取消的检查必须标注为基础设施阻塞，不能用本地结果冒充 CI 通过。
- 严禁为了让验证变绿而删除测试、弱化断言、关闭检查、降低质量门槛或伪造状态。
- 交付状态按实际情况标注：`IMPLEMENTED`、`LOCAL VERIFIED`、`CI PENDING`、`CI PASSED`、`READY FOR MERGE`、`MERGED`、`DONE`、`BLOCKED`。`LOCAL VERIFIED` 与 `CI PASSED` 是两条可组合的证据；只有任务范围内的验证（本地、远程或组合）完成且未验证边界已说明才可标为 `DONE`，不要求远程 CI 全部通过；未获合并授权时不得自行合并。

### 公共 API 与发布

- 1.x 公开接入面是 `Package.swift` 中六个 `.library` 产物。修改公共 API 前检查源码兼容性、默认行为与配置变化、macOS/iOS/iPadOS 差异、Swift 和系统版本要求、独立消费者工程，以及 Muci、MeloX 等已知接入项目的影响。
- 非必要不引入破坏性变更。确有必要时遵循 SemVer，只进入下一个 MAJOR，并给出迁移说明与示例；已发布标签不可移动。
- 新增公开 API 写清参数单位、默认值、线程约束和可用平台，并同步更新中英文文档、公开英文 DocC 注释、示例与 `CHANGELOG.md` / `Documentation/en/CHANGELOG.md`。运行：

```sh
bash script/check_api_compatibility.sh
python3 script/check_docs.py
swift build --package-path Examples/ConsumerSmoke --configuration release -Xswiftc -warnings-as-errors
```

- 兼容范围、废弃流程、双语 Release Notes 发布步骤与 Swift Package Index 条件以 [API 稳定性与发布规范](Documentation/API_STABILITY.md)（[English](Documentation/en/API_STABILITY.md)）为准。发布只通过新的版本或 RC 标签完成，不通过移动旧标签完成；正式发布前需由 `script/check_release.py` 校验 `CHANGELOG.md` 与 `Documentation/en/CHANGELOG.md` 均包含目标版本条目。

### 双语文档与英文开发者体验

- 项目保留简体中文作为主要维护语言与 GitHub 默认入口（不改变现有中文文档路径），同时保持仓库根目录整洁：根目录仅 `README.md` / `README.en.md` 分文件维护，`CONTRIBUTING.md`、`SECURITY.md`、`CODE_OF_CONDUCT.md` 为单文件双语合编；其余全部英文文档与英文变更记录统一置于 `Documentation/en/*.md`（含 `Documentation/en/CHANGELOG.md`），示例工程文档配对维护 `Examples/MelismaPlayground/README.en.md`。
- 新增或修改公开功能、公共 API、配置项、行为默认值或公开专题指南时，必须同步更新对应的中英文文档、`CHANGELOG.md` 与 `Documentation/en/CHANGELOG.md`，并确保公开 API 的英文 DocC 注释准确、易懂，使英文开发者可直接通过 Xcode Quick Help 理解接口语义（内部实现注释不强制全部翻译）。
- 新增或修改 `Examples/MelismaPlayground` 界面文案时，必须同步维护 `Resources/Localizable.xcstrings` 的简体中文与英文词条（默认跟随系统语言）。
- `python3 script/check_docs.py`（已集成在 `script/verify.sh macos` 与 CI）负责校验本地 Markdown 链接与锚点、中英文文档配对、根目录单文件双语章节完整性、跨语言切换入口、文档索引完整覆盖，以及 `CHANGELOG.md` 与 `Documentation/en/CHANGELOG.md` 版本标题一致性；不得通过删减文档或跳过检查绕过。

### 公开仓库与许可证边界

- 公开仓库不得写入私人路径、凭据、个人信息、本地设备细节或未公开资源来源。
- 项目以 **AGPL-3.0-only** 分发，不得擅自变更许可证或删除 `LICENSE`、`NOTICE`、README 与文档中的版权、上游归属和修改声明。
- AMLL 归属集中在 `NOTICE`、README 和文档中；源码不重复添加逐文件 AMLL 头注释。新增第三方代码、Fixture、截图、录屏、音频或字体时，必须记录具体来源、许可证和修改范围，并更新 `NOTICE` 或相应文档。
- 不提交没有明确授权的商业歌词、封面、音频、图片或其他第三方素材；Fixture 和示例优先使用合成内容。

### 验证与视觉质量

- 常规改动运行与影响范围匹配的编译、测试和静态检查。统一入口为 `script/verify.sh`，本地与 CI 调用同一套底层检查；所有公开模块、警告检查、iOS 构建、独立消费者、文档链接与架构检查的定义以该脚本和 `.github/workflows/ci.yml` 为准。
- 涉及渲染、歌词动效、背景、交互或 UI 的改动，不能只靠阅读代码和编译通过验收。尽可能用相同输入提供修改前后的截图、录屏、性能数据和真实运行对比；无法进行真机或图形验证时明确标注限制，不得把模拟器结果写成真机验收，也不得编造视觉结果。
- 性能改动附同环境前后基准数据与命令；视觉改动附同输入前后素材。跳过或省略的检查在 PR 中列出原因。
- 提交前进行第二轮审查，检查正确性、架构边界、边界条件、并发、性能、冗余、公共 API 兼容性、测试有效性和文档同步。

## 推荐实践

- 先跑通最小可用实现，再根据实际问题加固；避免没有依据的防御性框架和过度设计。
- 优先修复根因，不在重复问题附近继续叠加特判；发现与当前任务无关但有长期影响的债务时报告位置、证据、风险和优先级，不擅自扩大改动范围。
- 查公共行为先看 `Documentation/` 与 README，再读源码中的实现和测试；仓库有 CodeGraph 索引时优先用符号与调用链查询。
- 文档以中文为主要维护语言并保持中英文同步更新；先更新现有专题，再考虑新增文件。英文文案使用自然、专业的开源技术表达，不机械直译，且始终以当前源码为准。不要放内部计划、流水账或临时验证记录到公开文档。
- 保留 README 现有视觉设计、预览素材与 Muci、MeloX、apple-like-waves 等项目介绍；除非素材已失效、存在授权问题或维护者明确要求，不要重做图片或大规模改写成熟内容。
- 对外能力描述以实际实现和验证为依据，不使用未经验证的性能承诺或营销性绝对化措辞。
- Issue 表单、PR 模板、标签和文档导航保持双语并随公共模块、支持平台及接入方式同步更新，明确欢迎中文或英文讨论与贡献；不引用已经移除的 API。

## 项目知识

- 仓库定位是 **Native Music UI Toolkit for Apple Platforms**；六个公开模块为 `MelismaKit`、`MelismaModel`、`MelismaFormats`、`MelismaBackground`、`MelismaControls`、`MelismaStage`。
- `MelismaTTML` 是内部目标。Demo、Probe、Bench、Parity、Playground、测试、Fixtures 和 `specs/` 是开发与验证材料，不属于第三方接入契约。
- 源码目录：`Sources/`；测试：`Tests/`；公开文档：`Documentation/`；示例与独立消费者：`Examples/`；合成语料：`Fixtures/`；维护脚本：`script/`。
- 公共 API 与发布规则：`Documentation/API_STABILITY.md`；测试方法：`Documentation/TESTING.md`；性能口径：`Documentation/PERFORMANCE.md`；CI 配置：`.github/workflows/ci.yml`。
- 仓库只有单一 CI 工作流。`macOS`、`iOS` 与 `Release candidate` 是可选的远程验证路径，分支保护不强制状态检查；所需验证可由本地、远程或组合完成并留证据。API 兼容性检测在 `macOS` job 内运行；`Release candidate` 只在标签或手工 dispatch 时运行，手工 dispatch 会校验候选版本与 CHANGELOG、运行 Release 验证（并触发 macOS/iOS job），不创建或移动标签。

## 常用验证命令

```sh
# 统一验证入口（本地与 CI 共用；报告写入 .local/verify/）
bash script/verify.sh macos
bash script/verify.sh ios
bash script/verify.sh release
bash script/verify.sh all

# 单项检查
swift package dump-package
swift build --configuration debug --build-tests -Xswiftc -warnings-as-errors
swift test --configuration debug
bash script/check-architecture.sh --strict
python3 script/check_docs.py
bash script/check_api_compatibility.sh
swift build --package-path Examples/ConsumerSmoke --configuration release -Xswiftc -warnings-as-errors
swift run --quiet MelismaKitBench --verify-fixtures
```

iOS 模拟器测试、Probe、Bench、像素一致性检查与真机验收见 [测试指南](Documentation/TESTING.md)。

## 交付报告

报告开发分支、PR 和最终 Commit SHA、本地实际执行的验证（含 Commit SHA、环境、命令、测试数量/失败/跳过）、远程 CI 运行链接与结论（若已触发；区分 `CI PASSED` 与基础设施阻塞，未触发时说明等价本地验证范围与未覆盖边界）、未验证内容、新发现的债务或风险，以及最终交付状态。只写实际完成和实际验证过的内容。
