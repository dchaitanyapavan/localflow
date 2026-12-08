import Testing
@testable import LocalFlowCore

private let loud = (0..<16_000).map { Float($0 % 40 < 20 ? 0.3 : -0.3) }
private func hiss(_ count: Int) -> [Float] { (0..<count).map { $0 % 2 == 0 ? 0.004 : -0.004 } }

@Suite struct SilenceDetectorTests {
    @Test func `quiet only after 100 ms below speech level`() {
        var detector = SilenceDetector()
        #expect(!detector.isQuiet)
        detector.add(loud)
        #expect(!detector.isQuiet)
        detector.add(hiss(1_280))      // 80 ms
        #expect(!detector.isQuiet)
        detector.add(hiss(320))
        #expect(detector.isQuiet)
        detector.add(Array(loud.prefix(320)))
        #expect(!detector.isQuiet)
    }

    @Test func `finds where speech ends`() { #expect(SilenceDetector.speechEnd(loud + hiss(8_000)) == 1.0) }
}
