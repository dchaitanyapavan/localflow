// Draws the app and menu-bar icon options as PNG files, and the chosen one into the app.
//
//     swift tools/draw_icons.swift build/icon-options
//     swift tools/draw_icons.swift --final b-wave-to-text app/Resources/Assets.xcassets   (the owner chose B, 9 Dec 2026)
//
// Each option: <name>.png (1024 px, full bleed: macOS rounds the corners itself), <name>-menu.png (the menu-bar
// symbol, 22 x 18 pt at 2x, black on clear), and a sheet.png that shows all of them side by side.
import AppKit

typealias Paint = (CGContext, Double) -> Void

struct Option {
    let name: String, title: String
    let top: NSColor, bottom: NSColor
    /// Draws the symbol into a square of the given size, in the current colour.
    let symbol: Paint
}

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
}

/// A loopy scribble that calms down into a straight line, centred on `y`.
func scribble(_ c: CGContext, _ s: Double, loops: Double = 3, width: Double = 0.06, y: Double = 0.5) {
    let path = CGMutablePath(), theta = loops * 2 * .pi, b0 = 0.13
    var points: [CGPoint] = []
    for i in 0...800 {
        let t = Double(i) / 800 * theta, b = b0 * pow(1 - t / theta, 0.9)
        // A trochoid: the pen moves right while circling, and the circles shrink to nothing.
        points.append(CGPoint(x: 0.05 * t - b * sin(t), y: -b * cos(t)))
    }
    points.append(CGPoint(x: points.last!.x + 0.2, y: 0))
    let left = points.map(\.x).min()!, right = points.map(\.x).max()!
    let top = points.map(\.y).min()!, bottom = points.map(\.y).max()!
    // Fit into 66% of the width, centred.
    let k = 0.66 / (right - left)
    for (n, p) in points.enumerated() {
        let q = CGPoint(x: (0.17 + (p.x - left) * k) * s, y: (y + (p.y - (top + bottom) / 2) * k) * s)
        n == 0 ? path.move(to: q) : path.addLine(to: q)
    }
    c.addPath(path)
    c.setLineWidth(width * s)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    c.strokePath()
}

let options = [
    Option(name: "a-scribble", title: "A · Scribble becomes a line", top: color(0x7B5CFF), bottom: color(0x2D1FB8)) { c, s in
        scribble(c, s)
    },
    Option(name: "b-wave-to-text", title: "B · Voice becomes text", top: color(0x22C7A9), bottom: color(0x0A6E73)) { c, s in
        // Sound bars on the left, lines of text on the right.
        let heights = [0.16, 0.30, 0.44, 0.26, 0.12]
        for (i, h) in heights.enumerated() {
            let x = (0.20 + Double(i) * 0.065) * s, w = 0.042 * s
            c.addPath(CGPath(roundedRect: CGRect(x: x - w / 2, y: (0.5 - h / 2) * s, width: w, height: h * s), cornerWidth: w / 2, cornerHeight: w / 2, transform: nil))
        }
        for (i, length) in [0.30, 0.26, 0.18].enumerated() {
            let y = (0.39 + Double(i) * 0.11) * s, h = 0.05 * s
            c.addPath(CGPath(roundedRect: CGRect(x: 0.55 * s, y: y - h / 2, width: length * s, height: h), cornerWidth: h / 2, cornerHeight: h / 2, transform: nil))
        }
        c.fillPath()
    },
    Option(name: "c-messy-over-clean", title: "C · Messy above, clean below", top: color(0x34343C), bottom: color(0x141418)) { c, s in
        // The faint scribble is what you said, the bold line with a cursor is what gets typed.
        // One layer, so the faint line doesn't darken where it crosses itself.
        c.setAlpha(0.45)
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.setAlpha(1)
        scribble(c, s, loops: 4, width: 0.04, y: 0.38)
        c.endTransparencyLayer()
        c.setAlpha(1)
        c.setStrokeColor(color(0xFF8A2A).cgColor)
        c.setFillColor(color(0xFF8A2A).cgColor)
        c.setLineWidth(0.06 * s)
        c.setLineCap(.round)
        c.move(to: CGPoint(x: 0.17 * s, y: 0.68 * s))
        c.addLine(to: CGPoint(x: 0.70 * s, y: 0.68 * s))
        c.strokePath()
        c.fill(CGRect(x: 0.78 * s, y: 0.55 * s, width: 0.04 * s, height: 0.26 * s))
    },
]

func image(_ size: Int, height: Int? = nil, _ draw: (CGContext) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: height ?? size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    // Top-left origin, like the numbers above.
    c.translateBy(x: 0, y: Double(height ?? size))
    c.scaleBy(x: 1, y: -1)
    draw(c)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func appIcon(_ o: Option, _ size: Int, rounded: Bool) -> NSBitmapImageRep {
    image(size) { c in
        let s = Double(size), box = CGRect(x: 0, y: 0, width: s, height: s)
        if rounded {
            c.addPath(CGPath(roundedRect: box.insetBy(dx: s * 0.1, dy: s * 0.1), cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil))
            c.clip()
        }
        let gradient = CGGradient(colorsSpace: nil, colors: [o.top.cgColor, o.bottom.cgColor] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: s), options: [])
        c.setStrokeColor(NSColor.white.cgColor)
        c.setFillColor(NSColor.white.cgColor)
        if rounded {
            c.translateBy(x: s * 0.1, y: s * 0.1)
            o.symbol(c, s * 0.8)
        } else {
            o.symbol(c, s)
        }
    }
}

