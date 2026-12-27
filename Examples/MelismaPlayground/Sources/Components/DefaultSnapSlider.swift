import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Native macOS / iOS `Slider` enhanced with a default-value marker dot on the track
/// and magnetic snapping (with alignment haptic feedback on macOS) when dragged near `defaultValue`.
struct DefaultSnapSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    var markerColor: Color = .secondary.opacity(0.78)
    var maxSnapDistance: Double = .infinity
    var snapsOnlyWhileEditing = true
    var editingChanged: (Bool) -> Void = { _ in }

    @State private var isEditing = false
    @State private var movedAwayFromDefault = false
    @State private var hasSnappedDuringEditing = false

    private var snapTolerance: Double {
        min((range.upperBound - range.lowerBound) * 0.04, maxSnapDistance)
    }

    private var sliderBinding: Binding<Double> {
        Binding(
            get: { min(max(value, range.lowerBound), range.upperBound) },
            set: { proposedValue in
                let clampedValue = min(max(proposedValue, range.lowerBound), range.upperBound)
                let shouldSnap = (!snapsOnlyWhileEditing || isEditing)
                    && abs(clampedValue - defaultValue) <= snapTolerance

                if shouldSnap {
                    #if os(macOS)
                    if isEditing,
                       movedAwayFromDefault,
                       !hasSnappedDuringEditing {
                        hasSnappedDuringEditing = true
                        NSHapticFeedbackManager.defaultPerformer.perform(
                            .alignment,
                            performanceTime: .drawCompleted
                        )
                    }
                    #endif
                    value = defaultValue
                } else {
                    movedAwayFromDefault = true
                    hasSnappedDuringEditing = false
                    value = clampedValue
                }
            }
        )
    }

    var body: some View {
        Slider(
            value: sliderBinding,
            in: range
        ) { editing in
            isEditing = editing
            if editing {
                movedAwayFromDefault = abs(value - defaultValue) > snapTolerance
                hasSnappedDuringEditing = false
            } else {
                movedAwayFromDefault = false
                hasSnappedDuringEditing = false
            }
            editingChanged(editing)
        }
        .controlSize(.small)
        .overlay {
            if abs(value - defaultValue) > max((range.upperBound - range.lowerBound) * 0.002, 1e-6) {
                GeometryReader { geometry in
                    Circle()
                        .fill(markerColor)
                        .frame(width: 4.5, height: 4.5)
                        .position(
                            x: defaultMarkerX(in: geometry.size),
                            y: geometry.size.height / 2
                        )
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    private func defaultMarkerX(in size: CGSize) -> CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return size.width / 2 }
        let normalizedDefault = min(1, max(0, (defaultValue - range.lowerBound) / span))
        let horizontalInset = min(size.height / 2, size.width / 2)
        return horizontalInset + (size.width - horizontalInset * 2) * CGFloat(normalizedDefault)
    }
}

/// Subtle info icon that presents a concise popover on hover (macOS) or tap.
struct ParameterInfoBadge: View {
    let text: LocalizedStringKey
    @State private var isHovering = false
    @State private var showPopover = false
    @State private var hoverTask: Task<Void, Never>?

    var body: some View {
        Button {
            showPopover.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(isHovering || showPopover ? Color.accentColor : Color.secondary.opacity(0.75))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
            hoverTask?.cancel()
            if hovering {
                hoverTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    if !Task.isCancelled && isHovering {
                        showPopover = true
                    }
                }
            } else {
                hoverTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    if !Task.isCancelled && !isHovering {
                        showPopover = false
                    }
                }
            }
        }
        .popover(isPresented: $showPopover, arrowEdge: .leading) {
            Text(text)
                .font(.caption)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 230, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
        }
        .accessibilityLabel(text)
    }
}

