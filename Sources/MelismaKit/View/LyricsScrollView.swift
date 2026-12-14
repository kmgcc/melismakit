#if os(iOS)
import UIKit

/// A transparent interaction surface. UIKit owns drag resistance, deceleration,
/// bounce and interruption. The Metal layer stays fixed in the parent.
@MainActor
final class LyricsScrollView: UIScrollView, UIScrollViewDelegate {
    var onBegin: (() -> Void)?
    var onOffset: ((Double, Bool) -> Void)?
    var onRelease: (() -> Void)?
    var onRest: (() -> Void)?

    private(set) var ownsOffset = false
    private var draggingLyrics = false
    private var lowerBound = 0.0

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        scrollsToTop = false
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        bounces = true
        decelerationRate = .normal
        delegate = self
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    /// The playback focus moves even when the user isn't browsing. Map the
    /// signed offset around it to UIKit's zero-based range. During a gesture
    /// never write back an offset or content size over UIKit's spring.
    func synchronize(viewport: CGRect, range: ClosedRange<Double>, offset: Double) {
        guard !ownsOffset else { return }
        lowerBound = range.lowerBound
        if frame != viewport { frame = viewport }
        let size = CGSize(width: viewport.width, height: viewport.height + range.upperBound - lowerBound)
        if contentSize != size { contentSize = size }
        let position = CGPoint(x: 0, y: offset - lowerBound)
        if contentOffset != position { contentOffset = position }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        ownsOffset = true
        draggingLyrics = true
        onBegin?()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard ownsOffset else { return }
        onOffset?(contentOffset.y + lowerBound, draggingLyrics)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard draggingLyrics else { return }
        draggingLyrics = false
        // A host can synchronously seek in its ended callback.
        onRelease?()
        if !decelerate { finish() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard !draggingLyrics else { return }
        finish()
    }

    private func finish() {
        guard ownsOffset else { return }
        ownsOffset = false
        onRest?()
    }

    func cancelMotion() {
        guard ownsOffset || isDecelerating || isDragging else { return }
        let needsEnd = draggingLyrics
        draggingLyrics = false
        ownsOffset = false
        if isDragging {
            panGestureRecognizer.isEnabled = false
            panGestureRecognizer.isEnabled = true
        }
        stopScrollingAndZooming()
        onRest?()
        if needsEnd { onRelease?() }
    }
}
#endif
