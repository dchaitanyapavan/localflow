import Foundation

/// Last touches that depend on where the text goes.
public enum PasteText {
    static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty",
        "io.alacritty", "dev.warp.Warp-Stable", "com.github.wez.wezterm", "co.zeit.hyper",
    ]

    public static func isTerminal(bundleID: String?) -> Bool { bundleID.map(terminals.contains) ?? false }

    /// - before: the character left of the cursor, if it could be read.
    /// - terminal: line breaks become spaces, so a dictated list can't run commands.
    public static func prepare(_ text: String, before: Character?, terminal: Bool) -> String {
        var text = String(String.UnicodeScalarView(text.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || $0.properties.generalCategory != .control
        }))
        if terminal { text = text.split(whereSeparator: { $0.isNewline || $0 == "\t" }).joined(separator: " ") }
        guard let before, let first = text.first else { return text }
        let joins = before.isWhitespace || "([{<\"'“‘/@#$£€-–—_`".contains(before) || ".,;:!?)]}%".contains(first)
        return joins ? text : " " + text
    }
}