/// Adobe-style scrubbable & click-to-type numeric parameter badge.
///
/// - Drag horizontally to scrub continuously (hold Shift on macOS for 0.2× fine stepping).
/// - Click once to enter inline numeric editing for precise values; commits on Return,
///   focus loss, or clicking anywhere outside the field.
struct PlaygroundScrubbableNumberField: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var unit: String = ""
    var fractionDigits: Int = 2
    var isModified: Bool = false
    var freeRange: ClosedRange<Double>? = nil
    var pointsPerUnit: Double? = nil
    var onEditingChanged: (Bool) -> Void = { _ in }

    private var inputRange: ClosedRange<Double> { freeRange ?? range }

    @State private var isHovering = false
    @State private var isEditingText = false
    @State private var textInput = ""
    @State private var dragStartValue: Double?
    @FocusState private var isTextFieldFocused: Bool

    private let clickTolerance: CGFloat = 3

    var body: some View {
        Group {
            if isEditingText {
                textEditor
            } else {
                displayBadge
                    .contentShape(Rectangle())
                    .highPriorityGesture(dragGesture)
                    #if os(macOS)
                    .onHover(perform: setHovering)
                    #endif
                    .accessibilityElement(children: .ignore)
                    .accessibilityValue(Text(accessibilityValueText))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { beginTextEditing() }
            }
        }
        .onDisappear {
            #if os(macOS)
            setHovering(false)
            #endif
        }
    }

    private var textEditor: some View {
        TextField("", text: $textInput)
            .font(.caption.monospacedDigit())
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.plain)
            .focused($isTextFieldFocused)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.10))
            )
            #if os(macOS)
            .background(PlaygroundOutsideClickProbe(onOutsideClick: commitText))
            .onExitCommand(perform: cancelText)
            #endif
            .onSubmit(commitText)
            .onChange(of: isTextFieldFocused) { _, focused in
                if !focused, isEditingText { commitText() }
            }
            .onAppear {
                Task { @MainActor in isTextFieldFocused = true }
            }
    }

    private var displayBadge: some View {
        HStack(spacing: 2) {
            Text(formattedNumber(value))
                .font(.caption.monospacedDigit())
                .foregroundStyle(isModified ? Color.accentColor : .primary)

            if !unit.isEmpty {
                Text(unit)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(isHovering || dragStartValue != nil ? 0.10 : 0.05))
        )
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                let deltaX = gesture.translation.width
                if dragStartValue == nil {
                    guard abs(deltaX) >= clickTolerance else { return }
                    dragStartValue = value
                    onEditingChanged(true)
                }
                guard let start = dragStartValue else { return }
                #if os(macOS)
                let fineFactor = NSEvent.modifierFlags.contains(.shift) ? 0.2 : 1.0
                #else
                let fineFactor = 1.0
                #endif
                let travel = Double(deltaX - (deltaX > 0 ? clickTolerance : -clickTolerance)) * fineFactor
                let perPoint = pointsPerUnit.map { 1 / $0 } ?? max(step / 3.0, (range.upperBound - range.lowerBound) / 260.0)
                let raw = start + travel * perPoint
                let next = Self.quantize(raw, range: inputRange, step: step, fractionDigits: fractionDigits)
                if next != value { value = next }
            }
            .onEnded { gesture in
                if dragStartValue != nil {
                    dragStartValue = nil
                    onEditingChanged(false)
                } else if abs(gesture.translation.width) < clickTolerance,
                          abs(gesture.translation.height) < clickTolerance {
                    beginTextEditing()
                }
            }
    }

    private func beginTextEditing() {
        #if os(macOS)
        setHovering(false)
        #endif
        textInput = formattedNumber(value)
        isEditingText = true
    }

    private func commitText() {
        guard isEditingText else { return }
        isEditingText = false
        guard let parsed = Self.parse(textInput, unit: unit) else { return }
        // Preserve fine user-typed precision (up to 4 decimals), clamped to allowed input range.
        let fineDigits = max(fractionDigits, 4)
        let next = Self.quantize(parsed, range: inputRange, step: 0, fractionDigits: fineDigits)
        if next != value { value = next }
    }

    private func cancelText() {
        isEditingText = false
    }

    static func quantize(
        _ raw: Double,
        range: ClosedRange<Double>,
        step: Double,
        fractionDigits: Int
    ) -> Double {
        guard raw.isFinite else { return range.lowerBound }
        var result = min(max(raw, range.lowerBound), range.upperBound)
        if step > 0 {
            result = range.lowerBound + ((result - range.lowerBound) / step).rounded() * step
        }
        let factor = pow(10, Double(max(0, fractionDigits)))
        result = (result * factor).rounded() / factor
        return min(max(result, range.lowerBound), range.upperBound)
    }

    static func parse(_ input: String, unit: String) -> Double? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUnit = unit.trimmingCharacters(in: .whitespaces)
        if !trimmedUnit.isEmpty, text.hasSuffix(trimmedUnit) {
            text = String(text.dropLast(trimmedUnit.count)).trimmingCharacters(in: .whitespaces)
        }
        text = text
            .replacingOccurrences(of: "\u{2212}", with: "-")
            .replacingOccurrences(of: "+", with: "")
        if !text.contains("."), text.filter({ $0 == "," }).count == 1 {
            text = text.replacingOccurrences(of: ",", with: ".")
        }
        guard let parsed = Double(text), parsed.isFinite else { return nil }
        return parsed
    }

    #if os(macOS)
    private func setHovering(_ hovering: Bool) {
        guard hovering != isHovering else { return }
        isHovering = hovering
        if hovering {
            NSCursor.resizeLeftRight.push()
        } else {
            NSCursor.pop()
        }
    }
    #endif

    private var accessibilityValueText: String {
        unit.isEmpty ? formattedNumber(value) : "\(formattedNumber(value)) \(unit)"
    }

    private func formattedNumber(_ number: Double) -> String {
        // Show extra precision if user explicitly typed a finer value than `fractionDigits`.
        let scale = pow(10.0, Double(max(0, fractionDigits)))
        let rounded = (number * scale).rounded() / scale
        let digits = abs(number - rounded) > 1e-4 ? min(4, fractionDigits + 1) : fractionDigits
        return number.formatted(.number.grouping(.never).precision(.fractionLength(digits)))
    }
}

