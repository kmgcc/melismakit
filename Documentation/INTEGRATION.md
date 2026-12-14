# 接入指南

本文面向首次将 MelismaKit 集成进 macOS、iOS 或 iPadOS 应用的开发者，说明组件与宿主的职责边界、生命周期、时钟契约、交互回调以及多视图场景下的实践。

## 1. 职责边界

| 职责 | MelismaKit | 宿主应用 |
|---|---|---|
| TTML 解析、计时预处理、行/词时间轴 | 负责 | 提供原始 `Data` 或已解析 `LyricsDocument` |
| 排版、图层、动画、滚动与命中测试 | 负责 | 调用 `LyricsView` 接口并配置样式 |
| 歌词点击目标与长按/滚动事件 | 通过回调通知宿主 | 执行 Seek、分享或联动界面显隐 |
| 媒体时钟的采样与插值 | 在两次采样之间预测 | 提供媒体时间（秒）与播放状态 |
| 曲库、音频播放、封面、主题、持久化 | — | 负责 |
| SwiftUI 视图生命周期 | `LyricsPlayer` 创建并维护原生视图 | 提供不可变文档与时钟，或长期持有控制器 |

MelismaKit 的输入全部为值类型、配置对象与媒体时间；应用 Bundle、设置存储、主题管理与曲库状态由宿主维护。

## 2. 最小生命周期

```text
创建 LyricsView
  └─ 设置 configuration / onLineTap / onUserScroll / onLongPress / onFrame
       └─ load(ttml:) 或 install(document:)
            └─ synchronize(time:playing:)  ← 播放、暂停、Seek、切歌
                 └─ clear() 或 releaseRenderingResources()  ← 移除或销毁
```

`LyricsView` 是 `@MainActor` 视图（继承自 `MelismaPlatformView`：macOS 为 `NSView`，iOS / iPadOS 为 `UIView`）。创建、配置、加载与同步均在主线程执行；TTML 解析可在后台线程完成后回到主线程安装。

## 3. 创建与挂载

### SwiftUI（macOS / iOS / iPadOS 通用）

链接并导入 `MelismaKit`。简单绑定如下，切歌时替换文档，无歌词时传 `nil`。

```swift
import MelismaKit
import SwiftUI

struct LyricsPanel: View {
    let document: LyricsDocument?
    let seconds: Double
    let isPlaying: Bool
    let seek: (Double) -> Void

    var body: some View {
        LyricsPlayer(document: document, time: seconds, isPlaying: isPlaying)
            .onLineTap { seek($0.seekTime) }
            .frame(minHeight: 220)
    }
}
```

对于高频进度、倍速或自定义跳转，改用控制器。将它放在播放器会话或 SwiftUI `@State` 中，避免在 `body` 内创建。控制器不是 `ObservableObject`，可绕过父视图刷新。下例中的方法由宿主播放器在切歌和采样时调用：

```swift
@MainActor
final class PlaybackSession {
    let lyrics = LyricsController()

    func show(_ document: LyricsDocument, duration: Double?, seconds: Double, playing: Bool) {
        lyrics.install(document: document, mediaDuration: duration, time: seconds, playing: playing)
    }

    func sample(seconds: Double, playing: Bool, rate: Double, didSeek: Bool) {
        lyrics.synchronize(time: seconds, playing: playing, rate: rate, seek: didSeek)
    }
}

struct PlaybackPanel: View {
    let session: PlaybackSession
    var body: some View { LyricsPlayer(controller: session.lyrics) }
}
```

一个控制器同时只驱动一个画面，重新挂载会回放最近的状态。不要让同一控制器同时驱动窗口和全屏视图；应共享文档，分别采样。

### AppKit（macOS）

```swift
import AppKit
import MelismaKit

@MainActor
final class LyricsPanelController: NSViewController {
    let lyrics = LyricsView(frame: .zero)

    override func loadView() {
        view = lyrics
    }
}
```

### UIKit（iOS / iPadOS）

```swift
import MelismaKit
import UIKit

@MainActor
final class LyricsViewController: UIViewController {
    let lyrics = LyricsView(frame: .zero)

    override func viewDidLoad() {
        super.viewDidLoad()
        lyrics.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(lyrics)
        NSLayoutConstraint.activate([
            lyrics.topAnchor.constraint(equalTo: view.topAnchor),
            lyrics.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            lyrics.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            lyrics.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
}
```

