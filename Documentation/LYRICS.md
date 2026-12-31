[简体中文](LYRICS.md) | [English](en/LYRICS.md)

# 歌词组件指南

`MelismaKit` 是面向 macOS 15+、iOS 18+ 和 iPadOS 18+（Swift 6.1+ 工具链）的原生歌词呈现模块，面向需要在 SwiftUI、AppKit 或 UIKit 应用中展示逐字或逐行同步歌词的开发者。

模块负责 TTML 解码、时序预处理、Core Text 排版、Metal 字形图集与景深辉光渲染、弹簧滚动以及点击/浏览交互。所有输入均为值类型文档、配置对象和媒体时钟，不绑定曲库、音频引擎或主题持久化。

导入 `MelismaKit` 时，模块通过公共导出直接暴露 `MelismaModel` 与 `MelismaTTML` 的常用类型，无需额外显式导入这两个模块：

- 数据模型：`LyricsDocument`、`LyricGroup`、`LyricLine`、`LyricWord`、`LyricTextLayer`、`LyricRange`、`RubySyllable`、`LyricsTimingMode`、`LyricsDiagnostic`、`LyricsMetadataKey`。
- TTML 解码：`TTMLDecoder`、`TTMLDecoderOptions`、`TTMLTimingProfile`、`TTMLDecodingError`。

完整 8 组样式与行为参数见[配置参考](./CONFIGURATION.md)，与 `AVPlayer` 联动的端到端时钟同步流程见[播放器集成指南](./PLAYBACK_INTEGRATION.md)。

## 安装与模块选择

在 `Package.swift` 中仅需链接 `MelismaKit` 即可获得 TTML 解码与完整歌词界面。如果还需要解析、修复或清洗 LRC、YRC、QRC、Lyricify 等多格式歌词，或合并外挂翻译/罗马音轨，再额外链接 `MelismaFormats`。

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0")
],
targets: [
    .target(
        name: "MyPlayer",
        dependencies: [
            .product(name: "MelismaKit", package: "melismakit"),
            // 仅在需要 LRC / YRC / QRC / Lyricify 时追加
            .product(name: "MelismaFormats", package: "melismakit"),
        ]
    )
]
```

解码与装载遵循同一条数据流：在后台任务中把原始字节解码为 `Sendable` 的 `LyricsDocument`，再回到 `@MainActor` 安装到控制器或视图中。

```swift
import Foundation
import MelismaKit

func decodeTTML(_ data: Data) async throws -> LyricsDocument {
    let document = try await TTMLDecoder().decodeAsync(data)
    try Task.checkCancellation()
    return document
}
```

解析非 TTML 格式时，导入 `MelismaFormats` 并调用 `LyricsPipeline`：

```swift
import Foundation
import MelismaFormats
import MelismaKit

func decodeAnyFormat(_ data: Data) async throws -> LyricsDocument {
    let result = try await LyricsPipeline(.playback).processAsync(data)
    try Task.checkCancellation()
    return result.document
}
```

## 非视图歌词时间表

`LyricsCueSheet` 把 `LyricsView` 使用的歌词时间预处理结果做成不可变、`Sendable` 的值。适用于自定义歌词渲染器、桌面歌词、时间轴编辑器、外接显示设备等不需要创建 `LyricsView` 的场景。构造同步执行，可以在后台线程或任意 actor 调用，不会创建视图、显示链路、Metal 设备、播放时钟或后台任务。

### 构造与更新

```swift
import Foundation
import MelismaKit

