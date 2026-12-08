import Testing
@testable import LocalFlowCore

/// Index of the token that triggers the detector, or nil.
private func trigger(_ tokens: [Int]) -> Int? {
    var detector = LoopDetector()
    return tokens.firstIndex { detector.append($0) }
}

@Suite struct LoopDetectorTests {
    @Test func `one token over and over`() {
        #expect(trigger(Array(repeating: 7, count: 19)) == nil)
        #expect(trigger(Array(repeating: 7, count: 40)) == 19)
    }

    @Test(arguments: [2, 5, 12, 24]) func `repeating phrase`(period: Int) {
        let phrase = Array(1...period)
        let repeats = max(4, (20 + period - 1) / period)
        let looped = [90, 91] + (0..<repeats + 1).flatMap { _ in phrase }
        #expect(trigger(looped) == 2 + max(20, 4 * period) - 1)
    }

    @Test func `short real repeats are fine`() {
        #expect(trigger([8, 0, 8, 0, 8, 0, 8]) == nil)                        // 8.8.8.8
        #expect(trigger([1] + Array(repeating: 0, count: 16) + [2]) == nil)   // 0x0000000000000000
        #expect(trigger((0..<3).flatMap { _ in Array(1...20) }) == nil)       // the same sentence three times
    }

    @Test func `normal text never triggers`() { #expect(trigger(Array(1...500)) == nil) }
}