/// Unified 3-column parameter row:
/// `[Title (left)]   [Native macOS/iOS DefaultSnapSlider (middle)]   [Scrubbable & Editable Number (right)]`
struct SnapSliderRow: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    var step: Double? = nil
    var fractionDigits: Int = 2
    var unit: String = ""
    var freeRange: ClosedRange<Double>? = nil
    var info: LocalizedStringKey? = nil
    var onEditingChanged: (Bool) -> Void = { _ in }

    static let minimumSliderWidth: CGFloat = 114
    static let labelWidth: CGFloat = 145
    static let valueWidth: CGFloat = 62

    private var effectiveStep: Double {
        if let step, step > 0 { return step }
        return pow(10, -Double(max(0, fractionDigits)))
    }

    private var isModified: Bool {
        let tolerance = max((range.upperBound - range.lowerBound) * 0.002, 1e-5)
        return abs(value - defaultValue) > tolerance
    }

    private var quantizedSliderBinding: Binding<Double> {
        Binding(
            get: { min(max(value, range.lowerBound), range.upperBound) },
            set: { raw in
                let next = raw == defaultValue
                    ? defaultValue
                    : PlaygroundScrubbableNumberField.quantize(
                        raw,
                        range: range,
                        step: effectiveStep,
                        fractionDigits: fractionDigits
                    )
                if next != value { value = next }
            }
        )
    }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(title)
                if let info {
                    ParameterInfoBadge(text: info)
                }
            }
            .frame(maxWidth: Self.labelWidth, alignment: .leading)

            DefaultSnapSlider(
                value: quantizedSliderBinding,
                range: range,
                defaultValue: defaultValue,
                markerColor: Color.accentColor.opacity(0.82),
                maxSnapDistance: max(effectiveStep * 1.5, (range.upperBound - range.lowerBound) * 0.035),
                snapsOnlyWhileEditing: true,
                editingChanged: onEditingChanged
            )
            .frame(minWidth: Self.minimumSliderWidth, maxWidth: .infinity)
            .accessibilityLabel(title)

            PlaygroundScrubbableNumberField(
                value: $value,
                range: range,
                step: effectiveStep,
                unit: unit,
                fractionDigits: fractionDigits,
                isModified: isModified,
                freeRange: freeRange,
                onEditingChanged: onEditingChanged
            )
            .frame(width: Self.valueWidth, alignment: .trailing)
            .accessibilityLabel(title)
        }
        .frame(minHeight: 24)
    }
}

#if os(macOS)
private struct PlaygroundOutsideClickProbe: NSViewRepresentable {
    let onOutsideClick: () -> Void

    func makeNSView(context: Context) -> PlaygroundOutsideClickProbeView {
        PlaygroundOutsideClickProbeView()
    }

    func updateNSView(_ view: PlaygroundOutsideClickProbeView, context: Context) {
        view.onOutsideClick = onOutsideClick
    }

    static func dismantleNSView(_ view: PlaygroundOutsideClickProbeView, coordinator: ()) {
        view.stopMonitoring()
    }
}

private final class PlaygroundOutsideClickProbeView: NSView {
    var onOutsideClick: (() -> Void)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopMonitoring()
        } else {
            startMonitoring()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func startMonitoring() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, let window, event.window === window else { return event }
            let point = convert(event.locationInWindow, from: nil)
            if !bounds.contains(point) { onOutsideClick?() }
            return event
        }
    }

    func stopMonitoring() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
#endif
