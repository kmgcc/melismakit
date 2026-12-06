# MelismaKit

> macOS、iOS 与 iPadOS 上的原生逐字歌词渲染组件。

传入 TTML 歌词与当前播放时间，MelismaKit 即可在屏幕上渲染随音乐推进的逐字动画歌词——逐字扫亮、弹簧滚动、景深模糊、对唱分列与间奏呼吸点均由原生图层直接驱动。一个 Swift Package 同时支持 macOS 15 与 iOS / iPadOS 18，提供 SwiftUI、AppKit 与 UIKit 接入方式。

<img src="Documentation/images/playback-preview.webp" width="688" alt="两首歌的歌词截图，展示逐字高亮、对唱和中文翻译">

<img src="Documentation/images/playback.gif" width="688" alt="两首歌的并排歌词播放预览">

## 为什么选择 MelismaKit

- **纯原生渲染，无 WebView 开销**：使用 Core Text 排版、Core Animation 图层合成与平台原生模糊管线（macOS 使用 Core Image，iOS 使用离主线程 vImage 渐进模糊阶梯），没有浏览器内核的内存占用与首屏加载延迟，支持 120 Hz ProMotion 刷新。
- **细致的逐字动效**：支持卡拉 OK 平滑扫亮、长音重音上浮与辉光、按实际显示行数动态调节的弹簧滚动、非焦点行景深模糊、伴唱展开收缩、间奏三点呼吸以及双向点击跳转级联。
- **完整的多语言与多声部排版**：拉丁与 CJK 可分别指定字体和字重，原生处理 RTL、Emoji 与组合字符；支持对唱左右分列、翻译副行、日文 Ruby 注音以及与汉字/假名逐字对齐的罗马音。
- **边界清晰，易于集成**：组件只负责歌词解码、排版、动画与手势交互，由宿主传入媒体时间驱动，不介入音频播放、曲库、封面或主题管理。双端工程（macOS + iOS）共享同一个包与同一套配置模型。

## 效果一览

| | |
|---|---|
| ![逐字高亮](Documentation/images/word-highlight.png) | ![主文本上方的 Ruby 注音](Documentation/images/ruby.png) |
| 活跃行的逐字扫亮 | Ruby 注音、翻译与罗马音 |
| ![两行歌词之间的间奏点](Documentation/images/interlude-dots.png) | ![长音节处的重音发光](Documentation/images/glow.png) |
| 演唱间隙中的间奏呼吸点 | 由逐字时间驱动的重音与辉光 |

## 系统要求

- macOS 15 或更高版本
- iOS 18 / iPadOS 18 或更高版本
- Swift 6.1 或更高版本的兼容工具链（包使用 Swift 5 语言模式）

## 安装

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

在 Xcode 中选择 **File → Add Package Dependencies…**，输入 `https://github.com/kmgcc/melismakit.git`，选择版本规则后勾选 `MelismaKit` 与 `MelismaKitSwiftUI`。仅使用 AppKit 或 UIKit 时，只链接 `MelismaKit` 即可。

## 快速上手

### SwiftUI（macOS / iOS 通用）

`LyricsView` 持有全部渲染与交互状态。在控制器或模型中创建它，SwiftUI 仅通过 `MelismaKitViewRepresentable` 负责挂载：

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

### AppKit / UIKit

`LyricsView` 在 macOS 上继承 `NSView`，在 iOS 上继承 `UIView`，调用方式一致：

```swift
import MelismaKit

let lyrics = LyricsView(frame: .zero)
try lyrics.load(ttml: ttmlData, time: mediaTime, playing: isPlaying)

// 播放、暂停或进度同步时更新当前媒体时间（秒）
lyrics.synchronize(time: mediaTime, playing: isPlaying)
```

### 同步时间与点击跳转

`load`、`install` 与 `synchronize` 均接收**媒体时间**（单位：秒）。宿主不需要高频推送时间，`LyricsView` 会按 `hostTime` 在两次采样之间做平滑插值：

1. 在播放、暂停、切歌与恢复时调用 `synchronize(time:playing:)`。
2. 拖动进度条时传入 `seek: true` 与 `motion: .immediate`，让歌词栈立即定位。
3. 点击某行歌词时，`onSeek` 会回传该行的源媒体时间；执行播放器跳转后，传入 `motion: .cascade` 即可播放级联跟进动画。

```swift
func seek(to mediaTime: Double, cascade: Bool = false) {
    player.seek(to: mediaTime)
    lyrics.synchronize(
        time: mediaTime,
        playing: player.isPlaying,
        seek: true,
        motion: cascade ? .cascade : .immediate
    )
}
```

### 异步解码

较大的歌词文件可以在后台解码，完成后安装到视图：

```swift
@MainActor
func loadInBackground(_ data: Data, into view: LyricsView) async throws {
    let document = try await TTMLDecoder().decodeAsync(data)
    view.install(document: document, time: 0, playing: false)
}
```

