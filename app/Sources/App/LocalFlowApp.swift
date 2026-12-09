import LocalFlowCore
import ServiceManagement
import SwiftUI

@main
struct LocalFlowApp: App {
    @NSApplicationDelegateAdaptor private var app: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(app: app)
        } label: {
            // The app's own symbol when idle, standard ones for everything else.
            Group {
                if app.symbol == "waveform" { Image("MenuIcon") } else { Image(systemName: app.symbol) }
            }
            .accessibilityLabel("LocalFlow")
        }
    }
}

/// Owns everything and connects the parts.
@Observable
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let folder = URL.applicationSupportDirectory.appending(path: "LocalFlow", directoryHint: .isDirectory)

    let settings = AppSettings()
    let models: Models
    let history: HistoryLog
    let dictation: DictationController
    let windows = Windows()
    private(set) var microphone = Permissions.microphone
    private(set) var control = Permissions.control
    @ObservationIgnored private let shortcuts: Shortcuts

    override init() {
        models = Models(folder: Self.folder.appending(path: "Models", directoryHint: .isDirectory), settings: settings)
        history = HistoryLog(folder: Self.folder, settings: settings)
        dictation = DictationController(pill: Pill(), models: models, settings: settings, history: history)
        shortcuts = Shortcuts(dictation: dictation, history: history)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // uninstall.sh runs this: only the app itself can take its login item away cleanly.
        if CommandLine.arguments.contains("--remove-login-item") {
            try? SMAppService.mainApp.unregister()
            return NSApp.terminate(nil)
        }
        models.start()
        #if BENCH
        if Bench.runIfAsked(self) { return }
        #endif
        refresh()
        if !settings.finishedSetup || !models.isInstalled || microphone != .authorized || control != .full { windows.show(.setup, app: self) }

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.shortcuts.recover() } }
        }
        workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            guard let front = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated {
                if self.settings.helpsElectron, AXIsProcessTrusted() { Focus.wakeElectron(front) }
            }
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            for window in NSApp.windows where window.className.contains("StatusBar") {
                log.notice("menu-bar icon at \(NSStringFromRect(window.frame), privacy: .public), visible: \(window.occlusionState.contains(.visible))")
            }
        }
        // Permissions can change at any time, and an event tap must not outlive its permission.
        Task {
            while true {
                try? await Task.sleep(for: .seconds(windows.isOpen(.setup) ? 1 : 3))
                refresh()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { shortcuts.stop() }

    /// Opening the app again is how people find a menu-bar app they can't see.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        windows.show(.setup, app: self)
        return false
    }

    /// Match the shortcut and the paste to what the user has allowed.
    func refresh() {
        let microphone = Permissions.microphone, control = Permissions.control
        if self.microphone != microphone { self.microphone = microphone }
        if self.control != control {
            self.control = control
            log.notice("control permission: \(String(describing: control), privacy: .public)")
        }
        let canPaste = control == .full
        dictation.sendPaste = canPaste ? { PasteKey.press() } : nil
        shortcuts.use(canPaste ? settings.holdKey : nil, canTap: canPaste)
    }

    var symbol: String {
        if dictation.isListening { return "waveform.circle.fill" }
        if dictation.isProcessing { return "ellipsis.circle" }
        switch models.state {
        case .missing, .downloading: return "arrow.down.circle"
        case .loading: return "hourglass"
        case .failed: return "exclamationmark.triangle"
        case .ready, .unloaded: return microphone == .authorized ? "waveform" : "mic.slash"
        }
    }

    var comboName: String { shortcuts.comboName }

    var needsSetup: Bool {
        switch models.state {
        case .missing, .failed: true
        default: microphone != .authorized || control != .full
        }
    }

    var status: String {
        switch models.state {
        case .missing: return "Models not downloaded yet"
        case .downloading(let bytes): return "Downloading models: \(Int(100 * bytes / max(1, models.size)))%"
        case .loading: return "Getting ready…"
        case .failed: return "The models didn't load"
        case .ready, .unloaded: break
        }
        if microphone != .authorized { return "Microphone access is off" }
        if control != .full || settings.alwaysCopy { return "Ready to copy: \(control == .full ? shortcuts.name(settings.holdKey) : shortcuts.comboName), then ⌘V" }
        return "Hold \(shortcuts.name(settings.holdKey)) and talk"
    }
}

struct MenuContent: View {
    let app: AppDelegate

    var body: some View {
        Text(app.status)
        if app.needsSetup {
            Button("Finish Setup…") { app.windows.show(.setup, app: app) }
        }
        Divider()
        if let last = app.history.last {
            Text(last.text.replacing("\n", with: " ").prefix(40) + (last.text.count > 40 ? "…" : ""))
            Button("Copy Last Dictation") { ClipboardSwap.copy(last.text) }
            Button("Paste Last Dictation") { Task { await app.dictation.paste(last.text) } }
        }
        Button("History…") { app.windows.show(.history, app: app) }
        Divider()
        Button("Settings…") { app.windows.show(.settings, app: app) }.keyboardShortcut(",")
        Button("About LocalFlow") { app.windows.show(.about, app: app) }
        Divider()
        Button("Quit LocalFlow") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
