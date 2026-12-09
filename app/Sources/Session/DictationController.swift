import Carbon.HIToolbox
import LocalFlowCore
import LocalFlowSpeech
import OSLog
import SwiftUI

nonisolated let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "LocalFlow", category: "app")

/// Where audio comes from: the microphone, or a file in benchmarks.
nonisolated protocol AudioSource: Sendable {
    func start(deviceID: String?) -> AsyncStream<Microphone.Event>
    func stop()
}
extension Microphone: AudioSource {}

/// Runs dictations: listens to the shortcut, records, waits for the text and pastes it.
///
/// `SessionMachine` decides, this class does. Recordings are processed one after the other, but a new one can start
/// while the last is still being processed.
@Observable
final class DictationController {
    /// For the benchmark.
    struct Timing { var released, pasteSent: ContinuousClock.Instant, firstRead: ContinuousClock.Instant?, dictation: Dictation }

    private final class Recording {
        let id: Int
        let started = ContinuousClock.now
        var silence = SilenceDetector()
        var hasAudio = false
        /// Loudest sound since the waveform was last drawn.
        var level: Float = 0
        var drawn = ContinuousClock.now
        var released: ContinuousClock.Instant?
        var work: Task<Void, Never>?
        init(id: Int) { self.id = id }
    }

    private(set) var isListening = false
    private(set) var isProcessing = false
    @ObservationIgnored var source: any AudioSource = Microphone()
    @ObservationIgnored var pasteboard = NSPasteboard.general
    /// Sends the paste command. nil while the permission is missing: the text is then only copied.
    @ObservationIgnored var sendPaste: (() -> Void)?
    /// The benchmark pastes into its own window, so the app in front doesn't matter.
    @ObservationIgnored var skipsChecks = false
    @ObservationIgnored var onTiming: ((Timing) -> Void)?
    /// Called whenever Esc starts or stops being ours.
    @ObservationIgnored var onEscapeWanted: ((Bool) -> Void)?

    let pill: Pill
    private let models: Models, settings: AppSettings, history: HistoryLog
    @ObservationIgnored private var machine = SessionMachine()
    @ObservationIgnored private var recordings: [Int: Recording] = [:]
    /// The one that has the microphone.
    @ObservationIgnored private var current: Recording?
    @ObservationIgnored private var lastWork: Task<Void, Never>?
    @ObservationIgnored private var lastPaste: Task<Void, Never>?
    @ObservationIgnored private var alarm: Task<Void, Never>?

    init(pill: Pill, models: Models, settings: AppSettings, history: HistoryLog) {
        self.pill = pill
        self.models = models
        self.settings = settings
        self.history = history
    }

    // MARK: Events in, effects out

    func press() { handle(.press(blocked: block)) }

    func handle(_ event: SessionMachine.Event) {
        machine.maxLength = settings.maxMinutes * 60
        machine.style = settings.style
        let now = ContinuousClock.now
        for effect in machine.handle(event, at: Self.seconds(now)) { perform(effect, now) }
        isListening = machine.mode != nil
        isProcessing = machine.isProcessing
        onEscapeWanted?(machine.wantsEscape)
        alarm?.cancel()
        guard let deadline = machine.nextDeadline else { return }
        alarm = Task {
            try? await Task.sleep(for: .seconds(max(0, deadline - Self.seconds(.now))))
            if !Task.isCancelled { handle(.tick) }
        }
    }

    private static let epoch = ContinuousClock.now
    private static func seconds(_ time: ContinuousClock.Instant) -> Double { (time - epoch) / .seconds(1) }

    private var block: SessionMachine.Block? {
        if !skipsChecks, IsSecureEventInputEnabled() { return .secureInput }
        switch models.state {
        // Audio waits while the models load.
        case .ready, .loading, .unloaded: break
        case .missing, .downloading: return .modelsMissing
        case .failed: return .modelsFailed
        }
        return skipsChecks || Permissions.microphone == .authorized ? nil : .noMicrophoneAccess
    }

