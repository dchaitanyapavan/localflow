/// The words shown in the pill while you talk.
public struct LiveText: Sendable, Equatable {
    /// Won't change any more.
    public var committed = ""
    /// The newest words, which may still change.
    public var provisional = ""
    public init(committed: String = "", provisional: String = "") {
        self.committed = committed
        self.provisional = provisional
    }

    public var isEmpty: Bool { committed.isEmpty && provisional.isEmpty }

    /// From a recogniser event, with the same "no wait" repair the final text gets.
    public init(_ event: ASREvent) {
        guard case .partial(let committed, let provisional) = event else { self.init(); return }
        let words = (committed + provisional).split(whereSeparator: \.isWhitespace).map { TimedWord(text: String($0), start: 0, end: 0) }
        let fixed = SpeechFixes.apply(words).map(\.text)
        let stable = committed.split(whereSeparator: \.isWhitespace).count
        self.init(committed: fixed.prefix(stable).joined(separator: " "), provisional: fixed.dropFirst(stable).joined(separator: " "))
    }

    /// The newest whole words that fit in about `limit` characters, with "…" in front if anything was cut.
    public func tail(_ limit: Int = 150) -> LiveText {
        let words = committed.split(whereSeparator: \.isWhitespace).map { ($0, false) }
            + provisional.split(whereSeparator: \.isWhitespace).map { ($0, true) }
        var length = 0, kept = 0
        for (word, _) in words.reversed() {
            if kept > 0, length + 1 + word.count > limit { break }
            length += word.count + (kept > 0 ? 1 : 0)
            kept += 1
        }
        let shown = words.suffix(kept)
        let dark = shown.filter { !$0.1 }.map(\.0).joined(separator: " ")
        return LiveText(committed: (kept < words.count ? "…" : "") + dark, provisional: shown.filter(\.1).map(\.0).joined(separator: " "))
    }

    /// With a space between the two parts.
    public var spacedProvisional: String { committed.isEmpty || committed == "…" || provisional.isEmpty ? provisional : " " + provisional }
}
