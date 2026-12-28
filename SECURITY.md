[简体中文](#安全策略) | [English](#security-policy)

# 安全策略

## 支持范围

安全修复面向最新的 `1.x` 正式版本。`1.0.0` 之前的历史版本不再维护；升级前请先查看 [CHANGELOG](CHANGELOG.md) 和 [API 稳定性与发布规范](Documentation/API_STABILITY.md)。

## 报告安全问题

不要在公开 Issue 中描述漏洞细节、密钥、用户数据或可利用样本。请使用 GitHub Security Advisories 的私密报告入口（支持中文或英文）：

<https://github.com/kmgcc/melismakit/security/advisories/new>

报告里尽量包含以下信息：

- 受影响的公开模块、平台和最小复现输入；
- 版本号或 commit SHA；
- 影响（崩溃、拒绝服务、越界访问、资源无界增长、信息泄露等）；
- 已经尝试的缓解方式；如果可能，附最小修复建议。

日志、TTML 和截图请先移除密钥、账号信息与未公开的歌词内容。

## 处理方式

维护者会先确认报告，再评估影响范围和适用版本，并在私密 advisory 中协调修复与披露时间。修复会进入新的版本，已发布标签不会被移动。由于这是单人维护的社区项目，响应时间取决于可用时间和问题复杂度，不提供固定 SLA，也不提供漏洞赏金。

## 不在范围内的内容

- 宿主应用的音频播放、曲库、账号、网络抓取和本地权限管理；
- 第三方服务的漏洞或数据问题；
- 仅影响未发布开发分支、且无法证明会影响正式版本的表现问题；
- 缺少最小复现的通用安全扫描结果。

MelismaKit 的许可证与归属信息见 [LICENSE](LICENSE) 和 [NOTICE](NOTICE)。

---

# Security Policy

## Supported Versions

Security fixes are provided for the latest stable `1.x` release. Historical releases prior to `1.0.0` are no longer maintained. Before upgrading, review the [Changelog](Documentation/en/CHANGELOG.md) and the [API Stability and Release Policy](Documentation/en/API_STABILITY.md).

## Reporting a Vulnerability

Do not disclose vulnerability details, credentials, user data, or exploit inputs in public issues. Use GitHub Security Advisories to submit a private report (in **English or Chinese**):

<https://github.com/kmgcc/melismakit/security/advisories/new>

Please include as much of the following as possible:

- affected public module(s), platform(s), and a minimal reproduction input;
- release version or commit SHA;
- impact (crash, denial of service, out-of-bounds access, unbounded resource growth, information disclosure, etc.);
- any mitigations already tried, and a minimal suggested fix if available.

Strip credentials, account details, and private or unlicensed lyrics from logs, TTML files, and screenshots before attaching them.

## Response Process

Maintainers will acknowledge the report, assess scope and affected versions, and coordinate fixes and disclosure timelines within the private advisory. Fixes ship in a new release; published tags are never moved. Because MelismaKit is an independently maintained open-source project, response time depends on availability and complexity—there is no fixed SLA and no bug bounty program.

## Out of Scope

- Host application audio playback, music libraries, accounts, network scraping, and local permission handling;
- Vulnerabilities or data issues in third-party services;
- Issues affecting only unreleased development branches without a demonstrated impact on a released version;
- Generic automated scanner output without a minimal reproduction.

For licensing and third-party attribution, see [LICENSE](LICENSE) and [NOTICE](NOTICE).