`LyricsView` 的内容区域由外部 Auto Layout 约束或父视图给出的 `bounds` 决定。

### 背景与歌词合体（MelismaStage）

`LyricsView` 默认输出透明底画布，背景由宿主自由安排。若需要流动背景与歌词共享绘制目标，使用 `MelismaStage` 产物：它把背景与歌词编码进同一个 `CAMetalLayer` 与同一条命令流，背景默认按 1:2 重绘（歌词 60 fps 时背景 30 fps，歌词 120 fps 时背景 60 fps）。

```swift
import MelismaKit
import MelismaBackground
import MelismaStage

let stage = MelismaStage(
    controller: lyricsController,
    configuration: lyricsConfiguration,
    stageConfiguration: MelismaStageConfiguration(
        backdrop: backdropConfiguration,
        backdropFrameStride: 2,
        isPlaying: audioEngine.isPlaying
    ),
    artwork: artwork,
    audioEnergyProvider: { audioEngine.energyBox.load() }
)
```

`backdropFrameStride` 设为 `1` 时背景与歌词同帧重绘。`MelismaStageView` 提供同样的能力给 AppKit / UIKit 宿主，并通过 `lyricsView` 暴露内嵌的歌词表面，用于挂控制器与读取诊断信息。

### 歌词上下边缘羽化

默认从歌词视图的上边缘和下边缘向内渐变。边缘处的歌词完全透明，分别在视图高度的 8% 和 14% 处平滑恢复原有不透明度。`MelismaStage` 以 `lyricsFrame` 为准，背景保持原样。滚动和尾奏位移都不会移动渐变区域。

```swift
var configuration = LyricsConfiguration()
configuration.effects.topEdgeFadeFraction = 0.08
configuration.effects.bottomEdgeFadeFraction = 0.14
```

两个参数各自限制在 `0...0.5`。设为 `0` 可关闭对应一侧。宿主已提供蒙版时，可以两项都设为 `0` 以避免叠加。旧配置缺少这些字段时使用默认值。在 Playground 的「效果」中可按百分比调节。

## 4. 加载与缓存文档

### 同步加载

```swift
try lyrics.load(ttml: data, time: mediaTime, playing: isPlaying)
```

`load` 会先解码再替换当前文档。解码失败时抛出 `TTMLDecodingError`，原有歌词画面保持不变。

### 后台异步解码

```swift
let document = try await TTMLDecoder().decodeAsync(data)
try Task.checkCancellation()
lyrics.install(document: document, time: mediaTime, playing: isPlaying)
```

`TTMLDecoder` 与 `LyricsDocument` 均为 `Sendable` 值类型，可在后台任务中解码，再回到主线程安装。

异步切歌时取消上一请求，并在安装前核对请求标识仍属于当前曲目；只比曲名不足以处理 A → B → A。若歌词来自多种格式，额外导入 `MelismaFormats`，使用 `try await LyricsPipeline(.playback).processAsync(data).document`。允许自由编辑或存档时不要覆盖原始输入，先检查解析和转换报告。

### 音频总时长与尾奏

`install(document:mediaDuration:time:playing:)` 中的总时长是整首音频的长度，不是末句结束时间。迟到的时长用 `setMediaDuration(_:)` 补充，传 `nil` 恢复文档提供的时长。只有能确定末句结束时间时才判断长尾奏；默认至少 8 秒，结束后额外停留 1.8 秒，上移弹簧时长 1.2 秒。监听 `onOutroStateChange` 可区分隐藏、淡出和用户手动查看。不要用末句时间推断媒体播放已停止。

### 清空与切歌缓存

```swift
lyrics.clear(time: mediaTime, playing: isPlaying)
```

- 曲目没有歌词时调用 `clear`，保留当前播放状态以便后续安装新文档。
- `LyricsDocument` 可按“曲目 ID + 歌词文本”在宿主侧安全缓存和共享。切歌或文档内容变化时才调用 `load` / `install`；正常播放进度更新只调用 `synchronize`。

## 5. 时钟契约

### 单位与采样频率

`time` 与 `mediaDuration` 使用**媒体时间（秒）**，`hostTime` 使用单调时钟秒数。宿主无需高频推送时间：在播放、暂停、Seek、切歌、视图重新可见时调用 `synchronize(time:playing:)` 即可，`LyricsView` 会按 `hostTime` 在两次采样之间做连续预测；以 10–30 Hz 定期同步同样适用。

