// Draws the DMG window background: the splash art, the title, an arrow from
// the app to Applications, and the credits.
// swift scripts/dmg/background.swift <splash.png> <version> <out-folder>
// Writes background.png (1x) and background@2x.png.
import AppKit

let args = CommandLine.arguments
guard args.count == 4, let art = NSImage(contentsOfFile: args[1]) else {
    print("usage: background.swift splash.png version out-folder"); exit(1)
}
let version = args[2]
let outDir = URL(fileURLWithPath: args[3])

// Window content size in points. Icon positions in make-dmg.sh match these.
let W: CGFloat = 900, H: CGFloat = 560

func draw(scale: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ink = NSColor(srgbRed: 0.107, green: 0.104, blue: 0.157, alpha: 1)  // the splash art's own background
    ink.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    // Fill with a patch of the art's own dark background, so colour handling matches exactly.
    art.draw(in: NSRect(x: 0, y: 0, width: W, height: H),
             from: NSRect(x: art.size.width - 60, y: art.size.height / 2, width: 20, height: 20), operation: .copy, fraction: 1)

    // Art fills the height, anchored left; the dark right side carries the text and icons.
    let h = H, w = art.size.width * (h / art.size.height)
    art.draw(in: NSRect(x: -120, y: 0, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1)

    func text(_ s: String, _ font: NSFont, _ color: NSColor, x: CGFloat, top: CGFloat, width: CGFloat = 400,
              align: NSTextAlignment = .left, kern: CGFloat = 0) {
        let p = NSMutableParagraphStyle(); p.alignment = align
        let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: p, .kern: kern]
        let str = NSAttributedString(string: s, attributes: a)
        let size = str.boundingRect(with: NSSize(width: width, height: 200), options: .usesLineFragmentOrigin)
        str.draw(with: NSRect(x: x, y: H - top - size.height, width: width, height: size.height), options: .usesLineFragmentOrigin)
    }
    let mango = NSColor(srgbRed: 1.0, green: 0.58, blue: 0.16, alpha: 1)
    let soft = NSColor(white: 1, alpha: 0.62)
    let left: CGFloat = 470, colW: CGFloat = 400
    text("MangoFlicks", .systemFont(ofSize: 40, weight: .bold), .white, x: left, top: 46, width: colW, kern: -0.5)
    text("Films and TV shows, ready for every Apple screen", .systemFont(ofSize: 14, weight: .regular), soft,
         x: left, top: 98, width: colW)
    text("Version \(version)", .systemFont(ofSize: 12, weight: .medium), mango, x: left, top: 124, width: colW)

    // Arrow between the two icons (centres at x 570 and 770, y 240 from the top).
    let y = H - 240
    let path = NSBezierPath()
    path.move(to: NSPoint(x: 634, y: y)); path.line(to: NSPoint(x: 692, y: y))
    path.lineWidth = 5; path.lineCapStyle = .round
    mango.setStroke(); path.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 708, y: y)); head.line(to: NSPoint(x: 688, y: y + 13)); head.line(to: NSPoint(x: 688, y: y - 13)); head.close()
    mango.setFill(); head.fill()

    text("Drag MangoFlicks into Applications", .systemFont(ofSize: 15, weight: .semibold), .white,
         x: left, top: 326, width: colW, align: .center)
    text("If your Mac won't open it, the Read Me First guide below shows how.",
         .systemFont(ofSize: 12, weight: .regular), soft, x: left, top: 348, width: colW, align: .center)

    text("Created by Eugene Akiwumi  ·  © 2026 Eugene Akiwumi. Personal use.\nMetadata from TMDb and TheTVDB  ·  Uses FFmpeg",
         .systemFont(ofSize: 10.5, weight: .regular), NSColor(white: 1, alpha: 0.5), x: left, top: 516, width: colW, align: .center)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
try! draw(scale: 1).write(to: outDir.appendingPathComponent("background.png"))
try! draw(scale: 2).write(to: outDir.appendingPathComponent("background@2x.png"))
print("ok")
