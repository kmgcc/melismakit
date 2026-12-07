import MelismaFormats
import MelismaKit
import SwiftUI
import UniformTypeIdentifiers

enum FormatsPipelinePreset: String, CaseIterable, Identifiable {
    case raw = "Raw (无损原样)"
    case standard = "Standard (仅修复)"
    case playback = "Playback (修复 + 清洗)"

    var id: String { rawValue }
}

struct FormatsPage: View {
    @ObservedObject var state: PlaygroundState

    @State private var selectedDirtySampleIndex: Int = 0
    @State private var rawInputText: String = PlaygroundLyricSample.dirtyFormatSamples[0].content
    @State private var pipelinePreset: FormatsPipelinePreset = .playback

    @State private var applyOffset = true
    @State private var closeOpenLines = true
    @State private var fixOverlaps = true
    @State private var foldBilingual = true
    @State private var stripCredits = true
    @State private var truncateInterludes = true
    @State private var inferSpeakerDuet = true
    @State private var inferBracketBackground = true

    @State private var exportFormat: LyricsExportFormat = .ttml
    @State private var prettyPrintXML = true
    @State private var showFileImporter = false

    @State private var detectedFormat: LyricsFormat?
    @State private var pipelineResult: LyricsPipelineResult?
    @State private var exportResult: LyricsExportResult?
    @State private var parseErrorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            contentSplit
        }
        .onAppear { runPipeline() }
        .onChange(of: rawInputText) { _, _ in runPipeline() }
        .onChange(of: pipelinePreset) { _, newValue in
            applyPresetToggles(newValue)
            runPipeline()
        }
        .onChange(of: exportFormat) { _, _ in refreshExport() }
        .onChange(of: prettyPrintXML) { _, _ in refreshExport() }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.plainText, .xml, .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                loadExternalFile(url)
            }
        }
    }

    private var toolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(Array(PlaygroundLyricSample.dirtyFormatSamples.enumerated()), id: \.offset) { idx, sample in
                        Button("[\(sample.format)] \(sample.title)") {
                            selectedDirtySampleIndex = idx
                            rawInputText = sample.content
                        }
                    }
                } label: {
                    let current = PlaygroundLyricSample.dirtyFormatSamples.indices.contains(selectedDirtySampleIndex)
                        ? PlaygroundLyricSample.dirtyFormatSamples[selectedDirtySampleIndex].title
                        : "自定义文本"
                    Label(current, systemImage: "doc.badge.gearshape")
                }
                .controlSize(.small)

                Button("导入文件", systemImage: "square.and.arrow.down") {
                    showFileImporter = true
                }
                .controlSize(.small)

                Picker("预设", selection: $pipelinePreset) {
                    ForEach(FormatsPipelinePreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 310)
                .controlSize(.small)

                if let detectedFormat {
                    Text("检测: \(detectedFormat.rawValue.uppercased())")
                        .font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.15))
                        .clipShape(Capsule())
                }

                Spacer(minLength: 12)

                Button {
                    guard let doc = pipelineResult?.document else { return }
                    let duration = doc.mediaDuration ?? ((doc.lastKnownLyricTime ?? 25) + 6)
                    state.installDocument(
                        doc,
                        title: doc.resolvedTitle ?? "Formats 实验室文档",
                        mediaDuration: duration,
                        initialTime: 0,
                        switchToLyricsPage: true
                    )
                } label: {
                    Label("在 Lyrics 页实时播放", systemImage: "play.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(pipelineResult == nil)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    private var contentSplit: some View {
        GeometryReader { proxy in
            if proxy.size.width >= 900 {
                HStack(spacing: 0) {
                    inputPane.frame(width: proxy.size.width * 0.34)
                    Divider()
                    parsedInspectionPane.frame(width: proxy.size.width * 0.36)
                    Divider()
                    exportPane.frame(maxWidth: .infinity)
                }
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        inputPane.frame(minHeight: 260)
                        Divider()
                        parsedInspectionPane.frame(minHeight: 300)
                        Divider()
                        exportPane.frame(minHeight: 280)
                    }
                    .padding(12)
                }
            }
        }
    }

    private var inputPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("原始歌词文本")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(rawInputText.utf8.count) B")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            TextEditor(text: $rawInputText)
                .font(.system(.caption, design: .monospaced))
                .padding(6)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("管线开关")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 4) {
                    pipelineToggle("应用 offset", $applyOffset)
                    pipelineToggle("闭合开放行", $closeOpenLines)
                    pipelineToggle("修复重叠", $fixOverlaps)
                    pipelineToggle("双语折叠", $foldBilingual)
                    pipelineToggle("清理制作人行", $stripCredits)
                    pipelineToggle("间奏截断", $truncateInterludes)
                    pipelineToggle("说话人对唱推断", $inferSpeakerDuet)
                    pipelineToggle("括号背景人声", $inferBracketBackground)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
    }

    private func pipelineToggle(_ title: String, _ binding: Binding<Bool>) -> some View {
        Toggle(title, isOn: binding)
            .controlSize(.mini)
            .font(.caption)
            .onChange(of: binding.wrappedValue) { _, _ in runPipeline() }
    }

    private var parsedInspectionPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("解析与清洗结果")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let doc = pipelineResult?.document {
                    Text("\(doc.groups.count) 行 · \(doc.effectiveTimingMode.rawValue)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if let parseErrorMessage {
                Text(parseErrorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(12)
            } else if let result = pipelineResult {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        reportSummaryCard(result)

                        ForEach(Array(result.document.groups.enumerated()), id: \.offset) { idx, group in
                            groupRowCard(index: idx, group: group)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private func reportSummaryCard(_ result: LyricsPipelineResult) -> some View {
        let r = result.repairReport
        let c = result.cleanReport
        return VStack(alignment: .leading, spacing: 4) {
            Text("Repair / Clean 审计报告")
                .font(.caption.weight(.semibold))
            Text("offset: \(String(format: "%.2fs", r.appliedOffsetSeconds)) · 闭合: \(r.closedOpenLineCount) · 重叠修复: \(r.fixedOverlapCount) · 背景挂载: \(r.attachedBackgroundCount)")
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
            Text("双语折叠: \(c.foldedBilingualLineCount) · 移除行数: \(c.removedLines.count) · 间奏截断: \(c.truncatedInterludeLineCount) · 纯音乐占位: \(c.isInstrumentalPlaceholder ? "是" : "否")")
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
            Text("lastKnown: \(formatOptional(result.document.lastKnownLyricTime)) · reliableEnd: \(formatOptional(result.document.reliableLyricEndTime))")
                .font(.caption2.monospaced())
                .foregroundStyle(result.document.reliableLyricEndTime == nil ? .orange : .green)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func groupRowCard(index: Int, group: LyricGroup) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("#\(index)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                Text(formatRange(group.main.range))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.blue)
                if group.main.range.isOpen {
                    badge("OPEN", .orange)
                }
                if group.main.isEndEstimated {
                    badge("ESTIMATED", .purple)
                }
                if group.main.isDuet {
                    badge("DUET", .teal)
                }
                if group.main.isWordTimed {
                    badge("\(group.main.words.count)词", .green)
                }
            }
            Text(group.main.text)
                .font(.callout.weight(.medium))
            if let trans = group.main.translations.first?.text, !trans.isEmpty {
                Text("译: \(trans)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let bg = group.background {
                Text("BG [\(formatRange(bg.range))]: \(bg.text)")
                    .font(.caption2)
                    .foregroundStyle(.indigo)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var exportPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("导出与损益诊断")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Picker("导出格式", selection: $exportFormat) {
                    Text("TTML").tag(LyricsExportFormat.ttml)
                    Text("LRC").tag(LyricsExportFormat.lrc)
                    Text("LRC-A2").tag(LyricsExportFormat.lrcA2)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 185)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if exportFormat == .ttml {
                Toggle("格式化 XML (prettyPrintXML)", isOn: $prettyPrintXML)
                    .controlSize(.mini)
                    .font(.caption)
                    .padding(.horizontal, 12)
            }

            if let exportResult {
                if exportResult.isLossless {
                    Text("无损导出（0 项特性丢失）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 12)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(exportResult.diagnostics.enumerated()), id: \.offset) { _, diag in
                            HStack(spacing: 6) {
                                badge(diag.kind.rawValue, .orange)
                                Text("×\(diag.affectedCount) \(diag.message)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }

                ScrollView {
                    Text(exportResult.text)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .background(Color.primary.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.16))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private func applyPresetToggles(_ preset: FormatsPipelinePreset) {
        switch preset {
        case .raw:
            applyOffset = false
            closeOpenLines = false
            fixOverlaps = false
            foldBilingual = false
            stripCredits = false
            truncateInterludes = false
            inferSpeakerDuet = false
            inferBracketBackground = false
        case .standard:
            applyOffset = true
            closeOpenLines = true
            fixOverlaps = true
            foldBilingual = false
            stripCredits = false
            truncateInterludes = false
            inferSpeakerDuet = false
            inferBracketBackground = false
        case .playback:
            applyOffset = true
            closeOpenLines = true
            fixOverlaps = true
            foldBilingual = true
            stripCredits = true
            truncateInterludes = true
            inferSpeakerDuet = true
            inferBracketBackground = true
        }
    }

    private func runPipeline() {
        detectedFormat = LyricsFormatDetector.detect(in: rawInputText)
        var repair = LyricsRepairOptions.standard
        repair.applyOffsetMetadata = applyOffset
        repair.closeOpenLines = closeOpenLines
        repair.fixOverlaps = fixOverlaps

        var clean = LyricsCleanOptions.playback
        clean.foldPairedBilingualLines = foldBilingual
        clean.stripCreditLines = stripCredits
        clean.truncateLongInterludes = truncateInterludes
        clean.inferSpeakerDuet = inferSpeakerDuet
        clean.inferBracketBackground = inferBracketBackground

        let config = LyricsPipelineConfiguration(parse: .init(), repair: repair, clean: clean)
        do {
            pipelineResult = try LyricsPipeline(config).process(rawInputText)
            parseErrorMessage = nil
            refreshExport()
        } catch {
            pipelineResult = nil
            exportResult = nil
            parseErrorMessage = error.localizedDescription
        }
    }

    private func refreshExport() {
        guard let doc = pipelineResult?.document else {
            exportResult = nil
            return
        }
        let options = LyricsExportOptions(prettyPrintXML: prettyPrintXML)
        exportResult = try? LyricsExporter().export(doc, as: exportFormat, options: options)
    }

    private func loadExternalFile(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            if let decoded = LyricsTextDecoder.decode(data) {
                rawInputText = decoded
                state.statusBanner = "已载入歌词文本 \(url.lastPathComponent)"
            } else {
                parseErrorMessage = "无法识别该文件的字符编码"
            }
        } catch {
            parseErrorMessage = error.localizedDescription
        }
    }

    private func formatRange(_ range: LyricRange) -> String {
        let s = String(format: "%.2f", range.start)
        if let end = range.end {
            return "\(s) → \(String(format: "%.2f", end))"
        }
        return "\(s) → ∞"
    }

    private func formatOptional(_ value: Double?) -> String {
        value.map { String(format: "%.2fs", $0) } ?? "nil"
    }
}
