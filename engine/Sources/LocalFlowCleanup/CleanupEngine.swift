import Foundation
import LocalFlowCore
import MLX
import MLXLLM
import MLXLMCommon

public struct CleanupOptions: Sendable {
    /// Reuse the model state for the instructions, which are the same every time.
    public var prefixCache = true
    /// Tokens to guess per pass by copying from the input. 0 decodes one token at a time.
    public var draftLength = 7
    /// Length cap, loop detection, time limit and falling back to the dictated text.
    public var guardrails = true
    /// Longer dictations are cleaned in pieces of at most this many words.
    public var maxWords = Chunker.maxWords
    /// Output limit when guardrails are off.
    public var maxTokens = 512
    /// Repetition penalty on generated tokens, always on. Off by default: at every strength tested it made more
    /// outputs worse than better (notebook 10).
    public var penalty: Float?
    /// Penalty for the one retry after a loop. nil = no retry.
    public var retryPenalty: Float? = 1.1

    public init() {}

    /// Same steps as `clean_text` in scripts/cleanup_infer.py, for the parity test.
    public static var reference: CleanupOptions {
        var options = CleanupOptions()
        options.prefixCache = false
        options.draftLength = 0
        options.guardrails = false
        return options
    }
}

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
}

/// The fine-tuned Qwen3 cleanup model. Runs one request at a time and never touches the network.
public actor CleanupEngine {
    private let model: any LanguageModel
    private let tokenizer: any MLXLMCommon.Tokenizer
    private let stopTokens: Set<Int>
    private let prefix: [Int]
    private let prefixState: [any KVCache]

    public init(modelDir: URL) async throws {
        // MLX keeps freed buffers for reuse. A small pool is enough here and keeps the app's memory down.
        Memory.cacheLimit = 128 << 20
        let context = try await LLMModelFactory.shared.load(from: modelDir, using: LocalTokenizerLoader())
        model = context.model
        tokenizer = context.tokenizer
        stopTokens = Set(["<|im_end|>", "<|endoftext|>"].compactMap(context.tokenizer.convertTokenToId))
        // The instructions are whatever two different prompts have in common.
        let a = try Self.prompt("a", context.tokenizer), b = try Self.prompt("b", context.tokenizer)
        prefix = zip(a, b).prefix { $0 == $1 }.map(\.0)
        prefixState = try context.model.newCache(parameters: nil)
        _ = context.model(MLXArray(prefix.map(Int32.init))[.newAxis], cache: prefixState)
        eval(prefixState)
    }

    public func promptTokens(_ raw: String) throws -> [Int] { try Self.prompt(raw, tokenizer) }

    /// Clean a whole dictation, in pieces if it is long.
    public func clean(_ transcript: Transcript, options: CleanupOptions = .init()) throws -> CleanupResult {
        let start = ContinuousClock.now
        var total = CleanupResult(), texts: [String] = [], modelTexts: [String] = []
        for chunk in options.guardrails ? Chunker.split(transcript, maxWords: options.maxWords) : [transcript.text] {
            let part = try cleanChunk(chunk, options)
            texts.append(part.text)
            modelTexts.append(part.modelText)
            total.fallbacks += part.fallbacks
            total.retries += part.retries
            total.outputTokens += part.outputTokens
            total.passes += part.passes
        }
        total.text = Chunker.join(texts)
        total.modelText = Chunker.join(modelTexts)
        total.duration = .now - start
        return total
    }

    private func cleanChunk(_ raw: String, _ options: CleanupOptions) throws -> CleanupResult {
        let deadline = ContinuousClock.now + Guardrails.timeLimit
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return CleanupResult() }
        var result = CleanupResult()
        var penalty = options.penalty
        while true {
            let output = try generate(raw, options, penalty: penalty, deadline: deadline)
            result.outputTokens += output.tokens.count
            result.passes += output.passes
            result.modelText = Guardrails.tidy(tokenizer.decode(tokenIds: output.tokens, skipSpecialTokens: false))
            guard options.guardrails else { break }
            let problem = output.problem ?? Guardrails.check(output: result.modelText, raw: trimmed)
            if problem == .loop, result.retries == 0, let retryPenalty = options.retryPenalty {
                penalty = retryPenalty
                result.retries = 1
                continue
            }
            if let problem { result.fallbacks = [problem] }
            break
        }
        result.text = result.fallbacks.isEmpty ? result.modelText : trimmed
        return result
    }

    private struct Output {
        var tokens: [Int] = []
        var passes = 0
        var problem: FallbackReason?
    }

    /// Greedy decoding. Each pass feeds the last token plus some guesses and keeps the guesses the model agrees with.
    private func generate(
        _ raw: String, _ options: CleanupOptions, penalty: Float?, deadline: ContinuousClock.Instant
    ) throws -> Output {
        var prompt = try promptTokens(raw)[...]
        let input = tokenizer.encode(text: raw, addSpecialTokens: false)
        let limit = options.guardrails ? Guardrails.tokenLimit(inputTokens: input.count) : options.maxTokens
        let cache: [any KVCache]
        if options.prefixCache, prompt.starts(with: prefix), prompt.count > prefix.count + 1 {
            cache = prefixState.map { $0.copy() }
            prompt = prompt.dropFirst(prefix.count)
        } else {
            cache = try model.newCache(parameters: nil)
        }
        // Everything but the last prompt token first, as mlx-lm does.
        _ = model(MLXArray(prompt.dropLast().map(Int32.init))[.newAxis], cache: cache)
        eval(cache)

        var output = Output(), loop = LoopDetector()
        var lookup = PromptLookup(input: input, draftLength: options.draftLength)
        var last = prompt.last!
        while output.tokens.count < limit {
            try Task.checkCancellation()
            if options.guardrails, ContinuousClock.now > deadline { output.problem = .timeout; return output }
            let draft = lookup.draft(after: output.tokens)
            let logits = model(MLXArray(([last] + draft).map(Int32.init))[.newAxis], cache: cache)[0]
            let choices = Self.pick(logits, after: output.tokens, draft: draft, penalty: penalty)
            let agreed = zip(draft, choices).prefix { $0 == $1 }.count
            lookup.accepted(agreed)
            cache.forEach { $0.trim(draft.count - agreed) }
            output.passes += 1
            for token in choices.prefix(agreed + 1) {
                if stopTokens.contains(token) { return output }
                output.tokens.append(token)
                if options.guardrails, loop.append(token) { output.problem = .loop; return output }
                if output.tokens.count == limit { break }
                last = token
            }
        }
        if options.guardrails { output.problem = .tooLong }
        return output
    }

    /// The model's choice after each fed token. `logits` has one row per token.
    private static func pick(_ logits: MLXArray, after output: [Int], draft: [Int], penalty: Float?) -> [Int] {
        var rows = logits
        if let penalty {
            rows = stacked((0...draft.count).map { i in
                let row = logits[i]
                let recent = Set((output.suffix(32) + draft.prefix(i)).suffix(32))
                guard !recent.isEmpty else { return row }
                let ids = MLXArray(recent.map(Int32.init))
                let values = row[ids]
                row[ids] = which(values .< 0, values * penalty, values / penalty)
                return row
            })
        }
        // mlx-lm compares log-probabilities; at 16-bit precision that can settle ties differently from raw logits.
        let logprobs = rows - logSumExp(rows, axis: -1, keepDims: true)
        return argMax(logprobs, axis: -1).asArray(Int32.self).map(Int.init)
    }

    private static func prompt(_ raw: String, _ tokenizer: any MLXLMCommon.Tokenizer) throws -> [Int] {
        try tokenizer.applyChatTemplate(
            messages: [["role": "system", "content": CleanupPrompt.text], ["role": "user", "content": raw]],
            tools: nil, additionalContext: ["enable_thinking": false])
    }
}
