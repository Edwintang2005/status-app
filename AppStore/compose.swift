// Composes the captioned App Store screenshots: `swift AppStore/compose.swift` from the repo root.
// Reads AppStore/raw/NN-*.png (iPhone 17 captures, 1206×2622). Lays out at 1320×2868 and writes each
// App Store Connect iPhone slot: its sizes are exact, so a 6.9" image is refused in the 6.5" slot.
import AppKit

let W = 1320, H = 2868

struct Shot {
    let raw: String; let title: String; let subtitle: String
    /// A region of the capture (raw pixels) to show again, magnified, over the phone.
    var zoom: CGRect? = nil
}

let shots = [
    Shot(raw: "01-lock-widgets", title: "Their status,\non your lock screen",
         subtitle: "Glance down and know how they’re doing.",
         zoom: CGRect(x: 90, y: 1985, width: 500, height: 260)),
    Shot(raw: "02-home-widgets", title: "Their latest picture,\nright on your Home Screen",
         subtitle: "Photos, doodles and your days together."),
    Shot(raw: "03-home", title: "Say how you are\nin a tap",
         subtitle: "Set a status, send a heart, see when it’s seen."),
    Shot(raw: "04-send-moment", title: "Send a photo,\na doodle or a voice memo",
         subtitle: "Draw something just for them."),
    Shot(raw: "05-heart", title: "A heart, whenever\nyou’re thinking of them",
         subtitle: "It lands on their lock screen, wherever they are."),
    Shot(raw: "06-history", title: "Every picture,\nall in one place",
         subtitle: "Swipe past the newest into everything they’ve sent."),
    Shot(raw: "07-private", title: "Just the two of you",
         subtitle: "Your words are end-to-end encrypted in iCloud.\nNo servers, no accounts, no ads."),
]

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}
let ink = NSColor(srgbRed: 0.20, green: 0.09, blue: 0.11, alpha: 1)
let muted = NSColor(srgbRed: 0.42, green: 0.33, blue: 0.33, alpha: 1)
let accent = rgb(0.78, 0.27, 0.32)

func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    guard let d = base.fontDescriptor.withDesign(.rounded) else { return base }
    return NSFont(descriptor: d, size: size) ?? base
}

