import LocalFlowCleanup
import LocalFlowCore
import LocalFlowSpeech
import SwiftUI

/// Which speech model turns audio into words.
enum SpeechEngine: String, CaseIterable, Identifiable {
    /// The default: streams, so only the last half second is left when you let go.
    case nemotron
    /// More accurate on corrections, but 2–3 s slower after you let go.
    case whisper

    var id: Self { self }
    var name: String {
        switch self {
        case .nemotron: "NVIDIA Nemotron (fastest)"
        case .whisper: "Whisper large-v3 turbo (slower)"
        }
    }
    var folders: [String] {
        switch self {
        case .nemotron: ["nemotron-560ms"]
        case .whisper: ["whisper-turbo", "whisper-turbo-tokenizer"]
        }
    }
}

/// Downloads the models, keeps them loaded, and lets them go when they haven't been used for a while.
@Observable
final class Models {
    enum State: Equatable {
        case missing
        case downloading(Int64)
        case loading
        case ready
        /// On disk, not in memory. The next dictation loads them.
        case unloaded
        case failed(String)
    }

    static let cleanup = "cleanup-8bit"

    private(set) var state = State.missing
    /// Bytes on disk per model folder. Refreshed by `measure()`.
    private(set) var usage: [String: Int64] = [:]
    @ObservationIgnored private var pipeline: DictationPipeline?
    @ObservationIgnored private var loading: Task<DictationPipeline?, Never>?
    @ObservationIgnored private var downloading: Task<Void, Never>?
    @ObservationIgnored private var idleTimer: Task<Void, Never>?
    private let store: ModelStore
    private let settings: AppSettings

    init(folder: URL, settings: AppSettings) {
        var folder = folder
        #if BENCH
        if let other = Bench.argument("--models") { folder = URL(filePath: other) }
        #endif
        // A different server is only for testing the setup before the models are published.
        let server = UserDefaults.standard.string(forKey: "modelServer").flatMap(URL.init) ?? ModelStore.huggingFace
        store = ModelStore(root: folder, server: server)
        self.settings = settings
    }

    /// What the chosen engine needs.
    var needed: [ModelSpec] { (settings.engine.folders + [Self.cleanup]).map(ModelSpec.named) }
    var size: Int64 { needed.reduce(0) { $0 + $1.size } }
    var isInstalled: Bool { needed.allSatisfy(store.isInstalled) }
    func isInstalled(_ name: String) -> Bool { store.isInstalled(.named(name)) }

    /// Load the models if they are there.
    func start() {
        downloading?.cancel()
        unload()
        measure()
        guard isInstalled else { return state = .missing }
        load()
    }

    /// The models in memory, loading them first if needed. nil if they can't be loaded.
    func loaded() async -> DictationPipeline? {
        if let pipeline { return pipeline }
        if state == .unloaded { load() }
        return await loading?.value
    }

    func download() {
        downloading?.cancel()
        downloading = Task {
            state = .downloading(0)
            let (progress, report) = AsyncStream.makeStream(of: Int64.self, bufferingPolicy: .bufferingNewest(1))
            let display = Task {
                for await bytes in progress {
                    self.state = .downloading(bytes)
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            do {
                try await store.download(needed) { report.yield($0) }
                report.finish()
                await display.value
                measure()
                load()
            } catch {
                report.finish()
                display.cancel()
                measure()
                guard !Task.isCancelled else { return }
                log.error("download: \(error)")
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// Keeps what has arrived, so the download can go on later.
    func pause() {
        downloading?.cancel()
        state = .missing
    }

    /// Moves one model folder to the Trash.
    func remove(_ name: String) {
        if needed.contains(where: { $0.name == name }) { unload() }
        do { try store.remove(.named(name)) } catch { log.error("remove \(name): \(error)") }
        measure()
        if !isInstalled { state = .missing }
    }

    func measure() {
        usage = Dictionary(uniqueKeysWithValues: ModelSpec.bundled.map { ($0.name, store.diskUsage($0)) })
    }

    /// Call when a dictation starts or ends: the idle clock starts again.
    func touch() {
        idleTimer?.cancel()
        let minutes = settings.freeMemoryAfter
        guard minutes > 0, pipeline != nil else { return }
        idleTimer = Task {
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled else { return }
            log.notice("idle for \(Int(minutes)) min: releasing the models")
            unload()
            state = .unloaded
        }
    }

    private func unload() {
        idleTimer?.cancel()
        loading?.cancel()
        loading = nil
        guard pipeline != nil else { return }
        pipeline = nil
        // Let the engines' memory go before asking MLX to return its cache.
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            CleanupEngine.releaseMemory()
        }
    }

    private func load() {
        state = .loading
        let start = ContinuousClock.now, engine = settings.engine
        let folders = needed.map(store.folder)
        loading = Task {
            do {
                let pipeline = try await Self.load(engine, speech: folders.first!, cleanup: folders.last!)
                guard !Task.isCancelled else { return nil }
                self.pipeline = pipeline
                state = .ready
                log.notice("models ready in \(start.duration(to: .now) / .seconds(1), format: .fixed(precision: 2)) s")
                touch()
                return pipeline
            } catch {
                guard !Task.isCancelled else { return nil }
                log.error("models: \(error)")
                state = .failed(error.localizedDescription)
                return nil
            }
        }
    }

    @concurrent
    private nonisolated static func load(_ engine: SpeechEngine, speech: URL, cleanup: URL) async throws -> DictationPipeline {
        let recognizer: any SpeechRecognizer = engine == .whisper ? WhisperKitRecognizer() : NemotronRecognizer()
        async let cleaner = CleanupEngine(modelDir: cleanup)
        try await recognizer.prepare(modelDir: speech)
        let engine = try await cleaner
        let pipeline = DictationPipeline(recognizer: recognizer, cleaner: engine)
        // The first run of each model is slow. Do it now, not during the first dictation.
        async let warm = engine.cleanPiece("um hello there")
        _ = try await pipeline.start()
        try await pipeline.feed([Float](repeating: 0, count: 16_000))
        await pipeline.cancel()
        _ = try await warm
        return pipeline
    }
}
