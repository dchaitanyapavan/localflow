import Foundation

/// Why a piece of text was pasted as dictated instead of cleaned.
public enum FallbackReason: String, Sendable, Codable, CaseIterable {
    case loop, tooLong, empty, thinking, lostContent, invented, timeout, failed
}

/// Checks that keep a misbehaving model from ever pasting garbage.
public enum Guardrails {
    public static let timeLimit: Duration = .milliseconds(2_500)

    public static func tokenLimit(inputTokens: Int) -> Int { inputTokens * 3 / 2 + 32 }

    /// Looks at a finished output. Returns nil if it is fine to use.
    public static func check(output: String, raw: String) -> FallbackReason? {
        if output.isEmpty { return .empty }
        if output.contains("<think>") || output.contains("</think>") { return .thinking }
        if Double(output.count) > 1.6 * Double(raw.count) + 20 { return .tooLong }
        if raw.split(whereSeparator: \.isWhitespace).count >= 12, output.count * 4 < raw.count { return .lostContent }
        if mostlyInvented(output, raw: raw) { return .invented }
        return nil
    }

    /// True if over 40% of the output's words were never said: the model answered instead of cleaning up.
    /// Spaces are ignored in `raw`, so "v a t" still covers "VAT".
    static func mostlyInvented(_ output: String, raw: String) -> Bool {
        let said = String(raw.lowercased().filter { ("a"..."z").contains($0) })
        let words = output.lowercased().filter { $0 != "'" && $0 != "’" }
            .split { !("a"..."z").contains($0) }.filter { $0.count > 1 }
        let new = words.count { !said.contains($0) }
        return new >= 2 && new * 5 > words.count * 2
    }

    /// Same clean-up as `clean_text` in scripts/cleanup_infer.py.
    public static func tidy(_ output: String) -> String {
        output.replacing(/(?s)<think>.*?<\/think>/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
