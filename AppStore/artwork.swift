// Composes the App Store creative assets: `swift AppStore/artwork.swift` from the repo root.
// Two phones tied by the red string, which loops into a heart. Search shows little more than the universal
// asset's safe area, so there everything sits inside it; the header keeps its phones in the side margins. No text.
import AppKit

struct Asset {
    let name: String; let w: CGFloat; let h: CGFloat
    /// Apple's art safe area for this template: key art stays inside it.
    let safe: CGRect
    let phoneHeight: CGFloat; let phoneInset: CGFloat
    /// Phones' centre height, and the heart's width in pixels.
    let phoneY: CGFloat; let heartWidth: CGFloat
}

let assets = [
    Asset(name: "universal-5244x2950", w: 5244, h: 2950, safe: CGRect(x: 1921, y: 660, width: 1402, height: 962),
          phoneHeight: 820, phoneInset: 2151, phoneY: 1141, heartWidth: 500),
    Asset(name: "header-3840x1646", w: 3840, h: 1646, safe: CGRect(x: 1097, y: 493, width: 1646, height: 661),
          phoneHeight: 1300, phoneInset: 640, phoneY: 823, heartWidth: 748),
]
let screens = ("03-home", "05-heart")

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("AppStore")
try? FileManager.default.createDirectory(at: root.appendingPathComponent("artwork"), withIntermediateDirectories: true)

func capture(_ name: String) -> CGImage {
    guard let img = NSImage(contentsOf: root.appendingPathComponent("raw/\(name).png")),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fatalError("missing raw/\(name).png") }
    return cg
}

/// A phone centred on `center`, tilted by `angle` (radians, clockwise on the page).
func drawPhone(_ ctx: CGContext, _ screen: CGImage, center: CGPoint, height: CGFloat, angle: CGFloat) {
    let sw = height * CGFloat(screen.width) / CGFloat(screen.height)
    let bezel = sw * 0.023, radius = sw * 0.1375
    let screenRect = CGRect(x: -sw / 2, y: -height / 2, width: sw, height: height)
    let body = screenRect.insetBy(dx: -bezel, dy: -bezel)
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y); ctx.rotate(by: angle)
    ctx.saveGState()
    // Shadow offsets are in device space (y up): negative drops it down the page.
    ctx.setShadow(offset: CGSize(width: 0, height: -height * 0.025), blur: height * 0.07, color: rgb(0.45, 0.15, 0.18, 0.35))
    ctx.addPath(CGPath(roundedRect: body, cornerWidth: radius + bezel, cornerHeight: radius + bezel, transform: nil))
    ctx.setFillColor(rgb(0.09, 0.07, 0.08)); ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(CGPath(roundedRect: screenRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.clip()
    ctx.scaleBy(x: 1, y: -1)  // undo the page flip so the capture is upright
    ctx.interpolationQuality = .high
    ctx.draw(screen, in: screenRect)
    ctx.restoreGState()
}

for a in assets {
    let ctx = CGContext(data: nil, width: Int(a.w), height: Int(a.h), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.translateBy(x: 0, y: a.h); ctx.scaleBy(x: 1, y: -1)

    let bg = CGGradient(colorsSpace: cs, colors: [rgb(0.97, 0.85, 0.85), rgb(0.985, 0.94, 0.90), rgb(0.98, 0.90, 0.82)] as CFArray,
                        locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(bg, start: .zero, end: CGPoint(x: a.w * 0.35, y: a.h),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let glow = CGGradient(colorsSpace: cs, colors: [rgb(1, 1, 1, 0.6), rgb(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
    let mid = CGPoint(x: a.safe.midX, y: a.safe.midY)
    ctx.drawRadialGradient(glow, startCenter: mid, startRadius: 0, endCenter: mid, endRadius: a.safe.width * 0.75, options: [])

    // The heart: one stroke, entering at the tip from lower left and leaving to lower right. In units of
    // its width it spans y -0.34…0.42 around `c`, centred here in the safe area.
    let s = a.heartWidth
    let c = CGPoint(x: a.safe.midX, y: a.safe.midY - 0.04 * s)
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x * s, y: c.y + y * s) }
    let tip = p(0, 0.42), reach = s * 0.4, sag = a.h * 0.12
    let thread = CGMutablePath()
    thread.move(to: CGPoint(x: -a.w * 0.02, y: a.safe.midY - sag))
    thread.addCurve(to: tip, control1: CGPoint(x: a.w * 0.22, y: tip.y + sag * 1.6),
                    control2: CGPoint(x: tip.x - reach, y: tip.y + reach))
    thread.addCurve(to: p(0.5, -0.08), control1: p(0.12, 0.30), control2: p(0.5, 0.12))
    thread.addCurve(to: p(0, -0.22), control1: p(0.5, -0.38), control2: p(0.08, -0.42))
    thread.addCurve(to: p(-0.5, -0.08), control1: p(-0.08, -0.42), control2: p(-0.5, -0.38))
    thread.addCurve(to: tip, control1: p(-0.5, 0.12), control2: p(-0.12, 0.30))
    thread.addCurve(to: CGPoint(x: a.w * 1.02, y: a.safe.midY - sag), control1: CGPoint(x: tip.x + reach, y: tip.y + reach),
                    control2: CGPoint(x: a.w * 0.78, y: tip.y + sag * 1.6))
    ctx.addPath(thread)
    ctx.setStrokeColor(rgb(0.78, 0.27, 0.32, 0.9)); ctx.setLineWidth(s * 0.022)
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.strokePath()

    let cy = a.phoneY
    drawPhone(ctx, capture(screens.0), center: CGPoint(x: a.phoneInset, y: cy), height: a.phoneHeight, angle: -0.07)
    drawPhone(ctx, capture(screens.1), center: CGPoint(x: a.w - a.phoneInset, y: cy), height: a.phoneHeight, angle: 0.07)

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("artwork/\(a.name).png"))
    print("wrote artwork/\(a.name).png")
}
