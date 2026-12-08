import SwiftUI

/// Opens the app's few windows. A menu-bar app has to bring them to the front itself.
final class Windows {
    enum Kind: String {
        case setup = "Set Up LocalFlow", history = "History", settings = "LocalFlow Settings", about = "About LocalFlow"
    }
    private var open: [Kind: NSWindow] = [:]

    func isOpen(_ kind: Kind) -> Bool { open[kind]?.isVisible ?? false }
    func close(_ kind: Kind) { open[kind]?.close() }

    func show(_ kind: Kind, app: AppDelegate) {
        let window = open[kind] ?? make(kind, app)
        open[kind] = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func make(_ kind: Kind, _ app: AppDelegate) -> NSWindow {
        let content = switch kind {
        case .setup: AnyView(SetupView(app: app))
        case .history: AnyView(HistoryView(app: app))
        case .settings: AnyView(SettingsView(app: app))
        case .about: AnyView(AboutView())
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.title = kind.rawValue
        window.styleMask = kind == .history ? [.titled, .closable, .resizable] : [.titled, .closable]
        window.isReleasedWhenClosed = false
        // Centre it at its real size, not before SwiftUI has laid it out.
        window.layoutIfNeeded()
        window.setContentSize(window.contentViewController!.view.fittingSize)
        window.center()
        return window
    }
}
