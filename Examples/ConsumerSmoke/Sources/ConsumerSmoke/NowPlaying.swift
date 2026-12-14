import MelismaBackground
import MelismaControls
import MelismaFormats
import MelismaKit
import MelismaModel
import MelismaStage
import SwiftUI

struct NowPlaying: View {
    let controller: LyricsController
    let isPlaying: Bool
    let seek: (Double) -> Void
    let toggle: () -> Void

    var body: some View {
        VStack {
            MelismaStage(
                controller: controller,
                stageConfiguration: .init(backdrop: BackdropConfiguration.standard, isPlaying: isPlaying)
            )
            .onLineTap { seek($0.seekTime) }
            .contextMenuItems { _ in [] }
            PlayPauseButton(isPlaying: isPlaying, action: toggle)
        }
    }

    func install(_ lrc: String) async throws {
        let document: MelismaModel.LyricsDocument = try await LyricsPipeline(.playback).processAsync(lrc).document
        try Task.checkCancellation()
        controller.install(document: document, playing: isPlaying)
    }

    func convertToTTML(_ lrc: String) async throws -> String {
        let converted = try await LyricsConverter.convertAsync(lrc, to: .ttml)
        return converted.text
    }
}

struct DeclarativeStageSmoke: View {
    let document: LyricsDocument?
    let time: Double
    let isPlaying: Bool
    let seek: (Double) -> Void

    var body: some View {
        MelismaStage(document: document, time: time, isPlaying: isPlaying)
            .onLineTap { seek($0.seekTime) }
    }
}
