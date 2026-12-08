import Testing
@testable import LocalFlowCore

private func words(_ count: Int, pauseAfter: Int? = nil, sentenceEnds: Set<Int> = []) -> [TimedWord] {
    var time = 0.0
    return (1...count).map { i in
        defer { time += i == pauseAfter ? 1.3 : 0.3 }
        return TimedWord(text: sentenceEnds.contains(i) ? "End." : "Word", start: time, end: time + 0.25)
    }
}

private func transcript(_ words: [TimedWord]) -> Transcript {
    Transcript(text: words.map(\.text).joined(separator: " "), words: words)
}

@Suite struct ChunkerTests {
    @Test func `short text stays whole and untouched`() {
        #expect(Chunker.split(Transcript(text: "a  b\nc")) == ["a  b\nc"])
        #expect(Chunker.firstCut(words(100)) == nil)
    }

    @Test func `cuts at the last sentence end, then the longest pause, then the limit`() {
        #expect(Chunker.firstCut(words(200, pauseAfter: 60, sentenceEnds: [20, 50, 90, 180])) == 90)
        #expect(Chunker.firstCut(words(200, pauseAfter: 60)) == 60)
        #expect(Chunker.firstCut(words(200)) == 100)
    }

    @Test func `a full stop before a lowercase word is not a sentence end`() {
        var list = words(200, pauseAfter: 60)
        list[89].text = "e.g."
        list[90].text = "this"
        #expect(Chunker.firstCut(list) == 60)
    }

    @Test func `nothing is lost`() {
        let long = transcript(words(1_000, sentenceEnds: [100, 333, 420, 777]))
        let chunks = Chunker.split(long)
        #expect(chunks.joined(separator: " ") == long.text)
        #expect(chunks.allSatisfy { $0.split(separator: " ").count <= Chunker.maxWords })
        #expect(Chunker.split(Transcript(text: long.text)).joined(separator: " ") == long.text)
    }

    @Test func `lists keep their own lines`() {
        #expect(Chunker.join(["One.", "Two."]) == "One. Two.")
        #expect(Chunker.join(["Buy:\n- milk", "- eggs"]) == "Buy:\n- milk\n- eggs")
    }
}