解码失败时抛出 `LyricsError.invalidTTML`，原有歌词画面保持不变。

## 常用配置

外观与动效全部通过值类型 `LyricsConfiguration` 调整，赋值后即时生效：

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
configuration.fpsCap = 60
configuration.renderScale = 0.75
view.configuration = configuration
```

- 位置弹簧优先调节 `springDuration` 与 `springBounce`，默认随当前行实际显示行数动态缩放时长（可通过 `motion.dynamicSpringDuration` 开关）；需要完全自定义物理参数时再设置 `positionSpring`。
- 手动滚动浏览时可监听 `onUserScroll` 联动隐藏播放器控件；长按歌词行默认提供复制菜单（可通过 `contextMenuItems` 追加自定义项），也可通过 `onLongPress` 完全接管长按行为（例如弹出歌词分享页）。

全部配置项与平台默认值见 [配置参考](Documentation/CONFIGURATION.md)。

## 歌词格式支持

内置 `TTMLDecoder` 支持 AMLL 风格的逐字 TTML：

- 默认按绝对媒体时间解析 `begin` / `end`；通用 W3C 父子相对时间文档可使用 `TTMLDecoder(profile: .w3cRelative)`。
- 支持逐字 `span`、行级计时、对唱、伴唱、Ruby 注音、翻译、罗马音、间奏标记与常见 iTunes / AMLL 元数据。
- LRC、YRC、ASS 等格式可先转换为 TTML，或直接构造 `LyricsDocument` 传入 `install(document:)`。

## 生命周期与性能建议

- 每个可见歌词区域持有一个 `LyricsView`；视图被遮挡或切出屏幕时将 `automaticDisplayUpdates` 设为 `false`，重新可见时恢复为 `true`。
- 销毁视图前调用 `releaseRenderingResources()`；进入后台时可调用 `pruneTransientCaches()` 释放视口外字形缓存。
- 浮层覆盖歌词区域时，通过 `setPointerInteractionSuppressed(_:)` 暂停悬停响应。
- iPhone ProMotion 机型需在宿主 `Info.plist` 中开启 `CADisableMinimumFrameDurationOnPhone` 以启用 120 Hz。

更多细节见 [接入指南](Documentation/INTEGRATION.md) 与 [性能](Documentation/PERFORMANCE.md)。

## Demo 与基准工具（macOS）

```sh
# 运行 AppKit Demo（内置逐字、逐行、辉光、对唱/Ruby、伴唱样本）
swift run MelismaKitDemo

# 打开自定义 TTML
swift run MelismaKitDemo --ttml /path/to/lyrics.ttml

# 确定性渲染探针，输出帧耗时与缓存统计
swift run MelismaKitProbe Sources/MelismaKitDemo/Resources/complex.ttml /tmp/probe 10 760 720 --paused

# 120 行歌词 120fps 性能基准
swift run -c release MelismaKitBench --scale 120
```

## 文档索引

| 文档 | 内容 |
|---|---|
| [接入指南](Documentation/INTEGRATION.md) | 生命周期、时钟、Seek、SwiftUI 边界与多 surface |
| [配置参考](Documentation/CONFIGURATION.md) | 全部配置项、默认值、枚举与常用组合 |
| [架构](Documentation/ARCHITECTURE.md) | 解码、计时、排版、图层与性能设计 |
| [性能](Documentation/PERFORMANCE.md) | 参考测量、复现命令与 CI 阈值 |
| [测试指南](Documentation/TESTING.md) | 单元测试、Demo、Probe、Bench 与视觉检查 |
| [贡献指南](CONTRIBUTING.md) | 开发环境、提交规范、PR 与发布流程 |
| [变更记录](CHANGELOG.md) | 版本历史 |
| [许可证](Documentation/LICENSING.md) | AGPL 3.0 与第三方归属 |
| [源码溯源](Documentation/PROVENANCE.md) | 派生、原创与待考条目 |

## 致谢与实现来源

MelismaKit 的计时、布局、动效与交互模型转写自 [AMLL](https://github.com/steve-xmh/applemusic-like-lyrics)（Apple Music-like Lyrics）的 `packages/core` 与 `packages/ttml`，属于原生 Swift 派生作品。完整范围见 [NOTICE](NOTICE)，逐符号记录见 [源码溯源](Documentation/PROVENANCE.md)。

感谢 [AMLL](https://github.com/steve-xmh/applemusic-like-lyrics) 作者 [@Steve-xmh](https://github.com/Steve-xmh) 与所有贡献者在 TTML 歌词规范、逐字高亮曲线和动效细节上的开源积累。本项目最初源于我们的本地 macOS 播放器，随后独立为面向 Apple 平台的开源歌词组件，与 AMLL 各自维护。

## 许可证

本项目采用 GNU Affero 通用公共许可证第 3 版（AGPL 3.0）分发。完整条款见 [LICENSE](LICENSE)，第三方归属见 [NOTICE](NOTICE)。
