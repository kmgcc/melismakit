# MelismaKit

> **像素级接近 Apple Music / AMLL 的歌词动画，面向 Apple 平台的原生 Swift 歌词组件。**
>
> 细腻流畅的逐字高亮、富有弹性的歌词滚动、随演唱起伏的重音动效，以及自然的景深模糊。丰富的外观与动画参数，让歌词自然融入你自己的应用设计。
>
> MelismaKit 基于 [AMLL](https://github.com/steve-xmh/applemusic-like-lyrics) 转写为 Swift，并针对 Apple 平台持续优化与扩展。采用 Core Text 排版和 Metal 渲染，无需 WebView，可在支持的设备上请求最高 120 Hz 刷新率，统一适用于 macOS、iOS 和 iPadOS。

<p align="center">
  <img src="Documentation/images/playback-preview.webp" width="688" alt="MelismaKit 歌词静态预览，展示逐字高亮、对唱分列、中文翻译与景深模糊">
</p>

## 效果预览

<p align="center">
  <img src="Documentation/images/playback.gif" width="688" alt="MelismaKit 两首曲目的并排动态播放预览">
</p>

| | |
| :---: | :---: |
| <img src="Documentation/images/word-highlight.png" width="460" alt="逐字扫亮与对唱排版"> | <img src="Documentation/images/ruby.png" width="460" alt="主文本上方的 Ruby 注音与罗马音"> |
| 活跃行逐字扫亮与对唱分列 | 日文 Ruby 注音、翻译与罗马音 |
| <img src="Documentation/images/interlude-dots.png" width="460" alt="间奏三点呼吸动效"> | <img src="Documentation/images/glow.png" width="460" alt="长音重音上浮与辉光"> |
| 演唱间隙中的间奏三点呼吸 | 长音节重音上浮、辉光与伴唱 |

## 功能特性

- **逐字动画与重音表现**：支持平滑卡拉 OK 扫亮与离散高亮两种模式；长音节自动触发上浮、缩放与辉光，伴唱人声独立展开与收缩，长间隙显示三点呼吸间奏标记。
- **弹簧运动与景深模糊**：按相邻乐句节奏动态调节滚动弹簧时长，切行过渡紧致自然；非焦点行按距离施加景深模糊，点击跳转支持双向级联跟进，手动滚动时自动解除模糊并在停顿后回弹跟随。
- **多语言与多声部排版**：拉丁与 CJK 字体、字重独立配置，原生处理 RTL 文本、Emoji 与组合字符；完整支持对唱左右分列、多语种翻译副行、日文 Ruby 注音及罗马音。
- **纯原生高帧率渲染**：Core Text 排版后由单条 Metal 管线绘制。字形进 `.r8Unorm` 图集，逐字扫光在着色器里解析计算，重音辉光在局部多尺度纹理上重建反平方衰减，非焦点行的景深模糊逐行独立计算、半径大时降到 1/2 或 1/4 分辨率，支持 120 Hz ProMotion 刷新。
- **跨平台统一接入与交互**：单一 Swift Package 同时支持 macOS、iOS 和 iPadOS，提供 SwiftUI、AppKit 与 UIKit 入口；内置点击跳转、手动浏览事件 `onUserScroll`、长按回调 `onLongPress` 以及可扩展的上下文菜单。
- **独立或合体舞台**：`LyricsView` 输出透明底 Metal 画布，可任意叠在纯色、图片或毛玻璃上；需要背景与歌词共享同一个绘制目标时使用 `MelismaStage`，背景默认半速重绘、歌词跟随刷新率。

## 系统要求

- macOS 15 或更高版本
- iOS 18 / iPadOS 18 或更高版本
- Swift 6.1 或更高版本工具链（Package 使用 Swift 5 语言模式）

## 安装

此页对应 **1.0 开发分支，尚未发布正式标签**。使用旧版请查阅 [0.5.2 文档](https://github.com/kmgcc/melismakit/tree/v0.5.2)；升级前请阅读[迁移指南](MIGRATION.md)。歌词渲染需要 Metal，解析歌词无需 GPU。

| 按需链接的库 | 用途 |
|---|---|
| `MelismaKit` | SwiftUI `LyricsPlayer`、原生 `LyricsView`、`LyricsController` 与 TTML 解码 |
| `MelismaModel` | 只需要文档、行、词等值类型 |
| `MelismaFormats` | 多格式解析、修复、清洗、合并与导出 |
| `MelismaBackground` | 独立的流动背景 |
| `MelismaControls` | 播放、暂停与切歌按钮 |
| `MelismaStage` | 同一画布合成背景和歌词；使用 `LyricsController` 时显式链接并导入 `MelismaKit` |

### Swift Package Manager

在 `Package.swift` 中添加依赖：

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", branch: "develop/1.0")
]
```

在目标中链接所需产物：

```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "MelismaKit", package: "melismakit")
    ]
)
```

### Xcode

选择 **File → Add Package Dependencies…**，输入 `https://github.com/kmgcc/melismakit.git`，使用 Branch 规则 `develop/1.0`。SwiftUI、AppKit、UIKit 的基本接入都只需勾选 `MelismaKit`。正式标签发布后再切换版本规则，避免生产构建跟随开发分支。

