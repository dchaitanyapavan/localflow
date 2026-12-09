import Testing
@testable import LocalFlowCore

struct LiveTextTests {
    @Test func fromAnEvent() {
        let live = LiveText(.partial(committed: "Meet at seven, no", provisional: " weight eight"))
        #expect(live == LiveText(committed: "Meet at seven, no", provisional: "wait eight"))
    }

    @Test func shortTextIsKept() {
        let live = LiveText(committed: "one  two", provisional: "three").tail()
        #expect(live == LiveText(committed: "one two", provisional: "three") && live.spacedProvisional == " three")
        #expect(LiveText(provisional: "three").tail().spacedProvisional == "three")
    }

    @Test func longTextKeepsTheNewestWholeWords() {
        #expect(LiveText(committed: "alpha beta gamma delta", provisional: "epsilon").tail(16) == LiveText(committed: "…delta", provisional: "epsilon"))
        let grey = LiveText(committed: "alpha", provisional: "beta gamma delta epsilon").tail(16)
        #expect(grey == LiveText(committed: "…", provisional: "delta epsilon") && grey.spacedProvisional == "delta epsilon")
        // One word longer than the limit is still shown.
        #expect(LiveText(committed: "supercalifragilistic").tail(5) == LiveText(committed: "supercalifragilistic"))
    }
}
