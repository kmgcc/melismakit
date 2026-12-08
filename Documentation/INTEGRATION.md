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
| SwiftUI 视图生命周期 | 提供薄挂载层 `MelismaKitViewRepresentable` | 持有 `LyricsView` 实例 |

MelismaKit 的输入全部为值类型、配置对象与媒体时间；应用 Bundle、设置存储、主题管理与曲库状态由宿主维护。

## 2. 最小生命周期

```text
创建 LyricsView
  └─ 设置 configuration / onSeek / onUserScroll / onLongPress / onFrame
       └─ load(ttml:) 或 install(document:)
            └─ synchronize(time:playing:)  ← 播放、暂停、Seek、切歌
                 └─ clear() 或 releaseRenderingResources()  ← 移除或销毁
```

`LyricsView` 是 `@MainActor` 视图（继承自 `MelismaPlatformView`：macOS 为 `NSView`，iOS / iPadOS 为 `UIView`）。创建、配置、加载与同步均在主线程执行；TTML 解析可在后台线程完成后回到主线程安装。

## 3. 创建与挂载

### SwiftUI（macOS / iOS / iPadOS 通用）

```swift
import MelismaKit
import MelismaKitSwiftUI
import SwiftUI

struct LyricsPanel: View {
    let lyrics: LyricsView

    var body: some View {
        MelismaKitViewRepresentable(view: lyrics)
            .frame(minHeight: 220)
    }
}
```

`MelismaKitViewRepresentable` 在 macOS 上实现 `NSViewRepresentable`，在 iOS / iPadOS 上实现 `UIViewRepresentable`，仅负责把宿主持有的 `LyricsView` 挂载进视图树。请把 `LyricsView` 保存在 `@StateObject` 控制器、`@State` 持有的引用对象或更上层的服务中：

```swift
// 反例：SwiftUI 刷新视图时会反复创建新的渲染器并丢失状态
var body: some View {
    MelismaKitViewRepresentable(view: LyricsView(frame: .zero))
}
```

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

`LyricsView` 默认输出透明底画布，背景由宿主自由安排。若需要流动背景与歌词共享一块显存，使用 `MelismaStage` 产物：它把背景与歌词编码进同一个 `CAMetalLayer` 与同一条命令流，背景默认按 1:2 重绘（歌词 60 fps 时背景 30 fps，歌词 120 fps 时背景 60 fps）。

```swift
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

## 4. 加载与缓存文档

### 同步加载

```swift
try lyrics.load(ttml: data, time: mediaTime, playing: isPlaying)
```

`load` 会先解码再替换当前文档。解码失败时抛出 `LyricsError.invalidTTML`，原有歌词画面保持不变。

### 后台异步解码

```swift
let document = try await TTMLDecoder().decodeAsync(data)
lyrics.install(document: document, time: mediaTime, playing: isPlaying)
```

`TTMLDecoder` 与 `LyricsDocument` 均为 `Sendable` 值类型，可在后台任务中解码，再回到主线程安装。

### 清空与切歌缓存

```swift
lyrics.clear(time: mediaTime, playing: isPlaying)
```

- 曲目没有歌词时调用 `clear`，保留当前播放状态以便后续安装新文档。
- `LyricsDocument` 可按“曲目 ID + 歌词文本”在宿主侧安全缓存和共享。切歌或文档内容变化时才调用 `load` / `install`；正常播放进度更新只调用 `synchronize`。

## 5. 时钟契约

### 单位与采样频率

所有时间参数均为**媒体时间（秒）**。宿主无需高频推送时间：在播放、暂停、Seek、切歌、视图重新可见时调用 `synchronize(time:playing:)` 即可，`LyricsView` 会按 `hostTime` 在两次采样之间做连续预测；以 10–30 Hz 定期同步同样适用。

```swift
lyrics.synchronize(time: player.currentTime, playing: player.isPlaying)
```

`hostTime` 默认取 `CACurrentMediaTime()`。仅当宿主拥有同一单调时钟域的采样时间戳时显式传入。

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
lyrics.onSeek = { mediaTime in
    player.seek(to: mediaTime)
}
```

`onSeek` 回传该行对应的源媒体时间（已包含 `configuration.timing.seekOffset`）。若宿主另有全局提前量，请只在展示路径应用，避免叠加进跳转时间。

### 手动浏览与 `onUserScroll`

用户在歌词区域滚动（macOS 滚轮/触控板，iOS 拖拽与惯性甩动）时，视图会自动解除行模糊并暂停跟随；停止操作经过 `configuration.motion.browseResumeDelay` 秒（默认 `4.0` 秒，`.upstream` 模式下不自动恢复）后回到播放行，也可由宿主随时调用 `followCurrentLyrics()` 立即恢复。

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

- **默认菜单**：macOS 右键点击、iOS 长按歌词行时，内置菜单提供复制该行歌词（标题可通过 `copyLyricsMenuTitle` 本地化）。可通过 `contextMenuItems` 追加自定义菜单项（返回 `[MelismaPlatformMenuItem]`，即 macOS `[NSMenuItem]` / iOS `[UIMenuElement]`）。
- **接管长按（`onLongPress`）**：设置 `onLongPress` 后，长按歌词行会直接回调 `LyricsLongPressEvent(groupIndex:sourceTime:text:)`（适用于弹出歌词分享页等交互）。在 iOS 上，设置 `onLongPress` 会自动停用内置复制上下文菜单，避免手势冲突。

