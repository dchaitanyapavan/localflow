import ArgumentParser
import Foundation
import LocalFlowCore
import LocalFlowSpeech

struct Listen: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Dictate with your microphone. Return starts and stops, Control-C quits.")
    @OptionGroup var flags: PipelineFlags
    @Option(help: "Microphone name, or part of it.") var microphone: String?
    @Flag(help: "List microphones and quit.") var list = false

    func run() async throws {
        if list { return Microphone.devices.forEach { print($0.name) } }
        guard await Microphone.requestAccess() else {
            throw ValidationError("No microphone access. Allow it for this terminal in System Settings → Privacy & Security → Microphone.")
        }
        let device = microphone.flatMap { name in Microphone.devices.first { $0.name.localizedCaseInsensitiveContains(name) } }
        print("Loading models…")
        let pipeline = try await flags.load(), mic = Microphone(), clock = ContinuousClock()
        while true {
            print("\nPress Return and speak. Press Return again when you're done.")
            guard readLine() != nil else { return }
            let pressed = clock.now
            let live = try await pipeline.start()
            let events = mic.start(deviceID: device?.id)
            let stopping = StopTime()
            let recording = Task {
                var silence = SilenceDetector(), firstAudio: Duration?
                for await event in events {
                    switch event {
                    case .audio(let samples):
                        firstAudio = firstAudio ?? clock.now - pressed
                        silence.add(samples)
                        try await pipeline.feed(samples)
                        if let released = stopping.time, silence.isQuiet || clock.now - released > .seconds(SilenceDetector.maxTail) { mic.stop() }
                    case .switched(let name): print("\nMicrophone disconnected, now using \(name)")
                    case .failed(let message): print("\n\(message)")
                    }
                }
                return firstAudio
            }
            let display = Task {
                for await case .partial(let committed, let provisional) in live {
                    let text = (committed + provisional).replacingOccurrences(of: "\n", with: " ")
                    print("\r\u{1B}[2K  … \(text.suffix(90))", terminator: "")
                    fflush(stdout)
                }
            }
            _ = readLine()
            let released = clock.now
            stopping.set(released)
            // In case no more audio arrives to trigger the stop.
            Task { try? await clock.sleep(for: .milliseconds(400)); mic.stop() }
            let firstAudio = try await recording.value
            let result = try await pipeline.finish()
            let total = clock.now - released
            await display.value
            print("\r\u{1B}[2K\n  heard:  \(result.raw)\n  clean:  \(result.text.isEmpty ? "(nothing heard)" : result.text)")
            print(String(format: "  %.2f s after Return (speech %.0f ms, cleanup %.0f ms); microphone started in %.0f ms%@",
                         ms(total) / 1_000, ms(result.speechTail), ms(result.cleanupTail), firstAudio.map(ms) ?? .nan,
                         result.fallbacks.isEmpty ? "" : "; left as dictated: " + result.fallbacks.map(\.rawValue).joined(separator: ", ")))
        }
    }
}
