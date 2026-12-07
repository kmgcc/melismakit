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
/// Layout matches native desktop settings ergonomics:
/// - Left label, middle native snapping slider with default marker dot, right scrubbable/editable number
/// - Borderless sliding-capsule selectors for multi-option controls
/// - Left-aligned label with right-aligned switch for toggles
/// - Independent top-right "恢复默认" capsule button on every section
struct LyricsInspectorView: View {
    @ObservedObject var state: PlaygroundState
    @Binding var showCodeSheet: Bool

    @State private var newPresetName = ""
    @State private var showJSONExporter = false
    @State private var showJSONImporter = false
    @State private var showAdvancedCompositing = false
    @State private var showAdvancedTiming = false
    @State private var showPerformance = false

    private let defaults = LyricsConfiguration()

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
                collapsibleSection(
                    title: "高级计时 (Timing)",
                    isExpanded: $showAdvancedTiming,
                    isModified: state.lyricsConfiguration.behavior.timing != defaults.behavior.timing,
                    onReset: {
                        state.lyricsConfiguration.behavior.timing = defaults.behavior.timing
                    }
                ) {
                    advancedTimingSection
                }
                Divider()
                collapsibleSection(
                    title: "高级合成 (Compositing)",
                    isExpanded: $showAdvancedCompositing,
                    isModified: state.lyricsConfiguration.appearance.compositing != defaults.appearance.compositing,
                    onReset: {
                        state.lyricsConfiguration.appearance.compositing = defaults.appearance.compositing
                    }
                ) {
                    advancedCompositingSection
                }
                Divider()
                collapsibleSection(
                    title: "性能预算 (Performance)",
                    isExpanded: $showPerformance,
                    isModified: state.lyricsConfiguration.performance != defaults.performance,
                    onReset: {
                        state.lyricsConfiguration.performance = defaults.performance
                    }
                ) {
                    performanceSection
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
            sectionHeader(
                "预设与配置导出",
                isModified: state.lyricsConfiguration != defaults
            ) {
                state.resetLyricsConfiguration()
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(CandidateComparisonPreset.allCases) { preset in
                    Button {
                        state.applyComparisonPreset(preset)
                    } label: {
                        Text(preset.rawValue)
                            .font(.caption)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                }
            }

            FlowLayout(spacing: 6, lineSpacing: 6) {
                Button("复制 Swift") { showCodeSheet = true }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                Button("导出 JSON") { showJSONExporter = true }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                Button("导入 JSON") { showJSONImporter = true }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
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
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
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
            sectionHeader(
                "排版 (Typography)",
                isModified: state.lyricsConfiguration.typography != defaults.typography
            ) {
                state.lyricsConfiguration.typography = defaults.typography
            }

            optionalSliderRow(
                title: "主字号",
                value: configBinding.typography.fontSize,
                defaultFallback: 36,
                range: 14...96,
                step: 1,
                fractionDigits: 0,
                unit: "pt"
            )
            optionalSliderRow(
                title: "副行字号",
                value: configBinding.typography.secondaryFontSize,
                defaultFallback: 20,
                range: 10...60,
                step: 1,
                fractionDigits: 0,
                unit: "pt"
            )

            weightPicker(title: "主字重", selection: configBinding.typography.fontWeight)
            weightPicker(title: "副字重", selection: configBinding.typography.secondaryFontWeight)

            labeledTextField("主字体", placeholder: "系统默认 (nil)", value: Binding(
                get: { state.lyricsConfiguration.typography.fontFamily ?? "" },
                set: { state.lyricsConfiguration.typography.fontFamily = $0.isEmpty ? nil : $0 }
            ))
            labeledTextField("CJK 字体", placeholder: "系统回退 (nil)", value: Binding(
                get: { state.lyricsConfiguration.typography.cjkFontFamily ?? "" },
                set: { state.lyricsConfiguration.typography.cjkFontFamily = $0.isEmpty ? nil : $0 }
            ))
            labeledTextField("副行字体", placeholder: "跟随主字体 (nil)", value: Binding(
                get: { state.lyricsConfiguration.typography.secondaryFontFamily ?? "" },
                set: { state.lyricsConfiguration.typography.secondaryFontFamily = $0.isEmpty ? nil : $0 }
            ))
        }
    }

    // MARK: - 2. Layout

    private var layoutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "布局 (Layout)",
                isModified: state.lyricsConfiguration.layout != defaults.layout
            ) {
                state.lyricsConfiguration.layout = defaults.layout
            }

