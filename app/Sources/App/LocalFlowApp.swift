import LocalFlowCore
import SwiftUI

@main
struct LocalFlowApp: App {
    var body: some Scene {
        MenuBarExtra("LocalFlow", systemImage: "waveform") {
            Text("LocalFlow is being built")
            Divider()
            Button("Quit LocalFlow") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
