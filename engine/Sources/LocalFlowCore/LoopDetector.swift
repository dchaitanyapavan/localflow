/// Spots a model that has started repeating itself, one token at a time.
///
/// A loop is the same block of 1–24 tokens at least 4 times in a row, covering at least 20 tokens. The second
/// condition keeps real text like `8.8.8.8` or `0000011` from tripping it.
public struct LoopDetector: Sendable {
    static let maxPeriod = 24, minRepeats = 4, minTokens = 20

    private var tokens: [Int] = []
    /// matches[p]: how many tokens in a row equal the one p places earlier.
    private var matches = [Int](repeating: 0, count: maxPeriod + 1)

    public init() {}

    /// Returns true as soon as the sequence counts as a loop.
    public mutating func append(_ token: Int) -> Bool {
        tokens.append(token)
        let last = tokens.count - 1
        var looping = false
        for period in 1...Self.maxPeriod where last >= period {
            matches[period] = tokens[last] == tokens[last - period] ? matches[period] + 1 : 0
            if matches[period] + period >= max(Self.minTokens, Self.minRepeats * period) { looping = true }
        }
        return looping
    }
}
