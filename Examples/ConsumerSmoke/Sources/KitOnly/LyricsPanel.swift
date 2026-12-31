import Foundation
import MelismaKit
import SwiftUI

struct LyricsPanel: View {
    let document: LyricsDocument
    let seconds: Double
    let isPlaying: Bool
    let seek: (Double) -> Void

    var body: some View {
        LyricsPlayer(document: document, time: seconds, isPlaying: isPlaying)
            .onLineTap { seek($0.seekTime) }
    }
}

@MainActor
func mount(_ data: Data, controller: LyricsController) async throws -> LyricsView {
    let document = try await TTMLDecoder().decodeAsync(data)
    try Task.checkCancellation()
    let view = LyricsView(frame: .zero)
    view.configuration.layout.horizontalAlignment = .center
    view.configuration.motion.compactsInterludeSlot = true
    view.attach(controller: controller)
    controller.install(document: document, mediaDuration: 180)
    controller.synchronize(time: 12, playing: true, rate: 1.25)
    view.onLineTap = { [weak controller] event in
        controller?.synchronize(time: event.seekTime, playing: true, rate: 1.25, seek: true, motion: .cascade)
    }
    return view
}

func checkCueSheet(_ document: LyricsDocument, config: LyricsConfiguration, duration: Double?) -> any Sendable {
    let sheet = LyricsCueSheet(document: document, configuration: config, mediaDuration: duration)
    return (sheet, sheet.groups, sheet.sourceGroups, sheet.interludes, sheet.mediaDuration,
            sheet.outroRange, sheet.seekTime(forGroup: 0))
}

func prepareCueSheetInBackground(
    document: LyricsDocument,
    configuration: LyricsConfiguration,
    mediaDuration: Double?
) async -> LyricsCueSheet {
    await Task.detached(priority: .userInitiated) {
        LyricsCueSheet(
            document: document,
            configuration: configuration,
            mediaDuration: mediaDuration
        )
    }.value
}