            optionalSliderRow(
                title: "焦点位置",
                value: configBinding.layout.focusPosition,
                defaultFallback: 0.32,
                range: 0.05...0.85,
                step: 0.01,
                fractionDigits: 2,
                unit: ""
            )

            CapsulePickerRow(
                title: "焦点锚点",
                options: Array(LyricsFocusAnchor.allCases),
                selection: configBinding.layout.focusAnchor
            ) { $0.rawValue }

            SnapSliderRow(
                title: "焦点偏移",
                value: configBinding.layout.focusOffset,
                range: -120...120,
                defaultValue: defaults.layout.focusOffset,
                step: 1,
                fractionDigits: 0,
                unit: "pt"
            )

            optionalSliderRow(
                title: "水平边距",
                value: configBinding.layout.horizontalPadding,
                defaultFallback: 24,
                range: 0...120,
                step: 1,
                fractionDigits: 0,
                unit: "pt"
            )

            CapsulePickerRow(
                title: "折行策略",
                options: Array(LyricsLineWrapping.allCases),
                selection: configBinding.layout.lineWrapping
            ) { $0.rawValue }

            SnapSliderRow(
                title: "间奏点倍率",
                value: configBinding.layout.interludeDotScale,
                range: 0.5...2.5,
                defaultValue: defaults.layout.interludeDotScale,
                step: 0.05,
                fractionDigits: 2,
                unit: "×"
            )

