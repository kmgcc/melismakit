// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import Foundation

/// Host media samples can arrive at any cadence. Display refresh never integrates media deltas.
public struct LyricsClock: Sendable {
    /// Host playback updates may arrive sparsely (for example 4–10 Hz), while
    /// the lyric surface renders on the display clock. Ignoring small backwards
    /// jitter keeps the highlight smooth while staying below the discontinuity
    /// threshold so user seeks still apply immediately.
    public static let backwardsJitterTolerance = 0.35

    private var anchorMedia = 0.0
    private var anchorHost = 0.0
    private var hasAnchor = false
    public private(set) var isPlaying = false
    public var rate: Double = 1 {
        didSet { if !rate.isFinite || rate <= 0 { rate = 1 } }
    }

    public init() {}

    /// Even an invalid first sample must not carry the previous song's
    /// running clock into a newly installed (or cleared) document.
    static func initialSample(time: Double, playing: Bool, host: Double) -> (time: Double, playing: Bool, host: Double) {
        guard time.isFinite, host.isFinite else { return (0, false, host.isFinite ? host : 0) }
        return (max(0, time), playing, host)
    }

    public func time(at host: Double) -> Double {
        guard host.isFinite, isPlaying else { return anchorMedia }
        let media = anchorMedia + max(0, host - anchorHost) * rate
        return media.isFinite ? media : anchorMedia
    }

    public mutating func synchronize(time: Double, playing: Bool, host: Double, force: Bool = false) {
        guard time.isFinite, host.isFinite else { return }
        let requested = max(0, time)
        let predicted = self.time(at: host)
        let playbackTransition = hasAnchor && isPlaying != playing
        let staleBacktrack = !playbackTransition && isPlaying && playing && requested < predicted
            && predicted - requested <= Self.backwardsJitterTolerance
        // Freeze/resume at the predicted time only for nearby, low-cadence
        // samples. A simultaneous pause and scrub must land at the new time.
        let staleTransition = playbackTransition
            && abs(requested - predicted) <= Self.backwardsJitterTolerance

        anchorMedia = force || (!staleBacktrack && !staleTransition)
            ? requested
            : predicted
        anchorHost = host
        isPlaying = playing
        hasAnchor = true
    }
}
