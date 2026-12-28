import SwiftUI

@main
struct GoPulseApp: App {
    init() {
        _ = Announcer.shared
        _ = GoProMonitor.shared
        GoPulseShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup { ContentView().preferredColorScheme(.dark) }
    }
}
