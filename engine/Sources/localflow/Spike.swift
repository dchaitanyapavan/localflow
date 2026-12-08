import ArgumentParser
import CoreML
import Foundation
import LocalFlowCore
import LocalFlowSpeech

/// S1: is Nemotron fast and small enough on this Mac?
struct Spike: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Time the Nemotron recogniser on WAV files.")
    @Option(help: "Folder with the Core ML model.") var model: String
    @Argument(help: "16 kHz WAV files.") var wavs: [String]

    func run() async throws {
        let dir = URL(filePath: model)
        try await reportPlacement(dir.appending(path: "encoder/encoder_int8_v2.mlmodelc"))
        let clock = ContinuousClock()
        let before = ProcessMemory.read()
        let recognizer = NemotronRecognizer()
        let load = try await clock.measure { try await recognizer.prepare(modelDir: dir) }
        print("load \(ms(load)) ms")

        var tails: [Double] = [], steps: [Double] = [], audio = 0.0, busy = 0.0
        for wav in wavs {
            let samples = try AudioFile.samples(at: URL(filePath: wav))
            _ = try await recognizer.start()
            for start in stride(from: 0, to: samples.count, by: 1_600) {
                let slice = Array(samples[start..<min(start + 1_600, samples.count)])
                let t = ms(try await clock.measure { try await recognizer.feed(slice) })
                busy += t
                if t > 5 { steps.append(t) }
            }
            var transcript = Transcript(text: "")
            let tail = ms(try await clock.measure { transcript = try await recognizer.finish() })
            tails.append(tail)
            busy += tail
            audio += Double(samples.count) / 16
            print(String(format: "%5.1f s  tail %4.0f ms  ", Double(samples.count) / 16_000, tail) + transcript.text)
        }
        let after = ProcessMemory.read()
        print(String(format: "chunk step median %.0f ms, p95 %.0f ms (n=%d)", pct(steps, 0.5), pct(steps, 0.95), steps.count))
        print(String(format: "tail median %.0f ms, p95 %.0f ms, max %.0f ms", pct(tails, 0.5), pct(tails, 0.95), tails.max() ?? 0))
        print(String(format: "speed %.0fx real time", audio / busy))
        print(String(format: "memory footprint +%.0f MB, neural %.0f MB", Double(after.footprint - min(after.footprint, before.footprint)) / 1e6, Double(after.neural) / 1e6))
    }

    private func reportPlacement(_ url: URL) async throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        let plan = try await MLComputePlan.load(contentsOf: url, configuration: configuration)
        guard case .program(let program) = plan.modelStructure, let main = program.functions["main"] else { return }
        var counts: [String: Int] = [:]
        for op in main.block.operations {
            guard let usage = plan.deviceUsage(for: op) else { continue }
            switch usage.preferred {
            case .neuralEngine: counts["neural engine", default: 0] += 1
            case .cpu: counts["cpu", default: 0] += 1
            case .gpu: counts["gpu", default: 0] += 1
            @unknown default: counts["other", default: 0] += 1
            }
        }
        print("encoder operations:", counts)
    }
}

func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1e3 + Double(d.components.attoseconds) / 1e15 }

func pct(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return .nan }
    return values.sorted()[min(values.count - 1, Int(p * Double(values.count)))]
}
