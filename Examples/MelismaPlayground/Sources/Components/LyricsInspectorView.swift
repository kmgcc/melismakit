import MelismaKit
import SwiftUI
import UniformTypeIdentifiers

/// JSON document wrapper for macOS/iOS fileExporter.
struct LyricsConfigJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(configuration: LyricsConfiguration) {
        self.data = (try? LyricsConfigurationCodeGenerator.encodeJSON(configuration)) ?? Data("{}".utf8)
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Complete 8-group live inspector covering EVERY public property of `LyricsConfiguration`.
/// Common controls stay expanded at top; advanced compositing & performance stay collapsed cleanly.
struct LyricsInspectorView: View {
    @ObservedObject var state: PlaygroundState
    @Binding var showCodeSheet: Bool

    @State private var newPresetName = ""
    @State private var showJSONExporter = false
    @State private var showJSONImporter = false
    @State private var showAdvancedCompositing = false
    @State private var showAdvancedTiming = false
    @State private var showPerformance = false
    @State private var customFontFamily = ""
    @State private var customCJKFamily = ""
    @State private var customSecondaryFamily = ""

    private var configBinding: Binding<LyricsConfiguration> {
        $state.lyricsConfiguration
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                presetsSection
                Divider()
                typographySection
                Divider()
                layoutSection
                Divider()
                motionSection
                Divider()
                effectsSection
                Divider()
                outroSection
                Divider()
                contentSection
                Divider()
                appearanceSection
                Divider()
                interactionSection
                Divider()
                DisclosureGroup("高级计时 (Behavior.Timing)", isExpanded: $showAdvancedTiming) {
                    advancedTimingSection.padding(.top, 8)
                }
                DisclosureGroup("高级合成 (Appearance.Compositing)", isExpanded: $showAdvancedCompositing) {
                    advancedCompositingSection.padding(.top, 8)
                }
                DisclosureGroup("性能预算 (Performance)", isExpanded: $showPerformance) {
                    performanceSection.padding(.top, 8)
                }
            }
            .padding(14)
        }
        .fileExporter(
            isPresented: $showJSONExporter,
            document: LyricsConfigJSONDocument(configuration: state.lyricsConfiguration),
            contentType: .json,
            defaultFilename: "MelismaLyricsConfig"
        ) { result in
            if case .failure(let err) = result {
                state.statusBanner = "导出失败：\(err.localizedDescription)"
            } else {
                state.statusBanner = "已导出 JSON 配置"
            }
        }
        .fileImporter(
            isPresented: $showJSONImporter,
            allowedContentTypes: [.json]
        ) { result in
            if case .success(let url) = result {
                state.importConfigurationJSON(from: url)
            }
        }
    }

    // MARK: - Presets & Global Actions

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("预设与配置导出")
                .font(.headline)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(CandidateComparisonPreset.allCases) { preset in
                    Button(preset.rawValue) {
                        state.applyComparisonPreset(preset)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 6) {
                Button("恢复默认") { state.resetLyricsConfiguration() }
                    .controlSize(.small)
                Button("复制 Swift") { showCodeSheet = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button("导出 JSON") { showJSONExporter = true }
                    .controlSize(.small)
                Button("导入") { showJSONImporter = true }
                    .controlSize(.small)
            }

            HStack(spacing: 6) {
                TextField("命名保存当前预设", text: $newPresetName)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                Button("保存") {
                    state.saveCurrentPreset(named: newPresetName)
                    newPresetName = ""
                }
                .controlSize(.small)
                .disabled(newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if !state.savedPresets.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(state.savedPresets) { preset in
                        HStack {
                            Button(preset.name) {
                                state.lyricsConfiguration = preset.configuration
                                state.statusBanner = "已载入预设「\(preset.name)」"
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.tint)
                            .controlSize(.small)
                            Spacer()
                            Button {
                                state.deletePreset(preset)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 1. Typography

    private var typographySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("排版 (Typography)").font(.subheadline.bold())

            optionalSlider(
                title: "主字号",
                value: configBinding.typography.fontSize,
                defaultFallback: 36,
                range: 14...96,
                format: "%.0f pt"
            )
            optionalSlider(
                title: "副行字号",
                value: configBinding.typography.secondaryFontSize,
                defaultFallback: 20,
                range: 10...60,
                format: "%.0f pt"
            )

            weightPicker(title: "主字重", selection: configBinding.typography.fontWeight)
            weightPicker(title: "副字重", selection: configBinding.typography.secondaryFontWeight)

            HStack {
                Text("主字体").font(.caption).foregroundStyle(.secondary)
                TextField("系统默认 (nil)", text: Binding(
                    get: { state.lyricsConfiguration.typography.fontFamily ?? "" },
                    set: { state.lyricsConfiguration.typography.fontFamily = $0.isEmpty ? nil : $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            }
            HStack {
                Text("CJK 字体").font(.caption).foregroundStyle(.secondary)
                TextField("系统回退 (nil)", text: Binding(
                    get: { state.lyricsConfiguration.typography.cjkFontFamily ?? "" },
                    set: { state.lyricsConfiguration.typography.cjkFontFamily = $0.isEmpty ? nil : $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            }
            HStack {
                Text("副行字体").font(.caption).foregroundStyle(.secondary)
                TextField("跟随主字体 (nil)", text: Binding(
                    get: { state.lyricsConfiguration.typography.secondaryFontFamily ?? "" },
                    set: { state.lyricsConfiguration.typography.secondaryFontFamily = $0.isEmpty ? nil : $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            }
        }
    }

    // MARK: - 2. Layout

    private var layoutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("布局 (Layout)").font(.subheadline.bold())

            optionalSlider(
                title: "焦点位置",
                value: configBinding.layout.focusPosition,
                defaultFallback: 0.32,
                range: 0.05...0.85,
                format: "%.2f"
            )
            Picker("焦点锚点", selection: configBinding.layout.focusAnchor) {
                ForEach(LyricsFocusAnchor.allCases, id: \.self) { anchor in
                    Text(anchor.rawValue).tag(anchor)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            labeledSlider("焦点偏移", value: configBinding.layout.focusOffset, range: -120...120, format: "%.0f pt")
            optionalSlider(
                title: "水平边距",
                value: configBinding.layout.horizontalPadding,
                defaultFallback: 24,
                range: 0...120,
                format: "%.0f pt"
            )

            Picker("折行策略", selection: configBinding.layout.lineWrapping) {
                ForEach(LyricsLineWrapping.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            labeledSlider("间奏点倍率", value: configBinding.layout.interludeDotScale, range: 0.5...2.5, format: "%.2f×")
            Toggle("隐藏已过去的行", isOn: configBinding.layout.hidesPassedLines)
            Toggle("伴唱始终后置", isOn: configBinding.layout.alwaysPostpositionsBackground)
        }
    }

    // MARK: - 4. Motion

    private var motionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("动效与弹簧 (Motion)").font(.subheadline.bold())
            Toggle("启用弹簧动画", isOn: configBinding.motion.isSpringEnabled)
            labeledSlider("弹簧时长", value: configBinding.motion.springDuration, range: 0.25...1.2, format: "%.2f s")
            labeledSlider("弹簧弹性", value: configBinding.motion.springBounce, range: -0.25...1.5, format: "%.2f")
            Toggle("按行间隔动态缩放弹簧", isOn: configBinding.motion.dynamicSpringDuration)
            Toggle("间奏占据焦点槽位", isOn: configBinding.motion.focusesInterludeSlot)
            labeledSlider("点击级联间隔", value: configBinding.motion.clickStagger, range: 0...0.15, format: "%.3f s")
            labeledSlider("伴唱展开时长", value: configBinding.motion.backgroundTransition, range: 0.1...1.0, format: "%.2f s")
            labeledSlider("退场淡出", value: configBinding.motion.exitFade, range: 0.05...1.0, format: "%.2f s")
        }
    }

    // MARK: - 5. Effects

    private var effectsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("效果 (Effects)").font(.subheadline.bold())
            Picker("高亮模式", selection: configBinding.effects.highlightMode) {
                Text("Smooth 扫亮").tag(LyricsHighlightMode.smooth)
                Text("Discrete 逐词").tag(LyricsHighlightMode.discrete)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            Toggle("强制逐行计时", isOn: configBinding.effects.forcesLineTiming)
            labeledSlider("扫亮柔化宽度", value: configBinding.effects.wordFadeWidth, range: 0.1...1.5, format: "%.2f×")
            Toggle("景深模糊", isOn: configBinding.effects.isBlurEnabled)
            if state.lyricsConfiguration.effects.isBlurEnabled {
                labeledSlider("基础模糊", value: configBinding.effects.blurRadius, range: 0...10, format: "%.2f pt")
                labeledSlider("最大模糊", value: configBinding.effects.maxBlurRadius, range: 0...14, format: "%.2f pt")
                labeledSlider("模糊过渡", value: configBinding.effects.blurTransition, range: 0.05...1.2, format: "%.2f s")
                Toggle("静止模糊烘焙 (macOS)", isOn: configBinding.effects.bakesSettledBlur)
            }
            Toggle("焦点缩放差异", isOn: configBinding.effects.isScaleEnabled)
            Toggle("长音节重音", isOn: configBinding.effects.isEmphasisEnabled)
            Toggle("重音辉光", isOn: configBinding.effects.isGlowEnabled)
            if state.lyricsConfiguration.effects.isGlowEnabled {
                labeledSlider("辉光半径倍率", value: configBinding.effects.glowRadiusScale, range: 0.2...2.5, format: "%.2f×")
            }
        }
    }

    // MARK: - 7C. Outro

    private var outroSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("长尾奏自动隐藏 (Behavior.Outro)").font(.subheadline.bold())
            Toggle("启用长尾奏自动隐藏", isOn: configBinding.behavior.outro.autoHide)
            labeledSlider("最小尾奏时长", value: configBinding.behavior.outro.minimumDuration, range: 2...30, format: "%.1f s")
            labeledSlider("末句保持延时", value: configBinding.behavior.outro.hideDelay, range: 0...8, format: "%.1f s")
            labeledSlider("淡出时长", value: configBinding.behavior.outro.fadeDuration, range: 0.1...3.0, format: "%.2f s")
        }
    }

    // MARK: - 6. Content

    private var contentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("内容与副行 (Content)").font(.subheadline.bold())
            Toggle("显示翻译", isOn: configBinding.content.showsTranslation)
            Toggle("显示罗马音", isOn: configBinding.content.showsRomanization)
            Toggle("显示 Ruby 注音", isOn: configBinding.content.showsRuby)

            Picker("敏感词过滤", selection: configBinding.content.obscenityFilter) {
                ForEach(LyricsObscenityFilter.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            HStack {
                Text("优先译文语言").font(.caption).foregroundStyle(.secondary)
                TextField("自动跟随系统 (nil)", text: Binding(
                    get: { state.lyricsConfiguration.content.preferredTranslationLanguage ?? "" },
                    set: { state.lyricsConfiguration.content.preferredTranslationLanguage = $0.isEmpty ? nil : $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            }
            HStack {
                Text("页脚文案").font(.caption).foregroundStyle(.secondary)
                TextField("留空隐藏", text: Binding(
                    get: { state.lyricsConfiguration.content.footerText ?? "" },
                    set: { state.lyricsConfiguration.content.footerText = $0.isEmpty ? nil : $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            }
        }
    }

    // MARK: - 3. Appearance

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("外观与色板 (Appearance)").font(.subheadline.bold())
            Picker("色板模式", selection: Binding<Int>(
                get: {
                    if state.lyricsConfiguration.appearance.palette == nil { return 0 }
                    if state.lyricsConfiguration.appearance.palette == .dark { return 1 }
                    if state.lyricsConfiguration.appearance.palette == .light { return 2 }
                    return 3
                },
                set: { idx in
                    switch idx {
                    case 0: state.lyricsConfiguration.appearance.palette = nil
                    case 1: state.lyricsConfiguration.appearance.palette = .dark
                    case 2: state.lyricsConfiguration.appearance.palette = .light
                    default:
                        var custom = LyricsPalette.dark
                        custom.mainActive = LyricsColor(0.98, 0.85, 0.45)
                        custom.emphasisGlow = LyricsColor(0.98, 0.80, 0.35)
                        state.lyricsConfiguration.appearance.palette = custom
                    }
                }
            )) {
                Text("自动").tag(0)
                Text("深色").tag(1)
                Text("浅色").tag(2)
                Text("暖金").tag(3)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            labeledSlider("内容不透明度", value: configBinding.appearance.contentOpacity, range: 0.1...1.0, format: "%.2f")
            labeledSlider("非焦点行不透明度", value: configBinding.appearance.inactiveRowOpacity, range: 0.1...1.0, format: "%.2f")
        }
    }

    // MARK: - 7B. Interaction

    private var interactionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("交互 (Behavior.Interaction)").font(.subheadline.bold())
            optionalSlider(
                title: "浏览自动回位",
                value: configBinding.behavior.interaction.browseResumeDelay,
                defaultFallback: 4.0,
                range: 0.5...12.0,
                format: "%.1f s"
            )
            labeledSlider("指针移出延迟", value: configBinding.behavior.interaction.pointerExitDelay, range: 0...3.0, format: "%.2f s")
            Toggle("悬停背景 (macOS)", isOn: configBinding.behavior.interaction.showsHoverBackground)
        }
    }

    // MARK: - Advanced Sections

    private var advancedTimingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("启用提前量预处理", isOn: configBinding.behavior.timing.isLeadInEnabled)
            Picker("提前策略", selection: configBinding.behavior.timing.advanceStrategy) {
                ForEach(LyricsAdvanceStrategy.allCases, id: \.self) { s in
                    Text(s.rawValue).tag(s)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            labeledSlider("单曲偏移 (trackOffset)", value: configBinding.behavior.timing.trackOffset, range: -5...5, format: "%.2f s")
            labeledSlider("视觉提前 (visualAdvance)", value: configBinding.behavior.timing.visualAdvance, range: -2...2, format: "%.2f s")
            labeledSlider("点击跳转偏移 (seekOffset)", value: configBinding.behavior.timing.seekOffset, range: -2...2, format: "%.2f s")
            labeledSlider("近切换提前 (leadIn)", value: configBinding.behavior.timing.leadIn, range: 0...1.5, format: "%.2f s")
            labeledSlider("短间隙桥接 (bridgeShortGap)", value: configBinding.behavior.timing.bridgeShortGap, range: 0...3.5, format: "%.2f s")
            labeledSlider("词间前向预测", value: configBinding.behavior.timing.highlightAnticipation, range: 0...0.4, format: "%.2f s")
            Toggle("并行行保留完成高亮", isOn: configBinding.behavior.timing.preservesCompletedParallelHighlight)
        }
    }

    private var advancedCompositingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("渲染通道", selection: configBinding.appearance.compositing.renderPass) {
                ForEach(LyricsRenderPass.allCases, id: \.self) { pass in
                    Text(pass.rawValue).tag(pass)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            Toggle("不透明表面合成 (isOpaqueSurface)", isOn: configBinding.appearance.compositing.isOpaqueSurface)
            Toggle("隐藏活跃主行 (双层合成用)", isOn: configBinding.appearance.compositing.hidesActiveMainLine)

            Picker("图层混合 (macOS)", selection: configBinding.appearance.compositing.surfaceBlendMode) {
                ForEach(LyricsBlendMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
        }
    }

    private var performanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            labeledSlider("渲染倍率", value: configBinding.performance.renderScale, range: 0.35...1.0, format: "%.2f×")
            labeledSlider("视口外预渲染", value: configBinding.performance.overscan, range: 0...800, format: "%.0f pt")
            Picker("帧率上限", selection: configBinding.performance.fpsCap) {
                Text("原生 (0)").tag(0)
                Text("60 Hz").tag(60)
                Text("120 Hz").tag(120)
                Text("30 Hz").tag(30)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
        }
    }

    // MARK: - Control Helpers

    private func labeledSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.caption.monospacedDigit())
            }
            Slider(value: value, in: range)
                .controlSize(.small)
        }
    }

    private func optionalSlider(
        title: String,
        value: Binding<Double?>,
        defaultFallback: Double,
        range: ClosedRange<Double>,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let current = value.wrappedValue {
                    Text(String(format: format, current)).font(.caption.monospacedDigit())
                    Button("自动") { value.wrappedValue = nil }
                        .buttonStyle(.borderless)
                        .font(.caption2)
                } else {
                    Text("自动").font(.caption).foregroundStyle(.tertiary)
                    Button("自定义") { value.wrappedValue = defaultFallback }
                        .buttonStyle(.borderless)
                        .font(.caption2)
                }
            }
            if value.wrappedValue != nil {
                Slider(
                    value: Binding(
                        get: { value.wrappedValue ?? defaultFallback },
                        set: { value.wrappedValue = $0 }
                    ),
                    in: range
                )
                .controlSize(.small)
            }
        }
    }

    private func weightPicker(title: String, selection: Binding<LyricsFontWeight?>) -> some View {
        let choices: [(String, LyricsFontWeight?)] = [
            ("自动", nil), ("Light", .light), ("Regular", .regular),
            ("Medium", .medium), ("Semibold", .semibold), ("Bold", .bold), ("Heavy", .heavy)
        ]
        return HStack {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Picker("", selection: selection) {
                ForEach(choices.indices, id: \.self) { idx in
                    Text(choices[idx].0).tag(choices[idx].1)
                }
            }
            .labelsHidden()
            .controlSize(.small)
        }
    }
}
