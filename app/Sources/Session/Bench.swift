#if BENCH
import LocalFlowCore
import LocalFlowSpeech
import SwiftUI

/// Plays audio files into the real app at speaking speed and times key-up → text in a text view.
/// Built only by `tools/build_app.sh --bench`. Uses its own pasteboard and window, so it doesn't disturb the user.
///
///     open build/LocalFlowBench.app --args --clips clips.txt --out result.jsonl --models models
enum Bench {
    struct Row: Encodable {
        var id: String, output: String, releaseToPasteS: Double, releaseToTextS: Double?, speechTailS: Double, cleanupTailS: Double
        var footprintMb: Double, neuralMb: Double, launchToReadyS: Double
    }

    /// Feeds a file as if it were spoken now, then silence until stopped.
    nonisolated final class FileSource: AudioSource, @unchecked Sendable {
        private let lock = NSLock()
        private var samples: [Float] = [], task: Task<Void, Never>?
        func load(_ new: [Float]) { lock.withLock { samples = new } }
        func start(deviceID: String?) -> AsyncStream<Microphone.Event> {
            let samples = lock.withLock { self.samples } + [Float](repeating: 0, count: 16_000)
            let (stream, continuation) = AsyncStream.makeStream(of: Microphone.Event.self)
            let start = ContinuousClock.now
            let task = Task.detached(priority: .userInitiated) {
                for i in stride(from: 0, to: samples.count, by: 320) {
                    try? await Task.sleep(until: start + .seconds(Double(i + 320) / 16_000), tolerance: .zero, clock: .continuous)
                    if Task.isCancelled { break }
                    continuation.yield(.audio(Array(samples[i..<min(i + 320, samples.count)])))
                }
                continuation.finish()
            }
            lock.withLock { self.task = task }
            return stream
        }
        func stop() { lock.withLock { task?.cancel() } }
    }

    static func argument(_ name: String) -> String? {
        let all = CommandLine.arguments
        return all.firstIndex(of: name).flatMap { all.indices.contains($0 + 1) ? all[$0 + 1] : nil }
    }

    static func runIfAsked(_ app: AppDelegate) -> Bool {
        if let folder = argument("--snapshots") {
            Task {
                await snapshots(app, URL(filePath: folder))
                NSApp.terminate(nil)
            }
            return true
        }
        guard let clips = argument("--clips"), let out = argument("--out") else { return false }
        Task {
            do { try await run(app, clips, out) } catch { log.error("bench: \(error)") }
            NSApp.terminate(nil)
        }
        return true
    }

    /// Draws the app's views into PNG files, for checking the layout without looking at the screen.
    private static func snapshots(_ app: AppDelegate, _ folder: URL) async {
        for _ in 0..<1_000 where app.models.state == .loading { try? await Task.sleep(for: .milliseconds(20)) }
        let pills: [Pill.Content] = [.listening, .finishing, .notice("Copied. Press ⌘V to paste", symbol: "doc.on.clipboard")]
        var views: [(String, AnyView)] = [
            ("setup", AnyView(SetupView(app: app))), ("settings", AnyView(SettingsView(app: app))),
            ("history", AnyView(HistoryView(app: app))), ("about", AnyView(AboutView())),
        ]
        for (i, content) in pills.enumerated() {
            let pill = Pill()
            pill.show(content)
            (0..<PillView.bars).forEach { pill.add(level: Float($0 % 5) * 0.03) }
            views.append(("pill\(i)", AnyView(PillView(pill: pill))))
        }
        for (name, view) in views {
            let window = NSWindow(contentViewController: NSHostingController(rootView: view.background(.background)))
            window.setFrameOrigin(CGPoint(x: -5_000, y: -5_000))
            window.orderBack(nil)
            try? await Task.sleep(for: .milliseconds(400))
            guard let content = window.contentView, let image = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { continue }
            content.cacheDisplay(in: content.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name).png"))
            window.close()
        }
    }

    private static func run(_ app: AppDelegate, _ clips: String, _ out: String) async throws {
        let launched = NSRunningApplication.current.launchDate ?? .now
        while app.models.state != .ready {
            if case .failed = app.models.state { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        let ready = Date.now.timeIntervalSince(launched)
        guard FileManager.default.createFile(atPath: out, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let sink = try FileHandle(forWritingTo: URL(filePath: out)), encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase

        let source = FileSource(), pasteboard = NSPasteboard.withUniqueName(), text = NSTextView(frame: CGRect(x: 0, y: 0, width: 500, height: 200))
        app.dictation.source = source
        app.dictation.pasteboard = pasteboard
        app.dictation.sendPaste = { text.readSelection(from: pasteboard, type: .string) }
        app.dictation.skipsChecks = true
        for clip in try String(contentsOfFile: clips, encoding: .utf8).split(separator: "\n") {
            let url = URL(filePath: String(clip)), samples = try AudioFile.samples(at: url)
            source.load(samples)
            text.string = ""
            let (timings, report) = AsyncStream.makeStream(of: DictationController.Timing?.self)
            app.dictation.onTiming = { report.yield($0) }
            let start = ContinuousClock.now
            app.dictation.press()
            try await Task.sleep(until: start + .seconds(max(0.35, SilenceDetector.speechEnd(samples) + 0.05)), tolerance: .zero, clock: .continuous)
            app.dictation.handle(.release)
            let timeout = Task {
                try await Task.sleep(for: .seconds(20))
                report.yield(nil)
            }
            var timing: DictationController.Timing?
            for await value in timings {
                timing = value
                break
            }
            timeout.cancel()
            guard let timing else { continue }
            let memory = ProcessMemory.read()
            try sink.write(contentsOf: try encoder.encode(Row(
                id: url.deletingPathExtension().lastPathComponent, output: text.string,
                releaseToPasteS: (timing.pasteSent - timing.released) / .seconds(1),
                releaseToTextS: timing.firstRead.map { ($0 - timing.released) / .seconds(1) },
                speechTailS: timing.dictation.speechTail / .seconds(1), cleanupTailS: timing.dictation.cleanupTail / .seconds(1),
                footprintMb: Double(memory.footprint) / 1e6, neuralMb: Double(memory.neural) / 1e6, launchToReadyS: ready)) + Data("\n".utf8))
        }
    }
}
#endif