```swift
lyrics.synchronize(time: player.currentTime, playing: player.isPlaying)
```

倍速播放请在**每次**同步（包括暂停、跳转）传入正且有限的 `rate:`，默认值为 1。暂停使用 `playing: false` 而非零速。小幅校时不一定导致跳转，精确定位即使只差几十毫秒也应传 `seek: true`。`hostTime` 默认取 `CACurrentMediaTime()`。仅当宿主拥有同一单调时钟域的采样时间戳时显式传入。

### Seek 与跳转动画

```swift
lyrics.synchronize(
    time: targetTime,
    playing: isPlaying,
    seek: true,
    motion: .immediate
)
```

- `seek: true` 立即重算时间轴并取消排队中的旧弹簧。
- `motion: .immediate`：适用于进度条拖动、快进/快退与程序跳转。
- `motion: .cascade`：适用于用户点击歌词行后触发的双向级联滚动。
- `motion: .preview`：适用于拖动进度条时的预览定位。

`synchronize` 返回视图当前预测的媒体时间（`@discardableResult`）。

### 暂停

暂停时务必传入 `playing: false` 与准确的当前媒体时间；如果仅停止推送而不通知暂停，视图会按原有播放速率继续向前预测。

## 6. 交互与回调

### 点击跳转

```swift
lyrics.onLineTap = { event in
    player.seek(to: event.seekTime)
}
```

`onLineTap` 的 `event.seekTime` 是该行对应的目标时间（已包含 `configuration.behavior.timing.seekOffset`）。若宿主另有全局提前量，请只在展示路径应用，避免叠加进跳转时间。

**不要用 `event.groupIndex` 直接下标访问 `document.groups`。** 点击、长按及菜单事件中的行号按渲染时间线排列，乱序输入经整理后可能与原文档顺序不同。读取该行请用 `event.group`；需要回查来源可用 `sourceID` 配合时间与文本匹配，不能假定它存在或唯一。菜单点在空白处时 `group` 和 `groupIndex` 都可能为 `nil`。

### 手动浏览与 `onUserScroll`

用户在歌词区域滚动（macOS 滚轮/触控板，iOS 拖拽与惯性甩动）时，视图会自动解除行模糊并暂停跟随；停止操作经过 `configuration.behavior.interaction.browseResumeDelay` 秒（默认 `4.0` 秒，`nil` 时不自动恢复）后回到播放行，也可由宿主随时调用 `followCurrentLyrics()` 立即恢复。

iOS 上，`UIScrollView` 只处理手势与滚动物理，Metal 画布保持固定。手指拖过边界时，`event.offset` 可以暂时越过首尾行。`.ended` 表示手指松开或拖动取消，惯性和回弹期间不再发送 `.changed`。等待恢复跟随的计时从滚动静止时开始。程序调用 `scroll(by:)` 仍限制在歌词范围内。

若希望在手动滚动时联动隐藏或显示播放器底部控制栏，可监听 `onUserScroll`：

```swift
lyrics.onUserScroll = { event in
    switch event.phase {
    case .began, .changed:
        // event.delta > 0 向下浏览后续歌词；event.delta < 0 向上回看前面歌词
        updateControlsVisibility(delta: event.delta)
    case .ended:
        break
    }
}
```

### 长按、上下文菜单与分享

- **默认菜单**：macOS 右键点击、iOS 长按歌词行时，内置菜单提供复制该行歌词（标题可通过 `copyLyricsMenuTitle` 本地化）。原生视图可通过 `contextMenuProvider`、SwiftUI 通过 `.contextMenuItems` 追加自定义菜单项（返回 `[MelismaPlatformMenuItem]`，即 macOS `[NSMenuItem]` / iOS `[UIMenuElement]`）。
- **接管长按（`onLongPress`）**：设置 `onLongPress` 后，长按歌词行会直接回调 `LyricsLongPressEvent`（适用于弹出歌词分享页等交互）。在 iOS 上，设置 `onLongPress` 会自动停用内置复制上下文菜单，避免手势冲突。

```swift
lyrics.onLongPress = { event in
    presentLyricsShareSheet(text: event.group.main.text, at: event.seekTime)
}
```

### 平台交互差异

