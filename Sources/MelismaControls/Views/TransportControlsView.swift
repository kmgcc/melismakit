import CoreGraphics
import Foundation

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Native three-button horizontal transport container (`Previous`, `Play/Pause`, `Next`).
///
/// Combines independent skip enablement (`canSkipPrevious`, `canSkipNext`) with a master
/// `isEnabled` flag and exposes the three child buttons individually to VoiceOver.
@MainActor
public final class TransportControlsView: ControlPlatformView {
    internal let previousButton: SkipButtonView
    internal let playPauseButton: PlayPauseButtonView
    internal let nextButton: SkipButtonView

    /// Current playing state forwarded to the center Play/Pause button.
    public var isPlaying: Bool {
        get { playPauseButton.isPlaying }
        set { playPauseButton.isPlaying = newValue }
    }

    /// Synchronizes external playing state on the center Play/Pause button.
    public func setPlaying(_ isPlaying: Bool, animated: Bool) {
        playPauseButton.setPlaying(isPlaying, animated: animated)
    }

    /// Plays one-shot press/relay feedback on the specified button without invoking its action closure.
    ///
    /// Intended for user-initiated external commands (keyboard media keys, Control Center, remotes).
    /// When `includesHighlight` is `nil`, follows `configuration.style.showsExternalPressHighlight` (default `false`).
    public func triggerFeedback(_ action: ControlFeedbackEvent.Action, includesHighlight: Bool? = nil) {
        switch action {
        case .previous:
            previousButton.triggerPressFeedback(includesHighlight: includesHighlight)
        case .playPause:
            playPauseButton.triggerPressFeedback(includesHighlight: includesHighlight)
        case .next:
            nextButton.triggerPressFeedback(includesHighlight: includesHighlight)
        }
    }

    /// Master enable switch affecting all three buttons.
    public var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            syncButtonEnablement()
        }
    }

    /// Independent enable state for the previous-track button (effective: `isEnabled && canSkipPrevious`).
    public var canSkipPrevious: Bool {
        didSet {
            guard canSkipPrevious != oldValue else { return }
            syncButtonEnablement()
        }
    }

    /// Independent enable state for the next-track button (effective: `isEnabled && canSkipNext`).
    public var canSkipNext: Bool {
        didSet {
            guard canSkipNext != oldValue else { return }
            syncButtonEnablement()
        }
    }

    public var configuration: ControlConfiguration {
        didSet {
            guard configuration != oldValue else { return }
            previousButton.configuration = configuration
            playPauseButton.configuration = configuration
            nextButton.configuration = configuration
            if configuration.metrics != oldValue.metrics {
                invalidateIntrinsicContentSize()
                layoutButtons()
            }
        }
    }

    public var onPrevious: (() -> Void)? {
        didSet { previousButton.onTrigger = onPrevious }
    }

    public var onPlayPause: (() -> Void)? {
        didSet { playPauseButton.onToggle = onPlayPause }
    }

    public var onNext: (() -> Void)? {
        didSet { nextButton.onTrigger = onNext }
    }

    public init(
        isPlaying: Bool = false,
        isEnabled: Bool = true,
        canSkipPrevious: Bool = true,
        canSkipNext: Bool = true,
        configuration: ControlConfiguration = .standard,
        onPrevious: (() -> Void)? = nil,
        onPlayPause: (() -> Void)? = nil,
        onNext: (() -> Void)? = nil
    ) {
        self.isEnabled = isEnabled
        self.canSkipPrevious = canSkipPrevious
        self.canSkipNext = canSkipNext
        self.configuration = configuration
        self.onPrevious = onPrevious
        self.onPlayPause = onPlayPause
        self.onNext = onNext

        self.previousButton = SkipButtonView(
            direction: .previous,
            isEnabled: isEnabled && canSkipPrevious,
            configuration: configuration,
            onTrigger: onPrevious
        )
        self.playPauseButton = PlayPauseButtonView(
            isPlaying: isPlaying,
            isEnabled: isEnabled,
            configuration: configuration,
            onToggle: onPlayPause
        )
        self.nextButton = SkipButtonView(
            direction: .next,
            isEnabled: isEnabled && canSkipNext,
            configuration: configuration,
            onTrigger: onNext
        )

        let metrics = configuration.metrics
        let initialWidth = metrics.hitSize * 3 + metrics.spacing * 2
        let initialHeight = metrics.hitSize
        super.init(frame: CGRect(x: 0, y: 0, width: initialWidth, height: initialHeight))

        configureContainer()
        layoutButtons()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var intrinsicContentSize: CGSize {
        let metrics = configuration.metrics
        return CGSize(
            width: metrics.hitSize * 3 + metrics.spacing * 2,
            height: metrics.hitSize
        )
    }

    #if os(macOS)
    public override var isFlipped: Bool { true }
    public override var isOpaque: Bool { false }

    public override func layout() {
        super.layout()
        layoutButtons()
    }
    #elseif os(iOS)
    public override func layoutSubviews() {
        super.layoutSubviews()
        layoutButtons()
    }
    #endif

    // MARK: - Private

    private func configureContainer() {
        #if os(macOS)
        wantsLayer = true
        layer?.backgroundColor = nil
        layer?.masksToBounds = false
        setAccessibilityElement(false)
        #elseif os(iOS)
        isOpaque = false
        backgroundColor = .clear
        layer.masksToBounds = false
        isAccessibilityElement = false
        accessibilityElements = [previousButton, playPauseButton, nextButton]
        #endif

        addSubview(previousButton)
        addSubview(playPauseButton)
        addSubview(nextButton)
    }

    private func syncButtonEnablement() {
        previousButton.isEnabled = isEnabled && canSkipPrevious
        playPauseButton.isEnabled = isEnabled
        nextButton.isEnabled = isEnabled && canSkipNext
    }

    private func layoutButtons() {
        let hit = configuration.metrics.hitSize
        let spacing = configuration.metrics.spacing
        let totalWidth = hit * 3 + spacing * 2

        let originX: CGFloat
        let originY: CGFloat
        if bounds.width > 0 && bounds.height > 0 {
            originX = (bounds.width - totalWidth) / 2
            originY = (bounds.height - hit) / 2
        } else {
            originX = 0
            originY = 0
        }

        previousButton.frame = CGRect(x: originX, y: originY, width: hit, height: hit)
        playPauseButton.frame = CGRect(x: originX + hit + spacing, y: originY, width: hit, height: hit)
        nextButton.frame = CGRect(x: originX + (hit + spacing) * 2, y: originY, width: hit, height: hit)
    }
}