func prepareCueSheet(
    document: LyricsDocument,
    configuration: LyricsConfiguration,
    mediaDuration: Double?
) async -> LyricsCueSheet {
    await Task.detached {
        LyricsCueSheet(
            document: document,
            configuration: configuration,
            mediaDuration: mediaDuration
        )
    }.value
}
```

`configuration` 与 `LyricsView` 共用同一个 `LyricsConfiguration` 类型，时间表只读取 `behavior.timing` 和 `behavior.outro`；排版、外观、内容、动效、交互与性能配置不影响结果。要让原生视图和自定义界面使用相同时间，把同一个配置值传给两边即可，不需要另建一套时间配置。`mediaDuration` 是宿主媒体时长，单位为秒；正且有限的宿主时长优先于 `document.mediaDuration`，`nil`、0、负数、NaN 和无穷大会回退到文档中的有效时长，两者都无效时按未知处理。

时间表是快照，每次构造都会重新复制歌词数据。文档、时间或尾奏配置、有效媒体时长变化后重建一次，不要逐帧或每次跳转都重建。它遵循 `Equatable`、`Hashable` 和 `Sendable`。

### 显示时间与原始时间

`groups` 是按显示顺序排列的预处理结果，时间单位为秒，`trackOffset`、提前入场、近切换修正、短间隙桥接、伴唱让位和异常时间修复都已生效。自定义绘制直接读取 `groups[index]`，不要再次叠加偏移或提前量。每个 `LyricGroup` 包含主唱 `main`、可选伴唱 `background`，以及词、Ruby、翻译和罗马音的对应时间（显示副本中已同步处理）；主行 `main.range` 是该组的活动区间。`highlightAdvance` 只影响连续扫亮采样，不改变这些区间。

`sourceGroups` 是未修改原始组的副本，与 `groups` 使用同一索引，顺序与 `groups` 一致，不一定等于 `document.groups` 的文件顺序。它保留开放的结束时间（`end == nil`）、NaN、无穷大、负值和倒置区间，也不会写入 `trackOffset` 或视觉提前量。读取原文、原始时间或需要保留原始数据做编辑时，请用 `sheet.sourceGroups[index]`，不要拿这个索引去访问 `document.groups`；预处理会按显示起点重排，输入里还可能有重复的 `sourceID`。如果需要文件顺序，请直接使用自己持有的 `document.groups`。

显示副本里的主行与伴唱行区间保证是有限、闭合、非负的；缺失的结束时间按“下一句显示起点 → 有效媒体时长 → 起点后 5 秒”补齐。`sourceGroups` 中的原始值保持不变。

### 跳转时间

用 `sheet.seekTime(forGroup: index)` 获取点击或跳转目标，不要直接使用 `groups[index].main.range.start`。它按原始主行起点加 `behavior.timing.seekOffset` 计算，并钳制到 0；视觉提前量和 `trackOffset` 不参与。索引越界或原始主行起点为 NaN 或无穷大时返回 `nil`。`LyricsView.seekTime(forGroup:)` 使用同一套计算，相同文档与配置下两者结果一致；原始起点无效时，原生视图也不会再发出带错误 `seekTime` 的点击事件。

### 间奏与尾奏

`interludes` 与原生视图使用的间奏标记一致，`range` 位于预处理后的显示时间轴，按当前 `advanceStrategy` 和 `LyricsTimeline` 的间隙规则计算；`anchor` 为 `-1` 表示前奏间奏，否则是前一个显示行组的索引。末尾尾奏不放进 `interludes`。

`outroRange` 是按原始时间判定的长尾奏资格区间，范围为 `[reliableLyricEndTime, effectiveMediaDuration)`。只有开启 `behavior.outro.autoHide`、源结束时间可靠（不是开放行、异常值或估算结束）、总时长已知且差值不小于 `behavior.outro.minimumDuration` 时才非空。`outroRange` 不含 `trackOffset`、视觉补齐和淡出窗口。退场延迟、淡出时长、手动浏览恢复以及 `LyricsOutroState` 由视图的实时状态机维护，不在这个值里。

### 静态时间表与实时播放状态

`LyricsCueSheet` 只描述“何时显示哪些行与区间”，不是“当前正在唱哪一句”的查询器。它不包含播放时间、`playing`、`highlighted`、`focus`、间奏呼吸进度、弹簧、模糊、入场动画或手动浏览状态。实时阶段请读取 `LyricsFrame.timeline`（`phase`、`playing`、`highlighted`、`focus`、`interlude`）和 `LyricsOutroState`，或由宿主按当前媒体时间实现与原生视图一致的实时状态机。经过异常提前量或重叠修正的输入，后一组显示起点可能早于前一组，因此不要假设 `groups` 起点递增，也不要只靠对起点二分或只检查间奏标记判断当前播放行。

### 自定义渲染示例

下面用一个最小的 SwiftUI 列表展示按显示时间高亮的自定义渲染器，点击时使用 `seekTime(forGroup:)` 跳转。`time` 由宿主传入，示例本身不创建时钟。

```swift
import MelismaKit
import SwiftUI

