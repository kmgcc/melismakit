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
        .animation(.easeInOut(duration: 0.2), value: state.statusBanner)
    }

    private var splitViewShell: some View {
        NavigationSplitView {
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
            .navigationTitle("MelismaKit 1.0")
            #if os(macOS)
            .navigationSplitViewColumnWidth(min: 165, ideal: 190, max: 230)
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
            LyricsPage(state: state, audioEngine: state.audioEngine)
        case .formats:
            FormatsPage(state: state)
        case .controls:
            ControlsPage(state: state)
        case .background:
            BackgroundPage(state: state, audioEngine: state.audioEngine)
        case .nowPlaying:
            NowPlayingPage(state: state, audioEngine: state.audioEngine)
        case .performance:
            PerformancePage(state: state)
        }
    }
}
