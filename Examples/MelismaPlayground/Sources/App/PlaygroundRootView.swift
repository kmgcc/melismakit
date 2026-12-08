import SwiftUI

struct PlaygroundRootView: View {
    @StateObject private var state = PlaygroundState()
    @State private var showInspector = true
    @State private var showCodeSheet = false
    @State private var backgroundOptions = BackgroundPreviewOptions()
    @State private var controlsOptions = ControlsPreviewOptions()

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
            #if os(macOS)
            macWorkbenchShell
                .ignoresSafeArea(.container, edges: .top)
            #else
            if useCompactTabs {
                compactTabShell
            } else {
                splitViewShell
            }
            #endif
        }
        .overlay(alignment: .top) {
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
        .preferredColorScheme(state.windowAppearance.colorScheme)
        .tint(Color("AccentColor"))
        .animation(.easeInOut(duration: 0.2), value: state.statusBanner)
        .task(id: state.statusBanner) {
            guard state.statusBanner != nil else { return }
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled {
                state.statusBanner = nil
            }
        }
    }

    #if os(macOS)
    private var macWorkbenchShell: some View {
        MacWorkbenchSplitView(
            pageTitle: state.selectedPage.rawValue,
            hasInspector: pageHasInspector(state.selectedPage),
            showInspector: $showInspector
        ) {
            sidebarContent
        } detail: {
            pageContent(for: state.selectedPage)
        } inspector: {
            inspectorContent(for: state.selectedPage)
        }
    }
    #endif

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            List(
                selection: Binding<PlaygroundPage?>(
                    get: { state.selectedPage },
                    set: { if let page = $0 { state.selectedPage = page } }
                )
            ) {
                ForEach([PlaygroundPage.lyrics, .formats, .controls, .background]) { page in
                    Label(page.rawValue, systemImage: page.systemImage)
                        .tag(page)
                }

                Divider()
                    .padding(.vertical, 6)
                    .listRowSeparator(.hidden)

                Label(PlaygroundPage.nowPlaying.rawValue, systemImage: PlaygroundPage.nowPlaying.systemImage)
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
                ) { $0.rawValue }
            }
            .padding(10)
        }
    }

    private var splitViewShell: some View {
        NavigationSplitView {
            sidebarContent
                .navigationTitle("MelismaKit 1.0")
        } detail: {
            pageContent(for: state.selectedPage)
        }
        .inspector(isPresented: inspectorPresentedBinding) {
            inspectorContent(for: state.selectedPage)
                .inspectorColumnWidth(min: 340, ideal: 382, max: 460)
        }
        .toolbar {
            if pageHasInspector(state.selectedPage) {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showInspector.toggle()
                        }
                    } label: {
                        Image(systemName: "sidebar.right")
                    }
                    .help(showInspector ? "隐藏参数面板" : "显示参数面板")
                }
            }
        }
    }

    private var compactTabShell: some View {
        TabView(selection: $state.selectedPage) {
            ForEach(PlaygroundPage.allCases) { page in
                NavigationStack {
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
                .tabItem {
                    Label(page.rawValue, systemImage: page.systemImage)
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
            FormatsPage(state: state)
        case .controls:
            ControlsPage(state: state, options: $controlsOptions)
        case .background:
            BackgroundPage(state: state, options: $backgroundOptions)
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
            BackgroundInspectorView(state: state, options: $backgroundOptions)
        case .controls:
            ControlsInspectorView(options: $controlsOptions)
        case .formats, .nowPlaying:
            EmptyView()
        }
    }
}
