// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import Foundation
import MelismaModel
import MelismaTTML
import QuartzCore

/// Zero-parent-redraw imperative playback controller for `LyricsPlayer`.
///
/// Deliberately does not conform to `ObservableObject` or `@Observable` so
/// high-frequency `synchronize(time:playing:)` updates flow directly into the
/// underlying `LyricsView` without triggering SwiftUI view tree invalidation.
@MainActor
public final class LyricsController {
    private weak var view: LyricsView?

    private var pendingDocument: LyricsDocument?
    private var pendingMediaDuration: Double?
    private var pendingTime: Double = 0
    private var pendingPlaying: Bool = false
    private var pendingRate: Double = 1
    private var pendingHostTime: Double = 0
    private var hasPendingState = false
    private var lastKnownOutroState = LyricsOutroState()

    public var document: LyricsDocument? {
        view?.document ?? pendingDocument
    }

    public var mediaDuration: Double? {
        view?.mediaDuration ?? OutroController.effectiveMediaDuration(document: pendingDocument, hostOverride: pendingMediaDuration)
    }

    public var outroState: LyricsOutroState {
        view?.outroState ?? lastKnownOutroState
    }

    public var isFollowing: Bool {
        view?.isFollowing ?? true
    }

    public init() {}

    func attach(_ lyricsView: LyricsView) {
        if view === lyricsView { return }
        view = lyricsView
        if hasPendingState {
            lyricsView.playbackRate = pendingRate
            if let doc = pendingDocument {
                lyricsView.install(
                    document: doc,
                    mediaDuration: pendingMediaDuration,
                    time: pendingTime,
                    playing: pendingPlaying,
                    hostTime: pendingHostTime > 0 ? pendingHostTime : CACurrentMediaTime()
                )
            } else {
                lyricsView.clear(
                    time: pendingTime,
                    playing: pendingPlaying,
                    hostTime: pendingHostTime > 0 ? pendingHostTime : CACurrentMediaTime()
                )
            }
            lastKnownOutroState = lyricsView.outroState
        }
    }

    func detach(_ lyricsView: LyricsView) {
        guard view === lyricsView else { return }
        lastKnownOutroState = lyricsView.outroState
        view = nil
    }

    /// Parses TTML data and installs the document atomically.
    public func load(
        ttml data: Data,
        mediaDuration: Double? = nil,
        time: Double = 0,
        playing: Bool = false,
        hostTime: Double = CACurrentMediaTime()
    ) throws {
        let decoded = try TTMLDecoder().decode(data)
        install(document: decoded, mediaDuration: mediaDuration, time: time, playing: playing, hostTime: hostTime)
    }

    public func install(
        document: LyricsDocument,
        mediaDuration: Double? = nil,
        time: Double = 0,
        playing: Bool = false,
        hostTime: Double = CACurrentMediaTime()
    ) {
        pendingDocument = document
        pendingMediaDuration = mediaDuration
        pendingTime = time
        pendingPlaying = playing
        pendingHostTime = hostTime
        hasPendingState = true
        if let view {
            view.install(document: document, mediaDuration: mediaDuration, time: time, playing: playing, hostTime: hostTime)
            lastKnownOutroState = view.outroState
        }
    }

    public func clear(
        time: Double = 0,
        playing: Bool = false,
        hostTime: Double = CACurrentMediaTime()
    ) {
        pendingDocument = nil
        pendingMediaDuration = nil
        pendingTime = time
        pendingPlaying = playing
        pendingHostTime = hostTime
        hasPendingState = true
        if let view {
            view.clear(time: time, playing: playing, hostTime: hostTime)
            lastKnownOutroState = view.outroState
        } else {
            lastKnownOutroState = LyricsOutroState()
        }
    }

    /// Updates the authoritative media duration asynchronously without reloading the document.
    public func setMediaDuration(_ duration: Double?) {
        pendingMediaDuration = duration
        view?.setMediaDuration(duration)
    }

    /// Supply the current positive playback rate on each sample, including seeks.
    /// Between samples the display clock extrapolates in media seconds per host second.
    @discardableResult
    public func synchronize(
        time: Double,
        playing: Bool,
        rate: Double = 1,
        seek: Bool = false,
        motion: LyricsSeekMotion = .immediate,
        hostTime: Double = CACurrentMediaTime()
    ) -> Double {
        pendingTime = time
        pendingPlaying = playing
        pendingRate = rate
        pendingHostTime = hostTime
        hasPendingState = true
        if let view {
            return view.synchronize(time: time, playing: playing, rate: rate, seek: seek, motion: motion, hostTime: hostTime)
        }
        return time.isFinite ? max(0, time) : 0
    }

    public func followCurrentLyrics() {
        view?.followCurrentLyrics()
    }

    public func prepareWakeEntryAnimation() {
        view?.prepareWakeEntryAnimation()
    }

    public func pruneTransientCaches() {
        view?.pruneTransientCaches()
    }
}
