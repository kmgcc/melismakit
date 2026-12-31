<!-- 欢迎使用中文或英文撰写 PR 说明 / Pull requests in Chinese or English are equally welcome. -->

## 改动 / Changes

<!-- 说明可观察的变化；视觉改动附改动后的截图或录屏。 / Describe observable changes; attach screenshots or recordings for visual changes. -->

## 为什么 / Motivation

<!-- 问题、使用场景、关联 Issue。 / Problem statement, use case, and linked issues. -->

## 公开 API 与双语文档 / Public API & Bilingual Docs

- [ ] 未改变公开 API 或已文档化的默认行为 / No public API or documented default behavior changes
- [ ] 新增或修改了公开 API，已同步中英文文档、`CHANGELOG.md` / `Documentation/en/CHANGELOG.md`、公开英文 DocC 注释与示例 / Public API changes are reflected in both ZH & EN docs, both changelogs, English DocC comments, and examples
- [ ] 包含破坏性变更，已注明目标主版本与迁移方式（1.x PR 不得破坏公开 API） / Breaking change targeting the next major version with migration notes (1.x PRs must remain source-compatible)

<!-- 说明受影响的产品：MelismaModel / MelismaKit / MelismaFormats / MelismaBackground / MelismaControls / MelismaStage，以及默认值、系统版本、Swift 版本或已知接入方影响。 -->

## 跨平台影响 / Cross-Platform Impact

- [ ] macOS
- [ ] iOS / iPadOS（含 iOS Simulator）
- [ ] 仅文档、脚本或 CI / Docs, scripts, or CI only

<!-- 说明平台差异、未覆盖的路径，以及需要真机验证的交互、Metal 特性或性能表现。 -->

## 性能与视觉回归 / Performance & Visual Regression

- [ ] 不涉及渲染、动效、布局或性能 / Does not affect rendering, motion, layout, or performance
- [ ] 已附同环境下的优化前后基准或探针数据及命令 / Attached same-environment before/after benchmark or probe results and commands
- [ ] 已附同一输入的截图、录屏或像素对比结果 / Attached same-input before/after screenshots, recordings, or parity comparisons

<!-- 视觉改动不能只写“编译通过”。无法在当前环境验证时，请在下方“未验证边界”中明确写出。 -->

## 代码自查清单 / Self-Review Checklist

- [ ] 如涉及渲染/背景/舞台，已核对 GPU 资源生命周期、离屏/后台暂停与内存边界 / Checked GPU lifecycle, background pausing, and memory bounds (if applicable)
- [ ] 已确认线程安全（`@MainActor`、不可变快照、`Sendable`、取消检查）与歌词/解析边界条件 / Checked thread safety and lyric/parser edge cases
- [ ] 未引入第三方依赖、网络框架、未声明的 Required Reason API 或未授权素材 / No third-party deps, networking frameworks, undeclared Required Reason APIs, or unlicensed assets
- [ ] 若使用 AI 工具辅助编写，我已逐项审阅全部改动并独立运行验证，未跳过测试或放宽检查 / If AI-assisted, I have reviewed every change and run verification without bypassing tests or checks

## 验证证据 / Verification Evidence

- [ ] 本地验证（`script/verify.sh <mode>`；填写下方 Commit SHA、环境、命令、测试数量/失败/跳过） / Local verification
- [ ] GitHub Actions CI（附运行链接与结论；真实失败已修复，或明确标为基础设施阻塞） / GitHub Actions CI
- [ ] 未触发远程 CI（记录本地等价验证范围与未覆盖边界） / Remote CI not triggered (equivalent local verification recorded below)

<!-- 记录实际验证的 Commit SHA、macOS/Xcode/Swift 与目标平台、命令、测试数量、失败项、跳过项和未覆盖范围。请区分 LOCAL VERIFIED 与 CI PASSED；因 Runner 容量等基础设施取消的检查不能写成通过。不要填写未运行的检查。 -->

## 未验证边界 / Unverified Boundaries

<!-- 真机、特定系统版本、模拟器 Metal 能力、宿主应用集成、基础设施阻塞或其他未覆盖范围。 -->
