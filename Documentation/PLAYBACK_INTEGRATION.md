[简体中文](PLAYBACK_INTEGRATION.md) | [English](en/PLAYBACK_INTEGRATION.md)

# AVPlayer 集成指南

本文档说明如何在 macOS 15+、iOS 18+ 和 iPadOS 18+ 的 SwiftUI 应用中，以 Swift 6 并发安全的方式将 `AVPlayer` 与 `LyricsController`、`MelismaStage` 或 `LyricsPlayer` 结合。重点解决播放时钟同步、连续切歌竞态、精确拖动与点击跳转、变速播放以及避免父视图高频重绘五个常见集成问题。

## 核心架构约束

1. 不在 SwiftUI `body` 中创建或重建 `LyricsController`。控制器应由持久的 `@MainActor` 状态对象或顶层 `@State` 持有；每次重建都会触发底层视图重绑并丢失已安装的文档与时钟锚点。
2. 不在 `@MainActor` 执行歌词解析、文件读取或封面解码。TTML 走 `TTMLDecoder().decodeAsync(_:)`，多格式歌词（LRC、YRC、QRC、TTML、Lyricify）走 `LyricsPipeline(.playback).processAsync(_:)`，封面图使用 `ImageIO` 在后台解码为 `CGImage`。
3. 不以 60/120 Hz 频率驱动 SwiftUI 父视图刷新。`AVPlayer` 周期时间观察器以 `0.25` 秒（4 Hz）采样调用 `LyricsController.synchronize`，帧间位置由 `LyricsClock` 在 `CADisplayLink` 内按媒体速率插值推进。
4. 禁止过期异步任务覆盖新曲目。每次切歌取消前一个加载 `Task` 并递增单调 `loadGeneration`，每个 `await` 返回后校验 `!Task.isCancelled && generation == loadGeneration`。
5. 以 `AVPlayer` 作为播放状态、时间与速率的唯一数据源。使用 `player.timeControlStatus == .playing` 判定媒体是否在前进（缓冲等待时传 `playing: false`）；同时始终向 `synchronize` 传入正数 `rate > 0`，暂停时不得直接传入 `Double(player.rate)`（此时为 `0`）。

## 完整 PlaybackCoordinator 实现

以下 `@MainActor @Observable` 协调器可直接集成到播放器工程中。所有不触发界面重绘的内部对象均使用 `@ObservationIgnored` 标记；进度条时间 `displayTime` 仅由独立的子视图读取，不会令托管 `MelismaStage` 的父视图在播放期间重绘。

