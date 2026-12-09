/// Decides what the shortcut, Esc and the clock mean. Pure logic: time comes in with each event, work goes out as effects.
///
/// Hold to talk, or tap twice for hands-free. Several finished recordings can be in processing while a new one runs.
public struct SessionMachine: Sendable {
    /// Why a dictation can't start.
    public enum Block: Sendable, Equatable { case secureInput, modelsMissing, modelsLoading, modelsFailed, noMicrophoneAccess }

    public enum Event: Sendable, Equatable {
        /// The shortcut went down. `blocked` is nil when dictation is possible.
        case press(blocked: Block?)
        case release
        /// Any other key, or another modifier.
        case otherKey
        /// A click or scroll.
        case pointer
        case escape
        /// The password check that runs beside the microphone found a password field.
        case secureFieldFound(id: Int)
        case microphoneFailed(id: Int)
        /// The text was pasted, copied or thrown away.
        case done(id: Int)
        /// Nothing happened, but `nextDeadline` was reached.
        case tick
    }

    public enum Effect: Sendable, Equatable {
        case record(id: Int)
        /// Stop recording and turn it into text.
        case finish(id: Int)
        /// Throw the recording or its text away.
        case discard(id: Int)
        case showBlocked(Block)
        case showCancelled
        case warnTimeLimit(secondsLeft: Int)
    }

    public enum Mode: Sendable, Equatable { case hold, tapped, handsFree }

    /// What a short tap of the shortcut does.
    public enum Style: String, Sendable, CaseIterable {
        /// Hold to talk, or tap twice for hands-free. Hard to start by accident.
        case holdOrDoubleTap
        case holdOnly
        /// One tap starts hands-free.
        case tapToToggle
    }

    public static let minimumHold = 0.3
    public static let doubleTapWindow = 0.4
    /// Clicks this early mean the key was held for a ⌘-click.
    static let pointerWindow = 1.0
    static let warningBefore = 30.0

    private struct Recording: Equatable { var id: Int, mode: Mode, started: Double, tappedAt = 0.0, warned = false }

    public var maxLength: Double
    public var style: Style
    private var recording: Recording?
    private var processing: Set<Int> = []
    private var lastID = 0

    public init(maxLength: Double = 300, style: Style = .holdOrDoubleTap) {
        self.maxLength = maxLength
        self.style = style
    }

    public var mode: Mode? { recording?.mode }
    public var isProcessing: Bool { !processing.isEmpty }
    /// Esc belongs to us only while there is something to cancel.
    public var wantsEscape: Bool { recording != nil || isProcessing }

    /// Send `.tick` at this time.
    public var nextDeadline: Double? {
        guard let recording else { return nil }
        if recording.mode == .tapped { return recording.tappedAt + Self.doubleTapWindow }
        return recording.started + maxLength - (recording.warned || maxLength <= Self.warningBefore ? 0 : Self.warningBefore)
    }

    public mutating func handle(_ event: Event, at now: Double) -> [Effect] {
        switch event {
        case .press(let blocked):
            switch recording?.mode {
            case .hold: return []                               // a repeat
            case .tapped where now < nextDeadline!:
                recording!.mode = .handsFree
                return []
            case .handsFree: return finish()
            case .tapped, nil:
                let dropped = discard()
                if let blocked { return dropped + [.showBlocked(blocked)] }
                lastID += 1
                recording = Recording(id: lastID, mode: .hold, started: now)
                return dropped + [.record(id: lastID)]
            }
        case .release:
            guard let current = recording, current.mode == .hold else { return [] }
            if now - current.started >= Self.minimumHold { return finish() }
            switch style {
            case .holdOnly: return discard()
            case .tapToToggle:
                recording!.mode = .handsFree
                return []
            case .holdOrDoubleTap: break
            }
            recording!.mode = .tapped
            recording!.tappedAt = now
            return []
        case .otherKey:
            return recording?.mode == .handsFree ? [] : discard()
        case .pointer:
            guard let current = recording, current.mode != .handsFree, now - current.started < Self.pointerWindow else { return [] }
            return discard()
        case .escape:
            if recording != nil { return discard() + [.showCancelled] }
            guard isProcessing else { return [] }
            defer { processing = [] }
            return processing.sorted().map { .discard(id: $0) } + [.showCancelled]
        case .secureFieldFound(let id):
            return recording?.id == id ? discard() + [.showBlocked(.secureInput)] : []
        case .microphoneFailed(let id):
            // Keep what was said up to now.
            return recording?.id == id ? finish() : []
        case .done(let id):
            processing.remove(id)
            return []
        case .tick:
            guard let current = recording, let deadline = nextDeadline, now >= deadline else { return [] }
            if current.mode == .tapped { return discard() }
            if now >= current.started + maxLength { return finish() }
            recording!.warned = true
            return [.warnTimeLimit(secondsLeft: Int((current.started + maxLength - now).rounded()))]
        }
    }

    private mutating func finish() -> [Effect] {
        guard let id = recording?.id else { return [] }
        recording = nil
        processing.insert(id)
        return [.finish(id: id)]
    }

    private mutating func discard() -> [Effect] {
        guard let id = recording?.id else { return [] }
        recording = nil
        return [.discard(id: id)]
    }
}