| 交互 | macOS（AppKit） | iOS / iPadOS（UIKit） |
|---|---|---|
| 悬停去模糊 | 鼠标悬停清除模糊，移出后按 `pointerExitDelay` 恢复 | 无悬停；拖动浏览时清除模糊 |
| 浮层指针抑制 | 浮层覆盖时调用 `setPointerInteractionSuppressed(true)` | 通常无需调用 |
| 点击反馈 | `showsHoverBackground` / `showsTapHighlight`（默认关闭） | `showsTapHighlight`（默认开启圆角按压高亮） |
| 滚动浏览 | 滚轮 / 触控板滚动 | 系统拖拽、惯性滚动与上下边缘回弹 |
| 上下文菜单 / 长按 | 右键菜单 + `contextMenuProvider` | 长按菜单 + `contextMenuProvider`，或通过 `onLongPress` 接管 |

在 macOS 上，如果歌词上方盖有浮层或全屏控制栏，调用：

```swift
lyrics.setPointerInteractionSuppressed(true)
```

恢复时传 `false`，视图会立即按当前指针位置重新核对 hover 状态。重新挂载视图时也可调用 `setPointerInside(false)` 重置指针状态。

### 自定义命中测试与离屏快照

```swift
if let index = lyrics.groupIndex(at: point),
   let time = lyrics.seekTime(forGroup: index) {
    // 自定义跳转或预览
}

let image = lyrics.snapshotImage(scale: 2)
```

`groupIndex(at:)` 接收视图坐标，`seekTime(forGroup:)` 返回源媒体时间；`snapshotImage(scale:)` 同步导出歌词层（含模糊、辉光与显式设置的 `appearance.backdropColor`），默认透明。**不包含 Stage 封面、背景或宿主混色**，也不是整个窗口截图。可能等待光栅和 GPU 完成，不要在逐帧回调中调用；不可用时返回 `nil`。

## 7. 生命周期、性能与 ProMotion

### 隐藏与重新显示

```swift
// 页面切到后台、被遮挡或收起为迷你播放器时
lyrics.automaticDisplayUpdates = false

// 重新可见时
lyrics.automaticDisplayUpdates = true
lyrics.prepareWakeEntryAnimation()
```

`LyricsView` 会在视图移出窗口或隐藏时自动停止 `CADisplayLink`；在视图被其他页面覆盖但仍在窗口树中（例如 Tab 切换、全屏切换）时，显式关闭 `automaticDisplayUpdates` 可避免无效渲染。

### 内存与缓存管理

```swift
// 进入后台、长时间暂停或收到内存警告时，压缩字形缓存并释放视口外内容
lyrics.pruneTransientCaches()

// 销毁视图前彻底释放图层、缓存与 DisplayLink
lyrics.releaseRenderingResources()
```

### iOS ProMotion 120 Hz

在支持 ProMotion 的 iPhone 上，需在宿主应用的 `Info.plist` 中添加以下键，否则系统的 `CADisplayLink` 会被限制在 60 Hz：

```xml
<key>CADisableMinimumFrameDurationOnPhone</key>
<true/>
```

组件内部已为 `CADisplayLink` 配置最高 120 Hz 的偏好帧率范围，受 `configuration.performance.fpsCap` 约束（`0` 表示跟随设备原生刷新率）。

## 8. 多视图与多 surface

同一应用可以同时拥有窗口歌词、全屏歌词、锁屏/画中画预览等多个界面：

- 每个可见区域对应一个独立的 `LyricsView`，同一实例不要同时挂载到两个父视图。
- 同一曲目的 `LyricsDocument` 可以在多个 `LyricsView` 间直接共享。
- 跨宿主迁移单个视图（例如主窗口切全屏）时，先暂停旧宿主更新，挂载完成后再恢复并调用 `prepareWakeEntryAnimation()`。

```swift
let document = try await TTMLDecoder().decodeAsync(data)
windowLyrics.install(document: document, time: t, playing: p)
fullscreenLyrics.install(document: document, time: t, playing: p)
```

## 9. 错误处理

`TTMLDecoder.decode`、`decodeAsync` 与 `LyricsView.load` 解码失败时抛出 `TTMLDecodingError`，包括输入过大、嵌套过深、外部实体、无效 XML、错误根节点、缺失正文和无效时序。不要吞掉异步取消错误并显示为歌词损坏。解码成功仍可能得到空文档或诊断信息；检查 `document.isEmpty` 和 `document.diagnostics` 后决定空状态。

