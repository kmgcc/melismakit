import SwiftUI

struct PlaygroundRootView: View {
    @StateObject private var state = PlaygroundState()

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

    var body: some View {
        ZStack(alignment: .top) {
            if useCompactTabs {
                compactTabShell
            } else {
                splitViewShell
            }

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
        .animation(.easeInOut(duration: 0.2), value: state.statusBanner)
        .task(id: state.statusBanner) {
            guard state.statusBanner != nil else { return }
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled {
                state.statusBanner = nil
            }
        }
    }

    private var splitViewShell: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(
                    PlaygroundPage.allCases,
                    selection: Binding<PlaygroundPage?>(
                        get: { state.selectedPage },
                        set: { if let page = $0 { state.selectedPage = page } }
                    )
                ) { page in
                    Label(page.rawValue, systemImage: page.systemImage)
                        .tag(page)
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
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
            .navigationTitle("MelismaKit 1.0")
            #if os(macOS)
            .navigationSplitViewColumnWidth(min: 185, ideal: 210, max: 245)
            #endif
        } detail: {
            pageContent(for: state.selectedPage)
        }
    }

    private var compactTabShell: some View {
        TabView(selection: $state.selectedPage) {
            ForEach(PlaygroundPage.allCases) { page in
                pageContent(for: page)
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
            LyricsPage(state: state)
        case .formats:
            FormatsPage(state: state)
        case .controls:
            ControlsPage(state: state)
        case .background:
            BackgroundPage(state: state)
        case .nowPlaying:
            NowPlayingPage(state: state)
        case .performance:
            PerformancePage(state: state)
        }
    }
}
