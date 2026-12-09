import Foundation

public struct CleanupResult: Sendable {
    /// What to paste.
    public var text = ""
    /// What the model wrote, even if it was rejected.
    public var modelText = ""
    /// One entry per piece that was left as dictated.
    public var fallbacks: [FallbackReason] = []
    public var retries = 0
    public var outputTokens = 0
    public var passes = 0
    public var duration: Duration = .zero
    public init() {}
}

public protocol TextCleaner: Sendable {
    /// Clean one piece of at most `Chunker.maxWords` words.
    func cleanPiece(_ text: String) async throws -> CleanupResult
}

public struct Dictation: Sendable {
    /// As heard, before cleanup.
    public var raw = ""
    /// What to paste. Empty if nothing was heard.
    public var text = ""
    public var fallbacks: [FallbackReason] = []
    /// From finish() to the final transcript, and from there to the cleaned text.
    public var speechTail: Duration = .zero
    public var cleanupTail: Duration = .zero
}

/// One dictation from audio to finished text: start, feed…, then finish or cancel.
///
/// Long dictations are cleaned piece by piece while you are still talking, so there is no long wait at the end.
public actor DictationPipeline {
    private let recognizer: any SpeechRecognizer
    private let cleaner: any TextCleaner
    private var pieces: [Task<CleanupResult, any Error>] = []
    /// Words already handed to the cleaner.
    private var sent = 0
    private var samplesSinceCheck = 0
    /// Off: paste what was heard, without the cleanup model.
    private var cleans = true

    public init(recognizer: any SpeechRecognizer, cleaner: any TextCleaner) {
        self.recognizer = recognizer
        self.cleaner = cleaner
    }

    public func start(cleanup: Bool = true) async throws -> AsyncStream<ASREvent> {
        dropPieces()
        cleans = cleanup
        return try await recognizer.start()
    }

    public func feed(_ samples: [Float]) async throws {
        try await recognizer.feed(samples)
        // Once per second of audio is plenty.
        samplesSinceCheck += samples.count
        guard samplesSinceCheck >= 16_000 else { return }
        samplesSinceCheck = 0
        let words = SpeechFixes.apply(await recognizer.committedWords())
        while let cut = Chunker.firstCut(Array(words.dropFirst(sent))) {
            send(words.dropFirst(sent).prefix(cut).map(\.text).joined(separator: " "))
            sent += cut
        }
    }

    public func finish() async throws -> Dictation {
        let start = ContinuousClock.now
        let words = SpeechFixes.apply(try await recognizer.finish().words)
        let heard = ContinuousClock.now
        let rest = Array(words.dropFirst(sent))
        if !rest.isEmpty {
            Chunker.split(Transcript(text: rest.map(\.text).joined(separator: " "), words: rest)).forEach(send)
        }
        var dictation = Dictation(), texts: [String] = []
        do {
            for piece in pieces {
                let result = try await piece.value
                texts.append(result.text)
                dictation.fallbacks += result.fallbacks
            }
        } catch {
            dropPieces()
            throw error
        }
        dropPieces()
        dictation.raw = words.map(\.text).joined(separator: " ")
        dictation.text = Chunker.join(texts)
        dictation.speechTail = heard - start
        dictation.cleanupTail = .now - heard
        return dictation
    }

    public func cancel() async {
        dropPieces()
        await recognizer.cancel()
    }

    private func dropPieces() {
        pieces.forEach { $0.cancel() }
        pieces = []
        sent = 0
    }

    private func send(_ text: String) {
        pieces.append(Task { [cleaner, cleans] in
            guard cleans else {
                var result = CleanupResult()
                result.text = text
                result.modelText = text
                return result
            }
            do {
                return try await cleaner.cleanPiece(text)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A broken model must not lose what was said.
                var result = CleanupResult()
                result.text = text
                result.fallbacks = [.failed]
                return result
            }
        })
    }
}
