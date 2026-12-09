import CryptoKit
import Foundation

/// One model folder: exact files from one commit of a Hugging Face repo.
public struct ModelSpec: Codable, Sendable, Equatable {
    public struct File: Codable, Sendable, Equatable {
        public var remote: String, path: String, size: Int64, sha256: String
    }
    public var name: String, repo: String, commit: String, files: [File]
    public var size: Int64 { files.reduce(0) { $0 + $1.size } }

    /// The models the app uses, from models.json.
    public static func named(_ name: String) -> ModelSpec { bundled.first { $0.name == name }! }

    public static let bundled: [ModelSpec] = {
        let url = Bundle.module.url(forResource: "models", withExtension: "json")!
        return try! JSONDecoder().decode([ModelSpec].self, from: Data(contentsOf: url))
    }()
}

public enum ModelStoreError: Error, Equatable, LocalizedError {
    case notEnoughSpace(needed: Int64)
    case server(status: Int, file: String)
    case checksum(file: String)

    public var errorDescription: String? {
        switch self {
        case .notEnoughSpace(let needed): "Not enough disk space: \(needed.formatted(.byteCount(style: .file))) needed."
        case .server(let status, let file): "The server answered \(status) for \(file)."
        case .checksum(let file): "\(file) arrived damaged. Try again."
        }
    }
}

/// Downloads models and knows which ones are there. The only part of the app that uses the network.
///
/// A file gets its final name only after its checksum matched, so a file that exists is a good file.
public struct ModelStore: Sendable {
    public static let huggingFace = URL(string: "https://huggingface.co")!
    public let root: URL
    public let server: URL

    public init(root: URL, server: URL = huggingFace) {
        self.root = root
        self.server = server
    }

    public func folder(_ spec: ModelSpec) -> URL { root.appending(path: spec.name, directoryHint: .isDirectory) }

    public func isInstalled(_ spec: ModelSpec) -> Bool { missing(spec).isEmpty }

    /// Bytes on disk, finished and partial files.
    public func diskUsage(_ spec: ModelSpec) -> Int64 {
        guard let files = FileManager.default.enumerator(at: folder(spec), includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        return files.reduce(0) { sum, file in
            sum + Int64((try? (file as! URL).resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
    }

    /// Moves the folder to the Trash.
    public func remove(_ spec: ModelSpec) throws {
        guard FileManager.default.fileExists(atPath: folder(spec).path) else { return }
        try FileManager.default.trashItem(at: folder(spec), resultingItemURL: nil)
    }

    private func missing(_ spec: ModelSpec) -> [ModelSpec.File] {
        spec.files.filter { Self.size(of: folder(spec).appending(path: $0.path)) != $0.size }
    }

    /// Fetch whatever is missing, continuing where an earlier attempt stopped. `progress` gets the bytes present so far.
    public func download(_ specs: [ModelSpec], progress: @escaping @Sendable (Int64) -> Void) async throws {
        let jobs = specs.flatMap { spec in missing(spec).map { (spec, $0) } }
        let needed = jobs.reduce(0) { $0 + $1.1.size - min($1.1.size, Self.size(of: partial($1.0, $1.1)) ?? 0) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let space = try root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? .max
        // Leave half a gigabyte free.
        if needed > 0, space < needed + 500_000_000 { throw ModelStoreError.notEnoughSpace(needed: needed + 500_000_000) }

        var done = specs.reduce(0) { $0 + $1.size } - jobs.reduce(0) { $0 + $1.1.size }
        progress(done)
        for (spec, file) in jobs {
            let before = done
            try await fetch(spec, file) { progress(before + $0) }
            done += file.size
            progress(done)
        }
    }

    private func partial(_ spec: ModelSpec, _ file: ModelSpec.File) -> URL { folder(spec).appending(path: file.path + ".partial") }

    private func fetch(_ spec: ModelSpec, _ file: ModelSpec.File, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let url = server.appending(path: "\(spec.repo)/resolve/\(spec.commit)/\(file.remote)")
        let partial = partial(spec, file), final = folder(spec).appending(path: file.path), files = FileManager.default
        try files.createDirectory(at: partial.deletingLastPathComponent(), withIntermediateDirectories: true)
        var attempt = 1
        while (Self.size(of: partial) ?? 0) != file.size {
            do {
                if (Self.size(of: partial) ?? 0) > file.size { try files.removeItem(at: partial) }
                try await FileDownload(to: partial, progress: progress).run(url)
                // A short answer without an error: ask for the rest.
                guard (Self.size(of: partial) ?? 0) != file.size else { break }
                if attempt >= 4 { throw URLError(.networkConnectionLost) }
            } catch let error as URLError where error.code != .cancelled && attempt < 4 {}
            try await Task.sleep(for: .seconds(attempt))
            attempt += 1
        }
        guard try Self.sha256(of: partial) == file.sha256 else {
            try files.removeItem(at: partial)
            throw ModelStoreError.checksum(file: file.path)
        }
        if files.fileExists(atPath: final.path) { try files.removeItem(at: final) }
        try files.moveItem(at: partial, to: final)
    }

    static func size(of url: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
    }

    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let block = try autoreleasepool(invoking: { try handle.read(upToCount: 4 << 20) }), !block.isEmpty {
            try Task.checkCancellation()
            hash.update(data: block)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// One request that appends to a file. All state is used on the session's serial delegate queue, after `run` set it up.
private final class FileDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let file: URL
    private let progress: @Sendable (Int64) -> Void
    private var handle: FileHandle?
    private var written: Int64 = 0
    private var failure: (any Error)?
    private var continuation: CheckedContinuation<Void, any Error>?

    init(to file: URL, progress: @escaping @Sendable (Int64) -> Void) {
        self.file = file
        self.progress = progress
    }

    func run(_ url: URL) async throws {
        let have = ModelStore.size(of: file) ?? 0
        if have == 0 { FileManager.default.createFile(atPath: file.path, contents: nil) }
        handle = try FileHandle(forWritingTo: file)
        defer { try? handle?.close() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        // Compressed answers can't be continued halfway.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if have > 0 { request.setValue("bytes=\(have)-", forHTTPHeaderField: "Range") }
        // Ephemeral: no cookies and no cache on disk.
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                continuation = $0
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse) async -> URLSession.ResponseDisposition {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        do {
            switch status {
            case 206: written = Int64(try handle?.seekToEnd() ?? 0)
            case 200: try handle?.truncate(atOffset: 0)
            default:
                // What we have doesn't fit the file on the server: start over next time.
                if status == 416 { try handle?.truncate(atOffset: 0) }
                throw ModelStoreError.server(status: status, file: file.deletingPathExtension().lastPathComponent)
            }
            return .allow
        } catch {
            failure = error
            return .cancel
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do {
            try handle?.write(contentsOf: data)
            written += Int64(data.count)
            progress(written)
        } catch {
            failure = error
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error = failure ?? error { continuation?.resume(throwing: error) } else { continuation?.resume() }
        continuation = nil
    }
}
