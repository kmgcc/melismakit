import SwiftUI

// Defer audio setup and folder loading until SwiftUI installs the window.
@MainActor
private final class PlaygroundSession: ObservableObject {
    let state = PlaygroundState()
}

struct PlaygroundRootView: View {
    @StateObject private var session = PlaygroundSession()

    var body: some View {
        PlaygroundWorkspace(state: session.state)
    }
}

private struct PlaygroundWorkspace: View {
    @Bindable var state: PlaygroundState
    @State private var formatsInput = FormatsInput()
    #if os(iOS)
    @State private var showInspector = false
    #else
    @State private var showInspector = true
    #endif
    @State private var showCodeSheet = false

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    private var useCompactTabs: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    private func pageHasInspector(_ page: PlaygroundPage) -> Bool {
        switch page {
        case .lyrics, .background, .controls:
            return true
        case .formats, .nowPlaying:
            return false
        }
    }

    private var inspectorPresentedBinding: Binding<Bool> {
        Binding(
            get: { pageHasInspector(state.selectedPage) && showInspector },
            set: { newValue in
                if pageHasInspector(state.selectedPage) {
                    showInspector = newValue
                }
            }
        )
    }

    var body: some View {
        Group {
            #if os(iOS)
            if state.selectedPage == .nowPlaying {
                // The player owns the whole screen, including the home indicator.
                NowPlayingPage(state: state)
            } else if useCompactTabs {
                compactTabShell
            } else {
                splitViewShell
            }
            #else
            splitViewShell
            #endif
        }
        .overlay(alignment: .top) {
            ZStack {
                if let banner = state.statusBanner {
                    HStack(spacing: 8) {
                        Text(banner)
                            .font(.caption.weight(.medium))
                        Button {
                            state.statusBanner = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThickMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: state.statusBanner)
        }
        .preferredColorScheme(state.windowAppearance.colorScheme)
        .tint(Color("AccentColor"))
        .task(id: state.statusBanner) {
            guard state.statusBanner != nil else { return }
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled {
                state.statusBanner = nil
            }
        }
    }

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            List(
                selection: Binding<PlaygroundPage?>(
                    get: { state.selectedPage },
                    set: { if let page = $0 { state.selectedPage = page } }
                )
            ) {
                ForEach([PlaygroundPage.lyrics, .formats, .controls, .background]) { page in
                    Label(page.localizedTitle, systemImage: page.systemImage)
                        .tag(page)
                }

                Divider()
                    .padding(.vertical, 6)
                    .listRowSeparator(.hidden)

                Label(PlaygroundPage.nowPlaying.localizedTitle, systemImage: PlaygroundPage.nowPlaying.systemImage)
                    .tag(PlaygroundPage.nowPlaying)
            }
            .listStyle(.sidebar)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Performance HUD", isOn: $state.showsPerformanceHUD)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help("在歌词界面右下角显示性能指标")

                Text("窗口外观")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                CapsuleSegmentedPicker(
                    options: Array(PlaygroundWindowAppearance.allCases),
                    selection: $state.windowAppearance,
                    horizontalPadding: 6,
                    expandsToFill: true
                ) { $0.localizedTitle }
            }
            .padding(10)
        }
    }

    private var splitViewShell: some View {
        NavigationSplitView {
            sidebarContent
                #if os(macOS)
                .navigationSplitViewColumnWidth(min: 185, ideal: 205, max: 245)
                #else
                .navigationTitle("MelismaKit 1.0")
                #endif
        } detail: {
            pageContent(for: state.selectedPage)
                #if os(macOS)
                .navigationTitle(state.selectedPage.localizedTitle)
                .frame(minWidth: 450, maxWidth: .infinity, maxHeight: .infinity)
                #else
                .toolbar { inspectorToolbar }
                #endif
        }
        .inspector(isPresented: inspectorPresentedBinding) {
            #if os(macOS)
            // Let the native inspector own the width. Optional controls appearing
            // in a preset must not change the column's intrinsic size.
            Color.clear
                .overlay { inspectorContent(for: state.selectedPage) }
                .inspectorColumnWidth(min: 380, ideal: 400, max: 620)
            #else
            inspectorContent(for: state.selectedPage)
                .inspectorColumnWidth(min: 340, ideal: 382, max: 460)
            #endif
        }
        #if os(macOS)
        .toolbar { inspectorToolbar }
        #endif
    }

    @ToolbarContentBuilder
    private var inspectorToolbar: some ToolbarContent {
        if pageHasInspector(state.selectedPage) {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showInspector.toggle()
                    }
                } label: {
                    Label("参数面板", systemImage: "sidebar.right")
                }
                .help(showInspector ? LocalizedStringKey("隐藏参数面板") : LocalizedStringKey("显示参数面板"))
            }
        }
    }

    private var compactTabShell: some View {
        TabView(selection: $state.selectedPage) {
            ForEach(PlaygroundPage.allCases) { page in
                NavigationStack {
                    if page == .nowPlaying {
                        // NowPlayingPage is presented full-screen at the root;
                        // avoid mounting a second MelismaStage inside TabView
                        // that would steal LyricsController and clear the visible view.
                        Color.clear
                    } else {
                        pageContent(for: page)
                            .inspector(
                                isPresented: Binding(
                                    get: { pageHasInspector(page) && state.selectedPage == page && showInspector },
                                    set: { showInspector = $0 }
                                )
                            ) {
                                inspectorContent(for: page)
                            }
                            .toolbar {
                                if pageHasInspector(page) {
                                    ToolbarItem(placement: .primaryAction) {
                                        Button {
                                            showInspector.toggle()
                                        } label: {
                                            Image(systemName: "sidebar.right")
                                        }
                                    }
                                }
                            }
                    }
                }
                .tabItem {
                    Label(page.localizedTitle, systemImage: page.systemImage)
                }
                .tag(page)
            }
        }
    }

    @ViewBuilder
    private func pageContent(for page: PlaygroundPage) -> some View {
        switch page {
        case .lyrics:
            LyricsPage(state: state, showCodeSheet: $showCodeSheet)
        case .formats:
            FormatsPage(input: $formatsInput)
        case .controls:
            ControlsPage(state: state, options: $state.controlsOptions)
        case .background:
            BackgroundPage(state: state, options: $state.backgroundOptions)
        case .nowPlaying:
            NowPlayingPage(state: state)
        }
    }

    @ViewBuilder
    private func inspectorContent(for page: PlaygroundPage) -> some View {
        switch page {
        case .lyrics:
            LyricsInspectorView(state: state, showCodeSheet: $showCodeSheet)
        case .background:
            BackgroundInspectorView(state: state, options: $state.backgroundOptions)
        case .controls:
            ControlsInspectorView(options: $state.controlsOptions)
        case .formats, .nowPlaying:
            EmptyView()
        }
    }
}