```swift
import AVFoundation
import CoreGraphics
import ImageIO
import MelismaFormats
import MelismaKit
import Observation
import QuartzCore
import SwiftUI

struct PlaybackTrack: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let audioURL: URL
    let lyricsURL: URL?
    let artworkURL: URL?
}

@MainActor
@Observable
final class PlaybackCoordinator {
    // 供 UI 订阅的低频状态
    private(set) var queue: [PlaybackTrack] = []
    private(set) var currentIndex: Int = 0
    private(set) var currentTrack: PlaybackTrack?
    private(set) var artwork: CGImage?
    private(set) var isPlaying: Bool = false
    private(set) var duration: Double = 0
    private(set) var playbackRate: Double = 1.0
    private(set) var lyricError: String?

    // 供独立进度条子视图订阅的 4 Hz 时间，父视图不读取此属性
    private(set) var displayTime: Double = 0

    @ObservationIgnored let lyricsController = LyricsController()
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var secondaryControllers: [LyricsController] = []

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObservation: NSObjectProtocol?

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration: UInt64 = 0
    @ObservationIgnored private var seekGeneration: UInt64 = 0
    @ObservationIgnored private var isScrubbing = false

    private var allControllers: [LyricsController] {
        [lyricsController] + secondaryControllers
    }

    init() {
        installPlayerObservers()
    }

    /// 退出或释放协调器前显式调用，移除 AVPlayer 观察器并取消在途任务。
    func teardown() {
        loadTask?.cancel()
        loadTask = nil
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObservation {
            NotificationCenter.default.removeObserver(endObservation)
            self.endObservation = nil
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    // MARK: - 队列与切歌

    func setQueue(_ tracks: [PlaybackTrack], startAt index: Int = 0, autoplay: Bool = true) {
        queue = tracks
        guard tracks.indices.contains(index) else {
            clearPlayback()
            return
        }
        currentIndex = index
        load(track: tracks[index], autoplay: autoplay)
    }

    func playNext() {
        guard !queue.isEmpty else { return }
        currentIndex = (currentIndex + 1) % queue.count
        load(track: queue[currentIndex], autoplay: true)
    }

    func playPrevious() {
        guard !queue.isEmpty else { return }
        if currentPlayerSeconds() > 3.0 {
            commitSeek(to: 0, motion: .immediate)
            return
        }
        currentIndex = (currentIndex - 1 + queue.count) % queue.count
        load(track: queue[currentIndex], autoplay: true)
    }

    /// 切换曲目，防抖连续切歌与 A -> B -> A 异步覆盖竞态。
    func load(track: PlaybackTrack, autoplay: Bool = true) {
        loadTask?.cancel()
        loadGeneration &+= 1
        seekGeneration &+= 1
        let generation = loadGeneration

        isScrubbing = false
        currentTrack = track
        lyricError = nil
        duration = 0
        displayTime = 0

        // 立即清空旧歌词，避免旧歌词继续随新音频滚动
        for controller in allControllers {
            controller.clear(time: 0, playing: false)
        }

        let item = AVPlayerItem(url: track.audioURL)
        player.replaceCurrentItem(with: item)
        player.defaultRate = Float(playbackRate)

        if autoplay {
            player.playImmediately(atRate: Float(playbackRate))
        } else {
            player.pause()
        }

        loadTask = Task { [weak self] in
            guard let self else { return }

            // 后台并发加载封面、时长与歌词；三者独立到达、互不阻塞
            await withTaskGroup(of: Void.self) { group in
                group.addTask { [weak self] in
                    let image = await Self.loadArtwork(from: track.artworkURL)
                    await MainActor.run { [weak self] in
                        guard let self, !Task.isCancelled, generation == self.loadGeneration else { return }
                        self.artwork = image
                    }
                }

                group.addTask { [weak self] in
                    let mediaDuration = await Self.loadDuration(for: track.audioURL)
                    await MainActor.run { [weak self] in
                        guard let self, !Task.isCancelled, generation == self.loadGeneration else { return }
                        if let mediaDuration {
                            self.duration = mediaDuration
                            for controller in self.allControllers {
                                controller.setMediaDuration(mediaDuration)
                            }
                        }
                    }
                }

                group.addTask { [weak self] in
                    let lyricsOutcome = await Self.loadLyrics(from: track.lyricsURL)
                    await MainActor.run { [weak self] in
                        guard let self, !Task.isCancelled, generation == self.loadGeneration else { return }
                        let now = self.currentPlayerSeconds()
                        let actuallyPlaying = self.isActuallyPlaying
                        let knownDuration: Double? = self.duration > 0 ? self.duration : nil

                        switch lyricsOutcome {
                        case .success(let document?):
                            let host = CACurrentMediaTime()
                            for controller in self.allControllers {
                                controller.install(
                                    document: document,
                                    mediaDuration: knownDuration,
                                    time: now,
                                    playing: actuallyPlaying,
                                    hostTime: host
                                )
                                controller.synchronize(
                                    time: now,
                                    playing: actuallyPlaying,
                                    rate: self.playbackRate,
                                    seek: true,
                                    motion: .immediate,
                                    hostTime: host
                                )
                            }
                        case .success(nil):
                            // 纯音乐或无歌词曲目：清空歌词并保持背景运行
                            for controller in self.allControllers {
                                controller.clear(time: now, playing: actuallyPlaying)
                            }
                        case .failure(let error):
                            if error is CancellationError { return }
                            self.lyricError = error.localizedDescription
                            for controller in self.allControllers {
                                controller.clear(time: now, playing: actuallyPlaying)
                            }
                        }
                    }
                }
            }
        }
    }

    func clearPlayback() {
        loadTask?.cancel()
        loadGeneration &+= 1
        currentTrack = nil
        artwork = nil
        duration = 0
        displayTime = 0
        isPlaying = false
        lyricError = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        for controller in allControllers {
            controller.clear(time: 0, playing: false)
        }
    }

    // MARK: - 播放、暂停与变速

    func play() {
        player.defaultRate = Float(playbackRate)
        player.playImmediately(atRate: Float(playbackRate))
        syncControllers(time: currentPlayerSeconds(), playing: isActuallyPlaying)
    }

    func pause() {
        player.pause()
        syncControllers(time: currentPlayerSeconds(), playing: false)
    }

    func togglePlayPause() {
        if player.timeControlStatus == .paused {
            play()
        } else {
            pause()
        }
    }

    func setPlaybackRate(_ newRate: Double) {
        let clamped = min(max(newRate, 0.25), 4.0)
        playbackRate = clamped
        player.defaultRate = Float(clamped)
        if player.timeControlStatus != .paused {
            player.rate = Float(clamped)
        }
        syncControllers(time: currentPlayerSeconds(), playing: isActuallyPlaying)
    }

    // MARK: - 精确拖动与点击歌词跳转

    func beginScrub() {
        isScrubbing = true
    }

    func updateScrub(to seconds: Double) {
        let target = clampMediaTime(seconds)
        displayTime = target
        // 拖动期间以 .preview 实时预览目标行（无过冲临界阻尼并临时清除模糊），暂停自动推进
        syncControllers(time: target, playing: false, seek: true, motion: .preview)
    }

    func commitScrub(to seconds: Double) {
        isScrubbing = false
        commitSeek(to: seconds, motion: .immediate)
    }

    func seekFromLyricTap(to seconds: Double) {
        isScrubbing = false
        commitSeek(to: seconds, motion: .cascade)
    }

    private func commitSeek(to seconds: Double, motion: LyricsSeekMotion) {
        let target = clampMediaTime(seconds)
        displayTime = target
        seekGeneration &+= 1
        let expectedSeek = seekGeneration
        let expectedLoad = loadGeneration
        let playingBeforeSeek = isActuallyPlaying

        // 先驱动歌词响应交互，消除等待解码器 seek 完成的视觉迟滞
        syncControllers(time: target, playing: playingBeforeSeek, seek: true, motion: motion)

        let cmTime = CMTime(seconds: target, preferredTimescale: 600)
        Task { [weak self] in
            guard let self else { return }
            let finished = await self.player.seek(
                to: cmTime,
                toleranceBefore: .zero,
                toleranceAfter: .zero
            )
            guard finished,
                  expectedSeek == self.seekGeneration,
                  expectedLoad == self.loadGeneration,
                  !self.isScrubbing
            else { return }
            let actual = self.currentPlayerSeconds()
            self.displayTime = actual
            self.syncControllers(
                time: actual,
                playing: self.isActuallyPlaying,
                seek: true,
                motion: .immediate
            )
        }
    }

    // MARK: - 场景前后台与多表面同步

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            for controller in allControllers {
                controller.pruneTransientCaches()
            }
        case .active:
            let now = currentPlayerSeconds()
            displayTime = now
            syncControllers(time: now, playing: isActuallyPlaying, seek: true, motion: .immediate)
            for controller in allControllers {
                controller.prepareWakeEntryAnimation()
            }
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    /// 为第二个同时可见的歌词窗口或小窗注册独立控制器，共享当前 LyricsDocument。
    func registerSecondaryController(_ controller: LyricsController) {
        guard !secondaryControllers.contains(where: { $0 === controller }) else { return }
        secondaryControllers.append(controller)
        let now = currentPlayerSeconds()
        if let document = lyricsController.document {
            controller.install(
                document: document,
                mediaDuration: duration > 0 ? duration : nil,
                time: now,
                playing: isActuallyPlaying
            )
            controller.synchronize(time: now, playing: isActuallyPlaying, rate: playbackRate)
        } else {
            controller.clear(time: now, playing: isActuallyPlaying)
        }
    }

    func unregisterSecondaryController(_ controller: LyricsController) {
        secondaryControllers.removeAll { $0 === controller }
    }

    // MARK: - AVPlayer 观察与后台加载

    private var isActuallyPlaying: Bool {
        player.timeControlStatus == .playing
    }

    private func currentPlayerSeconds() -> Double {
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(0, seconds) : 0
    }

    private func clampMediaTime(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        let upper = duration > 0 ? duration : seconds
        return min(max(0, seconds), upper)
    }

    private func syncControllers(
        time: Double,
        playing: Bool,
        seek: Bool = false,
        motion: LyricsSeekMotion = .immediate
    ) {
        let host = CACurrentMediaTime()
        let positiveRate = playbackRate > 0 ? playbackRate : 1.0
        for controller in allControllers {
            controller.synchronize(
                time: time,
                playing: playing,
                rate: positiveRate,
                seek: seek,
                motion: motion,
                hostTime: host
            )
        }
    }

    private func installPlayerObservers() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                let seconds = cmTime.seconds
                guard seconds.isFinite else { return }
                self.displayTime = max(0, seconds)
                // 常规周期同步保持 seek: false，让 LyricsClock 过滤 <= 0.35s 的微小回抖
                self.syncControllers(time: max(0, seconds), playing: self.isActuallyPlaying)
            }
        }

        statusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let active = self.isActuallyPlaying
                self.isPlaying = active
                guard !self.isScrubbing else { return }
                self.syncControllers(time: self.currentPlayerSeconds(), playing: active)
            }
        }

        endObservation = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let finishedItemID = (notification.object as? AVPlayerItem).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self,
                      let finishedItemID,
                      let currentItem = self.player.currentItem,
                      finishedItemID == ObjectIdentifier(currentItem)
                else { return }
                self.syncControllers(time: self.duration, playing: false)
                self.playNext()
            }
        }
    }

    nonisolated private static func loadDuration(for url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
        guard let cmDuration = try? await asset.load(.duration),
              cmDuration.isValid,
              !cmDuration.isIndefinite
        else { return nil }
        let seconds = cmDuration.seconds
        return (seconds.isFinite && seconds > 0) ? seconds : nil
    }

    nonisolated private static func loadLyrics(from url: URL?) async -> Result<LyricsDocument?, Error> {
        guard let url else { return .success(nil) }
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try Task.checkCancellation()
                return try Data(contentsOf: url)
            }.value
            try Task.checkCancellation()

            // 纯 TTML 可走 TTMLDecoder().decodeAsync(data)；混合格式走 LyricsPipeline
            if url.pathExtension.lowercased() == "ttml" {
                let document = try await TTMLDecoder().decodeAsync(data)
                return .success(document)
            } else {
                let result = try await LyricsPipeline(.playback).processAsync(data)
                return .success(result.document)
            }
        } catch {
            return .failure(error)
        }
    }

    nonisolated private static func loadArtwork(from url: URL?, maxPixelSize: Int = 512) async -> CGImage? {
        guard let url else { return nil }
        return await Task.detached(priority: .utility) {
            guard !Task.isCancelled,
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil)
            else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }.value
    }
}
```

