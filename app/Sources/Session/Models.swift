import LocalFlowCleanup
import LocalFlowCore
import LocalFlowSpeech
import SwiftUI

/// Downloads the two models and keeps them loaded.
@Observable
final class Models {
    enum State: Equatable {
        case missing
        case downloading(Int64)
        case loading
        case ready
        case failed(String)
    }

    static let size = ModelSpec.bundled.reduce(0) { $0 + $1.size }

    private(set) var state = State.missing
    @ObservationIgnored private(set) var pipeline: DictationPipeline?
    @ObservationIgnored private var work: Task<Void, Never>?
    private let store: ModelStore

    init(folder: URL) {
        var folder = folder
        #if BENCH
        if let other = Bench.argument("--models") { folder = URL(filePath: other) }
        #endif
        // A different server is only for testing the setup before the models are published.
        let server = UserDefaults.standard.string(forKey: "modelServer").flatMap(URL.init) ?? ModelStore.huggingFace
        store = ModelStore(root: folder, server: server)
    }

    var isInstalled: Bool { ModelSpec.bundled.allSatisfy(store.isInstalled) }

    /// Load the models if they are there.
    func start() {
        guard isInstalled else { return state = .missing }
        run { try await self.load() }
    }

    func download() {
        run {
            self.state = .downloading(0)
            let (progress, report) = AsyncStream.makeStream(of: Int64.self, bufferingPolicy: .bufferingNewest(1))
            let display = Task {
                for await bytes in progress {
                    self.state = .downloading(bytes)
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            defer {
                report.finish()
                display.cancel()
            }
            try await self.store.download(ModelSpec.bundled) { report.yield($0) }
            report.finish()
            await display.value
            try await self.load()
        }
    }

    /// Keeps what has arrived, so the download can go on later.
    func pause() {
        work?.cancel()
        state = .missing
    }

    private func run(_ job: @escaping () async throws -> Void) {
        work?.cancel()
        work = Task {
            do {
                try await job()
            } catch {
                guard !Task.isCancelled else { return }
                log.error("models: \(error)")
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func load() async throws {
        state = .loading
        let start = ContinuousClock.now
        let folders = ModelSpec.bundled.map(store.folder)
        pipeline = try await Self.load(speech: folders[0], cleanup: folders[1])
        state = .ready
        log.notice("models ready in \(start.duration(to: .now) / .seconds(1), format: .fixed(precision: 2)) s")
    }

    @concurrent
    private nonisolated static func load(speech: URL, cleanup: URL) async throws -> DictationPipeline {
        let recognizer = NemotronRecognizer()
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