## 快速接入

用 `let document = try await TTMLDecoder().decodeAsync(data)` 解析一次歌词。播放器以秒为单位提供进度，接收点击事件后自行跳转：

```swift
import MelismaKit
import SwiftUI

struct LyricsPanel: View {
    let document: LyricsDocument
    let seconds: Double
    let isPlaying: Bool
    let seek: (Double) -> Void

    var body: some View {
        LyricsPlayer(document: document, time: seconds, isPlaying: isPlaying)
            .onLineTap { seek($0.seekTime) }
    }
}
```

高频采样或倍速播放可用 `LyricsPlayer(controller:)`，通过 `LyricsController.synchronize` 直接更新时钟。AppKit 和 UIKit 使用 `LyricsView(frame:)`。参见[独立 Swift 6 客户端](Examples/ConsumerSmoke)和[接入指南](Documentation/INTEGRATION.md)。

## 自定义配置

字号与中英文字体、色板、景深模糊、滚动弹簧、对唱/伴唱与 Ruby 显隐、间奏焦点、渲染倍率与帧率上限均通过值类型 `LyricsConfiguration` 实时调整。

全部配置项、macOS / iOS 默认值差异与常用预设组合，请参阅 **[配置参考](Documentation/CONFIGURATION.md)**。

## 歌词格式支持

内置 `TTMLDecoder` 支持 AMLL 风格的逐字 TTML 歌词：

- 默认按绝对媒体时间解析 `begin` / `end`；若输入为通用 W3C 父子相对时间文档，可初始化 `TTMLDecoder(profile: .w3cRelative)`。
- 支持逐字 `span`、行级计时、对唱声部、伴唱、日文 Ruby 注音、翻译、罗马音、间奏标记及常见 iTunes / AMLL 元数据。
- 另行链接 `MelismaFormats` 后，`try await LyricsPipeline(.playback).processAsync(data).document` 可处理 LRC、LRC A2、YRC、QRC、LYS、LYL、LQE 和 TTML。其他格式（如 ASS）请先转换或构造 `LyricsDocument`。

## Demo 与详细文档

在 macOS 上可直接运行仓库内置的 Demo、渲染探针与性能基准：

```sh
# 运行 AppKit Demo（内置逐字、逐行、辉光、对唱/Ruby 与伴唱样本）
swift run MelismaKitDemo

# 打开自定义 TTML 文件
swift run MelismaKitDemo --ttml /path/to/lyrics.ttml

# 确定性渲染探针，输出帧耗时与缓存统计
swift run MelismaKitProbe Sources/MelismaKitDemo/Resources/complex.ttml /tmp/probe 10 760 720 --paused

# 120 行歌词 120fps 性能基准
swift run -c release MelismaKitBench --scale 120
```

详细文档：

| 文档 | 说明 |
|---|---|
| [文档总览](Documentation/README.md) | 全部技术文档导航 |
| [接入指南](Documentation/INTEGRATION.md) | 跨平台挂载、生命周期、时钟、Seek、交互回调与多视图管理 |
| [配置参考](Documentation/CONFIGURATION.md) | 完整配置项、macOS / iOS 默认值、枚举与常用组合 |
| [内部架构](Documentation/ARCHITECTURE.md) | 解码、计时、排版、Metal 渲染管线与缓存设计 |
| [性能与基准](Documentation/PERFORMANCE.md) | 离屏 GPU、窗口呈现、历史 CPU 数据与本地回归检查 |
| [测试指南](Documentation/TESTING.md) | macOS 与 iOS 单元测试、Demo、Probe、Bench 与像素一致性工具 |
| [贡献指南](CONTRIBUTING.md) | 开发环境、测试检查、提交规范与发布流程 |
| [变更记录](CHANGELOG.md) | 各版本更新说明 |

## 使用 MelismaKit 的项目

- **[Muci](https://player.kmgccc.cn)**（[GitHub](https://github.com/kmgcc/Muci)）— 面向 macOS 的原生本地音乐播放器，使用 MelismaKit 驱动主窗口、全屏与自定义皮肤的逐字歌词界面。
- **[MeloX](https://melox.luoxe.cn)**（[GitHub](https://github.com/youshen2/MeloX)）— 面向 iOS 与 macOS 的原生第三方网易云音乐客户端，使用 MelismaKit 驱动双端逐字歌词渲染。

如果你的应用正在使用 MelismaKit，欢迎提交 PR 或 Issue 加入列表。

## 致谢与许可证

MelismaKit 基于 [AMLL (Apple Music-like Lyrics)](https://github.com/steve-xmh/applemusic-like-lyrics) 转写为 Swift，并在此基础上针对 Apple 平台持续进行原生渲染适配、性能优化与功能演进。感谢 AMLL 作者 [@Steve-xmh](https://github.com/Steve-xmh) 与所有贡献者在 TTML 歌词规范、逐字动效曲线与交互细节上的开源贡献。

本项目采用 **GNU Affero General Public License v3.0 (AGPL-3.0)** 分发。完整许可证条款见 [LICENSE](LICENSE)，第三方版权与修改声明见 [NOTICE](NOTICE)。