            switchRow("隐藏已过去的行", isOn: configBinding.layout.hidesPassedLines)
            switchRow("伴唱始终后置", isOn: configBinding.layout.alwaysPostpositionsBackground)
        }
    }

    // MARK: - 4. Motion

    private var motionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "动效与弹簧 (Motion)",
                isModified: state.lyricsConfiguration.motion != defaults.motion
            ) {
                state.lyricsConfiguration.motion = defaults.motion
            }
            switchRow("启用弹簧动画", isOn: configBinding.motion.isSpringEnabled)
            SnapSliderRow(
                title: "弹簧时长",
                value: configBinding.motion.springDuration,
                range: 0.25...1.2,
                defaultValue: defaults.motion.springDuration,
                step: 0.01,
                fractionDigits: 2,
                unit: "s"
            )
            SnapSliderRow(
                title: "弹簧弹性",
                value: configBinding.motion.springBounce,
                range: -0.25...1.5,
                defaultValue: defaults.motion.springBounce,
                step: 0.01,
                fractionDigits: 2
            )
            switchRow("按行间隔动态缩放弹簧", isOn: configBinding.motion.dynamicSpringDuration)
            switchRow("间奏占据焦点槽位", isOn: configBinding.motion.focusesInterludeSlot)
            SnapSliderRow(
                title: "点击级联间隔",
                value: configBinding.motion.clickStagger,
                range: 0...0.15,
                defaultValue: defaults.motion.clickStagger,
                step: 0.005,
                fractionDigits: 3,
                unit: "s"
            )
            SnapSliderRow(
                title: "伴唱展开时长",
                value: configBinding.motion.backgroundTransition,
                range: 0.1...1.0,
                defaultValue: defaults.motion.backgroundTransition,
                step: 0.01,
                fractionDigits: 2,
                unit: "s"
            )
            SnapSliderRow(
                title: "退场淡出",
                value: configBinding.motion.exitFade,
                range: 0.05...1.0,
                defaultValue: defaults.motion.exitFade,
                step: 0.01,
                fractionDigits: 2,
                unit: "s"
            )
        }
    }

    // MARK: - 5. Effects

    private var effectsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "效果 (Effects)",
                isModified: state.lyricsConfiguration.effects != defaults.effects
            ) {
                state.lyricsConfiguration.effects = defaults.effects
            }

            CapsulePickerRow(
                title: "高亮模式",
                options: [LyricsHighlightMode.smooth, .discrete],
                selection: configBinding.effects.highlightMode
            ) { mode in
                mode == .smooth ? "Smooth 扫亮" : "Discrete 逐词"
            }

            switchRow("强制逐行计时", isOn: configBinding.effects.forcesLineTiming)
            SnapSliderRow(
                title: "扫亮柔化宽度",
                value: configBinding.effects.wordFadeWidth,
                range: 0.1...1.5,
                defaultValue: defaults.effects.wordFadeWidth,
                step: 0.01,
                fractionDigits: 2,
                unit: "×"
            )
            switchRow("景深模糊", isOn: configBinding.effects.isBlurEnabled)
            if state.lyricsConfiguration.effects.isBlurEnabled {
                SnapSliderRow(
                    title: "基础模糊",
                    value: configBinding.effects.blurRadius,
                    range: 0...10,
                    defaultValue: defaults.effects.blurRadius,
                    step: 0.05,
                    fractionDigits: 2,
                    unit: "pt"
                )
                SnapSliderRow(
                    title: "最大模糊",
                    value: configBinding.effects.maxBlurRadius,
                    range: 0...14,
                    defaultValue: defaults.effects.maxBlurRadius,
                    step: 0.1,
                    fractionDigits: 2,
                    unit: "pt"
                )
                SnapSliderRow(
                    title: "模糊过渡",
                    value: configBinding.effects.blurTransition,
                    range: 0.05...1.2,
                    defaultValue: defaults.effects.blurTransition,
                    step: 0.01,
                    fractionDigits: 2,
                    unit: "s"
                )
                switchRow("静止模糊烘焙 (macOS)", isOn: configBinding.effects.bakesSettledBlur)
            }
            switchRow("焦点缩放差异", isOn: configBinding.effects.isScaleEnabled)
            switchRow("长音节重音", isOn: configBinding.effects.isEmphasisEnabled)
            switchRow("重音辉光", isOn: configBinding.effects.isGlowEnabled)
            if state.lyricsConfiguration.effects.isGlowEnabled {
                SnapSliderRow(
                    title: "辉光半径倍率",
                    value: configBinding.effects.glowRadiusScale,
                    range: 0.2...2.5,
                    defaultValue: defaults.effects.glowRadiusScale,
                    step: 0.05,
                    fractionDigits: 2,
                    unit: "×"
                )
            }
        }
    }

    // MARK: - 7C. Outro

    private var outroSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "长尾奏自动隐藏 (Outro)",
                isModified: state.lyricsConfiguration.behavior.outro != defaults.behavior.outro
            ) {
                state.lyricsConfiguration.behavior.outro = defaults.behavior.outro
            }
            switchRow("启用长尾奏自动隐藏", isOn: configBinding.behavior.outro.autoHide)
            SnapSliderRow(
                title: "最小尾奏时长",
                value: configBinding.behavior.outro.minimumDuration,
                range: 2...30,
                defaultValue: defaults.behavior.outro.minimumDuration,
                step: 0.5,
                fractionDigits: 1,
                unit: "s"
            )
            SnapSliderRow(
                title: "末句保持延时",
                value: configBinding.behavior.outro.hideDelay,
                range: 0...8,
                defaultValue: defaults.behavior.outro.hideDelay,
                step: 0.1,
                fractionDigits: 1,
                unit: "s"
            )
            SnapSliderRow(
                title: "淡出时长",
                value: configBinding.behavior.outro.fadeDuration,
                range: 0.1...3.0,
                defaultValue: defaults.behavior.outro.fadeDuration,
                step: 0.05,
                fractionDigits: 2,
                unit: "s"
            )
        }
    }

    // MARK: - 6. Content

    private var contentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "内容与副行 (Content)",
                isModified: state.lyricsConfiguration.content != defaults.content
            ) {
                state.lyricsConfiguration.content = defaults.content
            }
            switchRow("显示翻译", isOn: configBinding.content.showsTranslation)
            switchRow("显示罗马音", isOn: configBinding.content.showsRomanization)
            switchRow("显示 Ruby 注音", isOn: configBinding.content.showsRuby)

            CapsulePickerRow(
                title: "敏感词过滤",
                options: Array(LyricsObscenityFilter.allCases),
                selection: configBinding.content.obscenityFilter
            ) { $0.rawValue }

            labeledTextField("优先译文语言", placeholder: "自动跟随系统 (nil)", value: Binding(
                get: { state.lyricsConfiguration.content.preferredTranslationLanguage ?? "" },
                set: { state.lyricsConfiguration.content.preferredTranslationLanguage = $0.isEmpty ? nil : $0 }
            ))
            labeledTextField("页脚文案", placeholder: "留空隐藏", value: Binding(
                get: { state.lyricsConfiguration.content.footerText ?? "" },
                set: { state.lyricsConfiguration.content.footerText = $0.isEmpty ? nil : $0 }
            ))
        }
    }

    // MARK: - 3. Appearance

    private var isAppearanceBaseModified: Bool {
        let current = state.lyricsConfiguration.appearance
        let base = defaults.appearance
        return current.palette != base.palette ||
            current.contentOpacity != base.contentOpacity ||
            current.inactiveRowOpacity != base.inactiveRowOpacity
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "外观与色板 (Appearance)",
                isModified: isAppearanceBaseModified
            ) {
                state.lyricsConfiguration.appearance.palette = defaults.appearance.palette
                state.lyricsConfiguration.appearance.contentOpacity = defaults.appearance.contentOpacity
                state.lyricsConfiguration.appearance.inactiveRowOpacity = defaults.appearance.inactiveRowOpacity
            }

            CapsulePickerRow(
                title: "色板模式",
                options: [0, 1, 2, 3],
                selection: Binding<Int>(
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
                )
            ) { idx in
                switch idx {
                case 0: return "自动"
                case 1: return "深色"
                case 2: return "浅色"
                default: return "暖金"
                }
            }

            SnapSliderRow(
                title: "内容不透明度",
                value: configBinding.appearance.contentOpacity,
                range: 0.1...1.0,
                defaultValue: defaults.appearance.contentOpacity,
                step: 0.01,
                fractionDigits: 2
            )
            SnapSliderRow(
                title: "非焦点行不透明度",
                value: configBinding.appearance.inactiveRowOpacity,
                range: 0.1...1.0,
                defaultValue: defaults.appearance.inactiveRowOpacity,
                step: 0.01,
                fractionDigits: 2
            )
        }
    }

    // MARK: - 7B. Interaction

    private var interactionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "交互 (Interaction)",
                isModified: state.lyricsConfiguration.behavior.interaction != defaults.behavior.interaction
            ) {
                state.lyricsConfiguration.behavior.interaction = defaults.behavior.interaction
            }
            optionalSliderRow(
                title: "浏览自动回位",
                value: configBinding.behavior.interaction.browseResumeDelay,
                defaultFallback: 4.0,
                range: 0.5...12.0,
                step: 0.5,
                fractionDigits: 1,
                unit: "s"
            )
            SnapSliderRow(
                title: "指针移出延迟",
                value: configBinding.behavior.interaction.pointerExitDelay,
                range: 0...3.0,
                defaultValue: defaults.behavior.interaction.pointerExitDelay,
                step: 0.05,
                fractionDigits: 2,
                unit: "s"
            )
            switchRow("悬停背景 (macOS)", isOn: configBinding.behavior.interaction.showsHoverBackground)
        }
    }

    // MARK: - Advanced Sections

    private var advancedTimingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            switchRow("启用提前量预处理", isOn: configBinding.behavior.timing.isLeadInEnabled)

            CapsulePickerRow(
                title: "提前策略",
                options: Array(LyricsAdvanceStrategy.allCases),
                selection: configBinding.behavior.timing.advanceStrategy
            ) { $0.rawValue }

            SnapSliderRow(
                title: "单曲偏移",
                value: configBinding.behavior.timing.trackOffset,
                range: -5...5,
                defaultValue: defaults.behavior.timing.trackOffset,
                step: 0.05,
                fractionDigits: 2,
                unit: "s"
            )
            SnapSliderRow(
                title: "视觉提前",
                value: configBinding.behavior.timing.visualAdvance,
                range: -2...2,
                defaultValue: defaults.behavior.timing.visualAdvance,
                step: 0.02,
                fractionDigits: 2,
                unit: "s"
            )
            SnapSliderRow(
                title: "点击跳转偏移",
                value: configBinding.behavior.timing.seekOffset,
                range: -2...2,
                defaultValue: defaults.behavior.timing.seekOffset,
                step: 0.02,
                fractionDigits: 2,
                unit: "s"
            )
            SnapSliderRow(
                title: "近切换提前",
                value: configBinding.behavior.timing.leadIn,
                range: 0...1.5,
                defaultValue: defaults.behavior.timing.leadIn,
                step: 0.02,
                fractionDigits: 2,
                unit: "s"
            )
            SnapSliderRow(
                title: "短间隙桥接",
                value: configBinding.behavior.timing.bridgeShortGap,
                range: 0...3.5,
                defaultValue: defaults.behavior.timing.bridgeShortGap,
                step: 0.05,
                fractionDigits: 2,
                unit: "s"
            )
            SnapSliderRow(
                title: "词间前向预测",
                value: configBinding.behavior.timing.highlightAnticipation,
                range: 0...0.4,
                defaultValue: defaults.behavior.timing.highlightAnticipation,
                step: 0.01,
                fractionDigits: 2,
                unit: "s"
            )
            switchRow("并行行保留完成高亮", isOn: configBinding.behavior.timing.preservesCompletedParallelHighlight)
        }
    }

    private var advancedCompositingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            CapsulePickerRow(
                title: "渲染通道",
                options: Array(LyricsRenderPass.allCases),
                selection: configBinding.appearance.compositing.renderPass
            ) { $0.rawValue }

            switchRow("不透明表面合成", isOn: configBinding.appearance.compositing.isOpaqueSurface)
            switchRow("隐藏活跃主行", isOn: configBinding.appearance.compositing.hidesActiveMainLine)

            CapsulePickerRow(
                title: "图层混合",
                options: Array(LyricsBlendMode.allCases),
                selection: configBinding.appearance.compositing.surfaceBlendMode
            ) { $0.rawValue }
        }
    }

    private var performanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SnapSliderRow(
                title: "渲染倍率",
                value: configBinding.performance.renderScale,
                range: 0.35...1.0,
                defaultValue: defaults.performance.renderScale,
                step: 0.05,
                fractionDigits: 2,
                unit: "×"
            )
            SnapSliderRow(
                title: "视口外预渲染",
                value: configBinding.performance.overscan,
                range: 0...800,
                defaultValue: defaults.performance.overscan,
                step: 10,
                fractionDigits: 0,
                unit: "pt"
            )

            CapsulePickerRow(
                title: "帧率上限",
                options: [0, 30, 60, 120],
                selection: configBinding.performance.fpsCap
            ) { cap in
                cap == 0 ? "原生" : "\(cap)"
            }
        }
    }

    // MARK: - Unified Control Helpers

    private func collapsibleSection<Content: View>(
        title: String,
        isExpanded: Binding<Bool>,
        isModified: Bool,
        onReset: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isExpanded.wrappedValue.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isExpanded.wrappedValue ? 90 : 0))
                            .frame(width: 12)
                        Text(title)
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button("恢复默认", action: onReset)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.mini)
                    .tint(isModified ? .accentColor : .secondary)
                    .disabled(!isModified)
            }

            if isExpanded.wrappedValue {
                content()
                    .padding(.top, 10)
            }
        }
    }

    private func sectionHeader(_ title: String, isModified: Bool, onReset: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline.bold())
                .lineLimit(1)
            Spacer(minLength: 4)
            Button("恢复默认", action: onReset)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.mini)
                .tint(isModified ? .accentColor : .secondary)
                .disabled(!isModified)
        }
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .frame(minHeight: 22)
    }

    private func labeledTextField(_ title: String, placeholder: String, value: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            TextField(placeholder, text: value)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 184)
        }
    }

    private func optionalSliderRow(
        title: String,
        value: Binding<Double?>,
        defaultFallback: Double,
        range: ClosedRange<Double>,
        step: Double,
        fractionDigits: Int,
        unit: String
    ) -> some View {
        Group {
            if value.wrappedValue != nil {
                HStack(spacing: 6) {
                    SnapSliderRow(
                        title: title,
                        value: Binding(
                            get: { value.wrappedValue ?? defaultFallback },
                            set: { value.wrappedValue = $0 }
                        ),
                        range: range,
                        defaultValue: defaultFallback,
                        step: step,
                        fractionDigits: fractionDigits,
                        unit: unit
                    )
                    Button {
                        value.wrappedValue = nil
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("切回自动")
                }
            } else {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Button("自动 · 点此自定义") {
                        value.wrappedValue = defaultFallback
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.mini)
                    .tint(.secondary)
                }
                .frame(minHeight: 24)
            }
        }
    }

    private func weightPicker(title: String, selection: Binding<LyricsFontWeight?>) -> some View {
        let choices: [(String, LyricsFontWeight?)] = [
            ("自动", nil), ("Light", .light), ("Regular", .regular),
            ("Medium", .medium), ("Semibold", .semibold), ("Bold", .bold), ("Heavy", .heavy)
        ]
        return HStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer()
            Picker("", selection: selection) {
                ForEach(choices.indices, id: \.self) { idx in
                    Text(choices[idx].0).tag(choices[idx].1)
                }
            }
            .labelsHidden()
            .controlSize(.small)
        }
        .frame(minHeight: 24)
    }
}
