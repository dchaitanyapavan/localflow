// Draws the picture at the top of the README: the pill with the words as heard, then the clean text pasted into a window.
// The two texts are a real run of LocalFlow's speech and cleanup models on one sentence spoken by the macOS voice
// Samantha (`localflow run`), not made up. Solid white background, so it reads on GitHub's light and dark themes alike
// (GitHub picks light/dark image pairs from the computer's setting, not its own theme).
//
//     swift tools/draw_hero.swift docs/media/hero.png
import AppKit

let dark = false
let pad = 28.0
let heardSettled = "Hi Sam. Um, can we move the review to Friday at uh seven no wait eight and could you bring the"
let heardProvisional = " the Q three numbers"
let pasted = "Hi Sam. Can we move the review to Friday at 8 and could you bring the Q3 numbers?"

let width = 800.0 + 2 * pad, height = 214.0 + 2 * pad, scale = 2.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let cg = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
cg.translateBy(x: 0, y: height * scale)
cg.scaleBy(x: scale, y: -scale)
NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)   // top-left origin from here on
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()
cg.translateBy(x: pad, y: pad)

func color(_ hex: UInt32, _ alpha: Double = 1) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
}
let ink = dark ? color(0xE6EDF3) : color(0x191919)
let muted = dark ? color(0x9198A1) : color(0x666666)
let provisional = dark ? color(0x7D8590) : color(0x9A9A9A)
let accent = dark ? color(0x22C7A9) : color(0x0A6E73)
let pillFill = dark ? color(0x2B2F36) : color(0xFFFFFF)
let windowFill = dark ? color(0x161B22) : color(0xFFFFFF)
let border = dark ? color(0x3D444D) : color(0xD8DCE0)

func font(_ size: Double, _ weight: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: size, weight: weight) }
func paragraph(_ lineHeight: Double) -> NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.minimumLineHeight = lineHeight
    style.maximumLineHeight = lineHeight
    return style
}
/// Draws text wrapped to `width` with its top at `top`; returns its height.
@discardableResult func text(_ string: NSAttributedString, x: Double, top: Double, width: Double) -> Double {
    let size = string.boundingRect(with: NSSize(width: width, height: 1000), options: [.usesLineFragmentOrigin]).size
    string.draw(with: NSRect(x: x, y: top, width: width, height: size.height), options: [.usesLineFragmentOrigin])
    return size.height
}
func label(_ title: String, _ subtitle: String, x: Double) {
    text(NSAttributedString(string: title, attributes: [.font: font(11, .semibold), .foregroundColor: muted, .kern: 1.2]), x: x, top: 8, width: 360)
    text(NSAttributedString(string: subtitle, attributes: [.font: font(14, .medium), .foregroundColor: ink]), x: x, top: 26, width: 360)
}
func shadowed(_ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(dark ? 0.5 : 0.14)
    shadow.shadowBlurRadius = 8
    shadow.shadowOffset = NSSize(width: 0, height: -2)
    shadow.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

let body: [NSAttributedString.Key: Any] = [.font: font(15), .paragraphStyle: paragraph(21)]

// Left: the pill while you talk.
label("WHILE YOU TALK", "Words appear in a pill under your cursor", x: 0)
let pillText = NSMutableAttributedString(string: heardSettled, attributes: body.merging([.foregroundColor: ink]) { $1 })
pillText.append(NSAttributedString(string: heardProvisional, attributes: body.merging([.foregroundColor: provisional]) { $1 }))
let pillTextWidth = 296.0
let pillTextHeight = pillText.boundingRect(with: NSSize(width: pillTextWidth, height: 1000), options: [.usesLineFragmentOrigin]).height
let windowTextWidth = 326.0
let pastedText = NSAttributedString(string: pasted, attributes: body.merging([.foregroundColor: ink]) { $1 })
let pastedHeight = pastedText.boundingRect(with: NSSize(width: windowTextWidth, height: 1000), options: [.usesLineFragmentOrigin]).height
let boxHeight = max(pillTextHeight + 28, pastedHeight + 54)   // both boxes the same height
let pill = NSRect(x: 2, y: 66, width: 356, height: boxHeight)
let pillTextTop = pill.minY + (boxHeight - pillTextHeight) / 2
shadowed { pillFill.setFill(); NSBezierPath(roundedRect: pill, xRadius: 18, yRadius: 18).fill() }
border.setStroke()
NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: 18, yRadius: 18).stroke()
ink.setFill()
for (i, level) in [0.35, 0.8, 0.55, 1.0, 0.45, 0.7, 0.3].enumerated() {
    let barHeight = 3 + 15 * level
    let bar = NSRect(x: pill.minX + 16 + Double(i) * 5, y: pillTextTop + 10.5 - barHeight / 2, width: 2.5, height: barHeight)
    NSBezierPath(roundedRect: bar, xRadius: 1.25, yRadius: 1.25).fill()
}
text(pillText, x: pill.minX + 60, top: pillTextTop, width: pillTextWidth)

// Middle: the arrow.
let arrowY = pill.midY
accent.setStroke()
accent.setFill()
let shaft = NSBezierPath()
shaft.move(to: NSPoint(x: 372, y: arrowY))
shaft.line(to: NSPoint(x: 416, y: arrowY))
shaft.lineWidth = 2
shaft.stroke()
let head = NSBezierPath()
head.move(to: NSPoint(x: 424, y: arrowY))
head.line(to: NSPoint(x: 414, y: arrowY - 6))
head.line(to: NSPoint(x: 414, y: arrowY + 6))
head.close()
head.fill()
let letGo = NSAttributedString(string: "let go", attributes: [.font: font(12, .medium), .foregroundColor: muted])
letGo.draw(at: NSPoint(x: 398 - letGo.size().width / 2, y: arrowY + 8))

// Right: the clean text, pasted into a window.
label("WHEN YOU LET GO", "Clean text is pasted where you were typing", x: 440)
let window = NSRect(x: 440, y: 66, width: 358, height: boxHeight)
shadowed { windowFill.setFill(); NSBezierPath(roundedRect: window, xRadius: 10, yRadius: 10).fill() }
border.setStroke()
NSBezierPath(roundedRect: window.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10).stroke()
border.setFill()
for i in 0..<3 { NSBezierPath(ovalIn: NSRect(x: window.minX + 14 + Double(i) * 14, y: window.minY + 11, width: 8, height: 8)).fill() }
text(pastedText, x: window.minX + 16, top: window.minY + 36, width: windowTextWidth)
// A text cursor after the last word.
let layout = NSLayoutManager(), storage = NSTextStorage(attributedString: pastedText)
let container = NSTextContainer(size: NSSize(width: windowTextWidth, height: 1000))
container.lineFragmentPadding = 0
layout.addTextContainer(container)
storage.addLayoutManager(layout)
let end = layout.boundingRect(forGlyphRange: NSRange(location: layout.numberOfGlyphs - 1, length: 1), in: container)
accent.setFill()
NSRect(x: window.minX + 16 + end.maxX + 3, y: window.minY + 36 + end.minY + 2, width: 2, height: 18).fill()

// Footer.
let footerTop = window.maxY + 22
text(NSAttributedString(string: "About 0.4 s after you let go  ·  speech and cleanup both run on your Mac",
                        attributes: [.font: font(14, .medium), .foregroundColor: accent]), x: 0, top: footerTop, width: 800)

try! rep.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
print("wrote \(CommandLine.arguments[1])")