## 关键场景处理

### 首载时长与异步补齐

流媒体或本地 `AVURLAsset` 的时长需要异步加载。`LyricsController.install` 允许先传 `mediaDuration: nil` 让歌词立即上屏，待 `try await asset.load(.duration)` 返回有效正数后，再调用 `controller.setMediaDuration(seconds)`。`setMediaDuration` 只会重算尾奏判定与最后一句开放时间行，不会清空缓存或重载整份文档。

### 拖动进度条与点击歌词行

两种跳转交互应采用不同的同步策略：

1. 拖动进度条：`beginScrub()` 屏蔽周期观察器回写；拖动过程中每次 `updateScrub(to:)` 以 `playing: false, seek: true, motion: .preview` 实时预览目标行（无过冲并临时清除模糊）；松手时 `commitScrub(to:)` 对 `AVPlayer` 调用 `seek(to:toleranceBefore:.zero, toleranceAfter:.zero)` 并以 `.immediate` 用实际时间重新锚定。
2. 点击歌词行：在 `.onLineTap { coordinator.seekFromLyricTap(to: $0.seekTime) }` 中使用 `motion: .cascade` 触发逐行波浪弹簧过渡，同时通过 `seekGeneration` 丢弃被连续点击覆盖的旧 seek 回调，防止播放头回跳。

