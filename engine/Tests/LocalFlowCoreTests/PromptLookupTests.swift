import Testing
@testable import LocalFlowCore

@Suite struct PromptLookupTests {
    @Test func `starts by copying the input`() {
        var lookup = PromptLookup(input: [1, 2, 3, 4], draftLength: 3)
        #expect(lookup.draft(after: []) == [1, 2, 3])
    }

    @Test func `prefers the match after the current position`() {
        var lookup = PromptLookup(input: [5, 1, 5, 2, 5, 3], draftLength: 1)
        #expect(lookup.draft(after: [5]) == [1])
        lookup.accepted(1)
        #expect(lookup.draft(after: [5, 1, 9, 5]) == [2])
        lookup.accepted(1)
        #expect(lookup.draft(after: [5, 1, 9, 5, 2, 9, 5]) == [3])
    }

    @Test func `longer matches win`() {
        var lookup = PromptLookup(input: [1, 2, 7, 3, 2, 8], draftLength: 1)
        #expect(lookup.draft(after: [3, 2]) == [8])
    }

    @Test func `no match or end of input gives no guess`() {
        var lookup = PromptLookup(input: [1, 2], draftLength: 4)
        #expect(lookup.draft(after: [9]) == [])
        #expect(lookup.draft(after: [1, 2]) == [])
        var empty = PromptLookup(input: [], draftLength: 4)
        #expect(empty.draft(after: []) == [])
        #expect(empty.draft(after: [1]) == [])
    }
}
