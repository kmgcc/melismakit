[简体中文](API_STABILITY.md) | [English](en/API_STABILITY.md)

# API 稳定性与发布规范

本文规定 MelismaKit 公开 API 的兼容边界、语义化版本规则和发布流程。六类公开产物的职责与使用方式见 [文档索引](README.md)，内部实现见 [架构](ARCHITECTURE.md)。

## 公开 API 范围

对外稳定的接入面是 `Package.swift` 中六个 `.library` 产物的 `public` 声明：

| 产物 | 稳定接入面 |
|---|---|
| `MelismaModel` | 格式无关的歌词值模型与时间语义 |
| `MelismaKit` | 歌词计时、排版、Metal 渲染、SwiftUI/AppKit/UIKit 入口与配置 |
| `MelismaFormats` | 格式检测、解析、修复、清洗、合并、导出与 `LyricsConverter` |
| `MelismaBackground` | 流动背景视图、配置与 `BackdropRenderPass` |
| `MelismaControls` | 播放/暂停、切歌按钮与 `TransportControls` |
| `MelismaStage` | 背景与歌词的单画布舞台入口与配置 |

`MelismaTTML` 是内部共享目标，不在公开产物中。Demo、Probe、Bench、Parity、Playground、测试、Fixtures 和 `specs/` 属于开发与验证材料，也不构成第三方接入契约。

兼容目标是 Swift 源码兼容：现有接入工程升级到同一主版本的新版本时，不需要修改调用代码即可编译。Swift 不承诺二进制 ABI 稳定；逐帧像素、精确帧耗时、图集页数、绘制次数等诊断字段也不作为业务契约。`render(at:)`、`onFrame`、`snapshotImage(scale:)`、`BackdropRenderPass` 等公开进阶入口仍需保持源码兼容。

## 版本规则