func drawText(_ s: String, font: NSFont, color: NSColor, lineHeight: CGFloat, top: CGFloat) -> CGFloat {
    let p = NSMutableParagraphStyle()
    p.alignment = .center
    p.minimumLineHeight = lineHeight
    p.maximumLineHeight = lineHeight
    let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    let box = a.boundingRect(with: NSSize(width: CGFloat(W) - 160, height: 2000), options: [.usesLineFragmentOrigin])
    // Flipped context: y grows downward from `top`.
    a.draw(with: NSRect(x: 80, y: top, width: CGFloat(W) - 160, height: ceil(box.height)), options: [.usesLineFragmentOrigin])
    return top + ceil(box.height)
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("AppStore")
/// Folder and size per slot. Other sizes are the layout scaled to fill, top pinned, so any trim is a
/// pixel or two off the sides or the bottom margin. 6.3" also takes 1179×2556.
let slots = [("6.9-inch", 1320, 2868), ("6.3-inch", 1206, 2622)]
for slot in slots {
    try? FileManager.default.createDirectory(at: root.appendingPathComponent("screenshots/\(slot.0)"),
                                             withIntermediateDirectories: true)
}

for (i, shot) in shots.enumerated() {
    guard let img = NSImage(contentsOf: root.appendingPathComponent("raw/\(shot.raw).png")),
          let screen = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        fatalError("missing raw/\(shot.raw).png")
    }
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    // Flip to top-left origin so layout reads top-down.
    ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)

    // Background: blush to cream, with a warm glow low on the page.
    let bg = CGGradient(colorsSpace: cs, colors: [rgb(0.97, 0.85, 0.85), rgb(0.985, 0.94, 0.90), rgb(0.98, 0.90, 0.82)] as CFArray,
                        locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(bg, start: .zero, end: CGPoint(x: 0, y: H), options: [])
    let glow = CGGradient(colorsSpace: cs, colors: [rgb(1, 1, 1, 0.55), rgb(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 660, y: 420), startRadius: 0,
                           endCenter: CGPoint(x: 660, y: 420), endRadius: 760, options: [])

    // The red string: one loose thread behind the phone, mirrored on alternate shots.
    let flip: CGFloat = i % 2 == 0 ? 1 : -1
    let mx: (CGFloat) -> CGFloat = { flip > 0 ? $0 : CGFloat(W) - $0 }
    let thread = CGMutablePath()
    thread.move(to: CGPoint(x: mx(-40), y: 760))
    thread.addCurve(to: CGPoint(x: mx(700), y: 1500), control1: CGPoint(x: mx(420), y: 640), control2: CGPoint(x: mx(260), y: 1380))
    thread.addCurve(to: CGPoint(x: mx(1380), y: 2350), control1: CGPoint(x: mx(1140), y: 1620), control2: CGPoint(x: mx(860), y: 2300))
    ctx.addPath(thread)
    ctx.setStrokeColor(rgb(0.78, 0.27, 0.32, 0.55)); ctx.setLineWidth(7); ctx.setLineCap(.round)
    ctx.strokePath()

    // Caption.
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    var y = drawText(shot.title, font: rounded(92, .bold), color: ink, lineHeight: 108, top: 150)
    y = drawText(shot.subtitle, font: rounded(46, .medium), color: muted, lineHeight: 60, top: y + 28)
    NSGraphicsContext.current = nil

    // Phone: the capture inset in a thin dark bezel, with a soft shadow.
    let screenW: CGFloat = 960
    let screenH = screenW * CGFloat(screen.height) / CGFloat(screen.width)
    let bezel: CGFloat = 22
    let top = max(y + 80, CGFloat(H) - screenH - bezel - 60)
    let screenRect = CGRect(x: (CGFloat(W) - screenW) / 2, y: top + bezel, width: screenW, height: screenH)
    let bodyRect = screenRect.insetBy(dx: -bezel, dy: -bezel)
    let screenRadius: CGFloat = 132, bodyRadius = screenRadius + bezel

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 30), blur: 90, color: rgb(0.45, 0.15, 0.18, 0.35))
    ctx.addPath(CGPath(roundedRect: bodyRect, cornerWidth: bodyRadius, cornerHeight: bodyRadius, transform: nil))
    ctx.setFillColor(rgb(0.09, 0.07, 0.08)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: screenRect, cornerWidth: screenRadius, cornerHeight: screenRadius, transform: nil))
    ctx.clip()
    // Undo the flip for the image so it isn't drawn upside down.
    ctx.translateBy(x: 0, y: screenRect.maxY + screenRect.minY); ctx.scaleBy(x: 1, y: -1)
    ctx.interpolationQuality = .high
    ctx.draw(screen, in: screenRect)
    ctx.restoreGState()

    if let z = shot.zoom, let crop = screen.cropping(to: z) {
        let w: CGFloat = 1040, h = w * z.height / z.width
        let rect = CGRect(x: (CGFloat(W) - w) / 2, y: screenRect.minY + screenH * 0.42, width: w, height: h)
        let path = CGPath(roundedRect: rect, cornerWidth: 64, cornerHeight: 64, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 24), blur: 70, color: rgb(0, 0, 0, 0.45))
        ctx.addPath(path); ctx.setFillColor(rgb(0.09, 0.07, 0.08)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.translateBy(x: 0, y: rect.maxY + rect.minY); ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(crop, in: rect)
        ctx.restoreGState()
        ctx.addPath(path); ctx.setStrokeColor(rgb(1, 1, 1, 0.7)); ctx.setLineWidth(5); ctx.strokePath()
    }

    let layout = ctx.makeImage()!
    let name = String(format: "%02d", i + 1) + shot.raw.dropFirst(2) + ".png"
    for (folder, w, h) in slots {
        let sized = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        sized.interpolationQuality = .high
        let scale = max(CGFloat(w) / CGFloat(W), CGFloat(h) / CGFloat(H))
        let scaledW = CGFloat(W) * scale, scaledH = CGFloat(H) * scale
        // CG's origin is bottom-left: pin the top edge so any trim comes off the bottom margin.
        sized.draw(layout, in: CGRect(x: (CGFloat(w) - scaledW) / 2, y: CGFloat(h) - scaledH,
                                      width: scaledW, height: scaledH))
        let rep = NSBitmapImageRep(cgImage: sized.makeImage()!)
        try! rep.representation(using: .png, properties: [:])!
            .write(to: root.appendingPathComponent("screenshots/\(folder)/\(name)"))
        print("wrote screenshots/\(folder)/\(name) (\(w)×\(h))")
    }
}
