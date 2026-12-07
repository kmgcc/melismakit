#if os(macOS)
import AppKit
import AVFoundation
import MelismaBackground
import MelismaKit
import QuartzCore
import OSLog
import UniformTypeIdentifiers

@MainActor final class DemoController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private enum Sample: Int, CaseIterable {
        case library, motion, glow, duetRuby, chorus
        var title: String {
            switch self {
            case .library: return "Library song"
            case .motion: return "Lantern Street — word timing"
            case .glow: return "Slow Fire — glow & emphasis"
            case .duetRuby: return "星降る夜 — duet & ruby"
            case .chorus: return "We Rise — background vocals"
            }
        }
        var resourceName: String {
            switch self {
            case .library: return "song.ttml"
            case .motion: return "complex.ttml"
            case .glow: return "glow-showcase.ttml"
            case .duetRuby: return "duet-ruby.ttml"
            case .chorus: return "chorus-background.ttml"
            }
        }
        var usesAudio: Bool { self == .library }
    }

    private enum BackdropArtworkPreset: Int, CaseIterable {
        case sunsetNeon
        case oceanAurora
        case crimsonVelvet
        case snowWhite

        var title: String {
            switch self {
            case .sunsetNeon: return "Sunset Neon"
            case .oceanAurora: return "Ocean Aurora"
            case .crimsonVelvet: return "Crimson Velvet"
            case .snowWhite: return "Snow White (Legibility)"
            }
        }
    }

    private var window: NSWindow!
    private let backdropView = FluidBackdropView(frame: .zero)
    private let fluidBackdropToggle = NSButton(checkboxWithTitle: "Fluid backdrop", target: nil, action: nil)
    private let artworkPresetPopup = NSPopUpButton()
    private let simulateBeatToggle = NSButton(checkboxWithTitle: "Simulate beat", target: nil, action: nil)
    private var beatTimer: Timer?
    private let lyrics = LyricsView(frame:.zero)
    private let play = NSButton(title:"Play",target:nil,action:nil)
    private let slider = NSSlider(value:0,minValue:0,maxValue:70,target:nil,action:nil)
    private let status = NSTextField(labelWithString:""), clockLabel = NSTextField(labelWithString:"0:00.0 / 1:10.0")
    private let titleLabel = NSTextField(labelWithString:"MelismaKit")
    private var player: AVAudioPlayer?
    private var clock = LyricsClock()
    private var timer: Timer?
    private var frameCosts: [Double] = [], frameIntervals: [Double] = []
    private var lastFrameHost: Double?, measurementStart: Double?
    private var performanceOutput: String?
    private var measurementDuration = 12.0
    private var duration = 70.0
    private var mediaURL: URL?
    private let samplePopup = NSPopUpButton()
    private let libraryPopup = NSPopUpButton()
    private var librarySongs: [DemoLibrarySong] = []
    private var catalogTask: Task<Void, Never>?
    private var selectedSample: Sample = .motion
    private let logger = Logger(subsystem:"org.example.MelismaKitDemo",category:"demo")
    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:790,height:830),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.title = "MelismaKit Demo"; window.minSize = NSSize(width:380,height:420); window.delegate = self
        window.backgroundColor = NSColor(srgbRed:0.055,green:0.075,blue:0.12,alpha:1)
        window.appearance = NSAppearance(named:.darkAqua)
        let root = NSView(); window.contentView = root
        let controls = NSStackView(); controls.orientation = .vertical; controls.spacing = 9; controls.alignment = .leading
        let row = NSStackView(); row.orientation = .horizontal; row.spacing = 10
        play.target = self; play.action = #selector(toggle)
        row.addArrangedSubview(play)
        for (title,action) in [("−5s",#selector(back)),("+5s",#selector(forward)),("Follow",#selector(follow)),("Open TTML…",#selector(openTTML)),("Audio…",#selector(openAudio))] {
            row.addArrangedSubview(NSButton(title:title,target:self,action:action))
        }
        let profile = NSPopUpButton(); profile.addItems(withTitles:["Compatibility profile","Official upstream"]); profile.target = self; profile.action = #selector(changeProfile(_:)); row.addArrangedSubview(profile)
        controls.addArrangedSubview(row)
        let timing = NSStackView(views:[clockLabel,slider]); timing.orientation = .horizontal
        slider.target = self; slider.action = #selector(scrub); slider.isContinuous = true; controls.addArrangedSubview(timing)
        let options = NSStackView(); options.orientation = .horizontal; options.spacing = 10
        for (i,name) in ["Emphasis","Glow","Translation","Ruby","Blur"].enumerated() {
            let button = NSButton(checkboxWithTitle:name,target:self,action:#selector(option(_:))); button.tag = i; button.state = .on; options.addArrangedSubview(button)
        }
        let font = NSSlider(value:38,minValue:20,maxValue:70,target:self,action:#selector(fontSize(_:))); font.toolTip = "Font size"; options.addArrangedSubview(font)
        controls.addArrangedSubview(options)
        let glowRow = NSStackView(); glowRow.orientation = .horizontal; glowRow.spacing = 8
        glowRow.addArrangedSubview(NSTextField(labelWithString:"Glow radius"))
        let glowSlider = NSSlider(value:1,minValue:0.5,maxValue:3,target:self,action:#selector(glowRadius(_:))); glowSlider.toolTip = "AMLL glow radius scale"; glowSlider.widthAnchor.constraint(equalToConstant:190).isActive = true; glowRow.addArrangedSubview(glowSlider)
        glowRow.addArrangedSubview(NSTextField(labelWithString:"0.5×  —  3×"))
        controls.addArrangedSubview(glowRow); controls.addArrangedSubview(status)
        let interludeRow = NSStackView(); interludeRow.orientation = .horizontal; interludeRow.spacing = 8
        interludeRow.addArrangedSubview(NSTextField(labelWithString:"Interlude dots"))
        let interludeSlider = NSSlider(value:1,minValue:0.5,maxValue:2.5,target:self,action:#selector(interludeDotScale(_:)))
        interludeSlider.toolTip = "Interlude dot size"; interludeSlider.widthAnchor.constraint(equalToConstant:190).isActive = true
        interludeRow.addArrangedSubview(interludeSlider); interludeRow.addArrangedSubview(NSTextField(labelWithString:"0.5×  —  2.5×"))
        controls.addArrangedSubview(interludeRow)
        let styles = NSStackView(); styles.orientation = .horizontal; styles.spacing = 10
        let style = NSPopUpButton(); style.addItems(withTitles: ["Default (Transparent)", "Opaque Dark", "Opaque Light", "Plus Lighter", "Plus Darker"]); style.target = self; style.action = #selector(changeSurface(_:)); styles.addArrangedSubview(style)
        let mode = NSPopUpButton(); mode.addItems(withTitles:["Smooth words","Discrete words","Line timing only"]); mode.target = self; mode.action = #selector(changeMode(_:)); styles.addArrangedSubview(mode)
        controls.insertArrangedSubview(styles,at:3)
        let samples = NSStackView(); samples.orientation = .horizontal; samples.spacing = 8
        samples.addArrangedSubview(NSTextField(labelWithString:"Sample"))
        samplePopup.addItems(withTitles:Sample.allCases.map(\.title)); samplePopup.target = self; samplePopup.action = #selector(changeSample(_:)); samples.addArrangedSubview(samplePopup)
        controls.insertArrangedSubview(samples,at:3)
        let library = NSStackView(); library.orientation = .horizontal; library.spacing = 8
        library.addArrangedSubview(NSTextField(labelWithString:"Library songs"))
        libraryPopup.addItem(withTitle:"Scanning lyric directories…"); libraryPopup.isEnabled = false; libraryPopup.target = self; libraryPopup.action = #selector(changeLibrarySong(_:)); library.addArrangedSubview(libraryPopup)
        controls.insertArrangedSubview(library,at:4)
        let blends = NSStackView(); blends.orientation = .horizontal; blends.spacing = 8
        for (tag,title) in ["Inactive", "Current", "Highlight"].enumerated() {
            blends.addArrangedSubview(NSTextField(labelWithString:title))
            let popup = NSPopUpButton(); popup.tag = tag
            popup.addItems(withTitles:["normal","plusLighter","plusDarker"])
            popup.target = self; popup.action = #selector(changeChannelBlend(_:))
            blends.addArrangedSubview(popup)
        }
        lyrics.configuration.appearance.compositing.channelBlend = .init(inactive: .normal, current: .normal, highlight: .normal)
        controls.addArrangedSubview(blends)
        let blendTest = NSButton(checkboxWithTitle:"Colored blend test",target:self,action:#selector(toggleBlendTest(_:)))
        controls.addArrangedSubview(blendTest)

        let backdropRow = NSStackView(); backdropRow.orientation = .horizontal; backdropRow.spacing = 8
        fluidBackdropToggle.target = self; fluidBackdropToggle.action = #selector(toggleFluidBackdrop(_:)); fluidBackdropToggle.state = .on
        backdropRow.addArrangedSubview(fluidBackdropToggle)
        artworkPresetPopup.addItems(withTitles: BackdropArtworkPreset.allCases.map(\.title))
        artworkPresetPopup.target = self; artworkPresetPopup.action = #selector(changeBackdropArtwork(_:))
        backdropRow.addArrangedSubview(artworkPresetPopup)
        backdropRow.addArrangedSubview(NSButton(title: "Open Artwork…", target: self, action: #selector(openArtwork)))
        simulateBeatToggle.target = self; simulateBeatToggle.action = #selector(toggleSimulateBeat(_:)); simulateBeatToggle.state = .on
        backdropRow.addArrangedSubview(simulateBeatToggle)
        controls.addArrangedSubview(backdropRow)

        let controlsCard = NSView()
        controlsCard.wantsLayer = true
        controlsCard.layer?.backgroundColor = NSColor(srgbRed: 0.05, green: 0.06, blue: 0.09, alpha: 0.72).cgColor
        controlsCard.layer?.cornerRadius = 12
        controlsCard.translatesAutoresizingMaskIntoConstraints = false
        controls.translatesAutoresizingMaskIntoConstraints = false
        controlsCard.addSubview(controls)

        backdropView.translatesAutoresizingMaskIntoConstraints = false
        backdropView.configuration = .standard
        backdropView.isPlaying = false
        backdropView.setArtwork(makeProceduralArtwork(for: .sunsetNeon), animated: false)
        root.addSubview(backdropView)

        lyrics.configuration.appearance.backdropColor = nil

        for view in [titleLabel, lyrics, controlsCard] { view.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(view) }
        titleLabel.font = .systemFont(ofSize:14,weight:.semibold); titleLabel.lineBreakMode = .byTruncatingTail
        status.font = .monospacedSystemFont(ofSize:10,weight:.regular); status.textColor = .secondaryLabelColor
        clockLabel.font = .monospacedDigitSystemFont(ofSize:12,weight:.regular)
        NSLayoutConstraint.activate([
            backdropView.topAnchor.constraint(equalTo: root.topAnchor),
            backdropView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            backdropView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            titleLabel.topAnchor.constraint(equalTo:root.topAnchor,constant:12),titleLabel.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:20),titleLabel.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-20),
            lyrics.topAnchor.constraint(equalTo:titleLabel.bottomAnchor,constant:5),lyrics.leadingAnchor.constraint(equalTo:root.leadingAnchor),lyrics.trailingAnchor.constraint(equalTo:root.trailingAnchor),lyrics.bottomAnchor.constraint(equalTo:controlsCard.topAnchor,constant:-10),
            controlsCard.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:14),controlsCard.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-14),controlsCard.bottomAnchor.constraint(equalTo:root.bottomAnchor,constant:-14),
            controls.topAnchor.constraint(equalTo:controlsCard.topAnchor,constant:10),controls.leadingAnchor.constraint(equalTo:controlsCard.leadingAnchor,constant:12),controls.trailingAnchor.constraint(equalTo:controlsCard.trailingAnchor,constant:-12),controls.bottomAnchor.constraint(equalTo:controlsCard.bottomAnchor,constant:-10),
            timing.widthAnchor.constraint(equalTo:controls.widthAnchor),slider.widthAnchor.constraint(greaterThanOrEqualToConstant:120)
        ])
        lyrics.onLineTap = { [weak self] event in self?.seek(event.seekTime, motion: .cascade, playAfter: true) }
        window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true)
        let args = CommandLine.arguments
        let supplied = args.firstIndex(of:"--ttml").flatMap { $0+1<args.count ? URL(fileURLWithPath:args[$0+1]) : nil }
        if let supplied {
            samplePopup.selectItem(at:-1); load(supplied)
        } else {
            let local = Bundle.main.resourceURL?.appendingPathComponent("song.ttml")
            if let local, FileManager.default.fileExists(atPath:local.path), bundledLibrarySong() != nil {
                selectedSample = .library; samplePopup.selectItem(at:Sample.library.rawValue); loadFixture(.library)
            } else {
                // Motion starts with a five-second lead-in. Keep the first
                // launch visibly populated on machines without the optional
                // local library fixture; Motion remains selectable below.
                selectedSample = .glow; samplePopup.selectItem(at:Sample.glow.rawValue); loadFixture(.glow)
            }
        }
        func argument(_ name: String) -> String? { args.firstIndex(of:name).flatMap { $0+1<args.count ? args[$0+1] : nil } }
        performanceOutput = argument("--performance-output")
        measurementDuration = argument("--measure-seconds").flatMap(Double.init) ?? 12
        if let start = argument("--start").flatMap(Double.init) { seek(start) }
        lyrics.onFrame = { [weak self] frame in self?.recordFrame(frame) }
        if args.contains("--autoplay") { toggle() }
        refreshLibraryCatalog(roots: DemoLibraryCatalog.roots(from: args))
        timer = Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { [weak self] _ in MainActor.assumeIsolated { self?.updateControls() } }
        RunLoop.main.add(timer!,forMode:.common)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        beatTimer?.invalidate()
        catalogTask?.cancel()
        lyrics.releaseRenderingResources()
        backdropView.releaseRenderingResources()
        player?.stop()
    }
    private func makeMenu() {
        let menu = NSMenu(), app = NSMenuItem(); menu.addItem(app); let submenu = NSMenu(); app.submenu = submenu
        submenu.addItem(withTitle:"Quit MelismaKit Demo",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let transport = NSMenuItem(); menu.addItem(transport); let actions = NSMenu(title:"Playback"); transport.submenu = actions
        let p = actions.addItem(withTitle:"Play / Pause",action:#selector(toggle),keyEquivalent:" "); p.target = self; p.keyEquivalentModifierMask = []
        let f = actions.addItem(withTitle:"Follow current lyrics",action:#selector(follow),keyEquivalent:"f"); f.target = self
        NSApp.mainMenu = menu
    }
    private func load(_ url: URL, displayTitle: String? = nil) {
        do {
            let data = try Data(contentsOf:url)
            let imported = try DemoTTMLImporter.load(data)
            // A number of valid library exports contain an instrumental lead-in
            // before the first timed word. Starting the paused Demo at media
            // zero would make every visible row a blurred future row. Preview
            // the first timed word when no explicit start was requested;
            // the slider still allows returning to zero for timing checks.
            try lyrics.load(ttml:imported.data,time:0,playing:false)
            let firstLine = lyrics.document?.groups.first?.main
            let firstWord = firstLine?.words.first { !$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
            let firstWordStart = firstWord?.range.start ?? firstLine?.range.start ?? 0
            // Advance a small, bounded fraction into the first word so the
            // initial paused frame is visibly readable rather than sitting on
            // the mask's all-inactive leading edge.
            let previewNudge = firstWord.map { min(0.15,max(0.06,($0.range.duration ?? 0)*0.5)) } ?? 0
            let previewTime = max(0,firstWordStart+previewNudge)
            frameCosts.removeAll(); frameIntervals.removeAll(); lastFrameHost = nil; measurementStart = nil
            mediaURL = url; duration = max(1,lyrics.document?.mediaDuration ?? lyrics.document?.lastKnownLyricTime ?? 70); slider.maxValue = duration
            player?.stop(); player = nil; clock.synchronize(time:previewTime,playing:false,host:CACurrentMediaTime())
            if previewTime > 0.001 { lyrics.synchronize(time:previewTime,playing:false,seek:true) }
            let sidecar = sidecarTitle(for: url)
            let documentTitle = imported.document.title == "TTML Lyrics" ? nil : imported.document.title
            let title = displayTitle ?? sidecar ?? documentTitle ?? DemoTTMLImporter.metadataTitle(data) ?? url.deletingPathExtension().lastPathComponent
            titleLabel.stringValue = title
            updateControls()
        } catch { showError(error, url:url) }
    }
    private func loadFixture(_ fixture: Sample) {
        selectedSample = fixture
        libraryPopup.selectItem(at:-1)
        player?.stop(); player = nil
        let url = Bundle.main.resourceURL!.appendingPathComponent(fixture.resourceName)
        load(url)
        if fixture.usesAudio, let audio = Bundle.main.resourceURL?.appendingPathComponent("audio.m4a"), FileManager.default.fileExists(atPath:audio.path) {
            attachAudio(audio)
        }
    }
    private func attachAudio(_ url: URL) {
        let wasPlaying = clock.isPlaying
        let current = max(0,clock.time(at:CACurrentMediaTime()))
        player?.stop()
        do {
            let next = try AVAudioPlayer(contentsOf:url)
            next.prepareToPlay(); next.currentTime = min(current,next.duration); player = next
            duration = max(duration,next.duration); slider.maxValue = duration
            seek(min(current,next.duration),playAfter:wasPlaying)
        }
        catch { showError(error, url:url) }
    }
    private var time: Double { player?.currentTime ?? clock.time(at:CACurrentMediaTime()) }
    @objc private func toggle() {
        if !clock.isPlaying { lyrics.layoutSubtreeIfNeeded(); lyrics.render(at:CACurrentMediaTime()) }
        let now = CACurrentMediaTime(), current = time, playing = !clock.isPlaying
        clock.synchronize(time:current,playing:playing,host:now)
        if playing { player?.play() } else { player?.pause() }
        lyrics.synchronize(time:current,playing:playing,hostTime:now)
        syncBackdropPlaybackState()
        updateControls()
    }
    private func seek(_ time: Double, motion: LyricsSeekMotion = .immediate, playAfter: Bool = false) {
        let value = max(0,min(duration,time)), now = CACurrentMediaTime()
        player?.currentTime = value; clock.synchronize(time:value,playing:playAfter || clock.isPlaying,host:now)
        if playAfter { player?.play() }
        lyrics.synchronize(time:value,playing:clock.isPlaying,seek:true,motion:motion,hostTime:now)
        syncBackdropPlaybackState()
        updateControls()
    }
    @objc private func scrub() { seek(slider.doubleValue) }
    @objc private func changeChannelBlend(_ sender: NSPopUpButton) {
        let mode: LyricsBlendMode = [.normal,.plusLighter,.plusDarker][sender.indexOfSelectedItem]
        switch sender.tag {
        case 0: lyrics.configuration.appearance.compositing.channelBlend.inactive = mode
        case 1: lyrics.configuration.appearance.compositing.channelBlend.current = mode
        default: lyrics.configuration.appearance.compositing.channelBlend.highlight = mode
        }
    }
    @objc private func back() { seek(time-5) }
    @objc private func forward() { seek(time+5) }
    @objc private func follow() { lyrics.followCurrentLyrics() }
    @objc private func changeSample(_ sender: NSPopUpButton) {
        guard let fixture = Sample(rawValue:sender.indexOfSelectedItem) else { return }
        loadFixture(fixture)
    }
    @objc private func changeLibrarySong(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard librarySongs.indices.contains(index) else { return }
        let song = librarySongs[index]
        samplePopup.selectItem(at:-1)
        player?.stop(); player = nil
        load(song.lyricURL, displayTitle: song.title)
        if let audioURL = song.audioURL { attachAudio(audioURL) }
    }
    @objc private func changeProfile(_ sender: NSPopUpButton) {
        lyrics.configuration.behavior.timing.advanceStrategy = sender.indexOfSelectedItem == 0 ? .adaptive : .conservative
    }
    @objc private func changeSurface(_ sender: NSPopUpButton) {
        var compositing = lyrics.configuration.appearance.compositing
        switch sender.indexOfSelectedItem {
        case 1:
            compositing.isOpaqueSurface = true; compositing.surfaceBlendMode = .normal
            lyrics.configuration.appearance.palette = .dark
            window.backgroundColor = NSColor(srgbRed: 0.055, green: 0.075, blue: 0.12, alpha: 1)
        case 2:
            compositing.isOpaqueSurface = true; compositing.surfaceBlendMode = .normal
            lyrics.configuration.appearance.palette = .light
            window.backgroundColor = NSColor(srgbRed: 0.87, green: 0.84, blue: 0.80, alpha: 1)
        case 3:
            compositing.isOpaqueSurface = true; compositing.surfaceBlendMode = .plusLighter
            lyrics.configuration.appearance.palette = .dark
            window.backgroundColor = NSColor(srgbRed: 0.055, green: 0.075, blue: 0.12, alpha: 1)
        case 4:
            compositing.isOpaqueSurface = true; compositing.surfaceBlendMode = .plusDarker
            lyrics.configuration.appearance.palette = .light
            window.backgroundColor = NSColor(srgbRed: 0.87, green: 0.84, blue: 0.80, alpha: 1)
        default:
            compositing.isOpaqueSurface = false; compositing.surfaceBlendMode = .normal
            lyrics.configuration.appearance.palette = nil
            window.backgroundColor = NSColor(srgbRed: 0.055, green: 0.075, blue: 0.12, alpha: 1)
        }
        lyrics.configuration.appearance.compositing = compositing
        let bg = window.backgroundColor.usingColorSpace(.sRGB)!
        lyrics.configuration.appearance.backdropColor = fluidBackdropToggle.state == .on ? nil : LyricsColor(bg.redComponent, bg.greenComponent, bg.blueComponent)
    }
    @objc private func toggleBlendTest(_ sender: NSButton) {
        let enabled = sender.state == .on
        if enabled {
            fluidBackdropToggle.state = .off
            backdropView.isHidden = true
            syncBackdropPlaybackState()
        }
        lyrics.configuration.appearance.backdropColor = enabled ? LyricsColor(0.36, 0.2, 0.3) : (fluidBackdropToggle.state == .on ? nil : LyricsColor(0.055, 0.075, 0.12))
        var palette = lyrics.configuration.appearance.palette ?? .dark
        palette.mainActive = enabled ? LyricsColor(0.25, 0.7, 0.6) : .white
        lyrics.configuration.appearance.palette = palette
    }
    @objc private func toggleFluidBackdrop(_ sender: NSButton) {
        let enabled = sender.state == .on
        backdropView.isHidden = !enabled
        if enabled {
            lyrics.configuration.appearance.backdropColor = nil
        } else {
            let bg = window.backgroundColor.usingColorSpace(.sRGB)!
            lyrics.configuration.appearance.backdropColor = LyricsColor(bg.redComponent, bg.greenComponent, bg.blueComponent)
        }
        syncBackdropPlaybackState()
    }
    @objc private func changeBackdropArtwork(_ sender: NSPopUpButton) {
        guard let preset = BackdropArtworkPreset(rawValue: sender.indexOfSelectedItem) else { return }
        backdropView.setArtwork(makeProceduralArtwork(for: preset), animated: true)
    }
    @objc private func toggleSimulateBeat(_ sender: NSButton) {
        syncBackdropPlaybackState()
    }
    @objc private func openArtwork() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .bmp]
        panel.message = "Choose an artwork image (PNG/JPEG) to crossfade into FluidBackdropView"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let image = NSImage(contentsOf: url) else { return }
            self?.artworkPresetPopup.selectItem(at: -1)
            self?.backdropView.setArtwork(image, animated: true)
        }
    }
    private func syncBackdropPlaybackState() {
        let enabled = fluidBackdropToggle.state == .on
        let active = enabled && clock.isPlaying
        backdropView.isPlaying = active
        if active && simulateBeatToggle.state == .on {
            if beatTimer == nil {
                let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.updateSimulatedBeat() }
                }
                RunLoop.main.add(timer, forMode: .common)
                beatTimer = timer
            }
            updateSimulatedBeat()
        } else {
            beatTimer?.invalidate()
            beatTimer = nil
            backdropView.audioEnergy = .zero
        }
    }
    private func updateSimulatedBeat() {
        let t = max(0, time)
        // 120 BPM = 2 beats per second (0.5s per beat)
        let beats = t * 2.0
        let beatPhase = beats - floor(beats)
        let barBeat = Int(floor(beats)) % 4

        // Punchy kick decay on every quarter beat (stronger on downbeats 0 & 2)
        let kickAccent: Double = (barBeat == 0 || barBeat == 2) ? 1.0 : 0.72
        let bass = Float(kickAccent * exp(-beatPhase * 6.5))

        // Warm low-mid pulse following the groove
        let lowMid = Float(0.32 + 0.50 * exp(-beatPhase * 3.8))

        // Snare / vocal swell on beats 1 & 3 plus slow phrasing arc
        let snareAccent: Double = (barBeat == 1 || barBeat == 3) ? 0.92 : 0.25
        let phrase = 0.5 + 0.5 * sin(t * 0.85)
        let midHigh = Float(min(1.0, snareAccent * exp(-beatPhase * 5.0) + 0.25 * phrase))

        // Crisp 8th-note hi-hat presence shimmer
        let eighthPhase = (beats * 2.0) - floor(beats * 2.0)
        let presence = Float(0.22 + 0.58 * exp(-eighthPhase * 8.0))

        backdropView.audioEnergy = BackdropAudioEnergy(
            bass: bass,
            lowMid: lowMid,
            midHigh: midHigh,
            presence: presence
        )
    }
    private func makeProceduralArtwork(for preset: BackdropArtworkPreset) -> CGImage? {
        let size = 256
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: size * bytesPerRow)

        for y in 0..<size {
            let fy = Float(y) / Float(size - 1)
            for x in 0..<size {
                let fx = Float(x) / Float(size - 1)
                let r: Float
                let g: Float
                let b: Float

                switch preset {
                case .sunsetNeon:
                    let sun = exp(-((fx - 0.30) * (fx - 0.30) + (fy - 0.28) * (fy - 0.28)) / 0.14)
                    let magenta = exp(-((fx - 0.75) * (fx - 0.75) + (fy - 0.35) * (fy - 0.35)) / 0.18)
                    let indigo = exp(-((fx - 0.50) * (fx - 0.50) + (fy - 0.82) * (fy - 0.82)) / 0.22)
                    r = 0.16 + 0.84 * sun + 0.65 * magenta
                    g = 0.08 + 0.48 * sun + 0.12 * magenta + 0.10 * indigo
                    b = 0.26 + 0.18 * sun + 0.70 * magenta + 0.68 * indigo
                case .oceanAurora:
                    let cyan = exp(-((fx - 0.28) * (fx - 0.28) + (fy - 0.32) * (fy - 0.32)) / 0.16)
                    let emerald = exp(-((fx - 0.72) * (fx - 0.72) + (fy - 0.60) * (fy - 0.60)) / 0.18)
                    let cobalt = exp(-((fx - 0.45) * (fx - 0.45) + (fy - 0.80) * (fy - 0.80)) / 0.20)
                    r = 0.04 + 0.12 * cyan + 0.18 * emerald + 0.14 * cobalt
                    g = 0.14 + 0.72 * cyan + 0.76 * emerald + 0.26 * cobalt
                    b = 0.28 + 0.70 * cyan + 0.42 * emerald + 0.74 * cobalt
                case .crimsonVelvet:
                    let ruby = exp(-((fx - 0.34) * (fx - 0.34) + (fy - 0.38) * (fy - 0.38)) / 0.16)
                    let gold = exp(-((fx - 0.74) * (fx - 0.74) + (fy - 0.26) * (fy - 0.26)) / 0.14)
                    let plum = exp(-((fx - 0.58) * (fx - 0.58) + (fy - 0.78) * (fy - 0.78)) / 0.22)
                    r = 0.18 + 0.78 * ruby + 0.76 * gold + 0.42 * plum
                    g = 0.04 + 0.12 * ruby + 0.54 * gold + 0.06 * plum
                    b = 0.12 + 0.24 * ruby + 0.14 * gold + 0.56 * plum
                case .snowWhite:
                    // Pure white cover to verify lyric legibility luminance clamping
                    r = 1.0
                    g = 1.0
                    b = 1.0
                }

                let offset = y * bytesPerRow + x * 4
                pixels[offset + 0] = UInt8((min(max(r, 0), 1) * 255).rounded())
                pixels[offset + 1] = UInt8((min(max(g, 0), 1) * 255).rounded())
                pixels[offset + 2] = UInt8((min(max(b, 0), 1) * 255).rounded())
                pixels[offset + 3] = 255
            }
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
    @objc private func changeMode(_ sender: NSPopUpButton) {
        lyrics.configuration.effects.forcesLineTiming = sender.indexOfSelectedItem == 2
        lyrics.configuration.effects.highlightMode = sender.indexOfSelectedItem == 1 ? .discrete : .smooth
    }
    @objc private func fontSize(_ sender: NSSlider) { lyrics.configuration.typography.fontSize = sender.doubleValue }
    @objc private func glowRadius(_ sender: NSSlider) { lyrics.configuration.effects.glowRadiusScale = sender.doubleValue }
    @objc private func interludeDotScale(_ sender: NSSlider) { lyrics.configuration.layout.interludeDotScale = sender.doubleValue }
    @objc private func option(_ sender: NSButton) {
        let enabled = sender.state == .on
        switch sender.tag {
        case 0: lyrics.configuration.effects.isEmphasisEnabled = enabled
        case 1: lyrics.configuration.effects.isGlowEnabled = enabled
        case 2: lyrics.configuration.content.showsTranslation = enabled
        case 3: lyrics.configuration.content.showsRuby = enabled
        default: lyrics.configuration.effects.isBlurEnabled = enabled
        }
    }
    @objc private func openTTML() { let panel = NSOpenPanel(); panel.allowsMultipleSelection = false; panel.message = "Choose a TTML file (AMLL-compatible TTML is supported)"; panel.beginSheetModal(for:window) { [weak self] response in if response == .OK, let url = panel.url { self?.samplePopup.selectItem(at:-1); self?.libraryPopup.selectItem(at:-1); self?.load(url) } } }
    @objc private func openAudio() { let panel = NSOpenPanel(); panel.allowsMultipleSelection = false; panel.beginSheetModal(for:window) { [weak self] response in if response == .OK, let url = panel.url { self?.attachAudio(url) } } }
    private func refreshLibraryCatalog(roots: [URL]) {
        let bundled = bundledLibrarySong()
        librarySongs = bundled.map { [$0] } ?? []
        rebuildLibraryPopup()
        guard !roots.isEmpty else {
            libraryPopup.toolTip = "Pass --library-root to scan external TTML directories"
            return
        }
        libraryPopup.toolTip = "Scanning selected lyric directories…"
        catalogTask?.cancel()
        catalogTask = Task { [weak self] in
            let discovered = await Task.detached(priority: .utility) { DemoLibraryCatalog.discover(roots: roots) }.value
            // Keep the completed result even if the short-lived refresh task
            // was marked cancelled while the XML files were being inspected;
            // windowWillClose still releases the UI and no second refresh can
            // race this one during the Demo lifetime.
            guard let self else { return }
            var merged = bundled.map { [$0] } ?? []
            let known = Set(merged.map { $0.lyricURL.standardizedFileURL })
            merged.append(contentsOf: discovered.filter { !known.contains($0.lyricURL.standardizedFileURL) })
            self.librarySongs = merged
            self.rebuildLibraryPopup()
            self.libraryPopup.toolTip = "\(merged.count) selectable TTML songs"
            self.logger.info("Loaded \(merged.count) selectable library songs")
        }
    }
    private func bundledLibrarySong() -> DemoLibrarySong? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("song.ttml"),
              FileManager.default.fileExists(atPath:url.path),
              let data = try? Data(contentsOf:url),
              let imported = try? DemoTTMLImporter.load(data) else { return nil }
        let audio = Bundle.main.resourceURL?.appendingPathComponent("audio.m4a")
        return DemoLibrarySong(title: imported.document.resolvedTitle ?? "TTML Lyrics", subtitle: "Bundled word-timed fixture", lyricURL: url, audioURL: audio, rootLabel: "Demo")
    }
    private func sidecarTitle(for url: URL) -> String? {
        let metadataURL = url.deletingLastPathComponent().appendingPathComponent("meta.json")
        guard let data = try? Data(contentsOf: metadataURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = object["title"] as? String else { return nil }
        let title = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }
    private func rebuildLibraryPopup() {
        libraryPopup.removeAllItems()
        guard !librarySongs.isEmpty else {
            libraryPopup.addItem(withTitle:"No TTML lyrics found — use Open TTML…")
            libraryPopup.isEnabled = false
            return
        }
        for song in librarySongs {
            let label = song.subtitle.isEmpty ? song.title : "\(song.title) — \(song.subtitle)"
            libraryPopup.addItem(withTitle:label)
        }
        libraryPopup.isEnabled = true
        if let current = mediaURL, let index = librarySongs.firstIndex(where: { $0.lyricURL.standardizedFileURL == current.standardizedFileURL }) {
            libraryPopup.selectItem(at:index)
        }
    }
    private func recordFrame(_ frame: LyricsFrame) {
        guard clock.isPlaying else { lastFrameHost = nil; return }
        let now = CACurrentMediaTime()
        if measurementStart == nil { measurementStart = now }
        if frame.renderMilliseconds.isFinite { frameCosts.append(frame.renderMilliseconds) }
        if let lastFrameHost {
            let interval = (now-lastFrameHost)*1000
            if interval.isFinite && interval >= 0 { frameIntervals.append(interval) }
        }
        lastFrameHost = now
        if frameCosts.count > 7200 { frameCosts.removeFirst(120); frameIntervals.removeFirst(min(120,frameIntervals.count)) }
        if let path = performanceOutput, now-(measurementStart ?? now) >= measurementDuration {
            performanceOutput = nil
            let callbackMean = frameIntervals.isEmpty ? 0 : frameIntervals.reduce(0,+)/Double(frameIntervals.count)
            let callbackHz = callbackMean > 0 && callbackMean.isFinite ? 1000/callbackMean : 0
            let jsonNumber: (Double) -> Double = { $0.isFinite ? $0 : 0 }
            let report: [String:Any] = ["renderMedianMS":percentile(frameCosts,0.5),"renderP95MS":percentile(frameCosts,0.95),"renderMaxMS":frameCosts.max() ?? 0,
                "callbackIntervalP95MS":percentile(frameIntervals,0.95),"callbackHz":callbackHz,
                "screenMaxHz":window.screen?.maximumFramesPerSecond ?? 0,"frames":frameCosts.count,"duration":jsonNumber(now-(measurementStart ?? now)),"cacheBytes":frame.glyphCacheBytes,
                "width":jsonNumber(lyrics.bounds.width),"height":jsonNumber(lyrics.bounds.height),"renderCostsMS":frameCosts.map(jsonNumber),"callbackIntervalsMS":frameIntervals.map(jsonNumber)]
            do {
                let outputURL = URL(fileURLWithPath:path)
                try FileManager.default.createDirectory(at:outputURL.deletingLastPathComponent(),withIntermediateDirectories:true)
                try JSONSerialization.data(withJSONObject:report,options:[.sortedKeys]).write(to:outputURL,options:.atomic)
            }
            catch { logger.error("Performance report failed: \(error.localizedDescription, privacy: .public)") }
        }
    }
    private func percentile(_ values: [Double], _ fraction: Double) -> Double {
        guard !values.isEmpty else { return 0 }; let sorted = values.sorted()
        return sorted[min(sorted.count-1,Int(Double(sorted.count-1)*fraction))]
    }
    private func updateControls() {
        var current = time
        if current >= duration && clock.isPlaying { current = duration; player?.pause(); clock.synchronize(time:current,playing:false,host:CACurrentMediaTime()); syncBackdropPlaybackState() }
        if player != nil && clock.isPlaying { lyrics.synchronize(time:current,playing:true) }
        slider.doubleValue = current; play.title = clock.isPlaying ? "Pause" : "Play"
        func format(_ t: Double) -> String {
            let seconds = t.truncatingRemainder(dividingBy:60)
            return String(format:"%d:%04.1f",Int(t)/60,seconds)
        }
        clockLabel.stringValue = "\(format(current)) / \(format(duration))"
        if let frame = lyrics.lastFrame {
            let intervals = Array(frameIntervals.suffix(240)), costs = Array(frameCosts.suffix(240))
            let hz = intervals.isEmpty ? 0 : 1000/(intervals.reduce(0,+)/Double(intervals.count))
            status.stringValue = String(format:"%@ · %.0f Hz callbacks · render p95 %.2f ms · %.1f MB glyph cache",frame.following ? "Following" : "Manual scroll",hz,percentile(costs,0.95),Double(frame.glyphCacheBytes)/1048576)

        }
    }
    private func showError(_ error: Error, url: URL? = nil) {
        logger.error("\(error.localizedDescription,privacy:.public)")
        let alert = NSAlert(); alert.messageText = "Unable to load lyrics"
        let location = url.map { "\n\nFile: \($0.path)" } ?? ""
        alert.informativeText = "\(error.localizedDescription)\(location)\n\nThe native engine accepts AMLL TTML directly. LRC and other lyric formats remain outside this Demo import path."
        alert.alertStyle = .warning; alert.addButton(withTitle:"OK"); alert.beginSheetModal(for:window)
    }
}

MainActor.assumeIsolated {
    if let index = CommandLine.arguments.firstIndex(of: "--dump-import"), index + 1 < CommandLine.arguments.count {
        let url = URL(fileURLWithPath: CommandLine.arguments[index + 1])
        do {
            let imported = try DemoTTMLImporter.load(Data(contentsOf: url))
            print("title=\(imported.document.resolvedTitle ?? "") duration=\(imported.document.mediaDuration ?? imported.document.lastKnownLyricTime ?? 0) groups=\(imported.document.groups.count) timing=\(imported.document.effectiveTimingMode.rawValue)")
            for group in imported.document.groups.prefix(8) {
                let words = group.main.words.map { $0.text.replacingOccurrences(of: " ", with: "·") }.joined(separator: "|")
                print("\(group.main.range.start)-\(group.main.range.end ?? group.main.range.start) \(words)")
            }
            exit(0)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
    if CommandLine.arguments.contains("--dump-catalog") {
        let roots = DemoLibraryCatalog.roots(from: CommandLine.arguments)
        guard !roots.isEmpty else {
            FileHandle.standardError.write(Data("--dump-catalog requires at least one --library-root\n".utf8))
            exit(2)
        }
        let songs = DemoLibraryCatalog.discover(roots: roots)
        print("songs=\(songs.count)")
        for song in songs.prefix(12) { print("\(song.title)\t\(song.subtitle)\t\(song.lyricURL.path)") }
        exit(0)
    }
    let application = NSApplication.shared
    let delegate = DemoController()
    application.delegate = delegate
    application.setActivationPolicy(.regular)
    application.run()
}

#endif
