import Foundation
import Testing
@testable import LocalFlowCore

/// Hears one scripted word per 0.1 s of audio.
private actor FakeRecognizer: SpeechRecognizer {
    nonisolated let name = "fake"
    let script: [String]
    var heard = 0, cancelled = false
    init(_ script: [String]) { self.script = script }
    func prepare(modelDir: URL) async throws {}
    func start() async throws -> AsyncStream<ASREvent> { heard = 0; return AsyncStream { $0.finish() } }
    func feed(_ samples: [Float]) async throws { heard += samples.count / 1_600 }
    func committedWords() async -> [TimedWord] { words }
    func finish() async throws -> Transcript { Transcript(text: words.map(\.text).joined(separator: " "), words: words) }
    func cancel() async { cancelled = true }
    private var words: [TimedWord] { script.prefix(heard).enumerated().map { TimedWord(text: $1, start: Double($0), end: Double($0) + 1) } }
}

private actor FakeCleaner: TextCleaner {
    var pieces: [String] = []
    let fails: Bool
    init(fails: Bool = false) { self.fails = fails }
    func cleanPiece(_ text: String) async throws -> CleanupResult {
        pieces.append(text)
        if fails { throw SpeechError.notPrepared }
        var result = CleanupResult()
        result.text = text.uppercased()
        return result
    }
}

private func dictate(_ script: [String], cleaner: FakeCleaner, beforeFinish: () async -> Void = {}) async throws -> Dictation {
    let pipeline = DictationPipeline(recognizer: FakeRecognizer(script), cleaner: cleaner)
    _ = try await pipeline.start()
    for _ in script { try await pipeline.feed([Float](repeating: 0, count: 1_600)) }
    await beforeFinish()
    return try await pipeline.finish()
}

@Suite struct DictationPipelineTests {
    @Test func `short dictation is cleaned in one piece`() async throws {
        let cleaner = FakeCleaner()
        let result = try await dictate(["hello", "there"], cleaner: cleaner)
        #expect(result.text == "HELLO THERE" && result.raw == "hello there")
        #expect(await cleaner.pieces == ["hello there"])
    }

    @Test func `long dictation loses nothing and starts early`() async throws {
        let script = (1...350).map { "w\($0)" }, cleaner = FakeCleaner()
        let result = try await dictate(script, cleaner: cleaner) {
            for _ in 0..<200 where await cleaner.pieces.count < 3 { try? await Task.sleep(for: .milliseconds(5)) }
            #expect(await cleaner.pieces.count == 3)
        }
        #expect(result.text == script.joined(separator: " ").uppercased())
    }

    @Test func `a failing model keeps the dictated text`() async throws {
        let result = try await dictate(["hello"], cleaner: FakeCleaner(fails: true))
        #expect(result.text == "hello" && result.fallbacks == [.failed])
    }

    @Test func `silence gives empty text`() async throws {
        let cleaner = FakeCleaner()
        #expect(try await dictate([], cleaner: cleaner).text.isEmpty)
        #expect(await cleaner.pieces.isEmpty)
    }
}
