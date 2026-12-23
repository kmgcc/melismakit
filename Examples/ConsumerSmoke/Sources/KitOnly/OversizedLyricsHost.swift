import CoreGraphics
import MelismaKit

/// Keeps the lyrics taller than the visible area, so that showing or hiding a
/// control bar never reflows them, without paying for the hidden drawable.
@MainActor
public final class OversizedLyricsHost {
    public let lyricsView = LyricsView(frame: .zero)
    private let hiddenHeight: CGFloat

    public init(hiddenHeight: CGFloat) {
        self.hiddenHeight = hiddenHeight
        // Half the drawable memory for a dithered 8-bit result.
        lyricsView.prefersCompactDrawable = true
    }

    /// Before revealing the area behind the control bar.
    public func willRevealFullHeight() {
        lyricsView.visibleCanvasRect = nil
    }

    /// After the control bar has finished covering it again.
    public func didCoverBottom() {
        var visible = lyricsView.bounds
        visible.size.height = max(0, visible.height - hiddenHeight)
        lyricsView.visibleCanvasRect = visible
    }
}
