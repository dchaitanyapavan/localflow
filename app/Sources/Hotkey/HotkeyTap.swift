import CoreGraphics
import Foundation
import os

/// A modifier key you hold to talk.
nonisolated enum HoldKey: String, CaseIterable, Sendable, Identifiable {
    case rightCommand, rightOption, fn
    var id: Self { self }
    var name: String {
        switch self {
        case .rightCommand: "Right ⌘"
        case .rightOption: "Right ⌥"
        case .fn: "Fn 🌐"
        }
    }
    fileprivate var keyCode: Int64 {
        switch self {
        case .rightCommand: 54
        case .rightOption: 61
        case .fn: 63
        }
    }
    /// The flag bit that belongs to this key alone, so the left ⌘ never counts.
    fileprivate var bit: UInt64 {
        switch self {
        case .rightCommand: 0x10
        case .rightOption: 0x40
        case .fn: CGEventFlags.maskSecondaryFn.rawValue
        }
    }
    /// Modifiers that mean "this is a normal shortcut" when they are already down.
    fileprivate var others: CGEventFlags {
        let all: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand]
        switch self {
        case .rightCommand: return all.subtracting(.maskCommand)
        case .rightOption: return all.subtracting(.maskAlternate)
        case .fn: return all
        }
    }
}

/// Notices the push-to-talk key. It never records what is typed.
///
/// Two event taps run on their own thread. The first sees only modifier keys. The second sees key presses and clicks,
/// and is switched on only while the push-to-talk key is down or a dictation can be cancelled. It reports "Esc" or
/// "something else", never which key.
nonisolated final class HotkeyTap: @unchecked Sendable {
    enum Input: Sendable { case press, release, otherKey, pointer, escape }

    /// Marks the ⌘V we send ourselves.
    static let ownEvent: Int64 = 0x4C46_5056
    private static let escapeKey: Int64 = 53

    private struct State {
        var key: HoldKey?
        var isDown = false
        var wantsEscape = false
        /// Esc was swallowed and is still down.
        var escapeHeld = false
        var modifiers: CFMachPort?
        var watcher: CFMachPort?
        var runLoop: CFRunLoop?
        var watching: Bool { isDown || wantsEscape || escapeHeld }
    }
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let report: @Sendable (Input) -> Void

    init(report: @escaping @Sendable (Input) -> Void) { self.report = report }

    var isRunning: Bool { state.withLockUnchecked { $0.modifiers != nil } }

    /// `key` nil only watches for Esc. False if macOS refused, which means the permission is missing.
    func start(_ key: HoldKey?) -> Bool {
        if isRunning {
            state.withLockUnchecked { $0.key = key }
            return true
        }
        func tap(_ types: [CGEventType], _ callback: @escaping CGEventTapCallBack) -> CFMachPort? {
            CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: types.reduce(0) { $0 | 1 << $1.rawValue }, callback: callback,
                userInfo: Unmanaged.passUnretained(self).toOpaque())
        }
        guard let modifiers = tap([.flagsChanged], { _, type, event, me in
            Unmanaged<HotkeyTap>.fromOpaque(me!).takeUnretainedValue().modifierChanged(type, event)
            return .passUnretained(event)
        }) else { return false }
        guard let watcher = tap([.keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .scrollWheel], { _, type, event, me in
            Unmanaged<HotkeyTap>.fromOpaque(me!).takeUnretainedValue().swallows(type, event) ? nil : .passUnretained(event)
        }) else {
            CFMachPortInvalidate(modifiers)
            return false
        }
        CGEvent.tapEnable(tap: watcher, enable: false)
        nonisolated(unsafe) let ports = [modifiers, watcher]
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            for port in ports { CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes) }
            state.withLockUnchecked {
                $0.key = key
                $0.modifiers = ports[0]
                $0.watcher = ports[1]
                $0.runLoop = CFRunLoopGetCurrent()
            }
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "localflow.hotkey"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        state.withLockUnchecked {
            [$0.modifiers, $0.watcher].forEach { port in port.map(CFMachPortInvalidate) }
            if let runLoop = $0.runLoop { CFRunLoopStop(runLoop) }
            $0 = State()
        }
    }

    /// Esc is ours only while there is something to cancel.
    func setWantsEscape(_ wanted: Bool) {
        state.withLockUnchecked {
            $0.wantsEscape = wanted
            Self.updateWatcher($0)
        }
    }

    /// After sleep or a timeout macOS may have switched the taps off, and the key's release may have been missed.
    func recover() {
        let missedRelease = state.withLockUnchecked { state in
            guard let modifiers = state.modifiers else { return false }
            CGEvent.tapEnable(tap: modifiers, enable: true)
            let missed = state.isDown && CGEventSource.flagsState(.combinedSessionState).rawValue & (state.key?.bit ?? 0) == 0
            if missed { state.isDown = false }
            Self.updateWatcher(state)
            return missed
        }
        if missedRelease { report(.release) }
    }

    private static func updateWatcher(_ state: State) {
        if let watcher = state.watcher { CGEvent.tapEnable(tap: watcher, enable: state.watching) }
    }

    private func modifierChanged(_ type: CGEventType, _ event: CGEvent) {
        guard type == .flagsChanged else { return recover() }      // the tap was disabled
        let code = event.getIntegerValueField(.keyboardEventKeycode), flags = event.flags
        let input: Input? = state.withLockUnchecked { state in
            guard let key = state.key else { return nil }
            guard code == key.keyCode else { return state.isDown ? .otherKey : nil }
            let down = flags.rawValue & key.bit != 0
            guard down != state.isDown, !down || flags.isDisjoint(with: key.others) else { return nil }
            state.isDown = down
            Self.updateWatcher(state)
            return down ? .press : .release
        }
        if let input { report(input) }
    }

    private func swallows(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout:
            recover()
            return false
        // Also sent when we switch the tap off ourselves.
        case .tapDisabledByUserInput: return false
        case .keyDown, .keyUp:
            guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEvent else { return false }
            let isEscape = event.getIntegerValueField(.keyboardEventKeycode) == Self.escapeKey
            let (input, swallow): (Input?, Bool) = state.withLockUnchecked { state in
                // With a key combination, its own keys would count as "other".
                guard isEscape else { return (type == .keyDown && state.key != nil ? .otherKey : nil, false) }
                if state.escapeHeld {
                    // Swallow the repeats and the release too, so the app in front never sees half a key press.
                    if type == .keyUp {
                        state.escapeHeld = false
                        Self.updateWatcher(state)
                    }
                    return (nil, true)
                }
                guard type == .keyDown, state.isDown || state.wantsEscape else { return (nil, false) }
                state.escapeHeld = true
                return (.escape, true)
            }
            if let input { report(input) }
            return swallow
        default:
            if state.withLockUnchecked({ $0.key != nil }) { report(.pointer) }
            return false
        }
    }
}
