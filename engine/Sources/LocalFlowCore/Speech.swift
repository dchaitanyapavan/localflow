import Foundation

/// What a recogniser reports while audio is still arriving. Both carry the whole text so far.
public enum ASREvent: Sendable, Equatable {
    /// May still change. `committed` is the stable prefix, `provisional` the part after it.
    case partial(committed: String, provisional: String)
}

public struct TimedWord: Sendable, Equatable, Codable {
    public var text: String
    public var start: Double
    public var end: Double
    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

public struct Transcript: Sendable, Equatable {
    public var text: String
    /// Empty when the engine gives no timings.
    public var words: [TimedWord]
    public init(text: String, words: [TimedWord] = []) {
        self.text = text
        self.words = words
    }
}

/// A streaming speech engine. One utterance at a time: start, feed…, then finish or cancel.
public protocol SpeechRecognizer: Sendable {
    var name: String { get }
    /// Load models from a local folder. Never touches the network.
    func prepare(modelDir: URL) async throws
    func start() async throws -> AsyncStream<ASREvent>
    /// 16 kHz mono samples in -1…1.
    func feed(_ samples: [Float]) async throws
    /// The part that won't change any more, so long dictations can be cleaned up while you are still talking.
    func committedWords() async -> [TimedWord]
    func finish() async throws -> Transcript
    func cancel() async
}

public enum SpeechError: Error, Equatable {
    case notPrepared
    case badAudio(String)
}
