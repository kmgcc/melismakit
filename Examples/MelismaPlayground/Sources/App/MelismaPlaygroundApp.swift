import SwiftUI

@main
struct MelismaPlaygroundApp: App {
    var body: some Scene {
        WindowGroup("MelismaPlayground") {
            PlaygroundRootView()
            #if os(macOS)
                .frame(minWidth: 1020, minHeight: 640)
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 1360, height: 840)
        .commands {
            InspectorCommands()
        }
        #endif
    }
}
