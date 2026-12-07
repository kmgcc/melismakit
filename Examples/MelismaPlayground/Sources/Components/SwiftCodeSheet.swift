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

    private var swiftCode: String {
        LyricsConfigurationCodeGenerator.generateSwift(for: configuration)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Swift 配置代码")
                        .font(.headline)
                    Text("仅输出与 LyricsConfiguration() 默认值有差异的属性")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(copied ? "已复制" : "复制代码") {
                    copyToClipboard(swiftCode)
                    copied = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("关闭") { dismiss() }
                    .controlSize(.small)
            }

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
