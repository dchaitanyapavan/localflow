/// Tells whether the speaker has just gone quiet, so recording can stop right after the key is released instead of
/// clipping the last word or waiting a fixed time.
public struct SilenceDetector: Sendable {
    /// Longest extra recording after the key is released.
    public static let maxTail = 0.15
    private static let frame = 320                 // 20 ms at 16 kHz
    private static let quietFrames = 5             // 100 ms

    private var pending: [Float] = []
    private var loudest: Float = 0
    private var recent: [Float] = []

    public init() {}

    public mutating func add(_ samples: [Float]) {
        pending += samples
        while pending.count >= Self.frame {
            let level = Self.level(pending.prefix(Self.frame))
            pending.removeFirst(Self.frame)
            loudest = max(loudest, level)
            recent = (recent + [level]).suffix(Self.quietFrames)
        }
    }

    /// Loudness of the last 20 ms.
    public var level: Float { recent.last ?? 0 }

    /// The last 100 ms were at least 26 dB below the loudest moment so far, or close to digital silence.
    public var isQuiet: Bool {
        recent.count == Self.quietFrames && recent.allSatisfy { $0 < max(0.002, loudest * 0.05) }
    }

    static func level(_ samples: some Collection<Float>) -> Float {
        (samples.reduce(0) { $0 + $1 * $1 } / Float(max(1, samples.count))).squareRoot()
    }

    /// Seconds until the last frame that isn't quiet. For benchmarks.
    public static func speechEnd(_ samples: [Float]) -> Double {
        let levels = stride(from: 0, to: samples.count, by: frame).map { level(samples[$0..<min($0 + frame, samples.count)]) }
        let limit = max(0.002, (levels.max() ?? 0) * 0.05)
        return Double((levels.lastIndex { $0 >= limit } ?? 0) + 1) * 0.02
    }
}
