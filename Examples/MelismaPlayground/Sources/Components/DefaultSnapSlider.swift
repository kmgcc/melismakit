import SwiftUI

/// Custom slider that visualizes `defaultValue` as a marker dot directly on the track
/// and magnetically snaps back to `defaultValue` when dragged nearby.
///
/// - Drag within ~3.5% of the track width of `defaultValue` to snap cleanly onto default.
/// - Click the default dot or double-click the slider to reset the parameter immediately.
struct DefaultSnapSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    var step: Double? = nil

    @State private var isDragging = false

    private var span: Double {
        max(1e-9, range.upperBound - range.lowerBound)
    }

    private var normalizedValue: Double {
        min(1, max(0, (value - range.lowerBound) / span))
    }

    private var normalizedDefault: Double {
        min(1, max(0, (defaultValue - range.lowerBound) / span))
    }

    private var isAtDefault: Bool {
        let tolerance = max(span * 0.004, (step ?? 0) * 0.25)
        return abs(value - defaultValue) <= tolerance
    }

    var body: some View {
        GeometryReader { proxy in
            let thumbSize: CGFloat = 14
            let trackHeight: CGFloat = 4
            let width = max(1, proxy.size.width)
            let usableWidth = max(1, width - thumbSize)
            let thumbX = thumbSize * 0.5 + CGFloat(normalizedValue) * usableWidth
            let defaultX = thumbSize * 0.5 + CGFloat(normalizedDefault) * usableWidth
            let midY = proxy.size.height * 0.5

            ZStack(alignment: .leading) {
                // Base track
                Capsule()
                    .fill(Color.primary.opacity(0.16))
                    .frame(height: trackHeight)
                    .padding(.horizontal, thumbSize * 0.5)

                // Active fill
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(0, thumbX - thumbSize * 0.5), height: trackHeight)
                    .padding(.leading, thumbSize * 0.5)

                // Default value marker dot on the track
                Circle()
                    .fill(isAtDefault ? Color.accentColor : Color.primary.opacity(0.55))
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.85), lineWidth: 1)
                    )
                    .frame(width: 7, height: 7)
                    .position(x: defaultX, y: midY)
                    .allowsHitTesting(false)

                // Thumb
                Circle()
                    .fill(Color.white)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                isAtDefault ? Color.accentColor : Color.black.opacity(0.18),
                                lineWidth: isAtDefault ? 1.5 : 0.75
                            )
                    )
                    .shadow(color: .black.opacity(0.22), radius: isDragging ? 3 : 1.5, y: 1)
                    .frame(width: thumbSize, height: thumbSize)
                    .scaleEffect(isDragging ? 1.08 : 1.0)
                    .position(x: thumbX, y: midY)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        let fraction = min(1, max(0, Double((drag.location.x - thumbSize * 0.5) / usableWidth)))
                        let raw = range.lowerBound + fraction * span
                        let snapThreshold = span * 0.035
                        if abs(raw - defaultValue) <= snapThreshold {
                            value = defaultValue
                        } else if let step, step > 0 {
                            let stepped = (raw / step).rounded() * step
                            value = min(range.upperBound, max(range.lowerBound, stepped))
                        } else {
                            value = min(range.upperBound, max(range.lowerBound, raw))
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
            .onTapGesture(count: 2) {
                value = defaultValue
            }
        }
        .frame(height: 20)
        .accessibilityValue(String(format: "%.3g", value))
    }
}

/// Labeled slider row with default marker, magnetic snap, modified highlight, and double-click-to-reset.
struct SnapSliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    var step: Double? = nil
    var format: String = "%.2f"
    var suffix: String = ""

    private var isModified: Bool {
        let span = max(1e-9, range.upperBound - range.lowerBound)
        let tolerance = max(span * 0.004, (step ?? 0) * 0.25)
        return abs(value - defaultValue) > tolerance
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.caption)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if isModified {
                    Button {
                        value = defaultValue
                    } label: {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 6, height: 6)
                    }
                    .buttonStyle(.plain)
                    .help("点击恢复默认值（\(String(format: format, defaultValue))\(suffix)）")
                }
                Text(String(format: format, value) + suffix)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isModified ? Color.accentColor : .secondary)
                    .onTapGesture(count: 2) {
                        value = defaultValue
                    }
            }
            DefaultSnapSlider(
                value: $value,
                range: range,
                defaultValue: defaultValue,
                step: step
            )
        }
    }
}