`AVPlayer.seek` 应传入 `toleranceBefore: .zero, toleranceAfter: .zero`。默认容差可能吸附到相距数百毫秒甚至数秒的关键帧，会导致逐字高亮明显偏移。

### 变速播放与暂停速率陷阱

`LyricsController.synchronize` 与底层 `LyricsView.synchronize` 均在入口处校验 `rate.isFinite && rate > 0`。一旦传入 `rate <= 0`，整次同步调用会被直接忽略。

`AVPlayer` 在暂停时 `player.rate` 为 `0`。如果宿主直接写 `controller.synchronize(time: t, playing: false, rate: Double(player.rate))`，暂停事件会被丢弃，歌词时钟将继续自行向前推演。协调器应维护独立的正数属性 `playbackRate`（如 `0.25...4.0`），无论播放还是暂停，始终传入 `rate: playbackRate`，并用 `playing` 布尔值表达走停状态。

### 连续切歌竞态与 A -> B -> A 防护

用户连续快速点击上一曲/下一曲，或在短时间内执行 A → B → A 切歌时，较慢的 I/O 或歌词解析可能晚于后续切歌完成。仅靠比较曲目 ID 无法区分第一次加载 A 与第二次加载 A。

`PlaybackCoordinator` 用两层防护消除竞态：

