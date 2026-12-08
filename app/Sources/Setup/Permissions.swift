import AppKit
import ApplicationServices
import AVFoundation

/// The two things macOS asks the user about.
enum Permissions {
    enum Control { case none, someApps, full }

    static var microphone: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }

    /// Needed to notice the shortcut and to press ⌘V.
    static var control: Control {
        guard AXIsProcessTrusted() else { return .none }
        guard hasOverride else { return .full }
        // On 27.3 access can be limited to chosen apps. The shortcut and the paste then fail silently.
        return AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionTargetBundleIdentifier": "*"] as CFDictionary) ? .full : .someApps
    }

    /// macOS 27.3 split the permission in two. No prompt appears there: the user adds the app with the + button.
    static var hasOverride: Bool { ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 27, minorVersion: 3, patchVersion: 0)) }

    /// What System Settings calls it.
    static var controlName: String {
        if hasOverride { return "System & App Protection Override" }
        return ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? "Device Control and Data Access" : "Accessibility"
    }

    static func askForControl() {
        if !hasOverride { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
        openSettings("Privacy_Accessibility")
    }

    static func openSettings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