版本号遵循 [Semantic Versioning 2.0.0](https://semver.org/lang/zh-CN/)：

- **MAJOR**：不兼容的公开 API 或已文档化默认行为变更，例如删除或重命名符号、改变参数标签或类型、改变默认配置导致现有接入行为破坏、删除公开枚举 case、新增无默认实现的协议要求、放弃平台，或提高最低系统/Swift 工具链版本。
- **MINOR**：向后兼容的新能力、类型、配置项、默认关闭的行为开关，以及兼容的改进。
- **PATCH**：向后兼容的缺陷修复与安全修复，不改变公开 API 和已文档化默认行为。

新增带默认值的可选参数、新类型或新配置字段通常属于 MINOR；是否破坏源码兼容，以独立消费者工程和兼容性检查的实际结果为准。向公开枚举新增 case 可能破坏穷举 `switch`，无法保持兼容时按 MAJOR 处理。内部目标、内部实现和非公开诊断数据的调整不属于公开 API 变更，但不能改变公开行为。

1.x 的平台下限是 macOS 15、iOS 18、iPadOS 18 和 Swift 6.1+ 工具链；1.x 内不提高这些要求。渲染需要 Metal，播控需要 Core Animation，数据模型与格式处理仅依赖 Foundation。120 Hz ProMotion 受设备、系统、渲染负载和宿主设置影响；模拟器和 CI 不能替代真机验收。

## 废弃与迁移

需要淘汰的公开 API 先在次版本标记 `@available(*, deprecated, message:)`，并在文档与 CHANGELOG 给出替代方案；至少保留一个 MINOR 版本后再考虑在下一个 MAJOR 删除。安全漏洞或无法兼容的正确性问题可以缩短周期，但发布说明必须写明原因。

PR 需要标明公开 API 影响。破坏性变更附迁移示例，并且只进入下一个 MAJOR；不得用删除测试、跳过检查或改写已发布标签的方式规避。

## 兼容性检查

本地和 CI 都以最新 stable 标签为基线，使用 SwiftPM 的 API digester 比较六个公开产物：

```sh
bash script/verify.sh macos   # 包含 API 兼容性检查
bash script/check_api_compatibility.sh
```

本地 `script/verify.sh macos` 与 CI 的 `macOS` job 运行同一命令并输出每个公开产物的结果。标签推送时会排除当前稳定标签，改用上一个 stable 标签；没有更早的稳定标签时跳过并在日志中说明。开发下一个 MAJOR 时，维护者可通过本地环境或 CI 的仓库 Actions variable `API_BASELINE_REF` 传入上一个主版本的最新标签，并在 PR 中保留完整差异与迁移说明；普通的 1.x 开发应保持该变量未设置，不能用跳过检查绕过兼容性要求。

## 发布流程

发布由维护者执行，基于 `main` 上已审查并通过验证的提交：

1. 完成功能或修复 PR，完成与改动范围匹配的本地和/或 CI 验证并在 PR 留下证据（正式版本优先双环境验证）；同步更新 `CHANGELOG.md`、`Documentation/en/CHANGELOG.md`、相关中英文文档与示例。
2. **发布预演**：将目标版本同时写入 `CHANGELOG.md` 与 `Documentation/en/CHANGELOG.md`（均包含 `## [x.y.z] - YYYY-MM-DD` 和底部版本链接），在本地运行 `python3 script/check_release.py --version <version> --dry-run` 核对工作树、双语变更记录、`LICENSE`/`NOTICE`、`.spi.yml` 与六个 `PrivacyInfo.xcprivacy` 隐私清单。随后运行 **Actions → CI → Run workflow** 填写候选版本号（或在本地执行 `bash script/verify.sh all`）。手工 dispatch 会同时运行 macOS/iOS job 与 Release candidate，执行 Release 构建、性能门禁与确定性渲染探针，不会创建或移动任何标签。
3. **打标签**：验证通过后，在 `main` 的同一提交上创建 annotated tag `vX.Y.Z`（预发布使用 `vX.Y.Z-rc.N`）。推荐使用 SSH/GPG 签名标签（`git tag -s vX.Y.Z -m "MelismaKit X.Y.Z"`），本地可用 `python3 script/check_release.py --tag vX.Y.Z --require-main --require-signed-tag` 校验；尚未配置本机签名密钥时可使用未签名的 annotated tag（`git tag -a`），严禁使用 lightweight tag。标签推送后不可移动、不可删除，并会再次触发完整 CI 与 `Release candidate` 检查。
4. **发布与证据**：只有标签对应的验证通过后，才正式发布 GitHub Release（验证未完成前可先保持 Draft）。若 GitHub Runner 等基础设施不可用，记录阻塞并以等价的本地验证完成，不得伪造 CI 结果。GitHub Release Notes 采用**中英双语**结构（分别整理自 `CHANGELOG.md` 与 `Documentation/en/CHANGELOG.md`），写明公开 API 影响、平台支持、验证结果和未验证边界。
5. **失败处理与后续修复**：如果候选版本或已发布版本在打标签后发现问题，**不得删除或移动已推送标签**。直接在 `main` 提交修复后，推进到新的候选标签（如 `vX.Y.Z-rc.2`）或新的修订版本（如 `vX.Y.(Z+1)`），并在发布说明中说明替代关系。

`main` 受 PR、线性历史、仅允许 Squash Merge、解决评审对话、禁止强推/删除和合并后自动删除开发分支的规则保护；必需审批数为 0，适配单维护者模式。本地验证与 CI 是可组合路径，分支保护不强制要求远程状态检查，但所需验证仍必须完成并留下证据。`v*` 标签受禁止更新、移动和删除的规则保护。

## Swift Package Index 与 DocC

[Swift Package Index](https://swiftpackageindex.com/add-a-package) 的基础收录条件：

- 仓库公开可访问；
- 根目录有合法的 `Package.swift`；
- 使用 Swift 5.0 或更高版本；
- 至少有一个语义化版本标签；
- `swift package dump-package` 输出合法 JSON；
- 包 URL 带协议和 `.git` 后缀；
- 使用最新 Swift 工具链可编译；
- 内容遵守其行为准则。

本仓库已满足全部基础收录条件，并已在根目录提供 `.spi.yml`（声明六个公开模块的 `documentation_targets`）以及六个对应的 `.docc` 文档目录（可通过 `xcodebuild docbuild` 本地验证）。提交收录时使用 `https://github.com/kmgcc/melismakit.git`。

## 相关文档

- [贡献指南](../CONTRIBUTING.md)
- [测试指南](TESTING.md)
- [安全策略](../SECURITY.md)
- [行为准则](../CODE_OF_CONDUCT.md)
