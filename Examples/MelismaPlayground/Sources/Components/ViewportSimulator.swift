import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Device & viewport size simulator for evaluating responsive typography, padding, and wrapping.
enum PlaygroundViewportPreset: String, CaseIterable, Identifiable {
    case actual = "实际窗口"
    case iPhoneCompact = "iPhone 紧凑 (390×844)"
    case iPhoneLarge = "iPhone 大屏 (430×932)"
    case iPadLandscape = "iPad 横屏 (1194×834)"
    case desktopWide = "桌面宽屏 (1200×760)"
    case custom = "自定义"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .actual: return String(localized: "实际窗口")
        case .iPhoneCompact: return String(localized: "iPhone 紧凑 (390×844)")
        case .iPhoneLarge: return String(localized: "iPhone 大屏 (430×932)")
        case .iPadLandscape: return String(localized: "iPad 横屏 (1194×834)")
        case .desktopWide: return String(localized: "桌面宽屏 (1200×760)")
        case .custom: return String(localized: "自定义")
        }
    }

    var fixedSize: CGSize? {
        switch self {
        case .actual, .custom: return nil
        case .iPhoneCompact: return CGSize(width: 390, height: 844)
        case .iPhoneLarge: return CGSize(width: 430, height: 932)
        case .iPadLandscape: return CGSize(width: 1194, height: 834)
        case .desktopWide: return CGSize(width: 1200, height: 760)
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .actual: return 0
        case .iPhoneCompact, .iPhoneLarge: return 52
        case .iPadLandscape: return 36
        case .desktopWide: return 20
        case .custom: return 30
        }
    }
}

struct ViewportSimulatorContainer<Content: View>: View {
    let preset: PlaygroundViewportPreset
    @Binding var customSize: CGSize
    @ViewBuilder let content: () -> Content

    @State private var dragStartSize: CGSize?
    @State private var activeHandle: ResizeHandle?

    private var minWidth: CGFloat { 280 }
    private var maxWidth: CGFloat { 1600 }
    private var minHeight: CGFloat { 260 }
    private var maxHeight: CGFloat { 1200 }

    private enum ResizeHandle: Equatable {
        case left, right, top, bottom
        case topLeft, topRight, bottomLeft, bottomRight

        var horizontalSign: CGFloat {
            switch self {
            case .left, .topLeft, .bottomLeft: return -1
            case .right, .topRight, .bottomRight: return 1
            case .top, .bottom: return 0
            }
        }

        var verticalSign: CGFloat {
            switch self {
            case .top, .topLeft, .topRight: return -1
            case .bottom, .bottomLeft, .bottomRight: return 1
            case .left, .right: return 0
            }
        }
    }

