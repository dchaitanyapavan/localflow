import KeyboardShortcuts
import LocalFlowCore
import ServiceManagement
import SwiftUI

extension KeyboardShortcuts.Name {
    /// Used when "Custom" is chosen, and in copy mode.
    static let dictate = Self("dictate", initial: .init(.d, modifiers: [.control, .option]))
    /// No default: set in Settings.
    static let pasteLast = Self("pasteLast")
    /// Only registered while there is something to cancel and the event tap isn't available.
    static let cancel = Self("cancel", initial: .init(.escape))
}

@Observable
final class AppSettings {
    @ObservationIgnored private let store = UserDefaults.standard

    /// nil means the custom key combination.
    var holdKey: HoldKey? { didSet { store.set(holdKey?.rawValue ?? "custom", forKey: "holdKey") } }
    var style: SessionMachine.Style { didSet { store.set(style.rawValue, forKey: "style") } }
    /// nil means automatic.
    var microphoneID: String? { didSet { store.set(microphoneID, forKey: "microphone") } }
    var engine: SpeechEngine { didSet { store.set(engine.rawValue, forKey: "engine") } }
    /// Off: paste exactly what was heard.
    var cleanup: Bool { didSet { store.set(cleanup, forKey: "cleanup") } }
    var liveText: Bool { didSet { store.set(liveText, forKey: "liveText") } }
    var sounds: Bool { didSet { store.set(sounds, forKey: "sounds") } }
    var keepsHistory: Bool { didSet { store.set(keepsHistory, forKey: "history") } }
    var maxMinutes: Double { didSet { store.set(maxMinutes, forKey: "maxMinutes") } }
    /// 0 keeps the models loaded.
    var freeMemoryAfter: Double { didSet { store.set(freeMemoryAfter, forKey: "freeMemoryAfter") } }
    /// Never press ⌘V, even with the permission.
    var alwaysCopy: Bool { didSet { store.set(alwaysCopy, forKey: "alwaysCopy") } }
    /// Ask Electron apps to describe their text fields, so the pill finds the cursor. Can slow them slightly.
    var helpsElectron: Bool { didSet { store.set(helpsElectron, forKey: "helpsElectron") } }
    var finishedSetup: Bool { didSet { store.set(finishedSetup, forKey: "finishedSetup") } }
    var explainedClipboard: Bool { didSet { store.set(explainedClipboard, forKey: "explainedClipboard") } }
    /// For the debug section: how often the cleanup model was skipped.
    var dictations: Int { didSet { store.set(dictations, forKey: "dictations") } }
    var fallbacks: Int { didSet { store.set(fallbacks, forKey: "fallbacks") } }

    init() {
        let store = UserDefaults.standard
        store.register(defaults: [
            "holdKey": HoldKey.rightCommand.rawValue, "style": SessionMachine.Style.holdOrDoubleTap.rawValue,
            "engine": SpeechEngine.nemotron.rawValue, "cleanup": true, "liveText": true, "history": true, "maxMinutes": 5.0,
            "helpsElectron": true,
        ])
        holdKey = store.string(forKey: "holdKey").flatMap(HoldKey.init)
        style = store.string(forKey: "style").flatMap(SessionMachine.Style.init) ?? .holdOrDoubleTap
        microphoneID = store.string(forKey: "microphone")
        engine = store.string(forKey: "engine").flatMap(SpeechEngine.init) ?? .nemotron
        cleanup = store.bool(forKey: "cleanup")
        liveText = store.bool(forKey: "liveText")
        sounds = store.bool(forKey: "sounds")
        keepsHistory = store.bool(forKey: "history")
        maxMinutes = min(30, max(1, store.double(forKey: "maxMinutes")))
        freeMemoryAfter = max(0, store.double(forKey: "freeMemoryAfter"))
        alwaysCopy = store.bool(forKey: "alwaysCopy")
        helpsElectron = store.bool(forKey: "helpsElectron")
        finishedSetup = store.bool(forKey: "finishedSetup")
        explainedClipboard = store.bool(forKey: "explainedClipboard")
        dictations = store.integer(forKey: "dictations")
        fallbacks = store.integer(forKey: "fallbacks")
    }

    var launchesAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                log.error("login item: \(error)")
            }
        }
    }
}

/// The history on screen. The file work is in `History`.
@Observable
final class HistoryLog {
    private var history: History
    private let settings: AppSettings
    /// Kept in memory even when the history is off.
    private(set) var last: HistoryItem?
    var items: [HistoryItem] { history.items }

    init(folder: URL, settings: AppSettings) {
        history = History(file: folder.appending(path: "history.json"))
        self.settings = settings
        last = history.items.first
    }

    func add(_ item: HistoryItem) {
        last = item
        if settings.keepsHistory { attempt { try history.add(item) } }
    }

    func remove(_ item: HistoryItem) {
        if last?.id == item.id { last = nil }
        attempt { try history.remove(item.id) }
    }

    func clear() {
        last = nil
        attempt { try history.clear() }
    }

    private func attempt(_ change: () throws -> Void) {
        do { try change() } catch { log.error("history: \(error)") }
    }
}
