import Testing
@testable import LocalFlowCore

private func fix(_ text: String) -> String {
    SpeechFixes.apply(text.split(separator: " ").map { TimedWord(text: String($0), start: 0, end: 0) }).map(\.text).joined(separator: " ")
}

@Suite struct SpeechFixesTests {
    @Test(arguments: [
        ("was eight no weight sixteen heads", "was eight no wait sixteen heads"),
        ("the cortex, no weight, in the cingulate", "the cortex, no wait, in the cingulate"),
        ("two hundred no way three hundred", "two hundred no wait three hundred"),
        ("No weight that's wrong", "No wait that's wrong"),
    ]) func `corrections are repaired`(heard: String, fixed: String) { #expect(fix(heard) == fixed) }

    @Test(arguments: [
        "the patient reports no weight loss", "there is no weight on the bar", "no way he said that", "there's no way one person did it",
        "two kilograms of body weight", "wait a minute",
    ]) func `real uses stay`(text: String) { #expect(fix(text) == text) }
}
