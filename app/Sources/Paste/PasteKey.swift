import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Presses ⌘V.
enum PasteKey {
    static func press() {
        let source = CGEventSource(stateID: .privateState), key = keyForV
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = .maskCommand
            event?.setIntegerValueField(.eventSourceUserData, value: HotkeyTap.ownEvent)
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Where V is on the current keyboard layout while ⌘ is held (Dvorak, AZERTY and so on).
    private static var keyForV: CGKeyCode {
        let standard = CGKeyCode(kVK_ANSI_V)
        guard let layout = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else { return standard }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            guard let keys = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return standard }
            return ([standard] + (0..<50)).first { code in
                var dead: UInt32 = 0, length = 0, characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    keys, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, characters.count, &length, &characters)
                return status == noErr && String(utf16CodeUnits: characters, count: length).lowercased() == "v"
            } ?? standard
        }
    }
}
