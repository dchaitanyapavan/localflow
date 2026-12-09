import KeyboardShortcuts
import SwiftUI

/// Connects the keyboard to the dictation controller: the hold key when allowed, otherwise a normal key combination.
final class Shortcuts {
    private let dictation: DictationController
    private let tap: HotkeyTap
    private var usesCombo = false

    init(dictation: DictationController, history: HistoryLog) {
        self.dictation = dictation
        // A stream keeps the events in order.
        let (inputs, report) = AsyncStream.makeStream(of: HotkeyTap.Input.self)
        tap = HotkeyTap { report.yield($0) }
        Task {
            for await input in inputs {
                switch input {
                case .press: dictation.press()
                case .release: dictation.handle(.release)
                case .otherKey: dictation.handle(.otherKey)
                case .pointer: dictation.handle(.pointer)
                case .escape: dictation.handle(.escape)
                }
            }
        }
        KeyboardShortcuts.onKeyDown(for: .dictate) { dictation.press() }
        KeyboardShortcuts.onKeyUp(for: .dictate) { dictation.handle(.release) }
        KeyboardShortcuts.onKeyDown(for: .cancel) { dictation.handle(.escape) }
        KeyboardShortcuts.onKeyUp(for: .pasteLast) {
            guard let last = history.last else { return }
            Task { await dictation.paste(last.text) }
        }
        KeyboardShortcuts.disable(.dictate, .cancel)
        dictation.onEscapeWanted = { [weak self] wanted in self?.setEscape(wanted) }
    }

    var comboName: String { KeyboardShortcuts.getShortcut(for: .dictate)?.description ?? "no shortcut set" }
    func name(_ key: HoldKey?) -> String { key?.name ?? comboName }

    /// `key` nil means the key combination. Without `canTap` no event tap may exist.
    func use(_ key: HoldKey?, canTap: Bool) {
        if !canTap, tap.isRunning { tap.stop() }
        if canTap, !tap.start(key) { log.error("macOS refused the event tap") }
        guard usesCombo != (key == nil) else { return }
        usesCombo = key == nil
        if usesCombo { KeyboardShortcuts.enable(.dictate) } else { KeyboardShortcuts.disable(.dictate) }
    }

    func recover() { tap.recover() }
    func stop() { tap.stop() }

    private func setEscape(_ wanted: Bool) {
        tap.setWantsEscape(wanted)
        if wanted, !tap.isRunning { KeyboardShortcuts.enable(.cancel) } else { KeyboardShortcuts.disable(.cancel) }
    }
}
