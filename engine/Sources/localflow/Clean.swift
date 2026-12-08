import ArgumentParser
import Foundation
import LocalFlowCleanup
import LocalFlowCore
import LocalFlowSpeech

struct CleanupFlags: ParsableArguments {
    @Option(help: "Cleanup model folder.") var model = "models/qwen3-0.6b-cleanup-8bit"
    @Flag(help: "Decode exactly like the Python reference: no prefix cache, no guessing, no guardrails.") var reference = false
    @Flag(help: "Turn off the instruction cache.") var noPrefixCache = false
    @Flag(help: "Turn off guardrails.") var noGuardrails = false
    @Option(help: "Tokens to guess per pass.") var draft: Int?
    @Option(help: "Words per piece for long dictations.") var maxWords: Int?
    @Option(help: "Repetition penalty, always on.") var penalty: Float?
    @Option(help: "Repetition penalty for one retry after a loop.") var retryPenalty: Float?

    var options: CleanupOptions {
        var options = reference ? .reference : CleanupOptions()
        if noPrefixCache { options.prefixCache = false }
        if noGuardrails { options.guardrails = false }
        if let draft { options.draftLength = draft }
        if let maxWords { options.maxWords = maxWords }
        options.penalty = penalty ?? options.penalty
        options.retryPenalty = retryPenalty ?? options.retryPenalty
        return options
    }
}

struct Clean: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Clean up dictated text from the arguments or standard input.")
    @OptionGroup var flags: CleanupFlags
    @Argument var text: [String] = []

    func run() async throws {
        let raw = text.isEmpty ? String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) : text.joined(separator: " ")
        let engine = try await CleanupEngine(modelDir: URL(filePath: flags.model))
        let result = try await engine.clean(Transcript(text: raw), options: flags.options)
        print(result.text)
        let note = result.fallbacks.isEmpty ? "" : ", left as dictated: \(result.fallbacks.map(\.rawValue).joined(separator: ", "))"
        FileHandle.standardError.write(Data(String(format: "%.0f ms, %d tokens in %d passes%@\n", ms(result.duration), result.outputTokens, result.passes, note).utf8))
    }
}

struct Bench: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Run the cleanup model over a JSONL file and write one JSON line per item.")
    enum Mode: String, ExpressibleByArgument { case prompt, clean }
    struct Row: Encodable {
        var id: String
        var promptIds: [Int]?
        var output: String?, modelOutput: String?, fallbacks: [String]?
        var retries: Int?, outTokens: Int?, passes: Int?, latencyS: Double?
    }

    @OptionGroup var flags: CleanupFlags
    @Option(help: "prompt = only write prompt token ids; clean = run the model.") var mode = Mode.clean
    @Option(help: "Field that holds the dictated text.") var field = "raw"
    @Option(help: "Only the first N lines.") var limit: Int?
    @Argument var input: String
    @Argument(help: "Must not exist yet.") var output: String

    func run() async throws {
        guard !FileManager.default.fileExists(atPath: output) else { throw ValidationError("\(output) already exists") }
        let lines = try String(contentsOfFile: input, encoding: .utf8).split(separator: "\n").prefix(limit ?? .max)
        let clock = ContinuousClock(), before = ProcessMemory.read(), start = clock.now
        let engine = try await CleanupEngine(modelDir: URL(filePath: flags.model))
        let load = clock.now - start
        _ = try await engine.clean(Transcript(text: "um this is a warm up"), options: flags.options)

        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.withoutEscapingSlashes]
        var data = Data(), times: [Double] = [], fallbacks: [String: Int] = [:], peak = 0.0
        for line in lines {
            guard let item = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let id = item["id"] as? String, let raw = item[field] as? String
            else { throw ValidationError("expected id and \(field) in: \(line.prefix(80))") }
            var row = Row(id: id)
            switch mode {
            case .prompt: row.promptIds = try await engine.promptTokens(raw)
            case .clean:
                let r = try await engine.clean(Transcript(text: raw), options: flags.options)
                row.output = r.text
                row.modelOutput = r.modelText
                row.fallbacks = r.fallbacks.map(\.rawValue)
                row.retries = r.retries
                row.outTokens = r.outputTokens
                row.passes = r.passes
                row.latencyS = ms(r.duration) / 1_000
                times.append(ms(r.duration))
                r.fallbacks.forEach { fallbacks[$0.rawValue, default: 0] += 1 }
            }
            data += try encoder.encode(row) + Data("\n".utf8)
            peak = max(peak, Double(ProcessMemory.read().footprint) - Double(before.footprint))
        }
        try FileManager.default.createDirectory(at: URL(filePath: output).deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: URL(filePath: output), options: .withoutOverwriting)
        print(String(format: "%d items, load %.0f ms, median %.0f ms, p95 %.0f ms, peak memory +%.0f MB, left as dictated: %@",
                     lines.count, ms(load), pct(times, 0.5), pct(times, 0.95), peak / 1e6, "\(fallbacks)"))
    }
}