struct CueSheetLyricsPanel: View {
    let sheet: LyricsCueSheet
    let time: Double
    let onSeek: (Double) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(sheet.groups.indices, id: \.self) { index in
                    let group = sheet.groups[index]
                    let isActive = group.main.range.contains(time)
                    Button {
                        if let target = sheet.seekTime(forGroup: index) {
                            onSeek(target)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.main.text)
                                .foregroundStyle(isActive ? Color.primary : Color.secondary)
                            if let background = group.background, !background.text.isEmpty {
                                Text(background.text)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
    }
}
```

`Examples/ConsumerSmoke` 中的 `CueSheetCustomRenderer.swift` 使用同样的结构，并在独立 Swift 6 包中编译检查和运行调用。

### 边界

- 时间表在 `MelismaKit` 产物中。它不创建或启动任何渲染资源，但导入该产物仍会链接 `MelismaKit` 的渲染模块；1.1.0 不新增独立的纯时序产物，避免拆分 1.x 已有模块与配置类型。
- `sourceGroups` 可能包含异常时间，不能假设它闭合或有限。需要绘制用的可靠区间时使用 `groups`。
- 媒体时长未知时，开放末句按原生预处理相同的 5 秒回退；拿到有效宿主时长或文档时长后重建时间表。
- `LyricsCueSheet` 不提供布局、动画或当前焦点；这些仍由 `LyricsView` 的帧回调和宿主实时状态决定。

## 声明式 SwiftUI 接入

当父视图本身已经持有当前播放时间且不需要倍速外推或显式跳转动效时，直接使用 `LyricsPlayer(document:time:isPlaying:mediaDuration:configuration:)`。

```swift
import MelismaKit
import SwiftUI

struct SimpleLyricsPanel: View {
    let document: LyricsDocument?
    let currentTime: Double
    let isPlaying: Bool
    let mediaDuration: Double?
    let onSeek: (Double) -> Void

    var body: some View {
        LyricsPlayer(
            document: document,
            time: currentTime,
            isPlaying: isPlaying,
            mediaDuration: mediaDuration,
            configuration: LyricsConfiguration()
        )
        .onLineTap { event in
            onSeek(event.seekTime)
        }
        .frame(minHeight: 240)
    }
}
```

声明式入口内部维护了 O(1) 文档身份快路径（对比底层数组缓冲区地址、行数及文档头部字段），因此周期性传入新的 `time` 时不会对整份 `LyricsDocument` 做深度比对。需要留意两点边界：

- `time` 变化仍会触发声明它的父级 SwiftUI `View` 重新求值 `body`。
- 声明式入口始终以 `rate: 1`、`seek: false` 同步时钟，不暴露倍速 `rate:` 与 `LyricsSeekMotion`。

## 控制器驱动接入

正式播放器推荐使用 `LyricsController` 搭配 `LyricsPlayer(controller:configuration:)`。`LyricsController` 刻意不遵循 `ObservableObject` 或 `@Observable`，所有时钟采样直接写入底层 `LyricsView`，播放期间不会触发 SwiftUI 父视图重绘。

将 `LyricsController` 长期存放在播放器会话对象或 SwiftUI `@State` 中，不要在 `body` 内实例化。

```swift
import MelismaKit
import SwiftUI

@MainActor
final class PlaybackLyricsDriver {
    let controller = LyricsController()

    func loadTrack(ttmlData: Data, duration: Double?, time: Double, isPlaying: Bool) async throws {
        let document = try await TTMLDecoder().decodeAsync(ttmlData)
        try Task.checkCancellation()
        controller.install(
            document: document,
            mediaDuration: duration,
            time: time,
            playing: isPlaying
        )
    }

    func updateDuration(_ duration: Double?) {
        // 音频总时长异步就绪时调用，不重载文档
        controller.setMediaDuration(duration)
    }

    func sampleClock(time: Double, isPlaying: Bool, rate: Double) {
        controller.synchronize(time: time, playing: isPlaying, rate: rate)
    }

    func seek(to targetTime: Double, isPlaying: Bool, rate: Double, motion: LyricsSeekMotion) {
        controller.synchronize(
            time: targetTime,
            playing: isPlaying,
            rate: rate,
            seek: true,
            motion: motion
        )
    }

    func clear(time: Double = 0, isPlaying: Bool = false) {
        controller.clear(time: time, playing: isPlaying)
    }
}

struct ControllerLyricsPanel: View {
    let driver: PlaybackLyricsDriver
    let onSeek: (Double) -> Void

    var body: some View {
        LyricsPlayer(controller: driver.controller)
            .onLineTap { event in
                onSeek(event.seekTime)
            }
    }
}
```

控制器同步要点：

1. **倍速播放**：每次调用 `synchronize`（包括暂停与跳转）都传入当前正且有限的播放倍率 `rate:`（默认 `1`），组件会在两次采样之间按 `rate` 外推媒体时间。暂停必须传 `playing: false`，不能把 `rate` 设为 `0`（非正数 `rate` 会被忽略）。
2. **显式跳转动效（`LyricsSeekMotion`）**：传入 `seek: true` 时立即重算时间轴并取消旧弹簧队列。进度条定位或程序跳转使用 `.immediate`；点击歌词行跳转使用 `.cascade`（触发双向逐行级联滚动）；拖动进度条实时预览使用 `.preview`（启用无过冲临界阻尼并临时清除模糊）。
3. **异步补充总时长**：音频元数据晚于歌词加载完成时，调用 `setMediaDuration(_:)`。该调用只重算受影响的开放尾句与尾奏资格，不重置滚动位置和字形缓存；传入 `nil` 回退到文档自带的 `document.mediaDuration`。
4. **未挂载期间缓冲**：在 `LyricsPlayer` 尚未创建原生视图时，可先调用 `install`、`setMediaDuration`、`synchronize`；视图挂载后控制器会自动回放缓冲的文档与最新锚点。

`LyricsController` 公开成员一览（均为 `@MainActor`）：

| 成员 | 签名 / 类型 | 说明 |
|---|---|---|
| `document` | `LyricsDocument?` | 当前已装载或缓冲的歌词文档（只读） |
| `mediaDuration` | `Double?` | 当前生效的权威音频总时长（只读） |
| `outroState` | `LyricsOutroState` | 最新尾奏阶段与可见性状态（只读） |
| `isFollowing` | `Bool` | 当前是否处于自动跟随状态（只读） |
| `load(ttml:mediaDuration:time:playing:hostTime:)` | `throws` | 同步解码 TTML `Data` 并原子装载 |
| `install(document:mediaDuration:time:playing:hostTime:)` | `Void` | 装载已解码的 `LyricsDocument`（`hostTime` 默认 `CACurrentMediaTime()`） |
| `clear(time:playing:hostTime:)` | `Void` | 清空当前文档并重置时钟锚点 |
| `setMediaDuration(_:)` | `Void` | 异步补充或清除音频总时长，不重载整份文档 |
| `synchronize(time:playing:rate:seek:motion:hostTime:)` | `@discardableResult -> Double` | 同步播放进度与倍率，返回被时钟接受后的媒体时间 |
| `followCurrentLyrics()` | `Void` | 结束手动浏览，立即恢复自动跟随 |
| `prepareWakeEntryAnimation()` | `Void` | 窗口恢复前台前准备平滑入场，避免画面跳变 |
| `pruneTransientCaches()` | `Void` | 释放瞬态字形与模糊缓存，适合进入后台或收到内存警告时调用 |

## 原生 AppKit 与 UIKit 接入

`LyricsView` 是 `@MainActor` 原生视图，通过 `MelismaPlatformView` 在 macOS 上继承 `NSView`、在 iOS / iPadOS 上继承 `UIView`，底层直接驱动单个透明 `CAMetalLayer`。

```swift
#if os(macOS)
import AppKit
import MelismaKit

@MainActor
final class MacLyricsViewController: NSViewController {
    let lyricsView = LyricsView(frame: .zero)
    private let controller: LyricsController

    init(controller: LyricsController) {
        self.controller = controller
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Use init(controller:)") }

    override func loadView() {
        view = lyricsView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        lyricsView.attach(controller: controller)
        lyricsView.onLineTap = { [weak self] event in
            self?.controller.synchronize(
                time: event.seekTime,
                playing: true,
                seek: true,
                motion: .cascade
            )
        }
    }

    func tearDown() {
        lyricsView.detach(controller: controller)
        lyricsView.releaseRenderingResources()
    }
}
#endif
```

```swift
#if os(iOS)
import MelismaKit
import UIKit

@MainActor
final class IOSLyricsViewController: UIViewController {
    let lyricsView = LyricsView(frame: .zero)

    override func viewDidLoad() {
        super.viewDidLoad()
        lyricsView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(lyricsView)
        NSLayoutConstraint.activate([
            lyricsView.topAnchor.constraint(equalTo: view.topAnchor),
            lyricsView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            lyricsView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            lyricsView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    func show(document: LyricsDocument, duration: Double?, time: Double, playing: Bool) {
        lyricsView.install(document: document, mediaDuration: duration, time: time, playing: playing)
    }

    func tearDown() {
        lyricsView.releaseRenderingResources()
    }
}
#endif
```

`LyricsView` 的资源释放方法均标记为 `@MainActor`，在视图控制器移除或关闭前由主线程调用 `tearDown()`，不要在 `nonisolated` 的 `deinit` 中直接调用。

`LyricsView` 支持两种驱动路径：

- **挂接控制器**：调用 `lyricsView.attach(controller:)` 与 `detach(controller:)`，由 `LyricsController` 统一负责文档装载与时钟同步。
- **直调视图方法**：直接调用 `lyricsView.load(ttml:...)`、`install(document:...)`、`clear(...)`、`setMediaDuration(_:)` 与 `synchronize(...)`。

**禁止对同一个 `LyricsView` 混用两条时钟路径。** 调用 `attach(controller:)` 后，所有文档变更与 `synchronize` 都必须经由该 `LyricsController` 发起；绕过控制器直接调用 `lyricsView.install` 或 `lyricsView.synchronize` 会让控制器内部缓存的文档与时钟锚点失步，视图重新挂载或切换窗口时会出现歌词回退或时间跳变。

原生接入常用的额外属性与方法：

- `defersSurfaceBlendToHost`：默认为 `false`，由 `LyricsView` 内部处理 `surfaceBlendMode`；只有嵌入 `MelismaStage` 时才能读取背景像素，独立使用时不会与下方视图混合（SwiftUI `LyricsPlayer` 会自动将其设为 `true` 并改用外层 `.blendMode(...)`）。如果在 AppKit / UIKit 中由宿主图层自行施加混合模式，设为 `true` 以避免双重混合。
- `visibleCanvasRect`：默认为 `nil`，按完整 `bounds` 分配画布；视图比可见区大时用它缩小 drawable，见[可见画布](#visible-canvas)。
- `prefersCompactDrawable`：默认为 `true`，使用占用减半的 8 位 drawable；设为 `false` 切回 16 位浮点 drawable，见[紧凑 drawable](#compact-drawable)。
- `reduceMotionOverride`：默认为 `nil`，跟随系统「减少动态效果」设置；仅在宿主自行管理无障碍偏好时覆盖。
- `lowPowerModeOverride`：默认为 `nil`，跟随系统低电量模式（`ProcessInfo.processInfo.isLowPowerModeEnabled`）；仅在宿主自行管理省电状态或需要确定性测试/基准时覆盖（主执行器访问，macOS 15+ / iOS 18+）。
- `groupIndex(at:)` 与 `seekTime(forGroup:)`：按视图坐标做行命中测试并换算对应源媒体时间。
- `scroll(by:hostTime:)`：程序化触发浏览偏移，受当前歌词上下边界约束。
- `snapshotImage(scale:)`：同步导出当前歌词层的 `CGImage`（含模糊、辉光及显式设置的 `appearance.backdropColor`，默认透明背景；不含 `MelismaStage` 封面或宿主混合）。该调用会等待待光栅化字形与 GPU 回读，不要在每帧回调中调用；Metal 不可用时返回 `nil`。
- `willRenderFrame` 与 `render(at:)`：前者在主线程每帧组装场景前触发，后者用于测试或离屏重放指定宿主时间的单帧画面。

## 常见场景配置

### 字体、不透明表面与亮度层次

主行、副行与伴唱的字体、字号和字重均在 `configuration.typography` 中独立配置，未设置时按视口宽度自适应。

在深色动态封面或毛玻璃背景上，默认 `isOpaqueSurface = false` 会叠加行级不透明度（`inactiveRowOpacity`）与加色表面混合（`surfaceBlendMode = .plusLighter`），与亮色墨水配合更贴近 Apple Music 的通透观感。在 iOS 上，这种叠色应使用 `MelismaStage` 实现；`ZStack` 叠加两个视图时，真机上可能看不出效果，见 [iOS 上 Plus Lighter 看起来不生效](STAGE.md#ios-上-plus-lighter-看起来不生效)。

在浅色动态封面或明亮半透明背景上，建议改用 `.plusDarker` 并显式搭配深色墨水（`palette = .light`），避免加色模式泛白、或亮色墨水在压暗模式下失去可读性：

```swift
import MelismaKit

var config = LyricsConfiguration()
config.appearance.palette = .light
config.appearance.compositing.isOpaqueSurface = false
config.appearance.compositing.surfaceBlendMode = .plusDarker
```

若将歌词放在纯色不透明卡片或浅色窗口中，开启 `isOpaqueSurface = true` 并将 `surfaceBlendMode` 设为 `.normal`：此时行级透明保持为 `1`，焦点与非焦点层次改由 `LyricsPalette` 的前景色透明度区分，避免灰底叠灰。

```swift
import MelismaKit

var config = LyricsConfiguration()
config.typography.fontFamily = "SF Pro Rounded"
config.typography.cjkFontFamily = "PingFang SC"
config.typography.fontSize = 36
config.typography.fontWeight = .css(600)

config.appearance.palette = .light
config.appearance.contentOpacity = 0.95
config.appearance.inactiveRowOpacity = 0.8
config.appearance.compositing.isOpaqueSurface = true
config.appearance.compositing.surfaceBlendMode = .normal
```

### 调整长句后的间奏留白

默认采用「紧凑跟随」，把句间三点的占位限制在一行主歌词以内，多余空间由后续歌词同步上移填补。如果希望保留上一组歌词的完整高度、让后续歌词停在原位（即「上移前句」），可将 `compactsInterludeSlot` 设为 `false`：

```swift
import MelismaKit

var config = LyricsConfiguration()
config.motion.focusesInterludeSlot = true
config.motion.compactsInterludeSlot = false
```

需要让上一句停在原位时，将 `focusesInterludeSlot` 设为 `false`，三点会从下方出现并推开后续歌词。三种布局只改变显示位置，不改变间奏时间或下一句的开始时间。完整的组合与锚点规则见[间奏布局](./CONFIGURATION.md#间奏布局)。

### 上下边缘非对称透明度羽化

默认配置在歌词视口顶边与底边施加非对称透明度羽化：顶部从视口高度的 `8%`（`topEdgeFadeFraction = 0.08`）处渐变至完全透明，底部从 `14%`（`bottomEdgeFadeFraction = 0.14`）处渐变至完全透明。两个参数各自钳位在 `0...0.5`，相对歌词视口固定生效，不随滚动或尾奏位移移动。

如果宿主视图已经在 `LyricsPlayer` 或 `LyricsView` 外层套用了自定义渐变蒙版，将两项都设为 `0` 以关闭内置羽化，防止边缘被双重裁淡：

```swift
var config = LyricsConfiguration()
config.effects.topEdgeFadeFraction = 0
config.effects.bottomEdgeFadeFraction = 0
```

### 交互与状态回调

SwiftUI 修饰符与 `LyricsView` 回调属性一一对应：

| SwiftUI 修饰符 | `LyricsView` 属性 | 事件类型与要点 |
|---|---|---|
| `.onLineTap` | `onLineTap` | `LyricsLineTapEvent`：含 `groupIndex`、`sourceID`、`group`、`seekTime`（已含 `seekOffset`）。读取行内容应使用 `event.group`，不要用 `groupIndex` 直接索引原始 `document.groups`（乱序输入整理后的时间线顺序可能不同） |
| `.onLongPress` | `onLongPress` | `LyricsLongPressEvent`：字段与点击事件相同，触发阈值 0.45 秒。在 iOS 上设置后会停用内置长按上下文菜单，避免手势冲突 |
| `.onUserScroll` | `onUserScroll` | `LyricsScrollEvent`：含 `phase`（`.began` / `.changed` / `.ended`）、`delta`（正值向下浏览后续歌词，负值向上回看）与 `offset`，可用于联动隐藏或展开播放器控件 |
| `.onOutroStateChange` | `onOutroStateChange` | `LyricsOutroState`：仅在状态变化时边沿触发，包含 `phase`（`LyricsPlaybackPhase`）、`visibility`（`.visible` / `.fadingOut` / `.hidden` / `.revealedByUser`）与 `outroRange` |
| `.onFrame` | `onFrame` | `LyricsFrame`：包含 `timeline`（`LyricsTimelineSnapshot`）、`outro`（`LyricsOutroState`）、`groups`（`[LyricsGroupFrame]`）、`interlude`（`LyricsInterludeFrame?`）、`following`、`contentOpacity` 及耗时/图集遥测（`renderMilliseconds`、`gpuMilliseconds`、`drawCalls`、`glyphCacheBytes`、`glyphCacheMisses`、`glyphAtlasBytes`、`glyphAtlasPages`、`layoutCount`）。在渲染路径同步触发，只做轻量采集，不要执行同步 I/O 或触发布局 |

### 翻译、罗马音、Ruby 注音与内置菜单

`configuration.content` 独立控制翻译（`showsTranslation`）、罗马音（`showsRomanization`）和字顶注音（`showsRuby`），默认均为 `true`。翻译优先按 `preferredTranslationLanguage` 匹配，为 `nil` 时按系统 `Locale.preferredLanguages` 查找并回退至文档首层；罗马音为 `nil` 时直接选用文档首层。

当文档实际包含翻译或罗马音层，且 `LyricsView.showsRowVisibilityMenuItems` 为 `true`（默认）时，右键菜单（macOS）或长按菜单（iOS）会自动附带对应开关项。在 SwiftUI 中通过 `.rowVisibilityMenu` 本地化标题，通过 `.contextMenuItems` 自定义复制标题并追加宿主菜单项，同时必须用 `.onRowVisibilityChange` 把切换结果写回宿主配置：

```swift
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import MelismaKit
import SwiftUI

struct ContextMenuLyricsPanel: View {
    let controller: LyricsController
    @State private var configuration: LyricsConfiguration = {
        var config = LyricsConfiguration()
        config.content.showsTranslation = true
        config.content.showsRomanization = false
        config.content.showsRuby = true
        config.content.preferredTranslationLanguage = "zh-Hans"
        return config
    }()

    var body: some View {
        LyricsPlayer(controller: controller, configuration: configuration)
            .rowVisibilityMenu(translationTitle: "翻译", romanizationTitle: "罗马音")
            .onRowVisibilityChange { visibility in
                configuration.content.showsTranslation = visibility.showsTranslation
                configuration.content.showsRomanization = visibility.showsRomanization
            }
            .contextMenuItems(copyTitle: "复制歌词") { context in
                guard let text = context.group?.main.text else { return [] }
                #if os(macOS)
                let item = NSMenuItem(title: "拷贝纯文本", action: nil, keyEquivalent: "")
                item.representedObject = text
                return [item]
                #elseif os(iOS)
                return [UIAction(title: "分享该句", image: UIImage(systemName: "square.and.arrow.up")) { _ in
                    _ = text
                }]
                #endif
            }
    }
}
```

菜单点在行间空白处时，`LyricsMenuContext` 的 `groupIndex`、`sourceID`、`group`、`seekTime` 均为 `nil`，此时内置复制项自动隐藏，副行开关与宿主自定义项仍可显示。

### 多个独立歌词视图

单个 `LyricsController` 在同一时刻只能驱动一个 `LyricsView`：将其挂接到新视图会自动解绑并清空前一个视图。当应用同时展示多个可见歌词界面（例如主窗口与悬浮歌词窗、或外接显示器歌词页）时，按以下方式拆分：

1. 解码一次得到不可变的 `LyricsDocument`，在各界面之间直接共享该值。
2. 为每个同时可见的界面分配独立的 `LyricsController`。
3. 切歌和时钟采样时向所有活跃控制器广播相同的文档与时间。

```swift
import MelismaKit

@MainActor
final class MultiSurfaceCoordinator {
    let mainController = LyricsController()
    let floatingController = LyricsController()

    func install(_ document: LyricsDocument, duration: Double?, time: Double, playing: Bool) {
        mainController.install(document: document, mediaDuration: duration, time: time, playing: playing)
        floatingController.install(document: document, mediaDuration: duration, time: time, playing: playing)
    }

    func synchronize(time: Double, playing: Bool, rate: Double, seek: Bool = false) {
        mainController.synchronize(time: time, playing: playing, rate: rate, seek: seek)
        floatingController.synchronize(time: time, playing: playing, rate: rate, seek: seek)
    }
}
```

## 时钟同步、生命周期与资源管理

### 时钟与外推

`time` 与 `mediaDuration` 均以秒为单位，`hostTime` 默认取 `CACurrentMediaTime()`。宿主无需逐帧推送，播放期间以 4–30 Hz 采样或在播放、暂停、跳转、倍速变化时推送即可。播放中遇到不超过 `LyricsClock.backwardsJitterTolerance`（`0.35` 秒）的轻微回退抖动时，内部时钟会保持单调前进以避免扫亮倒退；显式传入 `seek: true` 或跳变超出阈值时则立即对齐。

### 显示链路与页面可见性

`LyricsView` 监听窗口遮挡、最小化（macOS）以及场景切入后台（iOS），在这些状态下自动停止 `CADisplayLink` 并暂停 GPU 渲染队列；动画收敛且处于暂停状态时也会自动停链。

如果视图仍在窗口层级内但被其他标签页、弹窗或收起的迷你播放器遮盖，将 `automaticDisplayUpdates` 设为 `false` 以避免空转；恢复可见时设回 `true`，并按需调用 `prepareWakeEntryAnimation()`（或 `controller.prepareWakeEntryAnimation()`）播放轻量入场过渡。

在支持 ProMotion 120 Hz 的 iPhone 上，宿主应用的 `Info.plist` 需包含以下配置，否则系统会将 `CADisplayLink` 限制在 60 Hz：

```xml
<key>CADisableMinimumFrameDurationOnPhone</key>
<true/>
```

<a id="visible-canvas"></a>
### 可见画布

宿主有时会把 `LyricsView` 做得比可见区更大再用遮罩裁掉，避免控制栏显示或隐藏时歌词重新排版。被裁掉的部分默认仍占用 drawable。设置 `visibleCanvasRect` 后，只有画布与 drawable 缩小到该矩形：

```swift
// lyricsView 比遮罩高 420 pt，顶边对齐。
lyricsView.visibleCanvasRect = CGRect(x: 0, y: 0, width: lyricsView.bounds.width, height: visibleHeight)
```

- 类型为 `CGRect?`，单位是点，使用 `LyricsView` 自身坐标，两个平台都以左上角为原点。默认 `nil`，绘制完整 `bounds`。只能在主线程（`@MainActor`）读写，macOS 与 iOS / iPadOS 均可用。
- 排版、滚动、行剔除、overscan、边缘羽化、进退场、命中测试和 `snapshotImage(scale:)` 始终使用完整 `bounds`。
- 矩形会裁剪到 `bounds`，交集为空时只保留极小的画布。它不是遮罩：画布按像素取整、原点对齐 32 像素，矩形动画期间还会留有余量，因此矩形外可能仍有内容，遮罩需要由宿主保留。
- 从视图左上角开始的矩形与未裁切时逐位一致。其他起点下，GPU 可能把恰好落在取整边界上的字形顶点取到相邻的 1/256 像素，使个别字形的边缘像素相差不到两个 8 位色阶。
- 视图移动、缩放或矩形含义变化时由宿主更新。`MelismaStage` 接管画布期间该属性不生效。

控制栏带动画时，只在动画两端各设置一次：

```swift
func setControlBar(hidden: Bool) {
    if hidden { lyricsView.visibleCanvasRect = expandedRect }      // 先扩大，再露出新区域
    NSAnimationContext.runAnimationGroup { _ in
        animateMask(hidden: hidden)
    } completionHandler: {
        if !hidden { lyricsView.visibleCanvasRect = collapsedRect } // 完全遮住后再缩小
    }
}
```

如果只能逐帧更新，视图不会逐帧重新分配：扩大时每次多留 256 像素，缩小则推迟到矩形停止变化 0.5 秒后一次完成。每次重新分配都要同步呈现一帧，所以仍建议使用上面的两端设置。

<a id="compact-drawable"></a>
### 紧凑 drawable

歌词图层默认开启 `prefersCompactDrawable`，使用每像素 4 字节的 `.bgra8Unorm`（Display P3）drawable，相比 `.rgba16Float`（每像素 8 字节）占用减半，可与 `visibleCanvasRect` 叠加：

```swift
lyricsView.prefersCompactDrawable = false // 需要 16 位浮点输出时关闭
```

- 类型为 `Bool`，默认 `true`。只能在主线程（`@MainActor`）读写。建议在视图显示前设置：切换会重新分配 drawable。
- 只有最终 drawable 是 8 位。混合画布、行模糊与辉光纹理仍是 16 位浮点；画布只存在于 GPU 的 tile 内存，不增加系统内存。
- 写入 drawable 时做一次抖动，避免大范围弱辉光出现色带。图案固定在视图像素上，静止画面不会闪烁；完全透明的像素保持为 0。
- 写入值与 16 位结果相差不超过一个 8 位色阶，合成到屏幕后最多约两个色阶，不是逐位一致。高于 8 位的显示器上，关闭后（16 位浮点）的渐变更细。
- 会多一次全画布的 tile 内转换，GPU 时间略增；GPU 预算紧张时请先在目标设备上测量。
- 需要 GPU 支持在渲染 pass 内读取画布。iOS 模拟器等不支持的环境会保持 16 位。`snapshotImage(scale:)` 与 `MelismaStage` 的共享画布不受影响。

### 内存与 GPU 资源回收

- `pruneTransientCaches()`（`LyricsView` 与 `LyricsController` 均提供）：将 CPU 字形缓存裁剪至预算的一半、清空文本测量缓存并释放视口外行的字形内容。适合在应用进入后台、长时间暂停或收到系统内存警告时调用。
- `releaseRenderingResources()`（`LyricsView` 提供）：立即停止 `CADisplayLink`、取消 iOS 滚动惯性、等待渲染队列空闲并释放 Metal 行模糊纹理池、辉光金字塔、字形图集与布局缓存，以及图层持有的全部 drawable。SwiftUI `LyricsPlayer` 在视图卸载（`dismantleNSView` / `dismantleUIView`）时会自动调用；直接托管 `LyricsView` 的 AppKit / UIKit 宿主应在销毁视图或长期离屏前显式调用。
  - 只能在主线程（`@MainActor`）调用。画面会立即变为透明，请先隐藏视图、移出窗口，或将 `automaticDisplayUpdates` 设为 `false`；否则正在播放的视图会在下一帧重新分配。
  - 视图之后仍可继续使用。重新显示、重新加入窗口、`automaticDisplayUpdates` 恢复为 `true`，或收到新的播放与配置变化时，会自动恢复画布尺寸并补一帧，宿主不需要再手动改 `drawableSize` 或提交透明 drawable。
  - `MelismaStage` 接管画布期间，共享图层不受影响。

### 减少动态效果

SwiftUI `LyricsPlayer` 会读取环境值 `accessibilityReduceMotion`，并同步到 `LyricsView.reduceMotionOverride`；原生 `LyricsView` 在 `reduceMotionOverride == nil` 时直接监听系统无障碍设置（macOS `NSWorkspace.accessibilityDisplayShouldReduceMotion`、iOS `UIAccessibility.isReduceMotionEnabled`）。开启后组件自动做出以下调整：

- 停用位置弹簧、非焦点行缩放、入场动画及长音字形放大上浮。
- 自然切行、恢复跟随与 `.cascade` 跳转改用原地不透明度淡出再淡入（`motion.reduceMotionFadeDuration`，默认 `0.30` 秒，设为 `0` 可恢复立即硬切）；手动拖动与 `.immediate` / `.preview` 跳转保持即时响应。
- 景深模糊切换时长归零（在淡出中点不可见时切换），间奏点取消呼吸缩放。
- 长尾奏退场不再整体上移，改为原地平滑淡出，淡出时长上限收敛为 `min(0.25, behavior.outro.fadeDuration)`。

### 低电量模式

`LyricsView` 自动读取 `ProcessInfo.processInfo.isLowPowerModeEnabled` 并监听 `.NSProcessInfoPowerStateDidChange`（macOS 15+ 与 iOS / iPadOS 18+ 均支持）。系统进入低电量模式时，按 `configuration.performance.lowPowerMode`（默认 `.automatic`）在渲染期叠加以下降级，且**不会修改调用方传入的 `configuration` 原始值**，退出低电量模式后自动恢复：

- 关闭非焦点行景深模糊（`disablesBlur = true`）并释放行模糊纹理池；
- 关闭长音节强调辉光（`disablesGlow = true`）；
- 将刷新率封顶至 `fpsCap`（默认 `60` Hz；若 `performance.fpsCap` 已有更低的非零上限则取更低者，设为 `nil` 不额外限帧）。

所有降级项均可逐项配置，设为 `configuration.performance.lowPowerMode = .disabled` 可完全关闭自动降级。原生集成还可通过 `LyricsView.lowPowerModeOverride` 覆盖系统状态。

## 平台交互差异

| 维度 | macOS（AppKit） | iOS / iPadOS（UIKit） |
|---|---|---|
| 原生基类与菜单项 | `NSView`、`NSMenuItem` | `UIView`、`UIMenuElement` |
| 滚动机制 | 重写 `scrollWheel(with:)`，兼容触控板相位与离散滚轮 | 内嵌透明 `UIScrollView` 接管拖拽阻尼、原生惯性与上下边缘回弹，底层 `CAMetalLayer` 位置固定。手指拖过首尾行时 `event.offset` 会短暂越界，手指抬起即发送 `.ended`，惯性回弹期间不重复发 `.changed`，待滚动完全静止后才开始 `browseResumeDelay` 计时 |
| 指针悬停与模糊清除 | 通过 `NSTrackingArea` 跟踪鼠标，移入清除模糊，移出后等待 `pointerExitDelay` 恢复。上方有浮层遮挡时调用 `setPointerInteractionSuppressed(true)`，移开时传 `false` 重新校对指针 | 触摸拖动期间清除模糊；iPadOS 外接触控板/鼠标通过 `UIHoverGestureRecognizer` 支持悬停清除模糊 |
| 上下文菜单与长按 | 右键触发 `menu(for:)`，左键长按触发 `onLongPress`，两者互不冲突 | 默认长按弹出 `UIContextMenuInteraction`；设置 `onLongPress` 后自动关闭内置菜单并附带中等触觉反馈 |
| 点击按压高亮 | `showsTapHighlight == nil` 时默认关闭；可另开启 `showsHoverBackground` 显示悬停胶囊 | `showsTapHighlight == nil` 时默认开启圆角按压高亮 |

## 常见问题排查

**歌词随每次界面刷新被清空或反复重播入场动画**
通常是在 SwiftUI `body` 中直接写了 `LyricsPlayer(controller: LyricsController())`。每次父视图重绘都会传入新的空控制器，触发解绑并清空画面。应将 `LyricsController` 放入 `@State` 或外部长生命周期对象中。

**歌曲尾奏很长，但歌词始终停留在末行不自动退场**
自动退场要求同时具备文档可靠的末句结束时间（`document.reliableLyricEndTime` 非空，不含开放行或估算结束行）与正的音频总时长（`mediaDuration`），且两者差值不小于 `behavior.outro.minimumDuration`（默认 `8.0` 秒）。若歌词安装时音频时长尚未就绪，就绪后必须调用 `setMediaDuration(_:)`。

**右键或长按菜单切换了翻译/罗马音，但改动下一次刷新后失效**
内置菜单会直接更新 `LyricsView.configuration.content`，但如果宿主持有的 `LyricsConfiguration` 仍保留旧值，后续 SwiftUI 更新或修改其他配置项时会把旧的 `showsTranslation` / `showsRomanization` 重新写回。监听 `onRowVisibilityChange` 并将值同步回宿主状态即可解决。

**同一 `LyricsView` 既挂了控制器又直接调用了 `synchronize`**
控制器与直接调用维护独立时钟锚点，混用会导致时间回跳或窗口切换后歌词消失。二选一，挂载 `LyricsController` 后禁止再直接调用视图的加载与同步方法。

**无 Metal 设备环境（如部分无头虚拟机）下画布空白且 `snapshotImage` 返回 `nil`**
`LyricsView` 仅通过 Metal 渲染，不包含 CPU 绘图回退路径。当 `MTLCreateSystemDefaultDevice()` 返回 `nil` 或着色器初始化失败时，视图不会崩溃，时间线推进、`render(at:)`、命中测试与 `onFrame` 回调仍正常工作，但不会输出像素且 `snapshotImage(scale:)` 返回 `nil`。

**歌词顶部或底部渐变区域过宽、显得发暗**
宿主外层叠加了自己的 `.mask` 渐变，同时保留了组件默认的 `topEdgeFadeFraction = 0.08` 和 `bottomEdgeFadeFraction = 0.14`。把这两项设为 `0`，或移除宿主侧蒙版，仅保留一层羽化。

**暂停播放后歌词仍在继续向前走**
停止定时推送不等于通知暂停，`LyricsClock` 会继续按最后一次 `playing: true` 和 `rate` 外推。暂停时必须显式发送一次 `synchronize(time: currentTime, playing: false, rate: currentRate)`。