    var body: some View {
        if preset == .actual {
            content()
        } else {
            let target = preset == .custom ? customSize : (preset.fixedSize ?? customSize)
            GeometryReader { proxy in
                let inset: CGFloat = preset == .custom ? 28 : 20
                let availableW = max(120, proxy.size.width - inset * 2)
                let availableH = max(120, proxy.size.height - inset * 2)
                let scale = min(
                    1,
                    max(
                        0.1,
                        min(availableW / target.width, availableH / target.height)
                    )
                )
                let scaledW = target.width * scale
                let scaledH = target.height * scale
                let visualCornerRadius = preset.cornerRadius * scale

                ZStack {
                    Color.black.opacity(0.22)

                    ZStack {
                        content()
                            .frame(width: target.width, height: target.height)
                            .clipShape(RoundedRectangle(cornerRadius: preset.cornerRadius, style: .continuous))
                            .scaleEffect(scale)
                            // `scaleEffect` only transforms drawing. Explicit footprint keeps layout centered.
                            .frame(width: scaledW, height: scaledH)

                        RoundedRectangle(cornerRadius: visualCornerRadius, style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(preset == .custom && activeHandle != nil ? 0.52 : 0.24),
                                lineWidth: preset == .custom && activeHandle != nil ? 1.5 : 1
                            )
                            .frame(width: scaledW, height: scaledH)
                            .allowsHitTesting(false)

                        if preset == .custom {
                            customResizeHandles(width: scaledW, height: scaledH, scale: scale)
                        }
                    }
                    .frame(width: scaledW, height: scaledH)
                    .overlay(alignment: .bottom) {
                        if preset == .custom {
                            customSizeBadge(target: target, scale: scale)
                                .offset(y: 26)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func customResizeHandles(width: CGFloat, height: CGFloat, scale: CGFloat) -> some View {
        let edgeThickness: CGFloat = 14
        let cornerSize: CGFloat = 24

        ZStack {
            // Left & Right edges
            resizeEdge(.left, scale: scale)
                .frame(width: edgeThickness, height: max(20, height - cornerSize * 2))
                .position(x: 0, y: height / 2)
            resizeEdge(.right, scale: scale)
                .frame(width: edgeThickness, height: max(20, height - cornerSize * 2))
                .position(x: width, y: height / 2)

            // Top & Bottom edges
            resizeEdge(.top, scale: scale)
                .frame(width: max(20, width - cornerSize * 2), height: edgeThickness)
                .position(x: width / 2, y: 0)
            resizeEdge(.bottom, scale: scale)
                .frame(width: max(20, width - cornerSize * 2), height: edgeThickness)
                .position(x: width / 2, y: height)

            // Four corners with subtle visual grip indicator
            cornerGrip(.topLeft, scale: scale)
                .frame(width: cornerSize, height: cornerSize)
                .position(x: 2, y: 2)
            cornerGrip(.topRight, scale: scale)
                .frame(width: cornerSize, height: cornerSize)
                .position(x: width - 2, y: 2)
            cornerGrip(.bottomLeft, scale: scale)
                .frame(width: cornerSize, height: cornerSize)
                .position(x: 2, y: height - 2)
            cornerGrip(.bottomRight, scale: scale)
                .frame(width: cornerSize, height: cornerSize)
                .position(x: width - 2, y: height - 2)
        }
        .frame(width: width, height: height)
    }

    private func resizeEdge(_ handle: ResizeHandle, scale: CGFloat) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(resizeGesture(for: handle, scale: scale))
            #if os(macOS)
            .onHover { hovering in
                updateCursor(for: handle, hovering: hovering)
            }
            #endif
    }

    private func cornerGrip(_ handle: ResizeHandle, scale: CGFloat) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(resizeGesture(for: handle, scale: scale))
            #if os(macOS)
            .onHover { hovering in
                updateCursor(for: handle, hovering: hovering)
            }
            #endif
    }

    private func resizeGesture(for handle: ResizeHandle, scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { gesture in
                if dragStartSize == nil {
                    dragStartSize = customSize
                    activeHandle = handle
                }
                guard let start = dragStartSize else { return }
                let safeScale = max(0.1, scale)
                // Symmetric scaling: frame stays strictly centered while the dragged edge tracks the pointer 1:1.
                let deltaW = handle.horizontalSign * gesture.translation.width * 2 / safeScale
                let deltaH = handle.verticalSign * gesture.translation.height * 2 / safeScale

                let nextW = min(maxWidth, max(minWidth, (start.width + deltaW).rounded()))
                let nextH = min(maxHeight, max(minHeight, (start.height + deltaH).rounded()))
                if nextW != customSize.width || nextH != customSize.height {
                    customSize = CGSize(width: nextW, height: nextH)
                }
            }
            .onEnded { _ in
                dragStartSize = nil
                activeHandle = nil
            }
    }

    private func customSizeBadge(target: CGSize, scale: CGFloat) -> some View {
        let w = Int(target.width.rounded())
        let h = Int(target.height.rounded())
        let ratio = aspectLabel(width: w, height: h)
        let scalePct = Int((scale * 100).rounded())
        let text = scale < 0.995
            ? "\(w) × \(h)  \(ratio)  (\(scalePct)%)"
            : "\(w) × \(h)  \(ratio)"

        return Text(text)
            .font(.caption2.monospacedDigit().weight(.medium))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.52), in: Capsule())
            .allowsHitTesting(false)
    }

    private func aspectLabel(width: Int, height: Int) -> String {
        guard width > 0, height > 0 else { return "" }
        let ratio = Double(width) / Double(height)
        let known: [(String, Double)] = [
            ("16:9", 16.0 / 9.0), ("16:10", 16.0 / 10.0), ("4:3", 4.0 / 3.0),
            ("3:2", 3.0 / 2.0), ("1:1", 1.0), ("3:4", 3.0 / 4.0),
            ("9:16", 9.0 / 16.0), ("9:19.5", 9.0 / 19.5)
        ]
        for (label, value) in known where abs(ratio - value) < 0.03 {
            return label
        }
        return String(format: "%.2f:1", ratio)
    }

    #if os(macOS)
    private func updateCursor(for handle: ResizeHandle, hovering: Bool) {
        guard hovering else {
            NSCursor.arrow.set()
            return
        }
        switch handle {
        case .left, .right:
            NSCursor.resizeLeftRight.set()
        case .top, .bottom:
            NSCursor.resizeUpDown.set()
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            NSCursor.crosshair.set()
        }
    }
    #endif
}
