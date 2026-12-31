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
        var configuration = LyricsPipelineConfiguration.playback
        configuration.clean.creditRules = LyricsCreditRules(additionalKeywords: ["编舞"], excludedKeywords: ["和声"])
        let result = try await LyricsPipeline(configuration).processAsync(lrc)
        try Task.checkCancellation()
        switch result.content {
        case .lyrics(let document):
            let document: MelismaModel.LyricsDocument = document
            controller.install(document: document, playing: isPlaying)
        case .instrumentalPlaceholder, .empty:
            controller.install(document: MelismaModel.LyricsDocument(groups: []), playing: isPlaying)
        }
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

func checkBackdropSendableAndResponseInit(_ pass: BackdropRenderPass) -> any Sendable {
    let response = BackdropAudioResponse(threshold: 0.12, zoom: 0.2)
    let config = BackdropRenderPass.Configuration(
        frameStride: 2,
        backdrop: BackdropConfiguration(audioResponse: response, reduceMotionBehavior: .system)
    )
    pass.configuration = config
    pass.isReduceMotionEnabled = false

    var lyrics = LyricsConfiguration()
    lyrics.motion.reduceMotionFadeDuration = 0.25
    lyrics.performance.lowPowerMode = LyricsLowPowerBehavior(
        isEnabled: true,
        disablesBlur: true,
        disablesGlow: true,
        fpsCap: 60
    )
    return (pass, config, lyrics)
}