## 10. 接入检查清单

- [ ] 原生 `LyricsView` 或命令式 `LyricsController` 长期持有，不在 SwiftUI `body` 内新建。
- [ ] 传入的播放时间单位为秒，暂停时同步传入 `playing: false`。
- [ ] 拖动进度条传 `seek: true, motion: .immediate`；响应 `onLineTap` 传 `motion: .cascade`。
- [ ] `behavior.timing.trackOffset` 与 `behavior.timing.seekOffset` 语义明确，不在宿主重复叠加偏移。
- [ ] 页面不可见时将 `automaticDisplayUpdates` 设为 `false`；销毁前调用 `releaseRenderingResources()`。
- [ ] 大文档通过 `TTMLDecoder().decodeAsync(_:)` 在后台解码。
- [ ] iOS 宿主已在 `Info.plist` 中配置 `CADisableMinimumFrameDurationOnPhone`（若需 120 Hz）。

## 11. 常见问题

**歌词区域空白。** 检查视图 `bounds` 是否非零、`document` 是否已安装、`automaticDisplayUpdates` 是否为 `true`，以及调色板与背景色对比度。

**文字边缘发虚。** `renderScale < 1` 会降低位图栅格分辨率；先保持默认值 `1`，有功耗预算限制时再下调。

**进度越走越偏。** 检查时间单位是否为秒，以及 `hostTime` 是否与 `CACurrentMediaTime()` 处于同一单调时钟域。

**点击跳转偏了几百毫秒。** 检查 `seekOffset` 与宿主自身延迟校正是否被重复计算。歌词整体偏移和逐字高亮提前量均不改变点击落点。

**暂停后歌词仍在滚动。** 停止定时同步时需再调用一次 `synchronize(time: currentTime, playing: false)`。

## 12. `LyricsView` 常用 API 速查

| API | 说明 |
|---|---|
| `configuration` | 读写 `LyricsConfiguration` |
| `onLineTap` | 点击事件含 `group`、`groupIndex`、可选 `sourceID` 与 `seekTime`（秒） |
| `onUserScroll` | 手动滚动浏览回调（`LyricsScrollEvent`） |
| `onLongPress` | 长按歌词行回调（`LyricsLongPressEvent`）；iOS 上设置后接管默认长按菜单 |
| `onFrame` | 每帧渲染完成后的轻量诊断快照（`LyricsFrame`） |
| `copyLyricsMenuTitle` | 内置复制歌词菜单项标题 |
| `contextMenuProvider` | 追加到上下文菜单的自定义项闭包 |
| `document` / `lastFrame` | 当前已安装文档与最近一帧快照（只读） |
| `automaticDisplayUpdates` | 是否启用 `CADisplayLink` 自动刷新 |
| `isDisplayUpdateRunning` / `isFollowing` | 当前刷新状态与自动跟随状态 |
| `load(ttml:mediaDuration:time:playing:hostTime:)` | 同步解码并安装 TTML |
| `install(document:mediaDuration:time:playing:hostTime:)` | 安装已解码的 `LyricsDocument` |
| `clear(time:playing:hostTime:)` | 清空当前歌词 |
| `synchronize(time:playing:rate:seek:motion:hostTime:)` | 提交媒体时间与播放状态 |
| `followCurrentLyrics()` | 立即退出浏览模式并恢复自动跟随 |
| `prepareWakeEntryAnimation()` | 重新显示时准备入场过渡 |
| `releaseRenderingResources()` | 释放图层、字形缓存与 `CADisplayLink` |
| `pruneTransientCaches()` | 收缩字形缓存并释放视口外行内容 |
| `scroll(by:hostTime:)` | 程序化触发滚动浏览 |
| `setPointerInside(_:hostTime:)` | 同步指针进入/移出状态（macOS） |
| `setPointerInteractionSuppressed(_:hostTime:)` | 浮层期间抑制指针交互（macOS） |
| `groupIndex(at:)` / `seekTime(forGroup:)` | 视图坐标命中测试与对应源媒体时间 |
| `snapshotImage(scale:)` | 导出当前帧的 `CGImage` |
| `render(at:)` | 在指定宿主时间显式渲染一帧（测试或离屏使用） |

`onFrame` 在渲染路径中同步触发，回调内请仅做轻量诊断，避免同步 I/O、触发布局或嵌套调用 `render`。
