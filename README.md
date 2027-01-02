**语言 / Language:** **简体中文** | [English](README.en.md)

[![CI](https://img.shields.io/github/actions/workflow/status/kmgcc/melismakit/ci.yml?branch=main&style=flat-square)](https://github.com/kmgcc/melismakit/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/kmgcc/melismakit?display_name=tag&sort=semver&style=flat-square)](https://github.com/kmgcc/melismakit/releases)
[![License](https://img.shields.io/badge/license-AGPL--3.0--only-blue?style=flat-square)](LICENSE)
[![Platforms](https://img.shields.io/badge/platforms-macOS%2015%2B%20%7C%20iOS%2018%2B-blue?style=flat-square)](#平台支持与-api-稳定性)

<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/images/brand/melismakit-wordmark-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="Documentation/images/brand/melismakit-wordmark-light.png">
    <img src="Documentation/images/brand/melismakit-wordmark-light.png" width="380" alt="MelismaKit">
  </picture>
</h1>

> **Native Music UI Toolkit for Apple Platforms**
>
> 面向 macOS 15+、iOS 18+ 与 iPadOS 18+ 的原生 Swift 音乐界面组件库，提供逐字歌词渲染、封面流动渐变背景、弹簧动效播放控件，以及 12 种歌词格式的解析与转换。
>
> 基于 Core Text、Metal 与 Core Animation 原生构建，渲染节奏跟随显示刷新率（在支持的设备上最高 120 Hz ProMotion）。六个公开模块可按需单独链接，零第三方包依赖，不发起网络请求。

<p align="center">
  <img src="Documentation/images/playback.gif" width="688" alt="MelismaKit 两首曲目的并排动态播放预览，展示逐字扫亮、对唱分列、中文翻译、流动背景与景深模糊">
</p>

MelismaKit 仍处于早期发展阶段。我们希望通过持续维护和改进，让它成为一个可靠、易用的原生音乐界面组件库。目前仍有许多值得完善的地方，欢迎分享使用体验、提出问题或参与贡献。感谢每一位关注和帮助 MelismaKit 成长的人。

## 核心亮点

### 原生逐字歌词渲染

采用 Core Text 排版并由单条 Metal 管线统一绘制，渲染节奏跟随显示刷新率，在支持的设备上最高为 120 Hz ProMotion。字形缓存至单通道纹理图集，逐字扫亮与上下边缘羽化在着色器中解析完成，长音重音辉光与非焦点行景深模糊独立计算。

- 支持平滑逐字扫亮与离散高亮、长音节上浮缩放与辉光、伴唱独立展开收缩、间奏三点呼吸指示。
- 支持对唱左右分列、多语种翻译副行、日文 Ruby 注音、逐字对齐罗马音、RTL 文本及独立拉丁/CJK 字体字重。
- 同时提供 SwiftUI 声明式 / 控制器双入口，以及原生 AppKit / UIKit 视图与原生滚动回弹体验。

| | |
| :---: | :---: |
| <img src="Documentation/images/word-highlight.png" width="440" alt="逐字扫亮与对唱排版"> | <img src="Documentation/images/ruby.png" width="440" alt="主文本上方的 Ruby 注音与罗马音"> |
| 活跃行逐字扫亮与对唱分列 | 日文 Ruby 注音、翻译与罗马音 |
| <img src="Documentation/images/interlude-dots.png" width="440" alt="间奏三点呼吸动效"> | <img src="Documentation/images/glow.png" width="440" alt="长音重音上浮与辉光"> |
| 演唱间隙的间奏三点呼吸 | 长音节重音上浮、辉光与伴唱 |

### 流动封面背景

基于 Metal 流体网格与降采样高斯模糊的封面背景引擎，从专辑封面提取主色调并生成柔和流动的渐变光影。

- 支持封面切换淡入淡出与感知色域调节，帮助明亮封面上的前景文字保持可读。
- 支持四频段音乐能量实时律动；暂停且过渡结束后停止渲染循环。

<p align="center">
  <img src="Documentation/images/backdrop-preview.png" width="688" alt="MelismaBackground 三种不同配色封面的实时 Metal 丝绸流动背景效果">
</p>

### 物理弹簧播放控件

提供播放/暂停形变按钮、上一曲/下一曲三箭头接力按钮与三键控制条，分别适配 macOS 与 iOS/iPadOS 的交互尺寸。

- 弹簧动效与矢量形变交由 Core Animation 渲染服务器执行。
- 支持多种混合模式、可配置触觉反馈与系统减少动态效果。

<p align="center">
  <img src="Documentation/images/controls.gif" width="680" alt="MelismaControls 播放、暂停形变与上一曲、下一曲三箭头接力动画演示">
</p>

### 多格式歌词处理与单画布舞台

- **多格式解析与转换**：纯 Foundation 实现，可直接用于主应用、系统扩展与命令行工具。`LyricsImporter` 支持 TTML、LRC、LRC-A2、YRC、QRC、LYS、LYL、LQE、明文 KRC、SRT、WebVTT，以及显式指定的 SPL。支持时间与结构修复、制作信息清洗、双语/音译辅轨合并以及结构化诊断导出。
- **单画布合体舞台**：将流动背景与逐字歌词合入同一块 Metal 画布与单条命令流中渲染，支持可配置的背景帧步长（默认每两帧重绘一次）。

## 六个公开模块

| 模块 | 内容 |
|---|---|
| `MelismaKit` | 歌词计时、Core Text 排版、Metal 渲染与 SwiftUI / AppKit / UIKit 入口 |
| `MelismaModel` | 格式无关的歌词值模型、时间与元数据语义 |
| `MelismaFormats` | 12 种格式的检测、解析、修复、清洗、合并、导出与一步转换 |
| `MelismaBackground` | 封面驱动的流动背景与可复用 `BackdropRenderPass` |
| `MelismaControls` | 播放/暂停形变按钮、切歌动画与 `TransportControls` |
| `MelismaStage` | 背景与歌词共享 `CAMetalLayer` 的单画布舞台 |

各模块可单独链接，依赖关系与接入方式见[快速开始](Documentation/GETTING_STARTED.md)。

## 安装

Swift Package Manager（macOS 15+、iOS 18+ / iPadOS 18+，Swift 6.1+ 工具链）：

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0")
]
```

在目标中按需链接 `.product(name: "MelismaKit", package: "melismakit")` 等公开产物。完整安装、模块选择与最小接入代码见[快速开始](Documentation/GETTING_STARTED.md) / [Getting Started (EN)](Documentation/en/GETTING_STARTED.md)。

## 平台支持与 API 稳定性

| 项目 | 说明 |
|---|---|
| 支持平台 | macOS 15+、iOS 18+、iPadOS 18+ |
| 开发工具链 | Swift 6.1+（Xcode 16.3+） |
| 图形与系统框架 | 歌词与背景需 Metal；播控需 Core Animation；模型与格式解析仅依赖 Foundation |
| 第三方依赖 | 零外部包依赖，仅链接 Apple 系统框架 |
| 隐私与权限 | 不发起网络请求、不采集遥测、不请求系统权限；六个公开模块均附带 `PrivacyInfo.xcprivacy` |
| API 兼容策略 | 1.x 目标为 Swift 源码兼容并遵循 SemVer；破坏性变更只进入下一个主版本，已发布标签不移动 |

### 当前状态与已知限制

- **Metal 依赖**：歌词与流动背景没有 CPU 绘制回退，在无 Metal 设备的虚拟机或无头环境中视图保持空白；纯歌词解析可单独链接 `MelismaFormats` 或 `MelismaModel`。
- **显示空间混色硬件条件**：在 `MelismaStage` 中读取背景像素的混色（如 `Plus Lighter`）与自适应辉光需要 Apple GPU family 7（A14 / M1 及更新机型）；模拟器和更早机型仅显示近似效果。
- **iOS 滚动期调整 `lyricsFrame`**：在 1.2.x 中，iOS 上滚动期间改变 `MelismaStage` 的 `lyricsFrame` 宽高会中断拖动或惯性滚动；控制栏收起或展开时建议保持 `lyricsFrame` 不变。
- **验证与维护节奏**：实际刷新率取决于设备、系统与渲染负载，CI 和模拟器不能替代真机 120 Hz 验收。当前为单人业余维护，问题修复与演进方向见[公开路线图](Documentation/ROADMAP.md)，API 边界与发布步骤见[API 稳定性与发布规范](Documentation/API_STABILITY.md)。

## 文档与示例

安装配置、模块选择与完整接入代码请查阅文档目录（完整英文文档见 [English Documentation](Documentation/en/README.md)）：

| 文档 | 说明 |
|---|---|
| [快速开始](Documentation/GETTING_STARTED.md) / [English](Documentation/en/GETTING_STARTED.md) | 系统要求、SPM / Xcode 安装、按场景选模块与最小接入示例 |
| [文档总览](Documentation/README.md) / [English](Documentation/en/README.md) | 全部公开模块与专题指南索引 |
| [歌词渲染指南](Documentation/LYRICS.md) | 歌词视图与交互、尾奏状态、非视图歌词时间表与跳转时间 |
| [歌词配置参考](Documentation/CONFIGURATION.md) | 排版、色彩、动效、效果与双端默认配置说明 |
| [流动背景指南](Documentation/BACKGROUND.md) | 封面背景视图、调色分级与音频能量驱动 |
| [播放控件指南](Documentation/CONTROLS.md) | 播控按钮、尺寸规范、混合模式与动效定制 |
| [多格式处理指南](Documentation/FORMATS.md) | 12 种格式解析、清洗修复管线、辅轨合并与导出 |
| [数据模型参考](Documentation/MODEL.md) | 格式无关歌词数据结构与时间语义 |
| [单画布舞台指南](Documentation/STAGE.md) | 背景与歌词合体舞台的使用方式与渲染步长 |
| [播放器时钟与交互集成](Documentation/PLAYBACK_INTEGRATION.md) | 播放时钟同步、倍速、跳转动效与音频分析桥接 |
| [内部架构](Documentation/ARCHITECTURE.md) | 解码、排版、Metal 渲染管线与缓存设计 |
| [性能与基准](Documentation/PERFORMANCE.md) | 帧耗时指标、基准工具与回归验证 |
| [测试指南](Documentation/TESTING.md) | 单元测试、离线渲染探针与一致性校验 |
| [变更记录](CHANGELOG.md) / [English](Documentation/en/CHANGELOG.md) | 各版本功能更新与修复历史 |
| [贡献指南](CONTRIBUTING.md) | 开发环境、分支与 PR、测试、文档与许可证约定（中英双语，欢迎中英文参与） |
| [安全策略](SECURITY.md) | 支持版本与私密漏洞报告（中英双语） |
| [行为准则](CODE_OF_CONDUCT.md) | 社区协作与举报方式（中英双语） |
| [API 稳定性与发布规范](Documentation/API_STABILITY.md) | 公开 API 范围、SemVer、废弃流程、发布步骤与 SPI 收录条件 |
| [公开路线图](Documentation/ROADMAP.md) / [English](Documentation/en/ROADMAP.md) | 近期维护重点、中期探索方向与非目标范围（不含未确定的发布日期） |

- **交互式示例工程**：打开 [Examples/MelismaPlayground](Examples/MelismaPlayground/README.md)（[English](Examples/MelismaPlayground/README.en.md)）中的 `MelismaPlayground.xcodeproj`，可在 macOS / iOS / iPadOS 上预览各模块并实时调参，界面提供简体中文与英文并随系统语言切换。

## 使用 MelismaKit 的项目

- **[Muci](https://player.kmgccc.cn)**（[GitHub](https://github.com/kmgcc/Muci)）：面向 macOS 的原生本地音乐播放器，使用 MelismaKit 驱动逐字歌词、流动封面背景与播放控件。
- **[MeloX](https://melox.luoxe.cn)**（[GitHub](https://github.com/youshen2/MeloX)）：面向 iOS 与 macOS 的原生第三方网易云音乐客户端，使用 MelismaKit 渲染双端逐字歌词。
- **[Melody](https://github.com/ili098/Melody)**：基于 Kumone 开发的第三方网易云音乐 iOS 播放器，使用 MelismaKit 的逐字歌词与播放控件。
- **[EchoNest](https://github.com/lauranthao/EchoNest)**：支持本地与远程音乐库的 iOS 音乐播放器。
- **[Cyanic](https://github.com/AuqarX/Cyanic)**：接入 MelismaKit 的多平台音乐播放器（iOS 端）。
- **[LyricKt](https://github.com/Zennmn/LyricKt)**：以 Kotlin 实现的 Android 原生歌词组件，移植了 MelismaKit 的部分歌词动效。

如果你的应用接入了 MelismaKit，欢迎通过 Pull Request 或 Issue 补充项目名称、链接与使用场景；实际接入中遇到的边界问题也能帮助我们更早发现并修复缺陷。

## 相关项目

- **[apple-like-waves](https://github.com/kmgcc/apple-like-waves)**：参考 Apple 系统动效实现的音频频谱可视化组件，支持 Swift 与 Web，可与 MelismaKit 搭配构建完整的音乐播放界面。
- **[AMLL TTML Database](https://github.com/amll-dev/amll-ttml-db)**：由社区共同维护的逐字歌词库。欢迎通过 [AMLL Hub](https://hub.amll.dev/) 查找歌词、参与制作与贡献，共同丰富逐字歌词生态。

## 致谢与许可证

MelismaKit 的歌词排版、动效曲线与部分格式规则参考了 [AMLL (Apple Music-like Lyrics)](https://github.com/amll-dev/applemusic-like-lyrics) 并在 Apple 平台上以原生 Swift、Metal、Core Text 与 Core Animation 重新实现与扩展。

感谢 AMLL 作者 [@Steve-xmh](https://github.com/Steve-xmh) 与社区贡献者的开源工作。

本项目采用 **GNU Affero General Public License v3.0 (AGPL-3.0-only)** 许可分发。完整许可证条款见 [LICENSE](LICENSE)，版权归属与第三方声明见 [NOTICE](NOTICE)。