1. 每次 `load(track:)` 先调用 `loadTask?.cancel()`，再执行 `loadGeneration &+= 1` 并捕获局部常量 `generation`。
2. 每个 `await`（封面、时长、歌词）恢复后都检查 `guard !Task.isCancelled, generation == self.loadGeneration else { return }`，且切歌瞬间即调用 `controller.clear(time: 0, playing: false)` 清除旧文档。

### 纯音乐与解析失败降级

- 纯音乐（`lyricsURL == nil`）：调用 `controller.clear(time: now, playing: actuallyPlaying)` 清空歌词行，不卸载 `MelismaStage`，动态背景继续运行并响应音频能量。
- 解析失败：捕获除 `CancellationError` 之外的错误，写入 `lyricError` 供界面提示，并调用 `controller.clear(time: now, playing: actuallyPlaying)` 防止上一首歌的歌词残留在屏幕上，音频本身继续正常播放。

### 异步解析选型

| 需求 | 推荐 API | 所属模块 | 行为差异 |
| --- | --- | --- | --- |
| 仅解析 W3C / AMLL TTML | `try await TTMLDecoder().decodeAsync(data)` | `MelismaKit` | 轻量直接解码为 `LyricsDocument`，支持结构化并发取消 |
| 解析 LRC / YRC / QRC / TTML / Lyricify 并清洗 | `try await LyricsPipeline(.playback).processAsync(data)` | `MelismaFormats` | 自动格式探测，执行时间修复、双语折叠、制作人员行过滤与长间奏截断 |

两个方法内部均通过结构化子任务将 CPU 工作移出调用方执行器，并在关键阶段检查 `Task.checkCancellation()`。

### 封面切换与背景过渡

封面解码放在后台任务中，使用 `ImageIO` 生成不超过 `512 px` 的缩略 `CGImage`（流体会对纹理做四分之一分辨率模糊，原始大图只会增加内存与上传耗时）。更新 `coordinator.artwork` 后，`MelismaStage` 与 `MelismaBackdropView` 会按 `BackdropConfiguration.crossfadeDuration`（默认 `0.8` 秒）自动完成新旧封面过渡。

### 窗口隐藏与前后台切换

`LyricsView` 与 `MelismaStageView` 已在框架层自动处理渲染暂停：

- macOS：监听窗口遮挡、最小化与 `viewDidHide`，隐藏时排空 GPU 队列并停止 `CADisplayLink`。
- iOS：监听 `UIScene` 进入后台通知，排空在途 Metal 命令并暂停提交。

宿主在 SwiftUI 中监听 `@Environment(\.scenePhase)` 以补齐两项应用级联动：进入 `.background` 时调用 `controller.pruneTransientCaches()` 将字形缓存收缩至一半预算并清理离屏行缓存；返回 `.active` 时用 `AVPlayer` 当前时间重新调用 `synchronize`（应对 iOS 后台持续播放音频造成的进度前进）并调用 `controller.prepareWakeEntryAnimation()`。

### 多歌词视图同步

一个 `LyricsController` 同时只能驱动一个可见表面：将其附着到第二个 `LyricsView` 时，原表面会被自动清空。当应用同时展示主播放器页面与独立桌面歌词窗（或外接屏幕歌词页）时：

1. 为每个同时可见的歌词表面创建一个独立的 `LyricsController`。
2. 多个控制器共享同一份不可变值类型 `LyricsDocument`，无需重复解析。
3. 通过 `registerSecondaryController(_:)` / `unregisterSecondaryController(_:)` 将次级控制器纳入协调器广播列表。

## SwiftUI 宿主连接示例

下方视图结构将 `MelismaStage` 与进度条拆分为独立子视图。`@Observable` 的属性级依赖追踪保证 `displayTime` 每 `0.25` 秒更新时仅重建 `PlaybackScrubberBar`，不会触发 `NowPlayingHostView` 或 `MelismaStage` 重算：

