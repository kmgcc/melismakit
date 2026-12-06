# MelismaKit

> **像素级接近 Apple Music / AMLL 的歌词动画，面向 Apple 平台的原生 Swift 歌词组件。**
>
> 细腻流畅的逐字高亮、富有弹性的歌词滚动、随演唱起伏的重音动效，以及自然的景深模糊。丰富的外观与动画参数，让歌词自然融入你自己的应用设计。
>
> MelismaKit 基于 [AMLL](https://github.com/steve-xmh/applemusic-like-lyrics) 转写为 Swift，并针对 Apple 平台持续优化与扩展。采用 Core Text 与 Core Animation 原生渲染，无需 WebView，支持最高 120 Hz 刷新率，统一适用于 macOS、iOS 和 iPadOS。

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
- **弹簧运动与景深模糊**：按实际显示行数动态调节滚动弹簧时长，切行过渡紧致自然；非焦点行按距离施加景深模糊，点击跳转支持双向级联跟进，手动滚动时自动解除模糊并在停顿后回弹跟随。
- **多语言与多声部排版**：拉丁与 CJK 字体、字重独立配置，原生处理 RTL 文本、Emoji 与组合字符；完整支持对唱左右分列、多语种翻译副行、日文 Ruby 注音及罗马音。
- **纯原生高帧率渲染**：基于 Core Text 排版与 Core Animation 图层合成，macOS 结合 Core Image，iOS / iPadOS 采用离主线程 vImage 渐进模糊阶梯与 `shadowPath` 辉光，支持 120 Hz ProMotion 刷新，无 WebView 内存占用与首屏加载延迟。
- **跨平台统一接入与交互**：单一 Swift Package 同时支持 macOS、iOS 和 iPadOS，提供 SwiftUI、AppKit 与 UIKit 入口；内置点击跳转、手动浏览事件 `onUserScroll`、长按回调 `onLongPress` 以及可扩展的上下文菜单。

## 系统要求

- macOS 15 或更高版本
- iOS 18 / iPadOS 18 或更高版本
- Swift 6.1 或更高版本工具链（Package 使用 Swift 5 语言模式）

## 安装

### Swift Package Manager

在 `Package.swift` 中添加依赖：

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "0.5.2")
]
```

在目标中链接所需产物：

```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "MelismaKit", package: "melismakit"),
        .product(name: "MelismaKitSwiftUI", package: "melismakit")
    ]
)
```

### Xcode

选择 **File → Add Package Dependencies…**，输入仓库地址 `https://github.com/kmgcc/melismakit.git`，设定版本规则后勾选 `MelismaKit` 与 `MelismaKitSwiftUI`。若仅使用 AppKit 或 UIKit，只链接 `MelismaKit` 即可。

## 快速接入

### SwiftUI（macOS / iOS / iPadOS 通用）

`LyricsView` 持有渲染、计时与交互状态。在控制器或模型中持有该视图实例，SwiftUI 通过 `MelismaKitViewRepresentable` 直接挂载：

```swift
import MelismaKit
import MelismaKitSwiftUI
import SwiftUI

@MainActor
final class LyricsController: ObservableObject {
    let view = LyricsView(frame: .zero)
    var onSeek: ((Double) -> Void)?

    init() {
        var configuration = LyricsConfiguration()
        configuration.fontSize = 32
        configuration.showTranslation = true
        view.configuration = configuration
        view.onSeek = { [weak self] mediaTime in
            self?.onSeek?(mediaTime)
        }
    }

    func load(_ ttml: Data, at mediaTime: Double, playing: Bool) throws {
        try view.load(ttml: ttml, time: mediaTime, playing: playing)
    }

    func update(mediaTime: Double, playing: Bool) {
        view.synchronize(time: mediaTime, playing: playing)
    }
}

struct LyricsPanel: View {
    @StateObject private var controller = LyricsController()
    let ttml: Data

    var body: some View {
        MelismaKitViewRepresentable(view: controller.view)
            .task { try? controller.load(ttml, at: 0, playing: false) }
    }
}
```

### AppKit 与 UIKit

`LyricsView` 继承自 `MelismaPlatformView`（macOS 为 `NSView`，iOS / iPadOS 为 `UIView`），两端的加载与同步接口完全一致：

```swift
import MelismaKit

let lyricsView = LyricsView(frame: .zero)
try lyricsView.load(ttml: ttmlData, time: mediaTime, playing: isPlaying)

// 播放、暂停或进度更新时同步当前媒体时间（单位：秒）
lyricsView.synchronize(time: mediaTime, playing: isPlaying)
```

### 同步时间与点击跳转

`load`、`install` 与 `synchronize` 均接收单位为秒的媒体时间。`LyricsView` 会在两次采样之间按 `hostTime` 自动插值，宿主只需在状态变化或常规进度回调时同步，无需自行起高频定时器：

```swift
func seek(to mediaTime: Double, cascade: Bool = false) {
    player.seek(to: mediaTime)
    lyricsView.synchronize(
        time: mediaTime,
        playing: player.isPlaying,
        seek: true,
        motion: cascade ? .cascade : .immediate
    )
}
```

