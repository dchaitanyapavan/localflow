/// Guesses the next output tokens by copying from the input.
///
/// Cleaned text is mostly the dictated text, so after matching the last few output tokens in the input, what
/// follows there is a good guess. The model checks all guesses in one pass, which is far cheaper than one pass
/// per token and never changes what it would have picked (apart from rounding).
public struct PromptLookup: Sendable {
    private let input: [Int]
    private let draftLength: Int
    /// Where copying left off. Matches at or after this point are preferred.
    private var cursor = 0
    private var draftStart: Int?

    public init(input: [Int], draftLength: Int) {
        self.input = input
        self.draftLength = draftLength
    }

    public mutating func draft(after output: [Int]) -> [Int] {
        draftStart = output.isEmpty ? 0 : match(output)
        guard draftLength > 0, let start = draftStart else { return [] }
        return Array(input[start..<min(start + draftLength, input.count)])
    }

    /// Tell the lookup how many of the guesses were right.
    public mutating func accepted(_ count: Int) {
        if let draftStart { cursor = draftStart + count }
    }

    private func match(_ output: [Int]) -> Int? {
        for length in [3, 2, 1] where output.count >= length && input.count >= length {
            let tail = output.suffix(length)
            let ends = (length...input.count).filter { input[($0 - length)..<$0].elementsEqual(tail) }
            if let end = ends.first(where: { $0 >= cursor }) ?? ends.last { return end }
        }
        return nil
    }
}
