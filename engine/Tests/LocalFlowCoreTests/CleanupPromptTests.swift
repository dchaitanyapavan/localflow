import Testing
@testable import LocalFlowCore

@Test func `prompt is bundled and has no stray whitespace`() {
    #expect(CleanupPrompt.text.hasPrefix("You clean up raw speech-to-text transcripts."))
    #expect(CleanupPrompt.text.hasSuffix("return it unchanged."))
}
