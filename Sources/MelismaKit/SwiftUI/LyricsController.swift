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
///
/// Use one controller per simultaneously visible surface. Attaching to a new
/// surface transfers playback and clears the previous one. Attaching a fresh
/// controller replaces any previous document with an empty surface.
@MainActor
public final class LyricsController {
    private weak var view: LyricsView?

    private var pendingDocument: LyricsDocument?
    private var pendingMediaDuration: Double?
    private var pendingClock = LyricsClock()
    private var pendingHostTime: Double?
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
        if let previous = view {
            detach(previous)
            previous.clear()
        }
        lyricsView.boundController?.detach(lyricsView)
        lyricsView.boundController = self
        view = lyricsView
        let host = pendingHostTime ?? CACurrentMediaTime()
        let time = pendingClock.time(at: host)
        lyricsView.playbackRate = pendingClock.rate
        if let document = pendingDocument {
            lyricsView.install(
                document: document,
                mediaDuration: pendingMediaDuration,
                time: time,
                playing: pendingClock.isPlaying,
                hostTime: host
            )
        } else {
            lyricsView.clear(time: time, playing: pendingClock.isPlaying, hostTime: host)
            lyricsView.setMediaDuration(pendingMediaDuration)
        }
        lastKnownOutroState = lyricsView.outroState
    }

    func detach(_ lyricsView: LyricsView) {
        guard view === lyricsView else { return }
        lastKnownOutroState = lyricsView.outroState
        lyricsView.boundController = nil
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
        let sample = LyricsClock.initialSample(time: time, playing: playing, host: hostTime)
        pendingHostTime = sample.host
        pendingClock.synchronize(time: sample.time, playing: sample.playing, host: sample.host, force: true)
        if let view {
            view.install(document: document, mediaDuration: mediaDuration, time: sample.time, playing: sample.playing, hostTime: sample.host)
            lastKnownOutroState = view.outroState
        } else {
            lastKnownOutroState = LyricsOutroState()
        }
    }

    public func clear(
        time: Double = 0,
        playing: Bool = false,
        hostTime: Double = CACurrentMediaTime()
    ) {
        pendingDocument = nil
        pendingMediaDuration = nil
        let sample = LyricsClock.initialSample(time: time, playing: playing, host: hostTime)
        pendingHostTime = sample.host
        pendingClock.synchronize(time: sample.time, playing: sample.playing, host: sample.host, force: true)
        if let view {
            view.clear(time: sample.time, playing: sample.playing, hostTime: sample.host)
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
        guard time.isFinite, hostTime.isFinite, rate.isFinite, rate > 0 else {
            return pendingClock.time(at: hostTime)
        }
        // Buffer the accepted anchor, not the raw sample. Reattaching must
        // not reintroduce a rejected jitter sample or undo a pause.
        if let view {
            let accepted = view.synchronize(time: time, playing: playing, rate: rate, seek: seek, motion: motion, hostTime: hostTime)
            pendingClock.synchronize(time: accepted, playing: playing, host: hostTime, force: true)
        } else {
            pendingClock.synchronize(time: time, playing: playing, host: hostTime, force: seek)
        }
        pendingHostTime = hostTime
        pendingClock.rate = rate
        return pendingClock.time(at: hostTime)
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