- 拖动进度条时使用 `motion: .immediate`，歌词栈立即对齐。
- 响应 `onSeek` 点击歌词跳转时使用 `motion: .cascade`，播放级联跟进动画。

### 后台异步解码

较大的 TTML 文件可在后台线程解码，完成后再安装到视图：

```swift
@MainActor
func loadInBackground(_ data: Data, into view: LyricsView) async throws {
    let document = try await TTMLDecoder().decodeAsync(data)
    view.install(document: document, time: 0, playing: false)
}
```

解码失败时抛出 `LyricsError.invalidTTML`，原有歌词画面保持不变。更多生命周期管理、缓存释放、多视图同步与 iOS ProMotion 配置见 [接入指南](Documentation/INTEGRATION.md)。

## 自定义配置

所有外观、排版、色彩与动画参数都通过值类型 `LyricsConfiguration` 配置，修改后即时生效：

```swift
var configuration = LyricsConfiguration()
configuration.fontName = LyricsConfiguration.systemFontName
configuration.fontNameCJK = "PingFang SC"
configuration.fontSize = 34
configuration.alignPosition = 0.32
configuration.springDuration = 0.55
configuration.springBounce = 0.75
configuration.showTranslation = true
configuration.showRuby = true
configuration.palette.mainActive = .white
configuration.palette.mainInactive = LyricsColor(0.52, 0.55, 0.60)
configuration.inactiveRowOpacity = 0.9
configuration.motion.focusInterludeSlot = true
configuration.fpsCap = 60
configuration.renderScale = 0.75
lyricsView.configuration = configuration
```

- 滚动弹簧默认随当前行实际显示行数动态调节时长，可通过 `springDuration`、`springBounce` 与 `motion.dynamicSpringDuration` 调整；如需完全接管物理参数，可直接指定 `positionSpring`。
- 手动滚动浏览时可通过 `onUserScroll` 联动隐藏或恢复播放器控件；长按歌词行默认提供复制菜单（支持通过 `contextMenuItems` 追加自定义菜单项），也可设置 `onLongPress` 接管长按事件以实现歌词分享等交互。

完整配置项、平台默认值与常用预设见 [配置参考](Documentation/CONFIGURATION.md)。

## 歌词格式支持

内置 `TTMLDecoder` 支持 AMLL 风格的逐字 TTML 歌词：

- 默认按绝对媒体时间解析 `begin` / `end`；若输入为通用 W3C 父子相对时间文档，可初始化 `TTMLDecoder(profile: .w3cRelative)`。
- 支持逐字 `span`、行级计时、对唱声部、伴唱、日文 Ruby 注音、翻译、罗马音、间奏标记及常见 iTunes / AMLL 元数据。
- 对于 LRC、YRC、ASS 等其他歌词格式，可在宿主侧转换为 TTML，或直接构造 `LyricsDocument` 传入 `install(document:)`。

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
| [内部架构](Documentation/ARCHITECTURE.md) | 解码、计时、排版、Core Animation / vImage 渲染管线与缓存设计 |
| [性能与基准](Documentation/PERFORMANCE.md) | 实测数据、复现命令、iOS 渲染优化与 CI 性能门禁 |
| [测试指南](Documentation/TESTING.md) | macOS 与 iOS 单元测试、Demo、Probe、Bench 与上游对照工具 |
| [贡献指南](CONTRIBUTING.md) | 开发环境、测试检查、提交规范与发布流程 |
| [变更记录](CHANGELOG.md) | 各版本更新说明 |

## 使用 MelismaKit 的项目

- **[Muci](https://player.kmgccc.cn)**（[GitHub](https://github.com/kmgcc/Muci)）— 面向 macOS 的原生本地音乐播放器，使用 MelismaKit 驱动主窗口、全屏与自定义皮肤的逐字歌词界面。
- **[MeloX](https://melox.luoxe.cn)**（[GitHub](https://github.com/youshen2/MeloX)）— 面向 iOS 与 macOS 的原生第三方网易云音乐客户端，使用 MelismaKit 驱动双端逐字歌词渲染。

如果你的应用正在使用 MelismaKit，欢迎提交 PR 或 Issue 加入列表。

## 致谢与许可证

MelismaKit 基于 [AMLL (Apple Music-like Lyrics)](https://github.com/steve-xmh/applemusic-like-lyrics) 转写为 Swift，并在此基础上针对 Apple 平台持续进行原生渲染适配、性能优化与功能演进。感谢 AMLL 作者 [@Steve-xmh](https://github.com/Steve-xmh) 与所有贡献者在 TTML 歌词规范、逐字动效曲线与交互细节上的开源贡献。

本项目采用 **GNU Affero General Public License v3.0 (AGPL-3.0)** 分发。完整许可证条款见 [LICENSE](LICENSE)，第三方版权与修改声明见 [NOTICE](NOTICE)。
