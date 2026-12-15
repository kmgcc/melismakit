import MelismaKit
import SwiftUI

/// A generic custom lyrics renderer driven by a prebuilt cue sheet.
/// `time` is the host's media time in seconds; this view owns no playback clock.
struct CueSheetLyricsPanel: View {
    let sheet: LyricsCueSheet
    let time: Double
    let onSeek: (Double) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(sheet.groups.indices, id: \.self) { index in
                    let group = sheet.groups[index]
                    Button {
                        if let target = sheet.seekTime(forGroup: index) {
                            onSeek(target)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.main.text)
                                .foregroundStyle(isActive(index) ? Color.primary : Color.secondary)
                            if let background = group.background, !background.text.isEmpty {
                                Text(background.text)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
    }

    private func isActive(_ index: Int) -> Bool {
        sheet.groups[index].main.range.contains(time)
    }
}
