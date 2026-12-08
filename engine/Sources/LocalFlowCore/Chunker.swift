import Foundation

/// Splits long dictations into pieces the cleanup model handles well.
public enum Chunker {
    /// The model saw mostly 20-100 word dictations in training. In one piece, long ones lose text (notebook 10).
    public static let maxWords = 100

    /// How many words to clean as the first piece, or nil if the text is short enough to clean in one go.
    ///
    /// Order of preference: the last sentence end, the longest pause, the word limit.
    public static func firstCut(_ words: [TimedWord], maxWords: Int = maxWords) -> Int? {
        guard words.count > maxWords else { return nil }
        // Don't cut off tiny pieces: the model needs context to apply corrections.
        let cuts = (maxWords * 2 / 5)...maxWords
        if let cut = cuts.last(where: { endsSentence(words, at: $0 - 1) }) { return cut }
        let pause = { (cut: Int) in words[cut].start - words[cut - 1].end }
        if let cut = cuts.max(by: { pause($0) < pause($1) }), pause(cut) > 0.15 { return cut }
        return maxWords
    }

    public static func split(_ transcript: Transcript, maxWords: Int = maxWords) -> [String] {
        let pieces = transcript.text.split(whereSeparator: \.isWhitespace)
        guard pieces.count > maxWords else { return [transcript.text] }
        let timed = transcript.words.count == pieces.count
        var words = timed ? transcript.words : pieces.map { TimedWord(text: String($0), start: 0, end: 0) }
        var chunks: [String] = []
        while let cut = firstCut(words, maxWords: maxWords) {
            chunks.append(words.prefix(cut).map(\.text).joined(separator: " "))
            words.removeFirst(cut)
        }
        chunks.append(words.map(\.text).joined(separator: " "))
        return chunks
    }

    /// Lists keep their own lines; everything else flows on.
    public static func join(_ chunks: [String]) -> String {
        chunks.reduce(into: "") { text, chunk in
            guard !text.isEmpty else { text = chunk; return }
            text += (text.contains("\n") || chunk.contains("\n") ? "\n" : " ") + chunk
        }
    }

    private static func endsSentence(_ words: [TimedWord], at index: Int) -> Bool {
        let word = words[index].text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'”’)]"))
        guard let last = word.last, ".!?".contains(last) else { return false }
        // "e.g. this" is not a sentence end.
        return words.indices.contains(index + 1) ? words[index + 1].text.first?.isLowercase != true : true
    }
}
