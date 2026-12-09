import CryptoKit
import Foundation
import Network
import Testing
@testable import LocalFlowCore

/// Talks to a tiny web server inside the test, on this Mac only.
struct ModelStoreTests {
    let content = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    let root = FileManager.default.temporaryDirectory.appending(path: "localflow-\(UUID())")

    func spec(sha256: String? = nil) -> ModelSpec {
        let hash = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
        return ModelSpec(name: "m", repo: "o/r", commit: "c", files: [.init(remote: "x/w.bin", path: "a/w.bin", size: 300_000, sha256: sha256 ?? hash)])
    }

    @Test func downloadsAndVerifies() async throws {
        let server = try await TestServer(content), store = ModelStore(root: root, server: server.url)
        #expect(!store.isInstalled(spec()))
        try await store.download([spec()]) { _ in }
        #expect(store.isInstalled(spec()))
        #expect(try Data(contentsOf: root.appending(path: "m/a/w.bin")) == content)
        #expect(server.requests.first?.hasPrefix("GET /o/r/resolve/c/x/w.bin ") == true)
    }

    @Test func continuesAPartialFile() async throws {
        let server = try await TestServer(content), store = ModelStore(root: root, server: server.url)
        try FileManager.default.createDirectory(at: root.appending(path: "m/a"), withIntermediateDirectories: true)
        try content.prefix(100_000).write(to: root.appending(path: "m/a/w.bin.partial"))
        try await store.download([spec()]) { _ in }
        #expect(server.requests.first?.contains("bytes=100000-") == true)
        #expect(try Data(contentsOf: root.appending(path: "m/a/w.bin")) == content)
    }

    @Test func damagedFileIsNeverInstalled() async throws {
        let server = try await TestServer(content), store = ModelStore(root: root, server: server.url)
        await #expect(throws: ModelStoreError.checksum(file: "a/w.bin")) { try await store.download([spec(sha256: "00")]) { _ in } }
        #expect(!store.isInstalled(spec()))
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "m/a/w.bin.partial").path))
    }

    @Test func missingOnServerIsReported() async throws {
        let server = try await TestServer(content, status: 404), store = ModelStore(root: root, server: server.url)
        await #expect(throws: ModelStoreError.server(status: 404, file: "w.bin")) { try await store.download([spec()]) { _ in } }
    }

    @Test func appModelsAreListed() {
        #expect(ModelSpec.bundled.map(\.name) == ["nemotron-560ms", "cleanup-8bit", "whisper-turbo", "whisper-turbo-tokenizer"])
        #expect(ModelSpec.bundled.allSatisfy { $0.files.allSatisfy { $0.sha256.count == 64 && $0.size > 0 && !$0.path.contains("..") } })
    }
}

/// Serves one body to every request, honouring Range.
final class TestServer: @unchecked Sendable {
    private let listener: NWListener
    private let lock = NSLock()
    private var log: [String] = []
    var requests: [String] { lock.withLock { log } }
    var url: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")! }

    init(_ body: Data, status: Int? = nil) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                self?.record(request)
                let offset = request.firstMatch(of: /bytes=(\d+)-/).flatMap { Int($0.1) }
                let part = status == nil ? body.dropFirst(offset ?? 0) : Data()
                let head = "HTTP/1.1 \(status ?? (offset == nil ? 200 : 206)) X\r\nContent-Length: \(part.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(head.utf8) + part, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        let listener = listener
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { if case .ready = $0 { ready.resume() } }
            listener.start(queue: .global())
        }
    }

    private func record(_ request: String) { lock.withLock { log.append(request) } }

    deinit { listener.cancel() }
}
