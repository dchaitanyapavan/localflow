import AVFoundation
import LocalFlowCore
import Speech

/// Apple's built-in on-device transcriber (macOS 26 and later). Needs no model download from us.
@available(macOS 26, *)
public actor AppleRecognizer: SpeechRecognizer {
    public nonisolated let name = "apple"
    private let locale: Locale
    private var format: AVAudioFormat?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, any Error>?
    private var continuation: AsyncStream<ASREvent>.Continuation?
    private var committed: [TimedWord] = []
    private var committedText = ""

    public init(locale: Locale = Locale(identifier: "en_GB")) { self.locale = locale }

    /// Throws if macOS hasn't installed the language yet. `modelDir` is not used.
    public func prepare(modelDir: URL) async throws {
        let installed = await SpeechTranscriber.installedLocales.map { $0.identifier(.bcp47) }
        guard installed.contains(locale.identifier(.bcp47)) else { throw SpeechError.notPrepared }
        format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [makeTranscriber()])
    }

    private func makeTranscriber() -> SpeechTranscriber {
        SpeechTranscriber(
            locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults],
            attributeOptions: [.audioTimeRange])
    }

    public func start() async throws -> AsyncStream<ASREvent> {
        guard let format else { throw SpeechError.notPrepared }
        await cancel()
        committed = []
        committedText = ""
        let transcriber = makeTranscriber()
        let analyzer = SpeechAnalyzer(
            modules: [transcriber], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        try await analyzer.prepareToAnalyze(in: format)
        let (audio, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let (stream, continuation) = AsyncStream.makeStream(of: ASREvent.self, bufferingPolicy: .bufferingNewest(8))
        self.input = input
        self.analyzer = analyzer
        self.continuation = continuation
        results = Task {
            for try await result in transcriber.results { handle(result) }
        }
        try await analyzer.start(inputSequence: audio)
        return stream
    }

    public func feed(_ samples: [Float]) async throws {
        guard let format, let input, !samples.isEmpty else { return }
        guard format.sampleRate == 16_000, format.commonFormat == .pcmFormatInt16,
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
            let channel = buffer.int16ChannelData?[0]
        else { throw SpeechError.badAudio("unexpected transcriber format \(format)") }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (i, sample) in samples.enumerated() { channel[i] = Int16(max(-1, min(1, sample)) * 32_767) }
        input.yield(AnalyzerInput(buffer: buffer))
    }

    public func finish() async throws -> Transcript {
        input?.finish()
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        try await results?.value
        continuation?.finish()
        (analyzer, input, results, continuation) = (nil, nil, nil, nil)
        return Transcript(text: committedText.trimmingCharacters(in: .whitespacesAndNewlines), words: committed)
    }

    public func cancel() async {
        input?.finish()
        await analyzer?.cancelAndFinishNow()
        results?.cancel()
        continuation?.finish()
        (analyzer, input, results, continuation) = (nil, nil, nil, nil)
    }

    public func committedWords() async -> [TimedWord] { committed }

    private func handle(_ result: SpeechTranscriber.Result) {
        let text = String(result.text.characters)
        guard result.isFinal else {
            continuation?.yield(.partial(committed: committedText, provisional: text))
            return
        }
        committedText += text
        committed += text.split(whereSeparator: \.isWhitespace).map {
            TimedWord(text: String($0), start: result.range.start.seconds, end: result.range.end.seconds)
        }
        continuation?.yield(.partial(committed: committedText, provisional: ""))
    }
}
