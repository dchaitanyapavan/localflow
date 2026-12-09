import AppKit

/// Quiet clicks when recording starts and stops, if turned on in Settings.
enum Sounds {
    enum Cue { case start, stop }

    private static let start = sound("Tink"), stop = sound("Pop")

    private static func sound(_ name: String) -> NSSound? {
        let sound = NSSound(named: name)
        sound?.volume = 0.25
        return sound
    }

    static func play(_ cue: Cue, if enabled: Bool) {
        guard enabled, let sound = cue == .start ? start : stop else { return }
        sound.stop()
        sound.play()
    }
}
