import Foundation

public struct HistoryItem: Codable, Sendable, Equatable, Identifiable {
    public var id = UUID()
    public var date: Date
    public var text: String
    /// As heard, before cleanup.
    public var raw: String
    public init(date: Date = .now, text: String, raw: String) {
        self.date = date
        self.text = text
        self.raw = raw
    }
}

/// The last dictations, newest first, in one file that only the user can read.
public struct History: Sendable {
    public static let maxItems = 200
    public static let maxAge: TimeInterval = 7 * 24 * 3600

    public private(set) var items: [HistoryItem] = []
    private let file: URL

    public init(file: URL, now: Date = .now) {
        self.file = file
        items = (try? JSONDecoder().decode([HistoryItem].self, from: Data(contentsOf: file))) ?? []
        prune(now)
    }

    public mutating func add(_ item: HistoryItem) throws {
        items.insert(item, at: 0)
        prune(item.date)
        try save()
    }

    public mutating func remove(_ id: UUID) throws {
        items.removeAll { $0.id == id }
        try save()
    }

    public mutating func clear() throws {
        items = []
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    private mutating func prune(_ now: Date) {
        items = Array(items.filter { now.timeIntervalSince($0.date) < Self.maxAge }.prefix(Self.maxItems))
    }

    private func save() throws {
        let files = FileManager.default, data = try JSONEncoder().encode(items)
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Created with the right access from the start, then swapped in.
        let temporary = file.appendingPathExtension("new")
        guard files.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        _ = try files.replaceItemAt(file, withItemAt: temporary)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
