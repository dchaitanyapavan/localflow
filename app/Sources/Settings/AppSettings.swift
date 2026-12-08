import KeyboardShortcuts
import LocalFlowCore
import SwiftUI

extension KeyboardShortcuts.Name {
    /// Used when "Custom" is chosen, and in copy mode.
    static let dictate = Self("dictate", initial: .init(.d, modifiers: [.control, .option]))
    /// Only registered while there is something to cancel and the event tap isn't available.
    static let cancel = Self("cancel", initial: .init(.escape))
}

@Observable
final class AppSettings {
    @ObservationIgnored private let store = UserDefaults.standard

    /// nil means the custom key combination.
    var holdKey: HoldKey? { didSet { store.set(holdKey?.rawValue ?? "custom", forKey: "holdKey") } }
    /// nil means automatic.
    var microphoneID: String? { didSet { store.set(microphoneID, forKey: "microphone") } }
    var keepsHistory: Bool { didSet { store.set(keepsHistory, forKey: "history") } }
    var maxMinutes: Double { didSet { store.set(maxMinutes, forKey: "maxMinutes") } }
    var finishedSetup: Bool { didSet { store.set(finishedSetup, forKey: "finishedSetup") } }
    var explainedClipboard: Bool { didSet { store.set(explainedClipboard, forKey: "explainedClipboard") } }

    init() {
        let store = UserDefaults.standard
        store.register(defaults: ["holdKey": HoldKey.rightCommand.rawValue, "history": true, "maxMinutes": 5.0])
        holdKey = store.string(forKey: "holdKey").flatMap(HoldKey.init)
        microphoneID = store.string(forKey: "microphone")
        keepsHistory = store.bool(forKey: "history")
        maxMinutes = min(30, max(1, store.double(forKey: "maxMinutes")))
        finishedSetup = store.bool(forKey: "finishedSetup")
        explainedClipboard = store.bool(forKey: "explainedClipboard")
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
