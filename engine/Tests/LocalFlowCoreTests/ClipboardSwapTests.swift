import AppKit
import Testing
@testable import LocalFlowCore

/// Uses private pasteboards, never the real clipboard.
@MainActor
struct ClipboardSwapTests {
    let pasteboard = NSPasteboard.withUniqueName()

    @Test func everythingComesBackAfterAPaste() async {
        let first = NSPasteboardItem(), second = NSPasteboardItem()
        first.setString("old", forType: .string)
        first.setData(Data([1, 2, 3]), forType: .png)
        second.setString("<b>x</b>", forType: .html)
        pasteboard.clearContents()
        pasteboard.writeObjects([first, second])
        let swap = ClipboardSwap("new", on: pasteboard)
        swap.offer()
        #expect(pasteboard.types?.contains(ClipboardSwap.markers[0]) == true)
        #expect(pasteboard.string(forType: .string) == "new")
        #expect(await swap.settle(minimum: .zero) == .pasted(restored: true))
        #expect(pasteboard.pasteboardItems?.count == 2)
        #expect(pasteboard.pasteboardItems?[0].data(forType: .png) == Data([1, 2, 3]))
        #expect(pasteboard.pasteboardItems?[1].string(forType: .html) == "<b>x</b>")
        pasteboard.releaseGlobally()
    }

    @Test func textStaysWhenNobodyReadsIt() async {
        let swap = ClipboardSwap("new", on: pasteboard)
        swap.offer()
        #expect(await swap.settle(timeout: .milliseconds(50)) == .notRead)
        #expect(pasteboard.string(forType: .string) == "new")
        #expect(pasteboard.types?.contains(ClipboardSwap.markers[0]) == false)
        pasteboard.releaseGlobally()
    }

    @Test func aNewCopyIsNeverOverwritten() async {
        ClipboardSwap.copy("old", to: pasteboard)
        let swap = ClipboardSwap("new", on: pasteboard)
        swap.offer()
        _ = pasteboard.string(forType: .string)
        ClipboardSwap.copy("copied by the user", to: pasteboard)
        #expect(await swap.settle(minimum: .zero) == .pasted(restored: false))
        #expect(pasteboard.string(forType: .string) == "copied by the user")
        pasteboard.releaseGlobally()
    }
}
