import Foundation
import Testing
@testable import LocalFlowCore

struct HistoryTests {
    let file = FileManager.default.temporaryDirectory.appending(path: "localflow-\(UUID())/history.json")

    @Test func keepsNewestFirstAndSurvivesARestart() throws {
        var history = History(file: file)
        try history.add(HistoryItem(text: "one", raw: "um one"))
        try history.add(HistoryItem(text: "two", raw: "two"))
        #expect(History(file: file).items.map(\.text) == ["two", "one"])
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        try history.clear()
        #expect(History(file: file).items.isEmpty && !FileManager.default.fileExists(atPath: file.path))
    }

    @Test func oldAndExtraItemsGo() throws {
        var history = History(file: file)
        try history.add(HistoryItem(date: .now - History.maxAge - 1, text: "old", raw: ""))
        for i in 0...History.maxItems { try history.add(HistoryItem(text: "\(i)", raw: "")) }
        #expect(history.items.count == History.maxItems && history.items.last?.text == "1")
    }
}
