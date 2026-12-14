import Foundation
import MelismaModel

/// State transitions are independent of text geometry, display refresh, and audio playback.
struct LyricsTimeline {
    var snapshot = LyricsTimelineSnapshot()
    let bounds: [LyricRange]
    let advanceStrategy: LyricsAdvanceStrategy
    let interludes: [LyricInterlude]
    /// Rows whose space the instrumental break inherits. The marker fades
    /// before the next cue, but the layout lasts right up to that cue.
    private let interludeSlots: [(start: Double, end: Double, rows: ClosedRange<Int>)]
    let preserveParallelHighlight: Bool
    let maxBoundEnd: Double
    let firstBoundStart: Double?

    init(prepared: [PreparedGroup], configuration: LyricsConfiguration) {
        self.init(
            bounds: prepared.map(\.range),
            advanceStrategy: configuration.behavior.timing.advanceStrategy,
            preserveParallelHighlight: configuration.behavior.timing.preservesCompletedParallelHighlight
        )
    }

    init(
        bounds: [LyricRange],
        advanceStrategy: LyricsAdvanceStrategy = .adaptive,
        preserveParallelHighlight: Bool = true
    ) {
        self.bounds = bounds
        self.advanceStrategy = advanceStrategy
        self.preserveParallelHighlight = preserveParallelHighlight
        self.maxBoundEnd = bounds.map(\.resolvedEnd).max() ?? 0
        self.firstBoundStart = bounds.first?.start

        var end = 0.0
        var gaps: [LyricInterlude] = []
        var slots: [(start: Double, end: Double, rows: ClosedRange<Int>)] = []
        var sectionStart = 0
        let leadMargin = advanceStrategy == .adaptive ? 0.25 : 0.0
        for i in bounds.indices {
            let gapEnd = max(end, bounds[i].start - leadMargin)
            if gapEnd - end >= 4 {
                gaps.append(LyricInterlude(range: LyricRange(end, gapEnd), anchor: i - 1))
                if i > 0 {
                    // Recover the outgoing focus even on a seek into the gap.
                    // Only voices in this section can overlap the final line.
                    let last = i - 1
                    let first = bounds[sectionStart..<last].firstIndex {
                        preserveParallelHighlight ? $0.resolvedEnd > bounds[last].start : $0.resolvedEnd >= end
                    } ?? last
                    slots.append((end, bounds[i].start, first...last))
                }
                sectionStart = i
            }
            // A union avoids phantom interludes inside a long overlapping voice.
            end = max(end, bounds[i].resolvedEnd)
        }
        self.interludes = gaps
        self.interludeSlots = slots
    }

    var interludeLayoutRows: ClosedRange<Int>? {
        guard snapshot.playing.isEmpty else { return nil }
        return interludeSlots.first { $0.start <= snapshot.time && snapshot.time < $0.end }?.rows
    }

    mutating func update(
        _ time: Double,
        seek: Bool = false,
        hasBottom: Bool = false,
        mediaDuration: Double? = nil,
        outroRange: LyricRange? = nil
    ) -> LyricsTimelineSnapshot {
        let previous = snapshot.playing
        let hot = Set(bounds.indices.filter { bounds[$0].contains(time) })
        let new = hot.subtracting(previous)
        let expired = snapshot.highlighted.subtracting(hot)
        let isSeek = seek || time < snapshot.time

        snapshot.time = time
        snapshot.playing = hot
        let probeAdvance = advanceStrategy == .adaptive ? 0.02 : 0.0
        snapshot.interlude = interludes.first { $0.range.contains(time + probeAdvance) }

        let endOfLyrics = !bounds.isEmpty && time >= maxBoundEnd

        if isSeek {
            snapshot.highlighted = preserveParallelHighlight ? foregroundSpan(for: hot) : hot
            if advanceStrategy == .conservative {
                if let anchor = bounds.indices.last(where: { bounds[$0].start <= time && bounds[$0].resolvedDuration > 0 }) {
                    if preserveParallelHighlight {
                        snapshot.highlighted = Set((0...anchor).filter {
                            bounds[$0].resolvedDuration > 0 && bounds[$0].resolvedEnd > bounds[anchor].start
                        })
                    }
                    snapshot.focus = snapshot.highlighted.min() ?? anchor
                } else {
                    snapshot.focus = 0
                }
            } else {
                snapshot.focus = hot.min() ?? bounds.firstIndex(where: { $0.start >= time }) ?? bounds.count
            }
        } else if !preserveParallelHighlight {
            snapshot.highlighted = hot
            snapshot.focus = hot.min() ?? snapshot.focus
        } else if !new.isEmpty {
            snapshot.highlighted = foregroundSpan(for: hot)
            snapshot.focus = snapshot.highlighted.min() ?? snapshot.focus
        } else if advanceStrategy == .adaptive && !expired.isEmpty && expired == snapshot.highlighted {
            snapshot.highlighted.removeAll()
        }

        if advanceStrategy == .conservative && ((snapshot.interlude != nil && hot.isEmpty) || endOfLyrics) {
            snapshot.highlighted.removeAll()
        }
        if endOfLyrics && snapshot.highlighted.isEmpty {
            snapshot.focus = hasBottom ? bounds.count : max(0, bounds.count - 1)
        }

        snapshot.phase = resolvePhase(
            time: time,
            hot: hot,
            endOfLyrics: endOfLyrics,
            mediaDuration: mediaDuration,
            outroRange: outroRange
        )
        return snapshot
    }

    private func resolvePhase(
        time: Double,
        hot: Set<Int>,
        endOfLyrics: Bool,
        mediaDuration: Double?,
        outroRange: LyricRange?
    ) -> LyricsPlaybackPhase {
        guard !bounds.isEmpty else { return .empty }
        if let mediaDuration, mediaDuration.isFinite, mediaDuration > 0, time >= mediaDuration {
            return .mediaEnded
        }
        if let outroRange, time >= outroRange.start {
            return .outro
        }
        if endOfLyrics {
            return .lyricsEnded
        }
        if let firstStart = firstBoundStart, time < firstStart, hot.isEmpty {
            return .intro
        }
        if snapshot.interlude != nil, hot.isEmpty {
            return .interlude
        }
        return .active
    }

    private func foregroundSpan(for hot: Set<Int>) -> Set<Int> {
        guard let first = hot.min(), let last = hot.max() else { return [] }
        return Set(first...last)
    }
}

struct LyricsInteraction {
    var offset = 0.0
    var suspended = false
    var lastWheel = -Double.infinity
    private var resumeArmedAt = -Double.infinity
    var frozenFocus = 0
    var frozenInterlude: LyricInterlude?

    mutating func scroll(_ delta: Double, now: Double, timeline: LyricsTimelineSnapshot) {
        if !suspended {
            frozenFocus = timeline.focus
            frozenInterlude = timeline.interlude
        }
        suspended = true
        offset += delta
        lastWheel = now
        resumeArmedAt = now
    }

    mutating func resume() {
        offset = 0
        suspended = false
        frozenInterlude = nil
        resumeArmedAt = -Double.infinity
    }

    mutating func pointerExited(now: Double) {
        guard suspended, now.isFinite else { return }
        resumeArmedAt = now
    }

    mutating func update(now: Double, allowAutoResume: Bool = true, resumeDelay: Double?) -> Bool {
        guard allowAutoResume, let delay = resumeDelay else { return false }
        if suspended && now - resumeArmedAt >= delay {
            resume()
            return true
        }
        return false
    }

    func dotsHidden(_ time: Double) -> Bool {
        time - lastWheel < 0.22
    }
}
