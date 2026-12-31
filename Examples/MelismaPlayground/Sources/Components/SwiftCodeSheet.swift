import MelismaKit
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct SwiftCodeExportSheet: View {
    let configuration: LyricsConfiguration
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var includesDefaults = true

    private var swiftCode: String {
        LyricsConfigurationCodeGenerator.generateSwift(for: configuration, includeDefaults: includesDefaults)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Swift 配置代码")
                    .font(.headline)
                Spacer()
                Button(copied ? LocalizedStringKey("已复制") : LocalizedStringKey("复制代码")) {
                    copyToClipboard(swiftCode)
                    copied = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("关闭") { dismiss() }
                    .controlSize(.small)
            }

            Toggle("包含默认值", isOn: $includesDefaults)
                .onChange(of: includesDefaults) { copied = false }

            ScrollView {
                Text(swiftCode)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(18)
        .frame(minWidth: 520, minHeight: 360)
    }

    private func copyToClipboard(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = text
        #endif
    }
}
