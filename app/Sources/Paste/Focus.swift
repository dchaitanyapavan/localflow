import AppKit
import ApplicationServices
import LocalFlowCore

/// What we need to know about the text field you're in. Nothing else is read, and nothing is kept.
nonisolated struct Focus: Sendable {
    var bundleID: String?
    var isPassword = false
    /// nil when the app doesn't say.
    var isText: Bool?
    var isTerminal = false
    /// The text cursor, in screen coordinates with the origin at the bottom left.
    var caret: CGRect?
    /// The character left of the cursor.
    var before: Character?

    private static let queue = DispatchQueue(label: "localflow.focus", qos: .userInteractive)
    private static let textRoles: Set<String> = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]
    private static let otherRoles: Set<String> = [
        kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole, kAXMenuButtonRole, kAXSliderRole, kAXImageRole,
        kAXMenuItemRole, kAXMenuBarItemRole,
    ]

    /// Slow apps are given up on after about a quarter of a second.
    static func read() async -> Focus {
        let screenHeight = await MainActor.run { NSScreen.screens.first?.frame.height ?? 0 }
        let front = await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        return await withCheckedContinuation { done in queue.async { done.resume(returning: read(front: front, screenHeight: screenHeight)) } }
    }

    private static func read(front: pid_t?, screenHeight: CGFloat) -> Focus {
        var focus = Focus()
        let deadline = ContinuousClock.now + .milliseconds(150)
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        var pid = front ?? 0
        var element: AXUIElement? = system[kAXFocusedUIElementAttribute]
        if element == nil, let front { element = AXUIElementCreateApplication(front)[kAXFocusedUIElementAttribute] }
        if let element { AXUIElementGetPid(element, &pid) }
        focus.bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        focus.isTerminal = PasteText.isTerminal(bundleID: focus.bundleID)
        guard let element else { return focus }

        let role: String? = element[kAXRoleAttribute], subrole: String? = element[kAXSubroleAttribute]
        focus.isPassword = subrole == kAXSecureTextFieldSubrole
        guard !focus.isPassword, ContinuousClock.now < deadline else { return focus }
        var settable = DarwinBoolean(false)
        if role.map(textRoles.contains) == true
            || (AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success && settable.boolValue) {
            focus.isText = true
        } else if role.map(otherRoles.contains) == true || focus.bundleID == "com.apple.finder" {
            focus.isText = false
        }
        // The terminal inside VS Code and similar editors.
        if let description: String = element[kAXDescriptionAttribute], description.hasPrefix("Terminal") { focus.isTerminal = true }
        guard ContinuousClock.now < deadline else { return focus }

        var box: CGRect?
        // Web pages describe the cursor with text markers, everything else with a range.
        if let marker: AXTextMarkerRange = element["AXSelectedTextMarkerRange"] {
            box = element.box("AXBoundsForTextMarkerRange", marker)
        }
        if ContinuousClock.now < deadline, let selection: AXValue = element[kAXSelectedTextRangeAttribute] {
            var range = CFRange()
            AXValueGetValue(selection, .cfRange, &range)
            var previous = CFRange(location: range.location - 1, length: 1)
            if range.location > 0, let value = AXValueCreate(.cfRange, &previous) {
                focus.before = element.ask(kAXStringForRangeParameterizedAttribute, value).flatMap { $0 as? String }?.last
                if !usable(box) { box = element.box(kAXBoundsForRangeParameterizedAttribute, selection) }
                // Many apps return nothing for an empty selection. The end of the previous character is the same place.
                if !usable(box), ContinuousClock.now < deadline {
                    box = element.box(kAXBoundsForRangeParameterizedAttribute, value)
                        .map { CGRect(x: $0.maxX, y: $0.minY, width: 1, height: $0.height) }
                }
            } else if !usable(box) {
                box = element.box(kAXBoundsForRangeParameterizedAttribute, selection)
            }
        }
        // A one-line field is close enough to the cursor. A big text area isn't.
        if !usable(box), focus.isText == true, ContinuousClock.now < deadline,
           let origin: AXValue = element[kAXPositionAttribute], let extent: AXValue = element[kAXSizeAttribute] {
            var frame = CGRect.zero
            AXValueGetValue(origin, .cgPoint, &frame.origin)
            AXValueGetValue(extent, .cgSize, &frame.size)
            if frame.height < 80 { box = frame }
        }
        if let box, usable(box) { focus.caret = CGRect(x: box.minX, y: screenHeight - box.maxY, width: box.width, height: box.height) }
        return focus
    }

    private static func usable(_ box: CGRect?) -> Bool { box.map { $0.height > 4 && $0.height < 400 && ($0.minX, $0.minY) != (0, 0) } ?? false }

    /// Electron apps describe their text fields only when asked.
    static func wakeElectron(_ app: NSRunningApplication) {
        guard let bundle = app.bundleURL,
              FileManager.default.fileExists(atPath: bundle.appending(path: "Contents/Frameworks/Electron Framework.framework").path) else { return }
        let pid = app.processIdentifier
        queue.async { _ = AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXManualAccessibility" as CFString, kCFBooleanTrue) }
    }
}

nonisolated private extension AXUIElement {
    subscript<T>(name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success, let value else { return nil }
        if T.self == AXUIElement.self { return CFGetTypeID(value) == AXUIElementGetTypeID() ? (value as! T) : nil }
        if T.self == AXValue.self { return CFGetTypeID(value) == AXValueGetTypeID() ? (value as! T) : nil }
        if T.self == AXTextMarkerRange.self { return CFGetTypeID(value) == AXTextMarkerRangeGetTypeID() ? (value as! T) : nil }
        return value as? T
    }

    func ask(_ name: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyParameterizedAttributeValue(self, name as CFString, parameter, &value) == .success ? value : nil
    }

    func box(_ name: String, _ parameter: CFTypeRef) -> CGRect? {
        guard let answer = ask(name, parameter), CFGetTypeID(answer) == AXValueGetTypeID() else { return nil }
        var result = CGRect.zero
        return AXValueGetValue(answer as! AXValue, .cgRect, &result) ? result : nil
    }
}
