import Synchronization

func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1e3 + Double(d.components.attoseconds) / 1e15 }

func pct(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return .nan }
    return values.sorted()[min(values.count - 1, Int(p * Double(values.count)))]
}

/// When the user asked to stop, shared between the keyboard and the recording task.
final class StopTime: Sendable {
    private let value = Mutex<ContinuousClock.Instant?>(nil)
    var time: ContinuousClock.Instant? { value.withLock { $0 } }
    func set(_ time: ContinuousClock.Instant) { value.withLock { $0 = time } }
}
