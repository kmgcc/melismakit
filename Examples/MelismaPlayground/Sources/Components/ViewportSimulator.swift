import SwiftUI

/// Device & viewport size simulator for evaluating responsive typography, padding, and wrapping.
enum PlaygroundViewportPreset: String, CaseIterable, Identifiable {
    case actual = "实际窗口"
    case iPhoneCompact = "iPhone 紧凑 (390×844)"
    case iPhoneLarge = "iPhone 大屏 (430×932)"
    case iPadSplit = "iPad 分屏 (500×900)"
    case desktopWide = "桌面宽屏 (1200×760)"

    var id: String { rawValue }

    var fixedSize: CGSize? {
        switch self {
        case .actual: return nil
        case .iPhoneCompact: return CGSize(width: 390, height: 844)
        case .iPhoneLarge: return CGSize(width: 430, height: 932)
        case .iPadSplit: return CGSize(width: 500, height: 900)
        case .desktopWide: return CGSize(width: 1200, height: 760)
        }
    }
}

struct ViewportSimulatorContainer<Content: View>: View {
    let preset: PlaygroundViewportPreset
    @ViewBuilder let content: () -> Content

    var body: some View {
        if let target = preset.fixedSize {
            GeometryReader { proxy in
                let scale = min(
                    1.0,
                    min(
                        max(0.25, (proxy.size.width - 32) / target.width),
                        max(0.25, (proxy.size.height - 32) / target.height)
                    )
                )
                ZStack {
                    Color.black.opacity(0.18)
                    content()
                        .frame(width: target.width, height: target.height)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                        )
                        .scaleEffect(scale)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            content()
        }
    }
}
