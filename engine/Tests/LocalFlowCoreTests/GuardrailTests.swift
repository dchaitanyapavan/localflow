import Testing
@testable import LocalFlowCore

@Suite struct GuardrailTests {
    @Test func `good output passes`() {
        #expect(Guardrails.check(output: "Let's meet at eight.", raw: "um lets meet at seven no eight") == nil)
        #expect(Guardrails.check(output: "Yes.", raw: "yes") == nil)
    }

    @Test func `bad output is caught`() {
        #expect(Guardrails.check(output: "", raw: "hello") == .empty)
        #expect(Guardrails.check(output: "<think>hm", raw: "hello there my friend") == .thinking)
        #expect(Guardrails.check(output: String(repeating: "a", count: 40), raw: "hello") == .tooLong)
        let long = "one two three four five six seven eight nine ten eleven twelve"
        #expect(Guardrails.check(output: "one two", raw: long) == .lostContent)
        #expect(Guardrails.check(output: "ok", raw: "um well you know ok") == nil)
    }

    @Test func `answers instead of clean-up are caught`() {
        #expect(Guardrails.check(output: "I'm sorry, I'm sorry.", raw: "um um um um um um") == .invented)
        #expect(Guardrails.check(output: "The VAT is £38.", raw: "the v a t is thirty eight pounds") == nil)
        #expect(Guardrails.check(output: "x = 5", raw: "x equals five") == nil)
        #expect(Guardrails.check(output: "I'll call Dr. Smith.", raw: "um ill call doctor smith") == nil)
    }

    @Test func `thinking block is removed`() {
        #expect(Guardrails.tidy("<think>\n\n</think>\n\nHello.\n") == "Hello.")
    }

    @Test func `token limit`() { #expect(Guardrails.tokenLimit(inputTokens: 100) == 182) }
}
