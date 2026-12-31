import MelismaFormats
import MelismaKit
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

private enum FormatsPipelinePreset: String, CaseIterable {
    case raw = "Raw"
    case standard = "Standard"
    case playback = "Playback"

    var config: LyricsPipelineConfiguration {
        switch self {
        case .raw: return .raw
        case .standard: return .standard
        case .playback:
            var config = LyricsPipelineConfiguration.playback
            config.clean.inferSpeakerDuet = true
            config.clean.inferBracketBackground = true
            return config
        }
    }

    var localizedTitle: String {
        switch self {
        case .raw: return String(localized: "Raw")
        case .standard: return String(localized: "Standard")
        case .playback: return String(localized: "Playback")
        }
    }

    var hint: String {
        switch self {
        case .raw: String(localized: "仅解析，保留原始时间与内容。")
        case .standard: String(localized: "修复时间与结构，保留署名和原始分行。")
        case .playback: String(localized: "启用下方全部处理项，包括推断对唱和括号转伴唱。")
        }
    }
}

struct FormatsInput: Equatable, Sendable {
    var text = PlaygroundFormats.processingSamples[0].content
    var sourceTitle = String(localized: String.LocalizationValue(PlaygroundFormats.processingSamples[0].title))
    var formatHint: LyricsInputFormat?
    var config = FormatsPipelinePreset.playback.config
}

struct FormatsPage: View {
    @Binding var input: FormatsInput
    @State private var audit: FormatsAudit?
    @State private var filter: FormatMark?
    @AppStorage("Formats.highlightSource") private var showHighlights = true
    @State private var exportFormat: LyricsExportFormat? = .ttml
    @State private var prettyPrintXML = true
    @State private var showFileImporter = false
    @State private var exportResult: LyricsExportResult?
    @State private var parseErrorMessage: String?
    @State private var exportError: String?
    @State private var importError: String?

    private var preset: FormatsPipelinePreset? {
        FormatsPipelinePreset.allCases.first { $0.config == input.config }
    }

