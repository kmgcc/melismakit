[简体中文](README.md) | [English](README.en.md)

# MelismaKit

> **Native Music UI Toolkit for Apple Platforms**
>
> 面向 macOS 15+、iOS 18+ 与 iPadOS 18+ 的原生 Swift 音乐界面组件库。将 Apple Music 级别的逐字歌词动效、封面驱动的流动渐变背景、带物理弹簧手感的播放控件，以及 8 种歌词格式的解析与转换直接带入你的应用。
>
> 基于 Core Text、Metal 与 Core Animation 原生构建，支持最高 120 Hz ProMotion 刷新率；6 个独立模块按需组合，兼顾开箱即用与精细定制。

<p align="center">
  <img src="Documentation/images/playback.gif" width="688" alt="MelismaKit 两首曲目的并排动态播放预览，展示逐字扫亮、对唱分列、中文翻译、流动背景与景深模糊">
</p>

## 核心亮点

### 原生逐字歌词渲染

采用 Core Text 排版并由单条 Metal 管线统一绘制，支持 ProMotion 120 Hz 高刷渲染。字形缓存至轻量纹理图集，逐字扫亮与上下边缘羽化在着色器中解析完成，长音重音辉光与非焦点行景深模糊独立计算，兼顾细腻观感与低功耗。

- 支持平滑逐字扫亮与离散高亮、长音节上浮缩放与辉光、伴唱独立展开收缩、间奏三点呼吸指示。
- 支持对唱左右分列、多语种翻译副行、日文 Ruby 注音、逐字对齐罗马音、RTL 文本及独立拉丁/CJK 字体字重。
- 同时提供 SwiftUI 声明式 / 控制器双入口，以及原生 AppKit / UIKit 视图与系统级滚动手势体验。

| | |
| :---: | :---: |
| <img src="Documentation/images/word-highlight.png" width="440" alt="逐字扫亮与对唱排版"> | <img src="Documentation/images/ruby.png" width="440" alt="主文本上方的 Ruby 注音与罗马音"> |
| 活跃行逐字扫亮与对唱分列 | 日文 Ruby 注音、翻译与罗马音 |
| <img src="Documentation/images/interlude-dots.png" width="440" alt="间奏三点呼吸动效"> | <img src="Documentation/images/glow.png" width="440" alt="长音重音上浮与辉光"> |
| 演唱间隙的间奏三点呼吸 | 长音节重音上浮、辉光与伴唱 |

### 流动封面背景

基于 Metal 流体网格与降采样高斯模糊的封面背景引擎，从专辑封面提取主色调并呈现丝绸般的流动光影。

- 支持封面切换平滑交叉淡入淡出与感知色域调节，在明亮封面上依然保证前景文字清晰可读。
- 支持四频段音乐能量实时律动，播放暂停并过渡结束后自动休眠渲染循环以节省电量。

<p align="center">
  <img src="Documentation/images/backdrop-preview.png" width="688" alt="MelismaBackground 三种不同配色封面的实时 Metal 丝绸流动背景效果">
</p>

### 物理弹簧播放控件

提供播放/暂停形变按钮、上一曲/下一曲三箭头接力按钮与三键控制条，在桌面端与移动端均有自然的触感反馈。

- 弹簧动效与矢量形变直接在 Core Animation 渲染服务器执行，连续快速点击依然顺滑跟手。
- 内置符合 macOS 与 iOS/iPadOS 交互规范的尺寸预设，支持多种混合模式、触觉反馈与系统减少动态效果适配。

<p align="center">
  <img src="Documentation/images/controls.gif" width="680" alt="MelismaControls 播放、暂停形变与上一曲、下一曲三箭头接力动画演示">
</p>

### 多格式歌词处理与单画布舞台

- **多格式解析与转换**：纯 Foundation 实现，可直接用于主应用、系统扩展与命令行工具。支持 TTML、LRC、LRC-A2、YRC、QRC、LYS、LYL、LQE 共 8 种格式的自动识别、时间与结构修复、制作信息清洗、双语/音译辅轨合并以及结构化诊断导出。
- **单画布合体舞台**：将流动背景与逐字歌词合入同一块 Metal 画布与单条命令流中渲染，减少额外图层合成开销，并支持背景半帧率节能绘制。