    private func perform(_ effect: SessionMachine.Effect, _ now: ContinuousClock.Instant) {
        switch effect {
        case .record(let id): record(id)
        case .finish(let id):
            guard let recording = recordings[id] else { return }
            recording.released = now
            pill.show(.finishing)
            Sounds.play(.stop, if: settings.sounds)
            // Normally the recording stops itself at the first quiet moment. This is for when no more audio arrives.
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                if current === recording { source.stop() }
            }
        case .discard(let id):
            guard let recording = recordings.removeValue(forKey: id) else { return }
            recording.work?.cancel()
            if current === recording {
                current = nil
                source.stop()
            }
            pill.hide()
        case .showBlocked(let block):
            pill.place(at: nil)
            switch block {
            case .secureInput: notice("Can't dictate here: password entry is on", "lock.fill")
            case .modelsMissing: notice("Set up LocalFlow from the menu bar first", "arrow.down.circle")
            case .modelsLoading: notice("Still getting ready…", "hourglass")
            case .modelsFailed: notice("The models didn't load. See the menu bar", "exclamationmark.triangle")
            case .noMicrophoneAccess: notice("LocalFlow needs the microphone. See the menu bar", "mic.slash.fill")
            }
        case .showCancelled: notice("Cancelled", "xmark")
        case .warnTimeLimit(let seconds): notice("\(seconds) seconds left", "timer")
        }
    }

    private func notice(_ text: String, _ symbol: String) { pill.show(.notice(text, symbol: symbol)) }

    // MARK: Recording

    private func record(_ id: Int) {
        let recording = Recording(id: id)
        recordings[id] = recording
        current = recording
        pill.show(live: LiveText())
        models.touch()
        Sounds.play(.start, if: settings.sounds)
        let events = source.start(deviceID: settings.microphoneID)
        let (audio, feed) = AsyncStream.makeStream(of: [Float].self)
        Task {
            for await event in events { receive(event, recording, feed) }
            feed.finish()
            if current === recording { current = nil }
            // The stream ended without a release: the microphone is gone.
            if recording.released == nil { handle(.microphoneFailed(id: id)) }
        }
        recording.work = Task { [lastWork] in
            // Audio waits in the stream until the last dictation is done.
            await lastWork?.value
            await process(audio, recording)
            recordings[id] = nil
            handle(.done(id: id))
            models.touch()
        }
        lastWork = recording.work
        Task {
            guard !skipsChecks else { return }
            let focus = await Focus.read()
            guard current === recording else { return }
            if focus.isPassword { return handle(.secureFieldFound(id: id)) }
            pill.place(at: focus.caret)
        }
    }

    private func receive(_ event: Microphone.Event, _ recording: Recording, _ feed: AsyncStream<[Float]>.Continuation) {
        switch event {
        case .audio(let samples):
            if !recording.hasAudio { log.info("first audio after \(recording.started.duration(to: .now) / .milliseconds(1), format: .fixed(precision: 0)) ms") }
            recording.hasAudio = true
            recording.silence.add(samples)
            feed.yield(samples)
            guard current === recording else { return }
            if let released = recording.released {
                if recording.silence.isQuiet || .now - released > .seconds(SilenceDetector.maxTail) { source.stop() }
                return
            }
            // About 30 frames a second is smooth enough.
            recording.level = max(recording.level, recording.silence.level)
            if .now - recording.drawn > .milliseconds(33) {
                pill.add(level: recording.level)
                recording.level = 0
                recording.drawn = .now
            }
            // Not at once, so ordinary ⌘ shortcuts don't make the pill flash.
            if pill.content == nil, machine.mode != .tapped, .now - recording.started > .milliseconds(200) { pill.show(.listening) }
        case .switched(let name): notice("Now using \(name)", "mic")
        case .failed(let message): notice(message, "mic.slash.fill")
        }
    }

    // MARK: Text

    private func process(_ audio: AsyncStream<[Float]>, _ recording: Recording) async {
        guard !Task.isCancelled, let pipeline = await models.loaded(), !Task.isCancelled else {
            if !Task.isCancelled { notice("The models didn't load. See the menu bar", "exclamationmark.triangle") }
            return
        }
        do {
            let words = try await pipeline.start(cleanup: settings.cleanup)
            let display = settings.liveText ? showLive(words, recording) : nil
            defer { display?.cancel() }
            for await samples in audio { try await pipeline.feed(samples) }
            guard !Task.isCancelled else { return await pipeline.cancel() }
            let dictation = try await pipeline.finish()
            guard !Task.isCancelled else { return }
            await deliver(dictation, recording)
        } catch {
            await pipeline.cancel()
            guard !Task.isCancelled else { return }
            log.error("dictation failed: \(error)")
            notice("Something went wrong. Please try again", "exclamationmark.triangle")
        }
    }

    /// Draws recognised words at most ten times a second, and only while this recording owns the pill.
    private func showLive(_ words: AsyncStream<ASREvent>, _ recording: Recording) -> Task<Void, Never> {
        Task {
            var drawn = ContinuousClock.now - .seconds(1)
            for await event in words {
                try? await Task.sleep(until: drawn + .milliseconds(100), clock: .continuous)
                guard !Task.isCancelled else { return }
                guard current === recording || (current == nil && recordings[recording.id] != nil) else { continue }
                pill.show(live: LiveText(event))
                drawn = .now
            }
        }
    }

    private func deliver(_ dictation: Dictation, _ recording: Recording) async {
        guard !dictation.text.isEmpty else { return notice("Didn't hear anything", "waveform.slash") }
        // The clipboard may still be on loan to the last paste.
        await lastPaste?.value
        let focus = skipsChecks ? Focus() : await Focus.read()
        guard !Task.isCancelled else { return }
        // A password spoken by mistake must not reach the clipboard or the history.
        if focus.isPassword || (!skipsChecks && IsSecureEventInputEnabled()) { return notice("Can't paste here: password entry is on", "lock.fill") }
        if !skipsChecks { history.add(HistoryItem(text: dictation.text, raw: dictation.raw)) }
        settings.dictations += 1
        settings.fallbacks += dictation.fallbacks.isEmpty ? 0 : 1
        if !dictation.fallbacks.isEmpty { log.info("left as dictated: \(dictation.fallbacks.map(\.rawValue).joined(separator: ","), privacy: .public)") }

        let text = PasteText.prepare(dictation.text, before: focus.before, terminal: focus.isTerminal)
        guard let sendPaste, !settings.alwaysCopy, focus.isText != false else {
            ClipboardSwap.copy(dictation.text, to: pasteboard)
            return notice("Copied. Press ⌘V to paste", "doc.on.clipboard")
        }
        let swap = ClipboardSwap(text, on: pasteboard)
        swap.offer()
        // From here on it's too late for Esc.
        handle(.done(id: recording.id))
        let sent = ContinuousClock.now
        sendPaste()
        if current == nil { settings.liveText ? pill.show(.cleaned(dictation.text)) : pill.hide() }
        lastPaste = Task {
            let outcome = await swap.settle()
            onTiming?(Timing(released: recording.released ?? sent, pasteSent: sent, firstRead: swap.firstRead, dictation: dictation))
            switch outcome {
            case .notRead where current == nil: notice("Copied. Press ⌘V to paste", "doc.on.clipboard")
            case .pasted(restored: false) where !ClipboardSwap.canRead(pasteboard) && !settings.explainedClipboard:
                settings.explainedClipboard = true
                notice("Your old clipboard wasn't kept. See Settings", "doc.on.clipboard")
            default: break
            }
        }
    }

    /// Paste an earlier dictation again.
    func paste(_ text: String) async {
        await lastPaste?.value
        let focus = await Focus.read()
        guard let sendPaste, !settings.alwaysCopy, focus.isText != false, !focus.isPassword, !IsSecureEventInputEnabled() else {
            return ClipboardSwap.copy(text, to: pasteboard)
        }
        let swap = ClipboardSwap(PasteText.prepare(text, before: focus.before, terminal: focus.isTerminal), on: pasteboard)
        swap.offer()
        sendPaste()
        lastPaste = Task { _ = await swap.settle() }
    }
}
