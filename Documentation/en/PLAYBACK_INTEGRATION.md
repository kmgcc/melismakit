[English](PLAYBACK_INTEGRATION.md) | [简体中文](../PLAYBACK_INTEGRATION.md)

# AVPlayer Integration Guide

This guide shows how to connect `AVPlayer` with `LyricsController`, `MelismaStage`, or `LyricsPlayer` in a Swift 6 concurrency-safe SwiftUI app on macOS 15+, iOS 18+, and iPadOS 18+. It focuses on five common integration concerns: clock synchronization, rapid track-switch races, accurate scrubbing and lyric tap seeks, variable-speed playback, and avoiding high-frequency parent-view invalidation.

## Architectural Rules

1. **Never instantiate `LyricsController` inside SwiftUI `body`**: Keep it in a long-lived `@MainActor` coordinator or top-level `@State`. Rebuilding it detaches the view and wipes the active document and clock anchor.
2. **Keep parsing, file I/O, and artwork decoding off `@MainActor`**: Use `TTMLDecoder().decodeAsync(_:)` for TTML, `LyricsPipeline(.playback).processAsync(_:)` for multi-format sources, and `ImageIO` thumbnail decoding in background tasks for `CGImage` artwork.
3. **Never invalidate parent SwiftUI views at 60/120 Hz**: Drive `LyricsController.synchronize` from `AVPlayer`'s periodic time observer at `0.25 s` (4 Hz); `LyricsClock` interpolates smoothly between samples inside `CADisplayLink`.
4. **Prevent stale async loads from overwriting newer tracks**: Cancel the previous load `Task`, increment a monotonic `loadGeneration`, and verify `!Task.isCancelled && generation == loadGeneration` after every `await`.
5. **Treat `AVPlayer` as the single source of truth for playback state, time, and rate**: Derive `playing` from `player.timeControlStatus == .playing` (sending `false` while buffering) and always pass a positive `rate > 0`—never pass `Double(player.rate)` when paused because `0` causes `synchronize` to be ignored.

## Complete `PlaybackCoordinator` Example

The `@MainActor @Observable` coordinator below isolates 4 Hz `displayTime` updates into a dedicated scrubber child view so the parent hosting `MelismaStage` does not redraw during playback:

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
    // Low-frequency UI state
    private(set) var queue: [PlaybackTrack] = []
    private(set) var currentIndex: Int = 0
    private(set) var currentTrack: PlaybackTrack?
    private(set) var artwork: CGImage?
    private(set) var isPlaying: Bool = false
    private(set) var duration: Double = 0
    private(set) var playbackRate: Double = 1.0
    private(set) var lyricError: String?

    // 4 Hz time read only by the isolated scrubber child view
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

    /// Call explicitly before dismissing or releasing the coordinator.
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

    // MARK: - Queue & Track Switching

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

    /// Loads a track while guarding against rapid switches and A -> B -> A races.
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

    // MARK: - Playback & Variable Rate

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
        if player.timeControlStatus == .paused { play() } else { pause() }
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

    // MARK: - Scrubbing & Lyric Tap Seeks

    func beginScrub() { isScrubbing = true }

    func updateScrub(to seconds: Double) {
        let target = clampMediaTime(seconds)
        displayTime = target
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

        // Drive lyrics immediately so UI responds without waiting for decoder seek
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

    // MARK: - Scene Lifecycle & Multi-Surface Support

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            for controller in allControllers { controller.pruneTransientCaches() }
        case .active:
            let now = currentPlayerSeconds()
            displayTime = now
            syncControllers(time: now, playing: isActuallyPlaying, seek: true, motion: .immediate)
            for controller in allControllers { controller.prepareWakeEntryAnimation() }
        case .inactive:
            break
        @unknown default:
            break
        }
    }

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

    // MARK: - Observers & Background Loaders

    private var isActuallyPlaying: Bool { player.timeControlStatus == .playing }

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
                // Keep seek: false so LyricsClock filters minor <= 0.35s backward jitter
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
              cmDuration.isValid, !cmDuration.isIndefinite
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

            if url.pathExtension.lowercased() == "ttml" {
                return .success(try await TTMLDecoder().decodeAsync(data))
            } else {
                return .success(try await LyricsPipeline(.playback).processAsync(data).document)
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

## Key Operational Details

- **Late duration arrival**: Install immediately with `mediaDuration: nil`, then call `controller.setMediaDuration(seconds)` once `asset.load(.duration)` resolves to update open final lines and outro eligibility without flushing caches.
- **Zero-tolerance seeks**: Always pass `toleranceBefore: .zero, toleranceAfter: .zero` to `AVPlayer.seek(to:)` so keyframe snapping does not introduce a 0.5–2 second lyric offset.
- **Pause rate trap**: Because `synchronize` ignores `rate <= 0`, maintain an independent positive `playbackRate` (`0.25...4.0`) and communicate pause exclusively via `playing: false`.
- **Artwork sizing**: Thumbnail artwork to `<= 512 px` off-thread before handing it to `MelismaStage` or `MelismaBackdropView`—the fluid pass downsamples to `256x256` and blurs at quarter resolution anyway.
- **Foreground return**: On `scenePhase == .active`, re-anchor with `player.currentTime()` and `seek: true` (accounting for background audio playback on iOS) and call `prepareWakeEntryAnimation()`.

## Troubleshooting Checklist

| Symptom | Root Cause | Fix |
| --- | --- | --- |
| Lyrics keep scrolling after pausing | Passed `rate: Double(player.rate)` (`0` when paused), causing `synchronize` to drop the call | Always pass positive `playbackRate` and `playing: false` |
| Lyrics keep advancing while buffering | Passed user play intent instead of actual playback status | Check `player.timeControlStatus == .playing` |
| Micro-jumps or hard snaps during steady playback | Periodic observer passed `seek: true`, bypassing `0.35 s` jitter tolerance | Keep `seek: false` on periodic ticks; use `seek: true` only on scrubs/taps/jumps |
| Audio lands 0.5–2 s off after tapping a lyric | `AVPlayer.seek` used default keyframe tolerances | Use `toleranceBefore: .zero, toleranceAfter: .zero` |
| Previous track's lyrics briefly flash during rapid skipping | Missing `loadTask?.cancel()` or `loadGeneration` check | Clear immediately on track change, cancel prior `Task`, and verify `loadGeneration` after every `await` |
| Long instrumental outro never hides | `setMediaDuration(_:)` was never called | Call `controller.setMediaDuration(seconds)` when duration resolves |
| Main window lyrics vanish when opening a second window | Two visible views shared one `LyricsController` | Assign one `LyricsController` per visible surface; share the `LyricsDocument` |
| High SwiftUI CPU cost during playback | Parent view reads 4 Hz `displayTime` or creates `LyricsController` in `body` | Isolate `displayTime` in a child scrubber view and keep `LyricsController` outside `body` |
| Lyrics lag behind after returning from iOS background audio | Clock was not re-anchored on foregrounding | Sync with `player.currentTime()` and `seek: true` on `scenePhase == .active` |