    var body: some View {
        contentSplit
            .task(id: input) { await runPipeline(input) }
            .onChange(of: exportFormat) { _, _ in refreshExport() }
            .onChange(of: prettyPrintXML) { _, _ in refreshExport() }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.plainText, .xml, .data]) { result in
                do {
                    let url = try result.get()
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url, options: .mappedIfSafe)
                    let decoded = try LyricsTextDecoder.decode(data, maximumBytes: input.config.parse.maxInputBytes)
                    load(decoded, title: url.lastPathComponent, hint: PlaygroundFormats.fileHint(for: url))
                } catch { importError = error.localizedDescription }
            }
    }

    private func load(_ text: String, title: String, hint: LyricsInputFormat? = nil) {
        input.formatHint = hint
        input.sourceTitle = title
        input.text = text
        importError = nil
        filter = nil
    }

    private var contentSplit: some View {
        GeometryReader { proxy in
            if proxy.size.width >= 860 {
                #if os(macOS)
                HSplitView {
                    inputPane.frame(minWidth: 250, maxWidth: .infinity)
                    parsedInspectionPane.frame(minWidth: 275, maxWidth: .infinity)
                    exportPane.frame(minWidth: 260, maxWidth: .infinity)
                }
                #else
                HStack(spacing: 0) {
                    inputPane.frame(width: proxy.size.width * 0.34)
                    Divider()
                    parsedInspectionPane.frame(width: proxy.size.width * 0.36)
                    Divider()
                    exportPane.frame(maxWidth: .infinity)
                }
                #endif
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        inputPane.frame(height: 370)
                        Divider()
                        parsedInspectionPane.frame(height: 520)
                        Divider()
                        exportPane.frame(height: 420)
                    }
                }
            }
        }
    }

    private var inputPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("原始歌词").font(.headline)
                if let format = audit?.result.inputFormat {
                    badge(format.displayName, .secondary)
                }
                Spacer()
                Button("导入文件", systemImage: "square.and.arrow.down") { showFileImporter = true }
                    .controlSize(.small)
            }
            Picker("输入格式", selection: $input.formatHint) {
                Text("自动识别").tag(nil as LyricsInputFormat?)
                ForEach(LyricsInputFormat.allCases, id: \.self) { format in
                    Text(verbatim: format.displayName).tag(Optional(format))
                }
            }
            .pickerStyle(.menu)
            .controlSize(.small)
            if input.formatHint == .krc {
                Text("仅支持明文 KRC。").font(.caption).foregroundStyle(.secondary)
            } else if input.formatHint == .spl {
                Text("SPL 与 LRC 的语法有重叠；请保留 SPL 选项。").font(.caption).foregroundStyle(.secondary)
            }
            Menu {
                Section("格式示例") {
                    ForEach(PlaygroundFormats.samples, id: \.format) { sample in
                        Button {
                            load(sample.content, title: sample.format.displayName, hint: sample.format)
                        } label: {
                            Text(verbatim: sample.format.displayName)
                        }
                    }
                }
                Section("修复与清洗示例") {
                    ForEach(PlaygroundFormats.processingSamples, id: \.title) { sample in
                        let title = String(localized: String.LocalizationValue(sample.title))
                        Button {
                            load(sample.content, title: title, hint: sample.format)
                        } label: {
                            Text(verbatim: "[\(sample.format.displayName)] \(title)")
                        }
                    }
                }
            } label: {
                Label(input.sourceTitle, systemImage: "doc.text").lineLimit(1).truncationMode(.middle)
            }
            .controlSize(.small)
            if let importError { Text(importError).foregroundStyle(.red).font(.caption) }
            FormatsSourceEditor(text: Binding(get: { input.text }, set: {
                input.text = $0
                input.sourceTitle = String(localized: "自定义文本")
                importError = nil
            }), highlights: showHighlights ? audit?.highlights(filter: filter) ?? [] : [])
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            HStack {
                Toggle("原文高亮", isOn: $showHighlights)
                    .toggleStyle(.switch).controlSize(.small)
                if showHighlights, let filter {
                    Button("清除筛选", systemImage: "xmark.circle") { self.filter = nil }
                        .foregroundStyle(filter.color).buttonStyle(.plain)
                }
                Spacer()
                Text("\(input.text.utf8.count) B").foregroundStyle(.secondary)
            }
            .font(.caption)
            .onChange(of: showHighlights) { _, _ in filter = nil }
            if showHighlights, audit?.sourceMapped == false {
                Text("无法准确定位原文，已暂停高亮。").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
    }

    private var parsedInspectionPane: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("歌词处理").font(.headline)
                Spacer()
                if preset == nil { badge(String(localized: "自定义"), .orange) }
            }
            CapsuleSegmentedPicker(
                options: FormatsPipelinePreset.allCases.map { Optional($0) },
                selection: Binding<FormatsPipelinePreset?>(get: { preset }, set: {
                    if let choice = $0 { input.config = choice.config }
                }),
                horizontalPadding: 3, expandsToFill: true
            ) { $0?.localizedTitle ?? "" }
            Text("网络歌词可能缺少结束时间、出现时间重叠，或不符合 TTML 规范，因此我们提供了以下处理选项。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(preset?.hint ?? String(localized: "已调整处理规则，点击上方预设可恢复。"))
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 6)], alignment: .leading, spacing: 6) {
                        pipelineToggle("应用时间偏移", $input.config.repair.applyOffsetMetadata,
                                       "读取文件的 offset 标签。比如 +250 毫秒会把 3.00 秒的歌词提前到 2.75 秒。已调整过时间的歌词可关闭。")
                        pipelineToggle("补全结束时间", $input.config.repair.closeOpenLines,
                                       "根据下一句、词尾或歌曲时长补全缺失的结束时间。估算值以品红色标记，末句没有依据时仍保留未知。")
                        pipelineToggle("修复重叠", $input.config.repair.fixOverlaps,
                                       "同一句内，前一个词唱到下一个词开始之后时，缩短前一个词。也会缩短超过下一句开头的估算结尾。")
                        pipelineToggle("裁剪跨句尾音", $input.config.repair.clipAuthoredTails,
                                       "歌词明确写出的词尾延续到同一歌手的下一句时，在下一句开始处截断。需同时开启「修复重叠」。")
                        pipelineToggle("转为译文", $input.config.clean.foldPairedBilingualLines,
                                       "将同一时间的第二行作为译文。至少需要两对，且成对时间点占一半以上。中日韩歌词同一时间有原文、音译、译文三行时，也会合并为一句。此规则在移除署名前执行。")
                        pipelineToggle("移除署名", $input.config.clean.stripCreditLines,
                                       "移除识别出的作词、作曲、版权、水印、平台声明及开头的歌名与歌手信息。原文仍会保留。")
                        pipelineToggle("留出间奏", $input.config.clean.truncateLongInterludes,
                                       "行级歌词没有结束时间，且到下一句的间隔比估计演唱时长多出 4 秒以上时，提前结束这一行，留出间奏。")
                        pipelineToggle("推断对唱", $input.config.clean.inferSpeakerDuet,
                                       "识别男、女或歌手名等前缀。出现至少两种角色后，去掉前缀并分配对唱位置。")
                        pipelineToggle("括号转伴唱", $input.config.clean.inferBracketBackground,
                                       "尝试把句内圆括号中的人声拆成伴唱。例如「再见（再见）」会保留主句，并单独显示括号中的回应。左右括号分在相邻两行时，两行会合成一条伴唱。")
                        pipelineToggle("移除纯音乐占位", Binding(
                            get: { input.config.clean.dropInstrumentalPlaceholder },
                            set: { enabled in
                                input.config.clean.detectInstrumentalPlaceholder = enabled
                                input.config.clean.dropInstrumentalPlaceholder = enabled
                            }
                        ),
                                       "当整份歌词只包含「纯音乐，请欣赏」一类提示时，清空展示内容。原始文本仍可查看。")
                    }
                    Divider()
                    if let parseErrorMessage {
                        Text(parseErrorMessage).font(.caption).foregroundStyle(.red)
                    } else if let audit {
                        reportSummaryCard(audit)
                        LazyVStack(spacing: 8) {
                            ForEach(Array(audit.result.document.groups.enumerated()), id: \.offset) { idx, group in
                                groupRowCard(index: idx, group: group)
                            }
                        }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
    }

    private func pipelineToggle(_ title: LocalizedStringKey, _ binding: Binding<Bool>, _ info: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Toggle(title, isOn: binding).toggleStyle(.automatic).controlSize(.mini).font(.caption)
            ParameterInfoBadge(text: info)
        }
    }

    private func reportSummaryCard(_ audit: FormatsAudit) -> some View {
        let doc = audit.result.document
        let offset = audit.result.repairReport.appliedOffsetSeconds
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("处理报告").fontWeight(.semibold)
                Spacer()
                Text(
                    doc.effectiveTimingMode == .word
                        ? LocalizedStringKey("\(doc.groups.count) 组 · 逐字")
                        : LocalizedStringKey("\(doc.groups.count) 组 · 逐行")
                )
            }
            FlowLayout(spacing: 5, lineSpacing: 5) {
                ForEach(FormatMark.allCases, id: \.self) { kind in
                    let count = audit.marks.values.filter { $0.contains(kind) }.count
                    if count > 0 {
                        let chipLabel: String = {
                            if kind == .offset {
                                let seconds = String(format: "%.3g", abs(offset))
                                return offset > 0
                                    ? String(localized: "提前 \(seconds) s")
                                    : String(localized: "延后 \(seconds) s")
                            }
                            return "\(kind.localizedTitle) \(count)"
                        }()
                        Button {
                            filter = filter == kind ? nil : kind
                        } label: {
                            Text(chipLabel)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6).padding(.vertical, 4)
                                .background(kind.color.opacity(filter == kind ? 0.45 : 0.2), in: Capsule())
                                .overlay(Capsule().stroke(kind.color, lineWidth: filter == kind ? 1 : 0))
                        }
                        .buttonStyle(.plain)
                        .disabled(!showHighlights || !audit.sourceMapped)
                    }
                }
            }
            Text("最后时间点 \(formatOptional(doc.lastKnownLyricTime)) · 可靠结束 \(formatOptional(doc.reliableLyricEndTime))")
                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }
        .font(.caption)
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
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
                    badge(String(localized: "结束未知"), .orange)
                }
                if group.main.isEndEstimated {
                    badge(String(localized: "估算结束"), FormatMark.estimated.color)
                }
                if group.main.isDuet {
                    badge(String(localized: "对唱"), .teal)
                }
                if group.main.isWordTimed {
                    badge(String(localized: "\(group.main.words.count)词"), .green)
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
        VStack(alignment: .leading, spacing: 10) {
            Text("导出预览").font(.headline)
            CapsuleSegmentedPicker(options: [.ttml, .lrc, .lrcA2, nil],
                                   selection: $exportFormat, horizontalPadding: 3, expandsToFill: true) { format in
                guard let format else { return String(localized: "Lyrics") }
                return format == .lrcA2 ? "LRC-A2" : format.rawValue.uppercased()
            }
            if exportFormat == nil {
                if let doc = audit?.result.document, !doc.groups.isEmpty {
                    FormatsLyricsPreview(document: doc)
                } else {
                    Text(parseErrorMessage ?? (audit == nil ? String(localized: "正在解析…") : String(localized: "处理后没有可播放的歌词")))
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                exportText
                Spacer(minLength: 0)
            }
        }
        .padding(12)
    }

    @ViewBuilder
    private var exportText: some View {
        if exportFormat == .ttml {
            Toggle("缩进与换行", isOn: $prettyPrintXML).controlSize(.mini).font(.caption)
        }
        if let exportError {
            Text(exportError).foregroundStyle(.red).font(.caption)
        } else if let exportResult {
            if exportResult.isLossless {
                Text("导出未发现额外损失").font(.caption).foregroundStyle(.green)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(exportResult.diagnostics.enumerated()), id: \.offset) { _, diag in
                        Text("\(diag.kind.rawValue) ×\(diag.affectedCount) · \(diag.message)")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                    Text(exportResult.text)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func runPipeline(_ request: FormatsInput) async {
        audit = nil
        exportResult = nil
        parseErrorMessage = nil
        exportError = nil
        do {
            try await Task.sleep(for: .milliseconds(100))
            let output = try await Task.detached(priority: .userInitiated) {
                try FormatsAudit(request.text, configuration: request.config, formatHint: request.formatHint)
            }.value
            guard !Task.isCancelled, request == input else { return }
            audit = output
            if let filter, !output.marks.values.contains(where: { $0.contains(filter) }) { self.filter = nil }
            refreshExport()
        } catch {
            if !Task.isCancelled { parseErrorMessage = error.localizedDescription }
        }
    }

    private func refreshExport() {
        exportError = nil
        guard let exportFormat, let doc = audit?.result.document else { exportResult = nil; return }
        do {
            exportResult = try LyricsExporter().export(doc, as: exportFormat, options: .init(prettyPrintXML: prettyPrintXML))
        } catch {
            exportResult = nil
            exportError = error.localizedDescription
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
    private func formatRange(_ range: LyricRange) -> String {
        let s = String(format: "%.2f", range.start)
        if let end = range.end {
            return "\(s) → \(String(format: "%.2f", end))"
        }
        return "\(s) → ∞"
    }

    private func formatOptional(_ value: Double?) -> String {
        value.map { String(format: "%.2fs", $0) } ?? String(localized: "未知")
    }
}

/// A silent transport local to Formats. The renderer advances its own clock between seeks.
private struct FormatsLyricsPreview: View {
    let document: LyricsDocument
    @State private var controller = LyricsController()
    @State private var position = 0.0
    @State private var startHost: Double?
    @State private var resumeAfterDrag = false

    private var duration: Double {
        max(1, document.mediaDuration ?? ((document.lastKnownLyricTime ?? 25) + 6))
    }

    var body: some View {
        VStack(spacing: 10) {
            LyricsPlayer(controller: controller)
                .onLineTap { event in
                    seek(event.seekTime, playing: startHost != nil, motion: .cascade)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 0.08, green: 0.09, blue: 0.12))
                .environment(\.colorScheme, .dark)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 6) {
                Button {
                    if let startHost {
                        seek(CACurrentMediaTime() - startHost, playing: false)
                    } else {
                        seek(position >= duration ? 0 : position, playing: true)
                    }
                } label: {
                    Image(systemName: startHost == nil ? "play.fill" : "pause.fill").frame(width: 20)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(startHost == nil ? LocalizedStringKey("播放") : LocalizedStringKey("暂停"))
                Text(timestamp(position))
                Slider(value: Binding(get: { position }, set: { seek($0, playing: startHost != nil) }),
                       in: 0...duration, onEditingChanged: { editing in
                    if editing {
                        resumeAfterDrag = startHost != nil
                        seek(position, playing: false)
                    } else if resumeAfterDrag {
                        seek(position, playing: position < duration)
                    }
                })
                .accessibilityLabel("歌词播放进度")
                Text(timestamp(duration))
            }
            .font(.caption.monospacedDigit())
        }
        .onAppear { controller.install(document: document, mediaDuration: duration, time: position) }
        .onDisappear { startHost = nil }
        .task(id: startHost) {
            guard let startHost else { return }
            while !Task.isCancelled {
                position = min(duration, CACurrentMediaTime() - startHost)
                if position >= duration {
                    seek(duration, playing: false)
                    return
                }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    private func seek(_ time: Double, playing: Bool, motion: LyricsSeekMotion = .immediate) {
        position = min(duration, max(0, time))
        let now = CACurrentMediaTime()
        startHost = playing ? now - position : nil
        controller.synchronize(time: position, playing: playing, seek: true, motion: motion, hostTime: now)
    }

    private func timestamp(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}
