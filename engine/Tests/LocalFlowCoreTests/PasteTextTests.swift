import Testing
@testable import LocalFlowCore

struct PasteTextTests {
    @Test(arguments: [
        ("Hello.", nil, "Hello."), ("Hello.", " ", "Hello."), ("Hello.", "\n", "Hello."), ("Hello.", ".", " Hello."),
        ("world", "o", " world"), ("world", "(", "world"), (", and", "o", ", and"), ("", "o", ""),
    ] as [(String, Character?, String)])
    func spacing(text: String, before: Character?, expected: String) {
        #expect(PasteText.prepare(text, before: before, terminal: false) == expected)
    }

    @Test func terminalNeverGetsALineBreak() {
        #expect(PasteText.prepare("ls\nrm x\r\n\tdone\u{2028}ok\n", before: nil, terminal: true) == "ls rm x done ok")
        #expect(PasteText.isTerminal(bundleID: "com.apple.Terminal") && !PasteText.isTerminal(bundleID: nil))
    }

    @Test func controlCharactersAreDroppedButLinesStay() {
        #expect(PasteText.prepare("a\u{1B}[31m\nb\u{7}", before: nil, terminal: false) == "a[31m\nb")
    }
}
