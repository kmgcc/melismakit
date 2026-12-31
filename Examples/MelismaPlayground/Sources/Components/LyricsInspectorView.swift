@_spi(Playground) import MelismaKit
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
    @Bindable var state: PlaygroundState
    @Binding var showCodeSheet: Bool

    @State private var fontInspector = LyricsFontInspector()
    @State private var editingPalette = false
    @State private var newPresetName = ""
    @State private var exportDocument: LyricsConfigJSONDocument?
    @State private var showJSONExporter = false
    @State private var showJSONImporter = false
    @State private var showAdvancedTiming = false
    @State private var showPerformance = false
    @State private var customMediaDuration: Double = 70
    @State private var mediaDurationEnabled = true

    private let defaults = CandidateComparisonPreset.standard.configuration

    private var configBinding: Binding<LyricsConfiguration> {
        $state.lyricsConfiguration
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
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
                outroDebugSection
                Divider()
                contentSection
                Divider()
                appearanceSection
                Divider()
                compositingSection
                Divider()
                interactionSection
                Divider()
                collapsibleSection(
                    title: "高级时间轴",
                    icon: "clock.arrow.2.circlepath",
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
                    title: "渲染性能",
                    icon: "gauge.with.dots.needle.67percent",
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
        .onAppear {
            syncMediaDurationControl()
        }
        .onChange(of: state.documentRevision) { _, _ in
            syncMediaDurationControl()
        }
        .fileExporter(
            isPresented: $showJSONExporter,
            document: exportDocument,
            contentType: .json,
            defaultFilename: "MelismaLyricsConfig"
        ) { result in
            if case .failure(let err) = result {
                state.statusBanner = String(localized: "导出失败：\(err.localizedDescription)")
            } else {
                state.statusBanner = String(localized: "已导出 JSON 配置")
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
                icon: "bookmark",
                isModified: state.lyricsConfiguration != defaults
            ) {
                state.resetLyricsConfiguration()
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(CandidateComparisonPreset.allCases) { preset in
                    Button {
                        state.applyComparisonPreset(preset)
                    } label: {
                        Text(preset.localizedTitle)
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
                Button("导出 JSON") {
                    exportDocument = LyricsConfigJSONDocument(configuration: state.lyricsConfiguration)
                    showJSONExporter = true
                }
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
                                state.statusBanner = String(localized: "已载入预设「\(preset.name)」")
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

    // MARK: - 1. Typography (3 Roles: Main / Translation / Background)

    private var typographySection: some View {
        let config = state.lyricsConfiguration
        let type = config.typography
        let mainSize = type.fontSize ?? 36
        let english = fontInspector.familyName(for: "A", family: type.fontFamily, weight: config.resolvedFontWeight, size: mainSize)
        let chinese = fontInspector.familyName(for: "歌", family: type.cjkFontFamily ?? type.fontFamily,
                                           weight: config.resolvedFontWeight, size: mainSize)
        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                "排版",
                icon: "textformat",
                isModified: state.lyricsConfiguration.typography != defaults.typography
            ) {
                state.lyricsConfiguration.typography = defaults.typography
            }

            // Role 1: 主歌词（含对唱主行）
            VStack(alignment: .leading, spacing: 6) {
                typographyRoleHeader("主歌词", note: "含对唱主行")
                optionalSliderRow(
                    title: "字号",
                    automaticLabel: "自动",
                    value: configBinding.typography.fontSize,
                    defaultFallback: 36,
                    range: 14...96,
                    step: 1,
                    fractionDigits: 0,
                    unit: "pt"
                )
                weightRow(configBinding.typography.fontWeight, weight: config.resolvedFontWeight)
                labeledTextField("英文字体", placeholder: LyricsWeightRow.fontLabel(english), value: Binding(
                    get: {
                        let name = state.lyricsConfiguration.typography.fontFamily ?? ""
                        return name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : name
                    },
                    set: { state.lyricsConfiguration.typography.fontFamily = $0.isEmpty ? nil : $0 }
                ))
                labeledTextField("中文字体", placeholder: LyricsWeightRow.fontLabel(chinese), value: Binding(
                    get: { state.lyricsConfiguration.typography.cjkFontFamily ?? "" },
                    set: { state.lyricsConfiguration.typography.cjkFontFamily = $0.isEmpty ? nil : $0 }
                ))
            }

            // Role 2: 翻译歌词
            VStack(alignment: .leading, spacing: 6) {
                typographyRoleHeader("翻译歌词")
                optionalSliderRow(
                    title: "字号",
                    automaticLabel: "自动",
                    value: configBinding.typography.secondaryFontSize,
                    defaultFallback: 20,
                    range: 10...60,
                    step: 1,
                    fractionDigits: 0,
                    unit: "pt"
                )
                weightRow(configBinding.typography.secondaryFontWeight, weight: config.resolvedSecondaryFontWeight)
                labeledTextField("字体", placeholder: String(localized: "跟随主歌词"), value: Binding(
                    get: { state.lyricsConfiguration.typography.secondaryFontFamily ?? "" },
                    set: { state.lyricsConfiguration.typography.secondaryFontFamily = $0.isEmpty ? nil : $0 }
                ))
            }

            // Role 3: 背景歌词
            VStack(alignment: .leading, spacing: 6) {
                typographyRoleHeader("背景歌词")
                optionalSliderRow(
                    title: "字号",
                    automaticLabel: "自动",
                    value: configBinding.typography.backgroundFontSize,
                    defaultFallback: 25,
                    range: 10...64,
                    step: 1,
                    fractionDigits: 0,
                    unit: "pt"
                )
                weightRow(configBinding.typography.backgroundFontWeight, weight: config.resolvedBackgroundFontWeight)
                labeledTextField("字体", placeholder: String(localized: "跟随主歌词"), value: Binding(
                    get: { state.lyricsConfiguration.typography.backgroundFontFamily ?? "" },
                    set: { state.lyricsConfiguration.typography.backgroundFontFamily = $0.isEmpty ? nil : $0 }
                ))
            }
        }
    }

    private func typographyRoleHeader(_ title: LocalizedStringKey, note: LocalizedStringKey? = nil) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let note {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.top, 2)
    }

    // MARK: - 2. Layout

    private var layoutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "布局",
                icon: "rectangle.split.1x2",
                isModified: state.lyricsConfiguration.layout != defaults.layout
            ) {
                state.lyricsConfiguration.layout = defaults.layout
            }

            optionalSliderRow(
                title: "焦点位置",
                value: configBinding.layout.focusPosition,
                defaultFallback: 0.32,
                range: 0.0...1.0,
                step: 0.01,
                fractionDigits: 2,
                unit: "",
                info: "当前演唱行在视口中的纵向基准高度，0 为顶部、1 为底部。",
                onEditingChanged: { editing in
                    state.setFocusGuideDragging(editing)
                }
            )

            CapsulePickerRow(
                title: "焦点锚点",
                options: Array(LyricsFocusAnchor.allCases),
                selection: configBinding.layout.focusAnchor,
                info: "决定当前行的顶部、中线或底部对齐到焦点线。"
            ) { anchor in
                switch anchor {
                case .top: return String(localized: "顶部")
                case .center: return String(localized: "居中")
                case .bottom: return String(localized: "底部")
                }
            }
            .onChange(of: state.lyricsConfiguration.layout.focusAnchor) { _, _ in
                state.flashFocusGuide(duration: 2.0)
            }

            SnapSliderRow(
                title: "焦点偏移",
                value: configBinding.layout.focusOffset,
                range: -240...240,
                defaultValue: defaults.layout.focusOffset,
                step: 1,
                fractionDigits: 0,
                unit: "pt",
                info: "在焦点位置基础上微调纵向偏移，正值上移、负值下移。",
                onEditingChanged: { editing in
                    state.setFocusGuideDragging(editing)
                }
            )

            optionalSliderRow(
                title: "左右边距",
                value: configBinding.layout.horizontalPadding,
                defaultFallback: 24,
                range: 0...140,
                step: 1,
                fractionDigits: 0,
                unit: "pt"
            )

            CapsulePickerRow(
                title: "水平对齐",
                options: Array(LyricsHorizontalAlignment.allCases),
                selection: configBinding.layout.horizontalAlignment,
                info: "分别对齐每一行歌词、译文和音译。对唱保留原来的左右位置。"
            ) { alignment in
                switch alignment {
                case .left: return String(localized: "左对齐")
                case .center: return String(localized: "居中")
                case .right: return String(localized: "右对齐")
                }
            }

            CapsulePickerRow(
                title: "折行策略",
                options: Array(LyricsLineWrapping.allCases),
                selection: configBinding.layout.lineWrapping,
                info: "长句换行方式；自动模式窄屏自然折行、宽屏尽量均衡各行长度。"
            ) { wrapping in
                switch wrapping {
                case .automatic: return String(localized: "自动")
                case .natural: return String(localized: "自然")
                case .balanced: return String(localized: "均衡")
                }
            }

            SnapSliderRow(
                title: "间奏点缩放",
                value: configBinding.layout.interludeDotScale,
                range: 0.5...2.5,
                defaultValue: defaults.layout.interludeDotScale,
                step: 0.05,
                fractionDigits: 2,
                unit: "×"
            )

            switchRow("隐藏已唱行", isOn: configBinding.layout.hidesPassedLines)
            switchRow(
                "伴唱置于主行后",
                isOn: configBinding.layout.alwaysPostpositionsBackground,
                info: "始终把伴唱排在主歌词下方，即使伴唱实际开唱更早。"
            )
        }
    }

    // MARK: - 4. Motion

    private var motionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "动效与弹簧",
                icon: "waveform.path",
                isModified: state.lyricsConfiguration.motion != defaults.motion
            ) {
                state.lyricsConfiguration.motion = defaults.motion
            }
            switchRow("启用弹簧动画", isOn: configBinding.motion.isSpringEnabled)
            SnapSliderRow(
                title: "弹簧时长",
                value: configBinding.motion.springDuration,
                range: 0.2...1.5,
                defaultValue: defaults.motion.springDuration,
                step: 0.01,
                fractionDigits: 2,
                unit: "s"
            )
            SnapSliderRow(
                title: "弹簧弹性",
                value: configBinding.motion.springBounce,
                range: -0.25...2.5,
                defaultValue: defaults.motion.springBounce,
                step: 0.01,
                fractionDigits: 2,
                freeRange: -0.25...3.25
            )
            switchRow(
                "切行弹簧自适应",
                isOn: configBinding.motion.dynamicSpringDuration,
                info: "根据句间停顿和前后切行间隔调节时长与阻尼。连续短句会加快，逐字上浮、强调辉光和回落也会跟随节奏。"
            )
            CapsulePickerRow(
                title: "间奏布局",
                options: InterludeLayout.allCases,
                selection: configBinding.motion.interludeLayout,
                info: "下推后句：前句不动，三点从下方出现。上移前句：后句不动，三点占据前句的位置。紧凑跟随：三点最多占一行，后句跟着上移填补多余留白。"
            ) { $0.localizedTitle }
            SnapSliderRow(
                title: "跳转波浪间隔",
                value: configBinding.motion.clickStagger,
                range: 0...0.20,
                defaultValue: defaults.motion.clickStagger,
                step: 0.005,
                fractionDigits: 3,
                unit: "s",
                info: "点击跳转后各行依次启动滚动的错峰延迟，营造波浪层次感。"
            )
            SnapSliderRow(
                title: "伴唱过渡基准",
                value: configBinding.motion.backgroundTransition,
                range: 0.1...1.2,
                defaultValue: defaults.motion.backgroundTransition,
                step: 0.01,
                fractionDigits: 2,
                unit: "s",
                info: "展开用时为基准的 110%，主行更慢时跟随主行。收拢和淡出分别用基准的 85% 和 60%。"
            )
            SnapSliderRow(
                title: "退场淡出时长",
                value: configBinding.motion.exitFade,
                range: 0.05...1.2,
                defaultValue: defaults.motion.exitFade,
                step: 0.01,
                fractionDigits: 2,
                unit: "s"
            )
            SnapSliderRow(
                title: "淡出延迟",
                value: configBinding.motion.exitFadeDelay,
                range: 0...2,
                defaultValue: defaults.motion.exitFadeDelay,
                step: 0.01,
                fractionDigits: 2,
                unit: "s",
                info: "歌词开始退场后，等待多久再淡出高亮。"
            )
            SnapSliderRow(
                title: "模糊延迟",
                value: configBinding.motion.exitBlurDelay,
                range: 0...2,
                defaultValue: defaults.motion.exitBlurDelay,
                step: 0.01,
                fractionDigits: 2,
                unit: "s",
                info: "歌词开始退场后，等待多久再开始模糊。"
            )
        }
    }

    // MARK: - 5. Effects

    private func edgeFadeRow(_ title: LocalizedStringKey, value: Binding<Double>, reset: Double) -> some View {
        SnapSliderRow(
            title: title,
            value: Binding(get: { value.wrappedValue * 100 }, set: { value.wrappedValue = $0 / 100 }),
            range: 0...50, defaultValue: reset * 100, step: 1, fractionDigits: 0, unit: "%",
            info: "从歌词视图边缘向内逐渐恢复不透明度，范围按视图高度计算。设为 0 可关闭这一侧的羽化。"
        )
    }

    private var effectsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "效果",
                icon: "sparkles",
                isModified: state.lyricsConfiguration.effects != defaults.effects
            ) {
                state.lyricsConfiguration.effects = defaults.effects
            }

            edgeFadeRow("顶部羽化", value: configBinding.effects.topEdgeFadeFraction,
                        reset: defaults.effects.topEdgeFadeFraction)
            edgeFadeRow("底部羽化", value: configBinding.effects.bottomEdgeFadeFraction,
                        reset: defaults.effects.bottomEdgeFadeFraction)
            CapsulePickerRow(
                title: "高亮模式",
                options: [LyricsHighlightMode.smooth, .discrete],
                selection: configBinding.effects.highlightMode
            ) { mode in
                mode == .smooth ? String(localized: "平滑扫亮") : String(localized: "逐词点亮")
            }

            switchRow(
                "强制按行高亮",
                isOn: configBinding.effects.forcesLineTiming,
                info: "即使歌词含逐字时间戳，也按整行切换高亮，关闭逐词扫亮。"
            )
            SnapSliderRow(
                title: "扫亮过渡宽度",
                value: configBinding.effects.wordFadeWidth,
                range: 0.05...2.0,
                defaultValue: defaults.effects.wordFadeWidth,
                step: 0.01,
                fractionDigits: 2,
                unit: "×",
                info: "逐词扫亮边缘的渐变柔和宽度，数值越大明暗过渡越柔和。"
            )
            switchRow("景深模糊", isOn: configBinding.effects.isBlurEnabled)
            if state.lyricsConfiguration.effects.isBlurEnabled {
                switchRow("缓存稳定行", isOn: configBinding.effects.bakesSettledBlur,
                          info: "字形、位置、透明度和模糊半径保持不变时，复用该行的滤波结果。")
                SnapSliderRow(
                    title: "基础模糊半径",
                    value: configBinding.effects.blurRadius,
                    range: 0...24,
                    defaultValue: defaults.effects.blurRadius,
                    step: 0.05,
                    fractionDigits: 2,
                    unit: "pt",
                    info: "焦点行相邻一行的基准景深；越远的行在此基础上叠加逐行增量。"
                )
                SnapSliderRow(
                    title: "逐行模糊增量",
                    value: configBinding.effects.blurRowStep,
                    range: 0...6,
                    defaultValue: defaults.effects.blurRowStep,
                    step: 0.05,
                    fractionDigits: 2,
                    unit: "pt",
                    info: "每远离焦点一行增加的模糊半径，逐行递增形成向下的景深坡度。"
                )
                SnapSliderRow(
                    title: "最大模糊半径",
                    value: configBinding.effects.maxBlurRadius,
                    range: 0...48,
                    defaultValue: defaults.effects.maxBlurRadius,
                    step: 0.1,
                    fractionDigits: 2,
                    unit: "pt"
                )
                SnapSliderRow(
                    title: "模糊过渡时长",
                    value: configBinding.effects.blurTransition,
                    range: 0.05...1.2,
                    defaultValue: defaults.effects.blurTransition,
                    step: 0.01,
                    fractionDigits: 2,
                    unit: "s"
                )
            }
            switchRow(
                "非焦点行缩小",
                isOn: configBinding.effects.isInactiveRowScaleEnabled,
                info: "播放时把非焦点行按比例缩小，焦点行维持原始字号。"
            )
            if state.lyricsConfiguration.effects.isInactiveRowScaleEnabled {
                SnapSliderRow(
                    title: "缩小至",
                    value: configBinding.effects.inactiveRowScale,
                    range: 0.80...1.0,
                    defaultValue: defaults.effects.inactiveRowScale,
                    step: 0.01,
                    fractionDigits: 2,
                    unit: "×",
                    info: "非焦点行相对焦点行的大小，设为 1.00× 时两行同高。"
                )
            }
            switchRow(
                "长音强调",
                isOn: configBinding.effects.isEmphasisEnabled,
                info: "拖长音节演唱时自动轻微放大并上浮，突出抒情延音。"
            )
            if state.lyricsConfiguration.effects.isEmphasisEnabled {
                switchRow(
                    "按词块强调",
                    isOn: configBinding.effects.groupsEmphasisByWord,
                    info: "开启时，长音带动整个词块。关闭后，仅强调歌词文件中持续至少 1 秒的独立时间片，可精确到单字。"
                )
            }
            switchRow("强调辉光", isOn: configBinding.effects.isGlowEnabled)
            if state.lyricsConfiguration.effects.isGlowEnabled {
                GlowParameterRows(effects: configBinding.effects)
            }
        }
    }

    // MARK: - 7C. Outro

    private var outroSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "尾奏自动隐藏",
                icon: "moon.stars",
                isModified: state.lyricsConfiguration.behavior.outro != defaults.behavior.outro
                    || state.lyricsConfiguration.motion.outroExitDuration != defaults.motion.outroExitDuration
            ) {
                state.lyricsConfiguration.behavior.outro = defaults.behavior.outro
                state.lyricsConfiguration.motion.outroExitDuration = defaults.motion.outroExitDuration
            }
            switchRow("长尾奏自动隐藏", isOn: configBinding.behavior.outro.autoHide)
            SnapSliderRow(
                title: "最短尾奏时长",
                value: configBinding.behavior.outro.minimumDuration,
                range: 2...30,
                defaultValue: defaults.behavior.outro.minimumDuration,
                step: 0.5,
                fractionDigits: 1,
                unit: "s",
                info: "末句结束到曲终的纯器乐尾奏超过此时长时，才触发自动退场。"
            )
            SnapSliderRow(
                title: "末句停留时长",
                value: configBinding.behavior.outro.hideDelay,
                range: 0...6,
                defaultValue: defaults.behavior.outro.hideDelay,
                step: 0.1,
                fractionDigits: 1,
                unit: "s",
                info: "最后一句唱完后继续停留在屏幕上的时间，结束后开始退场。"
            )
            SnapSliderRow(
                title: "上移退场时长",
                value: configBinding.motion.outroExitDuration,
                range: 0.2...1.5,
                defaultValue: defaults.motion.outroExitDuration,
                step: 0.05,
                fractionDigits: 2,
                unit: "s",
                info: "尾奏隐藏时整组歌词向上移出画面的动画时长。"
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

    // MARK: - 7D. Outro Verification

    private var outroDebugSection: some View {
        let reliableEnd = state.currentDocument?.reliableLyricEndTime
        let lastKnown = state.currentDocument?.lastKnownLyricTime
        let outro = state.activeOutroState
        let hideDelay = state.lyricsConfiguration.behavior.outro.hideDelay

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                sectionIconBadge("timer")
                Text("尾奏验证")
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("同步时长") { syncMediaDurationControl() }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.mini)
                    .tint(.secondary)
                    .help("按当前文档重新对齐媒体时长控件")
            }

            if let anchor = reliableEnd ?? lastKnown {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    Button("末句前 5s") {
                        state.seek(to: max(0, anchor - 5), motion: .immediate)
                    }
                    Button("末句结束") {
                        state.seek(to: anchor, motion: .immediate)
                    }
                    Button("淡出起点") {
                        state.seek(to: anchor + hideDelay, motion: .immediate)
                    }
                    Button("尾奏中段") {
                        let dur = state.audioEngine.duration
                        let target = min(max(anchor + hideDelay + 4, (anchor + dur) * 0.5), dur - 0.5)
                        state.seek(to: max(0, target), motion: .immediate)
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.mini)
            }

            switchRow("自定义媒体时长", isOn: Binding(
                get: { mediaDurationEnabled },
                set: { enabled in
                    mediaDurationEnabled = enabled
                    state.updateMediaDurationLive(enabled ? customMediaDuration : nil)
                }
            ))

            if mediaDurationEnabled {
                SnapSliderRow(
                    title: "媒体时长",
                    value: Binding(
                        get: { customMediaDuration },
                        set: { newValue in
                            customMediaDuration = newValue
                            state.updateMediaDurationLive(newValue)
                        }
                    ),
                    range: 10...600,
                    defaultValue: mediaDurationDefault,
                    step: 1,
                    fractionDigits: 0,
                    unit: "s"
                )
            }

            FlowLayout(spacing: 6, lineSpacing: 6) {
                statusPill(
                    title: "reliableEnd",
                    value: reliableEnd.map { String(format: "%.1fs", $0) } ?? "nil",
                    tint: reliableEnd == nil ? .orange : .green
                )
                statusPill(
                    title: "phase",
                    value: outro.phase.rawValue,
                    tint: outro.phase == .outro ? .purple : .blue
                )
                statusPill(
                    title: "visibility",
                    value: outro.visibility.rawValue,
                    tint: outro.visibility == .hidden ? .pink : .secondary
                )
            }
        }
    }

    private var mediaDurationDefault: Double {
        min(max(state.lyricsController.mediaDuration ?? state.audioEngine.duration, 10), 600)
    }

    private func syncMediaDurationControl() {
        if let dur = state.lyricsController.mediaDuration {
            mediaDurationEnabled = true
            customMediaDuration = min(max(dur, 10), 600)
        } else {
            mediaDurationEnabled = false
            customMediaDuration = min(max(state.audioEngine.duration, 10), 600)
        }
    }

    private func statusPill(title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .foregroundStyle(.secondary)
            Text(value)
                .fontWeight(.semibold)
                .foregroundStyle(tint)
        }
        .font(.caption2.monospaced())
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(tint.opacity(0.12))
        .clipShape(Capsule())
    }

    // MARK: - 6. Content

    private var contentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "内容与副行",
                icon: "text.bubble",
                isModified: state.lyricsConfiguration.content != defaults.content
            ) {
                state.lyricsConfiguration.content = defaults.content
            }
            switchRow("显示翻译", isOn: configBinding.content.showsTranslation)
            switchRow("显示罗马音", isOn: configBinding.content.showsRomanization)
            switchRow("显示注音", isOn: configBinding.content.showsRuby)

            CapsulePickerRow(
                title: "敏感词过滤",
                options: Array(LyricsObscenityFilter.allCases),
                selection: configBinding.content.obscenityFilter
            ) { filter in
                switch filter {
                case .disabled: return String(localized: "关闭")
                case .full: return String(localized: "全部遮蔽")
                case .partial: return String(localized: "部分遮蔽")
                }
            }

            labeledTextField("优先译文语言", placeholder: String(localized: "跟随系统"), value: Binding(
                get: { state.lyricsConfiguration.content.preferredTranslationLanguage ?? "" },
                set: { state.lyricsConfiguration.content.preferredTranslationLanguage = $0.isEmpty ? nil : $0 }
            ))
            labeledTextField("页脚文案", placeholder: String(localized: "留空隐藏"), value: Binding(
                get: { state.lyricsConfiguration.content.footerText ?? "" },
                set: { state.lyricsConfiguration.content.footerText = $0.isEmpty ? nil : $0 }
            ))
        }
    }

    // MARK: - 3. Appearance

    private var effectiveBasePalette: LyricsPalette {
        state.stageBackdrop == .light ? .light : .dark
    }

    private var resolvedCurrentPalette: LyricsPalette {
        state.lyricsConfiguration.appearance.palette ?? effectiveBasePalette
    }

    private enum PaletteChoice: String, CaseIterable {
        case automatic = "自动", dark = "深色", light = "浅色", gold = "暖金", custom = "自定义"

        var localizedTitle: String {
            switch self {
            case .automatic: return String(localized: "自动")
            case .dark: return String(localized: "深色")
            case .light: return String(localized: "浅色")
            case .gold: return String(localized: "暖金")
            case .custom: return String(localized: "自定义")
            }
        }

        static let warmGold: LyricsPalette = {
            var palette = LyricsPalette.dark
            palette.mainActive = LyricsColor(0.98, 0.85, 0.45)
            palette.emphasisGlow = LyricsColor(0.98, 0.80, 0.35)
            return palette
        }()
    }

    private var paletteChoice: PaletteChoice {
        guard let palette = state.lyricsConfiguration.appearance.palette else { return .automatic }
        if editingPalette { return .custom }
        if palette == .dark { return .dark }
        if palette == .light { return .light }
        if palette == PaletteChoice.warmGold { return .gold }
        return .custom
    }

    private func selectPalette(_ choice: PaletteChoice) {
        editingPalette = choice == .custom
        switch choice {
        case .automatic: state.lyricsConfiguration.appearance.palette = nil
        case .dark: state.lyricsConfiguration.appearance.palette = .dark
        case .light: state.lyricsConfiguration.appearance.palette = .light
        case .gold: state.lyricsConfiguration.appearance.palette = PaletteChoice.warmGold
        case .custom: state.lyricsConfiguration.appearance.palette = resolvedCurrentPalette
        }
    }

    private func colorRow(_ label: LocalizedStringKey, _ key: WritableKeyPath<LyricsPalette, LyricsColor>) -> some View {
        ColorPicker(label, selection: Binding<CGColor>(
            get: {
                let c = resolvedCurrentPalette[keyPath: key]
                return CGColor(colorSpace: CGColorSpace(name: c.usesDisplayP3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB)!,
                               components: [c.red, c.green, c.blue, c.alpha])!
            },
            set: { color in
                let p3 = color.colorSpace?.name == CGColorSpace.displayP3
                guard let space = CGColorSpace(name: p3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB),
                      let rgb = color.converted(to: space, intent: .defaultIntent, options: nil),
                      let values = rgb.components, values.count == 4 else { return }
                updatePalette { palette in
                    let value = LyricsColor(values[0], values[1], values[2], alpha: values[3], displayP3: p3)
                    palette[keyPath: key] = value
                    if key == \.mainInactive { palette.lineTimingInactive = nil }
                    if key == \.secondary { palette.lineTimingSecondary = nil }
                }
            }
        ), supportsOpacity: true)
        .font(.caption)
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("外观与色板", icon: "paintpalette", isModified: paletteChoice != .automatic) {
                selectPalette(.automatic)
            }
            Text("配色方案").font(.caption)
            CapsuleSegmentedPicker(
                options: PaletteChoice.allCases,
                selection: Binding(get: { paletteChoice }, set: selectPalette),
                horizontalPadding: 3,
                expandsToFill: true
            ) { $0.localizedTitle }
            if paletteChoice == .custom {
                colorRow("主歌词高亮", \.mainActive)
                colorRow("主歌词未高亮", \.mainInactive)
                colorRow("翻译与音译", \.secondary)
                colorRow("伴唱高亮", \.backgroundKaraoke)
                colorRow("伴唱未高亮", \.backgroundInactive)
                colorRow("强调辉光", \.emphasisGlow)
                colorRow("页脚", \.footer)
            }
        }
    }

    // MARK: - 7B. Interaction

    private var interactionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "交互",
                icon: "hand.tap",
                isModified: state.lyricsConfiguration.behavior.interaction != defaults.behavior.interaction
            ) {
                state.lyricsConfiguration.behavior.interaction = defaults.behavior.interaction
            }
            optionalSliderRow(
                title: "手动滚动回位",
                value: configBinding.behavior.interaction.browseResumeDelay,
                defaultFallback: defaults.behavior.interaction.browseResumeDelay ?? 3.0,
                range: 0.5...12.0,
                step: 0.5,
                fractionDigits: 1,
                unit: "s"
            )
            SnapSliderRow(
                title: "光标移出恢复延迟",
                value: configBinding.behavior.interaction.pointerExitDelay,
                range: 0...3.0,
                defaultValue: defaults.behavior.interaction.pointerExitDelay,
                step: 0.05,
                fractionDigits: 2,
                unit: "s",
                info: "鼠标移出歌词区域后，延迟恢复非焦点行景深模糊的等待时间。"
            )
            switchRow("行悬停背景", isOn: configBinding.behavior.interaction.showsHoverBackground)
        }
    }

    // MARK: - Advanced Sections

    private var advancedTimingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            switchRow(
                "启用提前切行",
                isOn: configBinding.behavior.timing.isLeadInEnabled,
                info: "在下一句开唱前略微提前滚动到位，让视线先落在新歌词上。"
            )

            CapsulePickerRow(
                title: "切行策略",
                options: Array(LyricsAdvanceStrategy.allCases),
                selection: configBinding.behavior.timing.advanceStrategy,
                info: "自适应策略自动规避句间重叠；保守策略按固定规则向前提前。"
            ) { strategy in
                switch strategy {
                case .adaptive: return String(localized: "自适应")
                case .conservative: return String(localized: "保守")
                }
            }

            SnapSliderRow(
                title: "歌词整体偏移",
                value: configBinding.behavior.timing.trackOffset,
                range: -1...1,
                defaultValue: defaults.behavior.timing.trackOffset,
                step: 0.01,
                fractionDigits: 2,
                unit: "s",
                freeRange: -20...20,
                info: "切行和逐字高亮一起调整。正值延后，负值提前。不改变点击跳转落点。可直接输入 ±20 秒内的数值。"
            )
            SnapSliderRow(
                title: "逐字高亮提前量",
                value: configBinding.behavior.timing.highlightAdvance,
                range: -1...1,
                defaultValue: defaults.behavior.timing.highlightAdvance,
                step: 0.01,
                fractionDigits: 2,
                unit: "s",
                freeRange: -2...2,
                info: "只调整当前行从左到右的扫亮。正值提前，负值延后。不改切行、跳转、逐字上浮或整行高亮。可直接输入 ±2 秒内的数值。"
            )
            SnapSliderRow(
                title: "点击跳转偏移",
                value: configBinding.behavior.timing.seekOffset,
                range: -2...2,
                defaultValue: defaults.behavior.timing.seekOffset,
                step: 0.02,
                fractionDigits: 2,
                unit: "s",
                info: "仅在点击或长按歌词跳转时附加的时间微调，影响实际播放落点。"
            )
            SnapSliderRow(
                title: "紧邻切行提前",
                value: configBinding.behavior.timing.leadIn,
                range: 0...1.5,
                defaultValue: defaults.behavior.timing.leadIn,
                step: 0.02,
                fractionDigits: 2,
                unit: "s",
                info: "两句间隔很短时，提前切换焦点行的最大提前量。"
            )
            SnapSliderRow(
                title: "短空隙衔接",
                value: configBinding.behavior.timing.bridgeShortGap,
                range: 0...2.0,
                defaultValue: defaults.behavior.timing.bridgeShortGap,
                step: 0.05,
                fractionDigits: 2,
                unit: "s",
                info: "将短于该时长的句间空隙直接衔接起来，减少频繁失焦回落。"
            )
            SnapSliderRow(
                title: "词间高亮预判",
                value: configBinding.behavior.timing.highlightAnticipation,
                range: 0...0.4,
                defaultValue: defaults.behavior.timing.highlightAnticipation,
                step: 0.01,
                fractionDigits: 2,
                unit: "s",
                info: "在词与词的短暂间隙内平滑推进扫亮进度，让逐词流动更连贯。"
            )
            switchRow(
                "伴唱让位给下一句",
                isOn: configBinding.behavior.timing.backgroundYieldsToNextLine,
                info: "伴唱可在主句结束后继续，最迟在下一句进入焦点时退场。关闭后，伴唱可以延长本组焦点。"
            )
            switchRow(
                "并行句保留高亮",
                isOn: configBinding.behavior.timing.preservesCompletedParallelHighlight,
                info: "多行同时演唱时，先唱完的一行保持高亮直至整组并行句结束。"
            )
        }
    }

    // MARK: - 3B. Compositing & Blend Mode

    private func isDarkeningBlendMode(_ mode: LyricsBlendMode) -> Bool {
        switch mode {
        case .plusDarker, .multiply, .darken:
            return true
        default:
            return false
        }
    }

    private func isBrighteningBlendMode(_ mode: LyricsBlendMode) -> Bool {
        switch mode {
        case .plusLighter, .screen, .colorDodge, .lighten:
            return true
        default:
            return false
        }
    }

    private var surfaceBlendModeBinding: Binding<LyricsBlendMode> {
        Binding(
            get: { state.lyricsConfiguration.appearance.compositing.surfaceBlendMode },
            set: { newMode in
                let oldMode = state.lyricsConfiguration.appearance.compositing.surfaceBlendMode
                state.lyricsConfiguration.appearance.compositing.surfaceBlendMode = newMode

                // Switching to a darkening mode (e.g. Plus Darker) needs dark ink to be visible;
                // switch palette to `.light` automatically when current main ink is bright.
                guard paletteChoice != .custom else { return }
                if isDarkeningBlendMode(newMode) {
                    let c = resolvedCurrentPalette.mainActive
                    let lum = c.red * 0.2126 + c.green * 0.7152 + c.blue * 0.0722
                    if lum > 0.5 {
                        state.lyricsConfiguration.appearance.palette = .light
                    }
                } else if isDarkeningBlendMode(oldMode) && (isBrighteningBlendMode(newMode) || newMode == .normal) {
                    if state.lyricsConfiguration.appearance.palette == .light && state.stageBackdrop != .light {
                        state.lyricsConfiguration.appearance.palette = nil
                    }
                }
            }
        )
    }

    private func updatePalette(_ mutate: (inout LyricsPalette) -> Void) {
        var pal = state.lyricsConfiguration.appearance.palette ?? effectiveBasePalette
        mutate(&pal)
        state.lyricsConfiguration.appearance.palette = pal
    }

    private var isCompositingSectionModified: Bool {
        let a = state.lyricsConfiguration.appearance
        let base = defaults.appearance
        let currentPal = resolvedCurrentPalette
        let defaultPal = effectiveBasePalette
        let paletteAlphaModified =
            abs(currentPal.mainActive.alpha - defaultPal.mainActive.alpha) > 0.005 ||
            abs(currentPal.mainInactive.alpha - defaultPal.mainInactive.alpha) > 0.005 ||
            abs(currentPal.secondary.alpha - defaultPal.secondary.alpha) > 0.005
        return a.compositing != base.compositing ||
            a.contentOpacity != base.contentOpacity ||
            a.inactiveRowOpacity != base.inactiveRowOpacity ||
            paletteAlphaModified
    }

    private var compositingSection: some View {
        let currentPal = resolvedCurrentPalette
        let defaultPal = effectiveBasePalette

        return VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                "混合与合成",
                icon: "square.2.layers.3d.top.filled",
                isModified: isCompositingSectionModified
            ) {
                let wasDarkening = isDarkeningBlendMode(state.lyricsConfiguration.appearance.compositing.surfaceBlendMode)
                state.lyricsConfiguration.appearance.compositing = defaults.appearance.compositing
                state.lyricsConfiguration.appearance.contentOpacity = defaults.appearance.contentOpacity
                state.lyricsConfiguration.appearance.inactiveRowOpacity = defaults.appearance.inactiveRowOpacity
                if wasDarkening && state.stageBackdrop != .light && paletteChoice != .custom {
                    state.lyricsConfiguration.appearance.palette = nil
                } else if var pal = state.lyricsConfiguration.appearance.palette {
                    let ref = (pal.mainActive.red * 0.2126 + pal.mainActive.green * 0.7152 + pal.mainActive.blue * 0.0722) < 0.5
                        ? LyricsPalette.light
                        : LyricsPalette.dark
                    pal.mainActive.alpha = ref.mainActive.alpha
                    pal.mainInactive.alpha = ref.mainInactive.alpha
                    pal.secondary.alpha = ref.secondary.alpha
                    state.lyricsConfiguration.appearance.palette = pal
                }
            }

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("混合模式")
                        .font(.caption)
                        .foregroundStyle(.primary)
                    ParameterInfoBadge(text: "歌词图层与背景的叠色方式；Plus Lighter 适合深色/彩色背景提亮发光，Plus Darker 等加深模式会自动切至浅色黑字以压色。")
                }
                Spacer()
                Picker("", selection: surfaceBlendModeBinding) {
                    ForEach(LyricsBlendMode.allCases, id: \.self) { mode in
                        Text(blendModeDisplayName(mode)).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 176)
            }
            .frame(minHeight: 24)

            SnapSliderRow(
                title: "整体不透明度",
                value: configBinding.appearance.contentOpacity,
                range: 0.1...1.0,
                defaultValue: defaults.appearance.contentOpacity,
                step: 0.01,
                fractionDigits: 2
            )

            SnapSliderRow(
                title: "主行高亮 (Highlight)",
                value: Binding(
                    get: { currentPal.mainActive.alpha },
                    set: { newAlpha in updatePalette { $0.mainActive.alpha = newAlpha } }
                ),
                range: 0.0...1.0,
                defaultValue: defaultPal.mainActive.alpha,
                step: 0.01,
                fractionDigits: 2
            )

            SnapSliderRow(
                title: "主行底字 (Base)",
                value: Binding(
                    get: { currentPal.mainInactive.alpha },
                    set: { newAlpha in updatePalette { $0.mainInactive.alpha = newAlpha } }
                ),
                range: 0.0...1.0,
                defaultValue: defaultPal.mainInactive.alpha,
                step: 0.01,
                fractionDigits: 2
            )

            SnapSliderRow(
                title: "翻译不透明度",
                value: Binding(
                    get: { currentPal.secondary.alpha },
                    set: { newAlpha in updatePalette { $0.secondary.alpha = newAlpha } }
                ),
                range: 0.0...1.0,
                defaultValue: defaultPal.secondary.alpha,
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

            switchRow(
                "不透明底面模式",
                isOn: configBinding.appearance.compositing.isOpaqueSurface,
                info: "在纯色不透明背景上启用，改用前景色透明度过渡以保证文字清晰。"
            )

            CapsulePickerRow(
                title: "渲染通道",
                options: Array(LyricsRenderPass.allCases),
                selection: configBinding.appearance.compositing.renderPass,
                info: "双层合成时选择输出全部、仅底层歌词或仅高亮层，供外部叠层使用。"
            ) { pass in
                switch pass {
                case .all: return String(localized: "全部")
                case .base: return String(localized: "底层")
                case .highlight: return String(localized: "高亮层")
                }
            }

        }
    }

    private func blendModeDisplayName(_ mode: LyricsBlendMode) -> String {
        switch mode {
        case .normal: return String(localized: "Normal（正常）")
        case .plusLighter: return String(localized: "Plus Lighter（提亮叠色）")
        case .plusDarker: return String(localized: "Plus Darker（压暗叠色）")
        case .screen: return String(localized: "Screen（滤色）")
        case .overlay: return String(localized: "Overlay（叠加）")
        case .lighten: return String(localized: "Lighten（变亮）")
        case .darken: return String(localized: "Darken（变暗）")
        case .multiply: return String(localized: "Multiply（正片叠底）")
        case .colorDodge: return String(localized: "Color Dodge（颜色减淡）")
        case .saturation: return String(localized: "Saturation（饱和度）")
        }
    }

    private var performanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SnapSliderRow(
                title: "渲染缩放",
                value: configBinding.performance.renderScale,
                range: 0.35...1.0,
                defaultValue: defaults.performance.renderScale,
                step: 0.05,
                fractionDigits: 2,
                unit: "×",
                info: "相对于屏幕原生分辨率的文字光栅化比例，调低可省电但文字略虚。"
            )
            SnapSliderRow(
                title: "视口外预渲染",
                value: configBinding.performance.overscan,
                range: 0...600,
                defaultValue: defaults.performance.overscan,
                step: 10,
                fractionDigits: 0,
                unit: "pt",
                info: "在画面上、下各提前准备这段距离内的歌词。快速滚动时若文字出现得晚，可适当调高。数值越大，每帧处理的行越多。"
            )

            CapsulePickerRow(
                title: "帧率上限",
                options: [0, 30, 60, 120],
                selection: configBinding.performance.fpsCap
            ) { cap in
                cap == 0 ? String(localized: "原生") : "\(cap)"
            }
        }
    }

    // MARK: - Unified Control Helpers

    private func collapsibleSection<Content: View>(
        title: LocalizedStringKey,
        icon: String,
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
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isExpanded.wrappedValue ? 90 : 0))
                            .frame(width: 11)
                        sectionIconBadge(icon)
                        Text(title)
                            .font(.system(size: 14, weight: .bold))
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

    private func sectionHeader(_ title: LocalizedStringKey, icon: String, isModified: Bool, onReset: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            sectionIconBadge(icon)
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button("恢复默认", action: onReset)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.mini)
                .tint(isModified ? .accentColor : .secondary)
                .disabled(!isModified)
        }
        .padding(.bottom, 2)
    }

    private func sectionIconBadge(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .frame(width: 24, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.accentColor.opacity(0.14))
            )
    }

    private func switchRow(_ title: LocalizedStringKey, isOn: Binding<Bool>, info: LocalizedStringKey? = nil) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let info {
                    ParameterInfoBadge(text: info)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .frame(minHeight: 22)
    }

    private func labeledTextField(_ title: LocalizedStringKey, placeholder: String, value: Binding<String>) -> some View {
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
        title: LocalizedStringKey,
        automaticLabel: LocalizedStringKey? = nil,
        value: Binding<Double?>,
        defaultFallback: Double,
        range: ClosedRange<Double>,
        step: Double,
        fractionDigits: Int,
        unit: String,
        info: LocalizedStringKey? = nil,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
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
                        unit: unit,
                        info: info,
                        onEditingChanged: onEditingChanged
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
                    HStack(spacing: 4) {
                        Text(title)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let info {
                            ParameterInfoBadge(text: info)
                        }
                    }
                    Spacer(minLength: 8)
                    if let automaticLabel {
                        Text(automaticLabel).font(.caption).foregroundStyle(.secondary)
                    }
                    Button("自定义") {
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

    private func weightRow(_ selection: Binding<LyricsFontWeight?>, weight: LyricsFontWeight) -> some View {
        LyricsWeightRow(value: Binding(
            get: { weight.resolvedCSSWeight },
            set: { selection.wrappedValue = .css($0) }
        ))
    }
}

private struct LyricsWeightRow: View {
    @Binding var value: Double

    private static let labels = ["Thin", "Extra Light", "Light", "Regular", "Medium",
                                 "Semibold", "Bold", "Heavy", "Black"]
    private static let stops = (1...9).map { Double($0 * 100) }

    static func fontLabel(_ family: String) -> String {
        let name: String
        switch family {
        case ".AppleSystemUIFont", ".SF NS", ".SF UI Text", ".SF UI Display": name = "SF Pro"
        case ".PingFang UI SC": name = String(localized: "苹方 UI SC")
        default: name = family
        }
        return name
    }

    private var sliderValue: Binding<Double> {
        Binding(get: { value }, set: { proposed in
            let nearest = (proposed / 100).rounded() * 100
            value = abs(proposed - nearest) <= 14 ? nearest : proposed.rounded()
        })
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("字重").font(.caption)
                Text(Self.stops.firstIndex(of: value).map { Self.labels[$0] } ?? String(localized: "自定义"))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: SnapSliderRow.labelWidth, alignment: .leading)
            Slider(value: sliderValue, in: 100...900)
                .controlSize(.small)
                .frame(minWidth: SnapSliderRow.minimumSliderWidth, maxWidth: .infinity)
                .accessibilityLabel("字重")
                .overlay {
                    GeometryReader { geometry in
                        let inset = geometry.size.height / 2
                        let width = max(0, geometry.size.width - 2 * inset)
                        ForEach(Self.stops, id: \.self) { stop in
                            Circle()
                                .fill(Color.gray.opacity(0.55))
                                .frame(width: 3, height: 3)
                                .position(x: inset + width * (stop - 100) / 800, y: inset)
                        }
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            PlaygroundScrubbableNumberField(value: $value, range: 100...900, step: 1,
                                            fractionDigits: 0, pointsPerUnit: 1)
                .frame(width: SnapSliderRow.valueWidth).accessibilityLabel("精确字重")
        }
        .frame(minHeight: 24)
    }
}

struct GlowParameterRows: View {
    @Binding var effects: LyricsConfiguration.Effects
    private let defaults = CandidateComparisonPreset.standard.configuration.effects

    var body: some View {
        VStack(spacing: 10) {
            GlowCurvePreview(exposure: effects.glowExposure, radius: effects.glowRadiusScale).equatable()
            SnapSliderRow(title: "发光强度", value: $effects.glowExposure, range: 0...6,
                          defaultValue: defaults.glowExposure, step: 0.05, fractionDigits: 2, unit: "×")
            SnapSliderRow(title: "扩散", value: $effects.glowRadiusScale, range: 0...3,
                          defaultValue: defaults.glowRadiusScale, step: 0.05, fractionDigits: 2, unit: "×",
                          info: "向左收紧笔画周围的光，向右让光晕更柔和、延伸更远。0 关闭辉光。")
        }
    }
}

private struct GlowCurvePreview: View, Equatable {
    let exposure: Double
    let radius: Double

    var body: some View {
        var config = LyricsConfiguration()
        config.effects.glowExposure = exposure
        config.effects.glowRadiusScale = radius
        let samples = (0...160).map { index in
            config.glowIntensity(atDistance: expm1(log(201.0) * Double(index) / 160))
        }
        return VStack(alignment: .leading, spacing: 5) {
            Text("光强随距离衰减 · 对数刻度")
                .font(.caption).foregroundStyle(.secondary)
            Canvas { context, size in
                let width = max(1, size.width - 36)
                let height = max(1, size.height - 24)
                var grid = Path()
                for distance in [0, 2, 10, 50, 200] {
                    let x = 12 + width * log1p(Double(distance)) / log(201.0)
                    grid.move(to: CGPoint(x: x, y: 4))
                    grid.addLine(to: CGPoint(x: x, y: height + 4))
                    let label = distance == 200 ? "200 pt" : String(distance)
                    context.draw(Text(label).font(.caption2).foregroundColor(.secondary),
                                 at: CGPoint(x: x, y: height + 14))
                }
                context.stroke(grid, with: .color(.secondary.opacity(0.2)), lineWidth: 1)
                var curve = Path()
                for (index, intensity) in samples.enumerated() {
                    let level = log1p(10000 * intensity) / log(60001.0)
                    let point = CGPoint(x: 12 + width * Double(index) / 160, y: 4 + height * (1 - level))
                    if index == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
                }
                context.stroke(curve, with: .color(.accentColor), lineWidth: 2)
            }
            .frame(height: 85)
        }
        .padding(8)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .help("单个光源的目标曲线。实际亮度还会受到笔画形状、光量归一化和背景亮度的影响。")
    }
}

private enum InterludeLayout: String, CaseIterable {
    case pushDown = "下推后句"
    case moveUp = "上移前句"
    case compact = "紧凑跟随"

    var localizedTitle: String {
        switch self {
        case .pushDown: return String(localized: "下推后句")
        case .moveUp: return String(localized: "上移前句")
        case .compact: return String(localized: "紧凑跟随")
        }
    }
}

private extension LyricsConfiguration.Motion {
    var interludeLayout: InterludeLayout {
        get {
            guard focusesInterludeSlot else { return .pushDown }
            return compactsInterludeSlot ? .compact : .moveUp
        }
        set {
            focusesInterludeSlot = newValue != .pushDown
            compactsInterludeSlot = newValue == .compact
        }
    }
}
