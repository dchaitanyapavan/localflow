import ArgumentParser
import Foundation
import LocalFlowCleanup
import LocalFlowCore
import LocalFlowSpeech

struct PipelineFlags: ParsableArguments {
    @Option(help: "Speech model folder, or apple[:locale] for the built-in transcriber.") var speechModel = "models/asr/nemotron-560ms"
    @Option(help: "Cleanup model folder.") var cleanupModel = "models/qwen3-0.6b-cleanup-8bit"

    func load() async throws -> DictationPipeline {
        let recognizer = try makeRecognizer(speechModel)
        async let cleaner = CleanupEngine(modelDir: URL(filePath: cleanupModel))
        try await recognizer.prepare(modelDir: URL(filePath: speechModel))
        return try await DictationPipeline(recognizer: recognizer, cleaner: cleaner)
    }
}

struct Run: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Audio files to clean text, through the same pipeline as the app.",
        discussion: "With --realtime, audio arrives at speaking speed and the key is released 50 ms after the last word.")
    struct Row: Encodable {
        var id: String, raw: String, output: String, fallbacks: [String]
        var audioS: Double, releaseToTextS: Double, extraRecordingS: Double, speechTailS: Double, cleanupTailS: Double
        var busyS: Double, footprintMb: Double, neuralMb: Double, totalMb: Double
    }

    @OptionGroup var flags: PipelineFlags
    @Flag(help: "Feed audio at speaking speed.") var realtime = false
    @Option(help: "Write JSON lines here instead of printing. Must not exist yet.") var output: String?
    @Argument(help: "Audio files, or one .txt file that lists them.") var files: [String]

    func run() async throws {
        if let output, FileManager.default.fileExists(atPath: output) { throw ValidationError("\(output) already exists") }
        let clock = ContinuousClock(), loading = clock.now
        let pipeline = try await flags.load()
        FileHandle.standardError.write(Data(String(format: "ready in %.1f s\n", ms(clock.now - loading) / 1_000).utf8))
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        if let output { FileManager.default.createFile(atPath: output, contents: nil) }
        let sink = try output.map { try FileHandle(forWritingTo: URL(filePath: $0)) }

        for file in try expandFileList(files) {
            let url = URL(filePath: file), audio = try AudioFile.samples(at: url)
            let keyUp = realtime ? min(Int((SilenceDetector.speechEnd(audio) + 0.05) * 16_000), audio.count) : audio.count
            // The clips end soon after the last word. A real microphone would keep delivering room sound.
            let samples = audio + [Float](repeating: 0, count: 8_000)
            let maxTail = realtime ? Int(SilenceDetector.maxTail * 16_000) : 0
            var silence = SilenceDetector(), fed = 0, busy = Duration.zero
            _ = try await pipeline.start()
            let start = clock.now
            while fed < keyUp || (fed < keyUp + maxTail && !silence.isQuiet) {
                let slice = Array(samples[fed..<min(fed + 320, samples.count)])
                fed += slice.count
                // A slice exists only once it has been spoken.
                if realtime { try await clock.sleep(until: start + .seconds(Double(fed) / 16_000), tolerance: .zero) }
                silence.add(slice)
                let t = clock.now
                try await pipeline.feed(slice)
                busy += clock.now - t
            }
            let released = realtime ? start + .seconds(Double(keyUp) / 16_000) : clock.now
            let stopped = clock.now
            let result = try await pipeline.finish()
            let done = clock.now
            guard let sink else { print(result.text); continue }
            let memory = ProcessMemory.read()
            try sink.write(contentsOf: try encoder.encode(Row(
                id: url.deletingPathExtension().lastPathComponent, raw: result.raw, output: result.text,
                fallbacks: result.fallbacks.map(\.rawValue), audioS: Double(audio.count) / 16_000,
                releaseToTextS: ms(done - released) / 1_000, extraRecordingS: ms(stopped - released) / 1_000,
                speechTailS: ms(result.speechTail) / 1_000, cleanupTailS: ms(result.cleanupTail) / 1_000, busyS: ms(busy) / 1_000,
                footprintMb: Double(memory.footprint) / 1e6, neuralMb: Double(memory.neural) / 1e6, totalMb: Double(memory.total) / 1e6)) + Data("\n".utf8))
        }
    }
}
