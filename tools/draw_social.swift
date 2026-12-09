// Draws the GitHub social preview (1280 x 640): icon, name, one line, and a messy sentence turning into a clean one.
//
//     swift tools/draw_social.swift docs/media/social.png
import AppKit

let width = 1280.0, height = 640.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func color(_ hex: UInt32, _ alpha: Double = 1) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
}
func font(_ size: Double, _ weight: NSFont.Weight) -> NSFont { .systemFont(ofSize: size, weight: weight) }
// AppKit's origin is bottom-left; this takes a top-left y.
func draw(_ text: String, x: Double, top: Double, _ attributes: [NSAttributedString.Key: Any]) {
    let string = NSAttributedString(string: text, attributes: attributes)
    string.draw(at: NSPoint(x: x, y: height - top - string.size().height))
}

color(0xF7F8F8).setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()
// A teal band on the left, the icon's colours.
let band = NSGradient(starting: color(0x22C7A9), ending: color(0x0A6E73))!
band.draw(in: NSRect(x: 0, y: 0, width: 14, height: height), angle: -90)

// Icon with rounded corners.
let icon = NSImage(contentsOfFile: "app/Resources/Assets.xcassets/AppIcon.appiconset/icon_512@2x.png")!
NSGraphicsContext.saveGraphicsState()
let iconRect = NSRect(x: 96, y: height - 96 - 132, width: 132, height: 132)
NSBezierPath(roundedRect: iconRect, xRadius: 30, yRadius: 30).addClip()
icon.draw(in: iconRect)
NSGraphicsContext.restoreGraphicsState()

let ink = color(0x191919), muted = color(0x666666)
draw("LocalFlow", x: 260, top: 100, [.font: font(76, .bold), .foregroundColor: ink])
draw("Local dictation for Apple Silicon Macs, with a cleanup model", x: 262, top: 192, [.font: font(28, .regular), .foregroundColor: muted])
draw("fine-tuned on a laptop.", x: 262, top: 228, [.font: font(28, .regular), .foregroundColor: muted])

// What you say → what gets typed.
draw("WHAT YOU SAY", x: 100, top: 330, [.font: font(17, .semibold), .foregroundColor: muted, .kern: 1.5])
draw("“um so let's meet at seven, no wait, eight on friday”", x: 100, top: 360, [
    .font: font(34, .regular), .foregroundColor: color(0x8A8A8A),
    .strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: color(0x8A8A8A, 0.6),
])
draw("WHAT GETS TYPED", x: 100, top: 450, [.font: font(17, .semibold), .foregroundColor: muted, .kern: 1.5])
draw("Let's meet at 8 on Friday.", x: 100, top: 480, [.font: font(44, .semibold), .foregroundColor: ink])
// A text cursor after the clean sentence.
let typed = NSAttributedString(string: "Let's meet at 8 on Friday.", attributes: [.font: font(44, .semibold)]).size().width
color(0x0A6E73).setFill()
NSRect(x: 100 + typed + 8, y: height - 480 - 52, width: 4, height: 50).fill()

draw("0.4 s after you stop talking  ·  nothing leaves your Mac", x: 100, top: 572, [.font: font(22, .medium), .foregroundColor: color(0x0A6E73)])

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
print("wrote \(CommandLine.arguments[1])")