```swift
lyrics.onLongPress = { event in
    presentLyricsShareSheet(text: event.text, at: event.sourceTime)
}
```

### 平台交互差异

| 交互 | macOS（AppKit） | iOS / iPadOS（UIKit） |
|---|---|---|
| 悬停去模糊 | 鼠标悬停清除模糊，移出后按 `pointerExitDelay` 恢复 | 无悬停；拖动浏览时清除模糊 |
| 浮层指针抑制 | 浮层覆盖时调用 `setPointerInteractionSuppressed(true)` | 通常无需调用 |
| 点击反馈 | `hoverBackground` / `tapHighlight`（默认关闭） | `tapHighlight`（默认开启圆角按压高亮） |
| 滚动浏览 | 滚轮 / 触控板滚动 | 拖拽平移与速度衰减惯性滚动 |
| 上下文菜单 / 长按 | 右键菜单 + `contextMenuItems` | 长按菜单 + `contextMenuItems`，或通过 `onLongPress` 接管 |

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

`groupIndex(at:)` 接收视图坐标，`seekTime(forGroup:)` 返回源媒体时间；`snapshotImage(scale:)` 导出与屏幕一致的渲染快照（包含模糊与 `backdropColor`），可用于导出、测试或调试。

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

组件内部已为 `CADisplayLink` 配置最高 120 Hz 的偏好帧率范围，受 `configuration.fpsCap` 约束（`0` 表示跟随设备原生刷新率）。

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

`TTMLDecoder.decode`、`decodeAsync` 与 `LyricsView.load` 失败时抛出 `LyricsError.invalidTTML(String)`，常见原因包括：

- 根元素不是 TTML 命名空间下的 `<tt>`；
- 文档包含被拒绝的外部实体或 `DOCTYPE`；
- 时间属性格式无效；
- 缺少可解析的 `<p>` / `<span>` 歌词节点。

## 10. 接入检查清单

- [ ] `LyricsView` 由控制器或模型持有，不在 SwiftUI `body` 内新建。
- [ ] 传入的播放时间单位为秒，暂停时同步传入 `playing: false`。
- [ ] 拖动进度条传 `seek: true, motion: .immediate`；响应 `onSeek` 传 `motion: .cascade`。
- [ ] `timing.trackOffset` 与 `timing.seekOffset` 语义明确，不在宿主重复叠加偏移。
- [ ] 页面不可见时将 `automaticDisplayUpdates` 设为 `false`；销毁前调用 `releaseRenderingResources()`。
- [ ] 大文档通过 `TTMLDecoder().decodeAsync(_:)` 在后台解码。
- [ ] iOS 宿主已在 `Info.plist` 中配置 `CADisableMinimumFrameDurationOnPhone`（若需 120 Hz）。

## 11. 常见问题

**歌词区域空白。** 检查视图 `bounds` 是否非零、`document` 是否已安装、`automaticDisplayUpdates` 是否为 `true`，以及调色板与背景色对比度。

**文字边缘发虚。** `renderScale < 1` 会降低位图栅格分辨率；先保持默认值 `1`，有功耗预算限制时再下调。

**进度越走越偏。** 检查时间单位是否为秒，以及 `hostTime` 是否与 `CACurrentMediaTime()` 处于同一单调时钟域。

**点击跳转偏了几百毫秒。** 检查 `trackOffset`、`globalAdvance`、`seekOffset` 与宿主自身延迟校正是否被重复计算。

**暂停后歌词仍在滚动。** 停止定时同步时需再调用一次 `synchronize(time: currentTime, playing: false)`。

## 12. `LyricsView` 常用 API 速查

| API | 说明 |
|---|---|
| `configuration` | 读写 `LyricsConfiguration` |
| `onSeek` | 点击歌词行时回传源媒体时间（秒） |
| `onUserScroll` | 手动滚动浏览回调（`LyricsScrollEvent`） |
| `onLongPress` | 长按歌词行回调（`LyricsLongPressEvent`）；iOS 上设置后接管默认长按菜单 |
| `onFrame` | 每帧渲染完成后的轻量诊断快照（`LyricsFrame`） |
| `copyLyricsMenuTitle` | 内置复制歌词菜单项标题 |
| `contextMenuItems` | 追加到上下文菜单的自定义项闭包 |
| `document` / `lastFrame` | 当前已安装文档与最近一帧快照（只读） |
| `automaticDisplayUpdates` | 是否启用 `CADisplayLink` 自动刷新 |
| `isDisplayUpdateRunning` / `isFollowing` | 当前刷新状态与自动跟随状态 |
| `load(ttml:time:playing:hostTime:)` | 同步解码并安装 TTML |
| `install(document:time:playing:hostTime:)` | 安装已解码的 `LyricsDocument` |
| `clear(time:playing:hostTime:)` | 清空当前歌词 |
| `synchronize(time:playing:seek:motion:hostTime:)` | 提交媒体时间与播放状态 |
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