```swift
import MelismaBackground
import MelismaKit
import MelismaStage
import SwiftUI

struct NowPlayingHostView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var coordinator = PlaybackCoordinator()

    var body: some View {
        ZStack {
            MelismaStage(
                controller: coordinator.lyricsController,
                stageConfiguration: MelismaStageConfiguration(
                    backdrop: .standard,
                    backdropFrameStride: 2,
                    isPlaying: coordinator.isPlaying
                ),
                artwork: coordinator.artwork
            )
            .onLineTap { event in
                coordinator.seekFromLyricTap(to: event.seekTime)
            }
            .ignoresSafeArea()

            VStack {
                Spacer()
                PlaybackScrubberBar(coordinator: coordinator)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            coordinator.handleScenePhase(newPhase)
        }
        .onDisappear {
            coordinator.teardown()
        }
    }
}

private struct PlaybackScrubberBar: View {
    let coordinator: PlaybackCoordinator
    @State private var isDragging = false
    @State private var dragSeconds: Double = 0

    var body: some View {
        let upperBound = max(coordinator.duration, 1)
        VStack(spacing: 12) {
            Slider(
                value: Binding(
                    get: { isDragging ? dragSeconds : coordinator.displayTime },
                    set: { value in
                        dragSeconds = value
                        if isDragging {
                            coordinator.updateScrub(to: value)
                        }
                    }
                ),
                in: 0...upperBound,
                onEditingChanged: { editing in
                    isDragging = editing
                    if editing {
                        dragSeconds = coordinator.displayTime
                        coordinator.beginScrub()
                    } else {
                        coordinator.commitScrub(to: dragSeconds)
                    }
                }
            )
            HStack(spacing: 24) {
                Button("上一曲") { coordinator.playPrevious() }
                Button(coordinator.isPlaying ? "暂停" : "播放") {
                    coordinator.togglePlayPause()
                }
                Button("下一曲") { coordinator.playNext() }
            }
            .buttonStyle(.borderedProminent)
        }
    }
}
```

## 故障排查清单

| 现象 | 根因 | 修复方式 |
| --- | --- | --- |
| 点击暂停后歌词仍在继续滚动 | 向 `synchronize` 传入了 `rate: Double(player.rate)`（暂停时为 `0`），触发 `rate > 0` 守卫导致整次调用被丢弃 | 始终传入正数 `playbackRate`（如 `1.0`），只用 `playing: false` 表示暂停 |
| 网络缓冲卡顿时歌词继续超前推进 | 将用户的播放意图标志传给了 `playing`，未反映播放器真实走停状态 | 监听 `player.timeControlStatus`，仅在 `.playing` 时传 `playing: true`，`.waitingToPlayAtSpecifiedRate` 时传 `false` |
| 正常播放时歌词反复微小回跳或触发硬跳 | 周期观察器每次回调都传了 `seek: true`，绕过了 `LyricsClock` 的 `0.35` 秒回抖过滤 | 周期采样保持 `seek: false`；只在拖动、点击歌词行或主动切点时传 `seek: true` |
| 点击歌词行后音频落点偏差 0.5–2 秒 | 调用 `AVPlayer.seek(to:)` 未指定零容差，解码器吸附到附近关键帧 | 使用 `player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)` |
| 快速连切曲目后偶尔闪现上一首歌词 | 未取消前序异步解析任务，或未校验 `loadGeneration` 就直接调用 `install` | 切歌时立即 `clear()`、取消旧 `Task`、递增 `loadGeneration`，并在每个 `await` 后比对代数 |
| 长纯音乐尾奏结束时不触发自动隐藏 | 从未将有效音频时长写入控制器 | 在 `asset.load(.duration)` 解析完成后调用 `controller.setMediaDuration(seconds)` |
| 打开第二个歌词窗口后主窗口歌词变空 | 两个同时可见的视图共用了同一个 `LyricsController` 实例 | 为每个可见表面分配独立的 `LyricsController`，共享同一份 `LyricsDocument` |
| 播放期间主线程 SwiftUI 刷新开销高 | 在包含 `MelismaStage` 的父视图中直接读取高频变化的进度状态，或在 `body` 内重建 `LyricsController` | 使用 `LyricsController` 托管播放时钟，将 `displayTime` 隔离到独立进度条子视图 |
| iOS 后台听歌切回前台后歌词停留在切后台时的位置 | 恢复前台后未用 `AVPlayer` 当前时间重新锚定控制器 | 监听 `scenePhase == .active`，立即以 `player.currentTime()` 调用 `synchronize(..., seek: true)` |