## 文档与示例

安装配置、模块选择与完整接入代码请查阅文档目录：

| 文档 | 说明 |
|---|---|
| [快速开始](Documentation/GETTING_STARTED.md) / [Getting Started (EN)](Documentation/GETTING_STARTED.en.md) | 系统要求、SPM / Xcode 安装、按场景选模块与最小接入示例 |
| [文档总览](Documentation/README.md) | 全部公开模块与专题指南索引 |
| [歌词渲染指南](Documentation/LYRICS.md) | 歌词视图与交互、尾奏状态、自定义界面的时间表（未发布） |
| [歌词配置参考](Documentation/CONFIGURATION.md) | 排版、色彩、动效、效果与双端默认配置说明 |
| [流动背景指南](Documentation/BACKGROUND.md) | 封面背景视图、调色分级与音频能量驱动 |
| [播放控件指南](Documentation/CONTROLS.md) | 播控按钮、尺寸规范、混合模式与动效定制 |
| [多格式处理指南](Documentation/FORMATS.md) | 8 种格式解析、清洗修复管线、辅轨合并与导出 |
| [数据模型参考](Documentation/MODEL.md) | 格式无关歌词数据结构与时间语义 |
| [单画布舞台指南](Documentation/STAGE.md) | 背景与歌词合体舞台的使用方式与渲染步长 |
| [播放器时钟与交互集成](Documentation/PLAYBACK_INTEGRATION.md) | 播放时钟同步、倍速、跳转动效与音频分析桥接 |
| [内部架构](Documentation/ARCHITECTURE.md) | 解码、排版、Metal 渲染管线与缓存设计 |
| [性能与基准](Documentation/PERFORMANCE.md) | 帧耗时指标、基准工具与回归验证 |
| [测试指南](Documentation/TESTING.md) | 单元测试、离线渲染探针与一致性校验 |
| [变更记录](CHANGELOG.md) | 各版本功能更新与修复历史 |

- **交互式示例工程**：打开 [Examples/MelismaPlayground](Examples/MelismaPlayground/README.md) 中的 `MelismaPlayground.xcodeproj`，可在 macOS / iOS / iPadOS 上直接预览各模块效果并实时调试配置。

## 使用 MelismaKit 的项目

- **[Muci](https://player.kmgccc.cn)**（[GitHub](https://github.com/kmgcc/Muci)）：面向 macOS 的原生本地音乐播放器，使用 MelismaKit 驱动逐字歌词、流动封面背景与播放控件。
- **[MeloX](https://melox.luoxe.cn)**（[GitHub](https://github.com/youshen2/MeloX)）：面向 iOS 与 macOS 的原生第三方网易云音乐客户端，使用 MelismaKit 渲染双端逐字歌词。

如果你的开源或商业应用使用了 MelismaKit，欢迎通过 Pull Request 或 Issue 提交项目名称、链接与使用说明。

## 相关项目

- **[apple-like-waves](https://github.com/kmgcc/apple-like-waves)**：参考 Apple 系统动效实现的音频频谱可视化组件，支持 Swift 与 Web，可与 MelismaKit 搭配构建完整的音乐播放界面。

## 致谢与许可证

MelismaKit 的歌词排版、动效曲线与部分格式规则参考了 [AMLL (Apple Music-like Lyrics)](https://github.com/amll-dev/applemusic-like-lyrics) 并在 Apple 平台上以原生 Swift、Metal、Core Text 与 Core Animation 重新实现与扩展。感谢 AMLL 作者 [@Steve-xmh](https://github.com/Steve-xmh) 与社区贡献者的开源工作。

本项目采用 **GNU Affero General Public License v3.0 (AGPL-3.0-only)** 许可分发。完整许可证条款见 [LICENSE](LICENSE)，版权归属与第三方声明见 [NOTICE](NOTICE)。
