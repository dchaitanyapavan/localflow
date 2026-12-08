import AppKit
import SwiftUI

/// The small capsule near the text cursor. It never takes focus and lets clicks through.
@Observable
final class Pill {
    enum Content: Equatable {
        case listening
        case finishing
        case notice(String, symbol: String)
    }

    private(set) var content: Content?
    /// Loudness of the last moments, 0…1.
    private(set) var levels = Array(repeating: 0.0, count: PillView.bars)
    private var hiding: Task<Void, Never>?
    private var anchor: CGRect?

    @ObservationIgnored private lazy var panel: NSPanel = {
        let panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: PillView.canvas), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.contentView = NSHostingView(rootView: PillView(pill: self))
        return panel
    }()

    /// Where the text cursor is. nil puts the pill near the mouse.
    func place(at caret: CGRect?) {
        anchor = caret
        if content != nil { move() }
    }

    func show(_ new: Content) {
        hiding?.cancel()
        if new == .listening, content != .listening { levels = Array(repeating: 0, count: PillView.bars) }
        content = new
        move()
        panel.orderFrontRegardless()
        guard case .notice(let text, _) = new else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
        hiding = Task {
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { hide() }
        }
    }

    func hide() {
        hiding?.cancel()
        content = nil
        panel.orderOut(nil)
    }

    func add(level: Float) {
        // Speech sits roughly between -50 and -15 dB.
        let decibels = 20 * log10(Double(max(level, 0.000_01)))
        levels = levels.dropFirst() + [min(1, max(0, (decibels + 50) / 35))]
    }

    private func move() {
        let size = PillView.canvas, mouse = NSEvent.mouseLocation
        let active = NSScreen.main ?? NSScreen.screens.first
        let screen = anchor.flatMap { a in NSScreen.screens.first { $0.frame.intersects(a) } } ?? active
        guard let area = screen?.visibleFrame else { return }
        var origin: CGPoint
        if let anchor, screen?.frame.intersects(anchor) == true {
            // Below the line you're writing, or above it near the bottom of the screen. The capsule is centred in its panel.
            origin = CGPoint(x: anchor.minX - size.width / 2, y: anchor.minY - size.height)
            if origin.y < area.minY { origin.y = anchor.maxY }
        } else if area.contains(mouse) {
            origin = CGPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height - 16)
            if origin.y < area.minY { origin.y = mouse.y + 12 }
        } else {
            origin = CGPoint(x: area.midX - size.width / 2, y: area.minY + 40)
        }
        origin.x = min(max(origin.x, area.minX), area.maxX - size.width)
        origin.y = min(max(origin.y, area.minY), area.maxY - size.height)
        panel.setFrameOrigin(origin)
    }
}

struct PillView: View {
    static let bars = 18
    static let canvas = CGSize(width: 360, height: 52)
    let pill: Pill

    var body: some View {
        Group {
            switch pill.content {
            case .listening:
                HStack(spacing: 2.5) {
                    ForEach(Array(pill.levels.enumerated()), id: \.offset) { _, level in
                        Capsule().frame(width: 2.5, height: 3 + 15 * level)
                    }
                }
                .frame(height: 18)
                .accessibilityLabel("Listening")
            case .finishing: ProgressView().controlSize(.small).frame(height: 18).accessibilityLabel("Finishing")
            case .notice(let text, let symbol): Label(text, systemImage: symbol).font(.callout).lineLimit(1).frame(height: 18)
            case nil: EmptyView()
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: .capsule)
        .overlay(Capsule().strokeBorder(.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
        .opacity(pill.content == nil ? 0 : 1)
        .frame(width: Self.canvas.width, height: Self.canvas.height)
    }
}
