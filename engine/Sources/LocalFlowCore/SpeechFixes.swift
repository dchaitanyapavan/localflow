import Foundation


/// Repairs one mishearing that matters a lot here: "no wait", the most common way to correct yourself, often comes
/// out as "no weight" (and before a number, "no way"). Real uses like "no weight loss" are left alone.
public enum SpeechFixes {
    private static let before: Set = [
        "is", "are", "was", "were", "has", "have", "had", "with", "at", "of", "there's", "it's", "put", "puts", "give", "gives",
        "carry", "carries", "lost", "gained", "add", "adds", "lift", "lifting", "virtually", "almost", "holds", "bears",
    ]
    private static let after: Set = [
        "loss", "gain", "limit", "limits", "change", "changes", "training", "bearing", "on", "at", "to", "behind", "restriction",
        "restrictions", "difference", "class", "lifting", "whatsoever", "attached", "added",
    ]
    private static let numbers: Set = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen",
        "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty",
        "seventy", "eighty", "ninety",
    ]

    public static func apply(_ words: [TimedWord]) -> [TimedWord] {
        var words = words
        let plain = words.map { $0.text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" } }
        for i in words.indices.dropFirst() where plain[i - 1] == "no" {
            let previous = i > 1 ? plain[i - 2] : "", next = i + 1 < plain.count ? plain[i + 1] : ""
            let isNumber = numbers.contains(next) || next.first?.isNumber == true
            guard !before.contains(previous), plain[i] == "weight" && !after.contains(next) || plain[i] == "way" && isNumber
            else { continue }
            words[i].text = words[i].text.replacingOccurrences(of: plain[i], with: "wait", options: .caseInsensitive)
        }
        return words
    }
}
