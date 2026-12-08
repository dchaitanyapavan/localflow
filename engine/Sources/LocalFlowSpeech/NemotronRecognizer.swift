import AVFoundation
import CoreML
import FluidAudio
import Foundation
import LocalFlowCore

/// NVIDIA Nemotron streaming 0.6B (English) through FluidAudio, on the Neural Engine.
///
/// The decoder never revises tokens, so everything up to the previous chunk is committed and only the
/// newest chunk is provisional (its last word may still be incomplete).
public actor NemotronRecognizer: SpeechRecognizer {
    public nonisolated let name: String
    private let manager: StreamingNemotronAsrManager
    private var isPrepared = false
    private var continuation: AsyncStream<ASREvent>.Continuation?
    private var lastText = ""
    /// Seconds of silence added before and after each utterance. Without it the model drops first and last words.
    private let leadIn: Double, leadOut: Double
    private static let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    public init(name: String = "nemotron-560ms", leadIn: Double = 0.3, leadOut: Double = 0.3) {
        self.name = name
        self.leadIn = leadIn
        self.leadOut = leadOut
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        manager = StreamingNemotronAsrManager(configuration: configuration)
    }

    public func prepare(modelDir: URL) async throws {
        try await manager.loadModels(from: modelDir)
        isPrepared = true
    }

    public func start() async throws -> AsyncStream<ASREvent> {
        guard isPrepared else { throw SpeechError.notPrepared }
        // finish() leaves encoder state behind, so every utterance starts from a full reset.
        await manager.reset()
        lastText = ""
        continuation?.finish()
        let (stream, continuation) = AsyncStream.makeStream(of: ASREvent.self, bufferingPolicy: .bufferingNewest(8))
        self.continuation = continuation
        try await append(Self.silence(leadIn))
        return stream
    }

    public func feed(_ samples: [Float]) async throws {
        guard !samples.isEmpty else { return }
        try await append(samples)
        try await manager.processBufferedAudio()
        let text = await manager.getPartialTranscript()
        if text != lastText {
            let committed = text.hasPrefix(lastText) ? lastText : ""
            continuation?.yield(.partial(committed: committed, provisional: String(text.dropFirst(committed.count))))
            lastText = text
        }
    }

    /// The last word may still grow, so it doesn't count yet.
    public func committedWords() async -> [TimedWord] { Self.words(from: await manager.getTokenTimings()).dropLast() }

    public func finish() async throws -> Transcript {
        try await append(Self.silence(leadOut))
        // finish() handles at most one chunk, so drain the whole ones first.
        try await manager.processBufferedAudio()
        let (text, timings) = try await manager.finishWithTokenTimings()
        continuation?.finish()
        continuation = nil
        return Transcript(
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            words: Self.words(from: timings))
    }

    public func cancel() async {
        await manager.reset()
        continuation?.finish()
        continuation = nil
    }

    private static func silence(_ seconds: Double) -> [Float] { Array(repeating: 0, count: Int(seconds * 16_000)) }

    private func append(_ samples: [Float]) async throws {
        guard !samples.isEmpty else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(samples.count)),
            let channel = buffer.floatChannelData?[0]
        else { throw SpeechError.badAudio("could not allocate a \(samples.count)-sample buffer") }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        try await manager.appendAudio(buffer)
    }

    /// Group sub-word tokens into words at the SentencePiece word marker.
    static func words(from timings: [TokenTiming]) -> [TimedWord] {
        var words: [TimedWord] = []
        for t in timings {
            let startsWord = t.token.hasPrefix("▁") || t.token.hasPrefix(" ")
            let piece = t.token.replacingOccurrences(of: "▁", with: "").trimmingCharacters(in: .whitespaces)
            if startsWord || words.isEmpty {
                words.append(TimedWord(text: piece, start: t.startTime, end: t.endTime))
            } else {
                words[words.count - 1].text += piece
                words[words.count - 1].end = t.endTime
            }
        }
        return words
    }
}