/// The symbol cropped to what was drawn and fitted into 22 x 18 pt (44 x 36 px), black on clear.
func menuIcon(_ o: Option) -> NSBitmapImageRep {
    let big = image(1024) { c in
        c.setStrokeColor(NSColor.black.cgColor)
        c.setFillColor(NSColor.black.cgColor)
        o.symbol(c, 1024)
    }
    var box = CGRect.null
    for y in 0..<1024 { for x in 0..<1024 where big.colorAt(x: x, y: y)!.alphaComponent > 0.05 { box = box.union(CGRect(x: x, y: y, width: 1, height: 1)) } }
    let cropped = big.cgImage!.cropping(to: box)!
    return image(44, height: 36) { c in
        let scale = min(42 / box.width, 32 / box.height), w = box.width * scale, h = box.height * scale
        // Images draw bottom-up: undo the flip for this one.
        c.translateBy(x: 0, y: 36)
        c.scaleBy(x: 1, y: -1)
        c.draw(cropped, in: CGRect(x: (44 - w) / 2, y: (36 - h) / 2, width: w, height: h))
    }
}

func save(_ rep: NSBitmapImageRep, _ url: URL) { try! rep.representation(using: .png, properties: [:])!.write(to: url) }

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "--final", arguments.count == 3, let chosen = options.first(where: { $0.name == arguments[1] }) {
    // An asset catalogue with every size macOS asks for, and the menu-bar symbol as a template image.
    let catalog = URL(filePath: arguments[2]), files = FileManager.default
    let icons = catalog.appending(path: "AppIcon.appiconset"), menu = catalog.appending(path: "MenuIcon.imageset")
    for folder in [icons, menu] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
    try Data(#"{"info":{"author":"xcode","version":1}}"#.utf8).write(to: catalog.appending(path: "Contents.json"))
    var entries: [String] = []
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let file = "icon_\(points)@\(scale)x.png"
            save(appIcon(chosen, points * scale, rounded: false), icons.appending(path: file))
            entries.append(#"{"idiom":"mac","size":"\#(points)x\#(points)","scale":"\#(scale)x","filename":"\#(file)"}"#)
        }
    }
    try Data(#"{"images":[\#(entries.joined(separator: ","))],"info":{"author":"xcode","version":1}}"#.utf8).write(to: icons.appending(path: "Contents.json"))
    save(menuIcon(chosen), menu.appending(path: "menu@2x.png"))
    try Data(#"{"images":[{"idiom":"universal","scale":"2x","filename":"menu@2x.png"}],"info":{"author":"xcode","version":1},"properties":{"template-rendering-intent":"template"}}"#.utf8)
        .write(to: menu.appending(path: "Contents.json"))
    print("wrote \(chosen.name) into \(catalog.path)")
    exit(0)
}
let out = URL(filePath: arguments.first ?? "build/icon-options")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for o in options {
    save(appIcon(o, 1024, rounded: false), out.appending(path: "\(o.name).png"))
    save(menuIcon(o), out.appending(path: "\(o.name)-menu.png"))
}

// A sheet to choose from: each icon as the Dock shows it, with its menu-bar symbol on a light and a dark bar.
let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1500, pixelsHigh: 700, bitsPerSample: 8, samplesPerPixel: 4,
                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
NSColor(white: 0.95, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: 1500, height: 700).fill()
for (i, o) in options.enumerated() {
    let x = 50 + Double(i) * 480
    NSImage(cgImage: appIcon(o, 400, rounded: true).cgImage!, size: .zero).draw(in: NSRect(x: x, y: 230, width: 400, height: 400))
    (o.title as NSString).draw(at: NSPoint(x: x + 40, y: 640), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 22)])
    for (j, dark) in [false, true].enumerated() {
        let bar = NSRect(x: x + 40 + Double(j) * 170, y: 120, width: 150, height: 60)
        (dark ? NSColor(white: 0.12, alpha: 1) : NSColor.white).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 10, yRadius: 10).fill()
        let symbol = NSImage(cgImage: menuIcon(o).cgImage!, size: NSSize(width: 44, height: 36))
        symbol.isTemplate = true
        let tinted = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            (dark ? NSColor.white : NSColor.black).set()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: NSRect(x: bar.midX - 22, y: bar.midY - 18, width: 44, height: 36))
    }
    ("menu bar, light and dark" as NSString).draw(at: NSPoint(x: x + 90, y: 80), withAttributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.gray])
}
NSGraphicsContext.restoreGraphicsState()
save(sheet, out.appending(path: "sheet.png"))
print("wrote \(options.count) options to \(out.path)")
