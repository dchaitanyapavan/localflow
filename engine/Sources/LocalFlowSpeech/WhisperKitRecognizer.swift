import Foundation
import LocalFlowCore
import Synchronization
@preconcurrency import WhisperKit

/// Whisper large-v3-turbo through WhisperKit. The comparison engine.
///
/// Whisper has no streaming mode, so this keeps transcribing the newest audio while you speak. All but the last
/// two segments of a pass are committed and never looked at again; finish() runs one more pass over the rest.
public actor WhisperKitRecognizer: SpeechRecognizer {
    public nonisolated let name: String
    /// Seconds of new audio before another pass is worth it.
    private static let step = 1.0
    private var kit: WhisperKit?
    private var samples: [Float] = []
    private var committed: [TimedWord] = []
    private var committedEnd = 0.0
    private var lastPassCount = 0
    private var worker: Task<Void, any Error>?
    /// Read from WhisperKit's decoding thread.
    private let isStopping = Atomic(false)
    private var continuation: AsyncStream<ASREvent>.Continuation?

    public init(name: String = "whisper-turbo") { self.name = name }

    /// Expects the tokenizer next to the model, in `<name>-tokenizer`.
    public func prepare(modelDir: URL) async throws {
        let tokenizer = modelDir.deletingLastPathComponent().appending(path: modelDir.lastPathComponent + "-tokenizer")
        let tokenizerFile = tokenizer.appending(path: "models/openai/whisper-large-v3/tokenizer.json")
        // WhisperKit would download a missing tokenizer. This app never does that on its own.
        guard FileManager.default.fileExists(atPath: tokenizerFile.path) else { throw SpeechError.notPrepared }
        kit = try await WhisperKit(WhisperKitConfig(
            modelFolder: modelDir.path, tokenizerFolder: tokenizer, verbose: false, logLevel: .error, load: true, download: false))
    }

    public func start() async throws -> AsyncStream<ASREvent> {
        guard kit != nil else { throw SpeechError.notPrepared }
        await cancel()
        samples = []
        committed = []
        committedEnd = 0
        lastPassCount = 0
        isStopping.store(false, ordering: .relaxed)
        let (stream, continuation) = AsyncStream.makeStream(of: ASREvent.self, bufferingPolicy: .bufferingNewest(8))
        self.continuation = continuation
        return stream
    }

    public func feed(_ new: [Float]) async throws {
        samples += new
        guard worker == nil, samples.count - lastPassCount >= Int(Self.step * 16_000) else { return }
        worker = Task {
            defer { worker = nil }
            let segments = try await pass(final: false)
            guard !isStopping.load(ordering: .relaxed), !segments.isEmpty else { return }
            commit(segments.dropLast(2))
            continuation?.yield(.partial(committed: Self.text(committed), provisional: " " + segments.suffix(2).map(\.text).joined()))
        }
    }

    public func finish() async throws -> Transcript {
        // Ask a running pass to stop early, then transcribe everything that isn't committed yet.
        isStopping.store(true, ordering: .relaxed)
        _ = try? await worker?.value
        commit(try await pass(final: true)[...])
        continuation?.finish()
        continuation = nil
        return Transcript(text: Self.text(committed), words: committed)
    }

    public func cancel() async {
        isStopping.store(true, ordering: .relaxed)
        _ = try? await worker?.value
        continuation?.finish()
        continuation = nil
    }

    public func committedWords() async -> [TimedWord] { committed }

    private struct Segment { var text: String, start: Double, end: Double }

    private func pass(final: Bool) async throws -> [Segment] {
        guard let kit else { throw SpeechError.notPrepared }
        let offset = committedEnd, count = samples.count
        let audio = Array(samples.dropFirst(Int(offset * 16_000)))
        guard audio.count > 1_600 else { return [] }
        lastPassCount = count
        let options = DecodingOptions(
            language: "en", temperatureFallbackCount: final ? 2 : 0, skipSpecialTokens: true, suppressBlank: true)
        let results = try await kit.transcribe(audioArray: audio, decodeOptions: options) { [self] _ in
            !final && isStopping.load(ordering: .relaxed) ? false : nil
        }
        return results.flatMap(\.segments).map {
            Segment(text: $0.text, start: offset + Double($0.start), end: offset + Double($0.end))
        }
    }

    private func commit(_ segments: ArraySlice<Segment>) {
        for segment in segments {
            committed += segment.text.split(whereSeparator: \.isWhitespace).map {
                TimedWord(text: String($0), start: segment.start, end: segment.end)
            }
            committedEnd = segment.end
        }
    }

    private static func text(_ words: [TimedWord]) -> String { words.map(\.text).joined(separator: " ") }
}
