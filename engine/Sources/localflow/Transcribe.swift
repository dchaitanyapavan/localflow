import ArgumentParser
import Foundation
import LocalFlowCore
import LocalFlowSpeech

struct Transcribe: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Turn audio files into text, as fast as possible.")
    struct Row: Encodable { var id: String, transcript: String, words: Int, audioS: Double, busyS: Double, tailS: Double }

    @Option(help: "Speech model folder, or apple[:locale] for the built-in transcriber.") var model = "models/asr/nemotron-560ms"
    @Option(help: "Seconds of silence added before the audio.") var leadIn = 0.3
    @Option(help: "Seconds of silence added after the audio.") var leadOut = 0.3
    @Option(help: "Write JSON lines here instead of printing. Must not exist yet.") var output: String?
    @Argument(help: "Audio files, or one .txt file that lists them.") var files: [String]

    func run() async throws {
        if let output, FileManager.default.fileExists(atPath: output) { throw ValidationError("\(output) already exists") }
        let recognizer = try makeRecognizer(model, leadIn: leadIn, leadOut: leadOut)
        try await recognizer.prepare(modelDir: URL(filePath: model))
        let encoder = JSONEncoder(), clock = ContinuousClock()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        var data = Data()
        for file in try expandFileList(files) {
            let url = URL(filePath: file), samples = try AudioFile.samples(at: url), start = clock.now
            _ = try await recognizer.start()
            for i in stride(from: 0, to: samples.count, by: 1_600) {
                try await recognizer.feed(Array(samples[i..<min(i + 1_600, samples.count)]))
            }
            let tail = clock.now
            let transcript = try await recognizer.finish()
            guard output != nil else { print(transcript.text); continue }
            data += try encoder.encode(Row(
                id: url.deletingPathExtension().lastPathComponent, transcript: transcript.text, words: transcript.words.count,
                audioS: Double(samples.count) / 16_000, busyS: ms(clock.now - start) / 1_000, tailS: ms(clock.now - tail) / 1_000))
            data += Data("\n".utf8)
        }
        if let output { try data.write(to: URL(filePath: output), options: .withoutOverwriting) }
    }
}

/// A single .txt argument is read as a list of files, one per line.
func expandFileList(_ files: [String]) throws -> [String] {
    guard files.count == 1, files[0].hasSuffix(".txt") else { return files }
    return try String(contentsOfFile: files[0], encoding: .utf8).split(separator: "\n").map(String.init)
}

/// The folder name decides which engine runs.
func makeRecognizer(_ model: String, leadIn: Double = 0.3, leadOut: Double = 0.3) throws -> any SpeechRecognizer {
    if model.hasPrefix("apple") {
        guard #available(macOS 26, *) else { throw ValidationError("the built-in transcriber needs macOS 26") }
        return AppleRecognizer(locale: Locale(identifier: model.split(separator: ":").dropFirst().first.map(String.init) ?? "en_GB"))
    }
    return model.contains("whisper") ? WhisperKitRecognizer() : NemotronRecognizer(leadIn: leadIn, leadOut: leadOut)
}
