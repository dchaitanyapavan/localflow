import AppKit
import LocalFlowCore
import SwiftUI

/// The small capsule near the text cursor. It never takes focus and lets clicks through.
///
/// With live text on, it widens to show the words as they are recognised: grey while they may still change, then dark,
/// then the cleaned text for a moment while it is pasted.
@Observable
final class Pill {
    enum Content: Equatable {
        case listening
        case finishing
        /// The pasted text, shown briefly.
        case cleaned(String)
        case notice(String, symbol: String)
    }

    private(set) var content: Content?
    private(set) var live = LiveText()
    /// Loudness of the last moments, 0…1.
    private(set) var levels = Array(repeating: 0.0, count: PillView.bars)
    /// Above the cursor instead of below it, near the bottom of the screen.
    private(set) var growsUp = false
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
        panel.setAccessibilityElement(false)
        return panel
    }()

    /// Where the text cursor is. nil puts the pill near the mouse.
    func place(at caret: CGRect?) {
        anchor = caret
        if content != nil { move() }
    }

    func show(_ new: Content) {
        hiding?.cancel()
        if new == .listening, content != .listening, content != .finishing { levels = Array(repeating: 0, count: PillView.bars) }
        if case .notice = new { live = LiveText() }
        content = new
        move()
        panel.orderFrontRegardless()
        switch new {
        case .notice(let text, _):
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
            hide(after: .seconds(2.2))
        // Long enough to see it land, short enough not to be in the way.
        case .cleaned: hide(after: .milliseconds(600))
        case .listening, .finishing: break
        }
    }

    /// New words. The caller limits this to ten updates a second.
    func show(live new: LiveText) { live = new }

    func hide() {
        hiding?.cancel()
        content = nil
        live = LiveText()
        panel.orderOut(nil)
    }

    private func hide(after delay: Duration) {
        hiding = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { hide() }
        }
    }

    func add(level: Float) {
        // Speech sits roughly between -50 and -15 dB.
        let decibels = 20 * log10(Double(max(level, 0.000_01)))
        levels = levels.dropFirst() + [min(1, max(0, (decibels + 50) / 35))]
    }

    private func move() {
        let size = PillView.canvas, mouse = NSEvent.mouseLocation, gap = 6.0
        let active = NSScreen.main ?? NSScreen.screens.first
        let screen = anchor.flatMap { a in NSScreen.screens.first { $0.frame.intersects(a) } } ?? active
        guard let area = screen?.visibleFrame else { return }
        // The pill sits at the top edge of its panel, or at the bottom edge when it grows upwards.
        let target: CGRect
        if let anchor, screen?.frame.intersects(anchor) == true {
            target = anchor
        } else if area.contains(mouse) {
            target = CGRect(x: mouse.x, y: mouse.y - 16, width: 0, height: 32)
        } else {
            target = CGRect(x: area.midX, y: area.minY + 40 + size.height, width: 0, height: 0)
        }
        growsUp = target.minY - gap - size.height < area.minY
        var origin = CGPoint(x: target.minX - size.width / 2, y: growsUp ? target.maxY + gap : target.minY - gap - size.height)
        origin.x = min(max(origin.x, area.minX), area.maxX - size.width)
        origin.y = min(max(origin.y, area.minY), area.maxY - size.height)
        panel.setFrameOrigin(origin)
    }
}

struct PillView: View {
    static let bars = 18
    /// Room for the widest pill (420 pt, three lines) and its shadow.
    static let canvas = CGSize(width: 470, height: 120)
    static let maxTextWidth = 360.0
    let pill: Pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
            .opacity(pill.content == nil ? 0 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: pill.content)
            .padding(10)
            .frame(width: Self.canvas.width, height: Self.canvas.height, alignment: pill.growsUp ? .bottom : .top)
    }

    @ViewBuilder private var content: some View {
        switch pill.content {
        case .listening:
            HStack(spacing: 10) {
                waveform
                liveText
            }
            .accessibilityLabel("Listening")
        case .finishing:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                liveText
            }
            .accessibilityLabel("Finishing")
        case .cleaned(let text):
            words(LiveText(committed: text).tail(), dim: false).transition(.opacity)
        case .notice(let text, let symbol): Label(text, systemImage: symbol).font(.callout).lineLimit(1).frame(height: 20)
        case nil: EmptyView()
        }
    }

    @ViewBuilder private var liveText: some View {
        if !pill.live.isEmpty { words(pill.live.tail(), dim: pill.content == .finishing) }
    }

    private func words(_ live: LiveText, dim: Bool) -> some View {
        (Text(live.committed).foregroundStyle(.primary) + Text(live.spacedProvisional).foregroundStyle(.secondary))
            .font(.callout)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: Self.maxTextWidth, alignment: .leading)
            .opacity(dim ? 0.7 : 1)
            .contentTransition(.opacity)
    }

    @ViewBuilder private var waveform: some View {
        if reduceMotion {
            Image(systemName: "mic.fill").frame(height: 20)
        } else {
            HStack(spacing: 2.5) {
                ForEach(Array(pill.levels.enumerated()), id: \.offset) { _, level in
                    Capsule().frame(width: 2.5, height: 3 + 15 * level)
                }
            }
            .frame(height: 20)
        }
    }
}
