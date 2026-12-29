import SwiftUI

/// The toolbar's, Home card's and photo widget's jar: SF Symbols has none. In the current style's colour.
struct JarGlyph: View {
    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width, geometry.size.height) / 24
            Self.path.applying(CGAffineTransform(scaleX: scale, y: scale))
                .stroke(style: StrokeStyle(lineWidth: 1.8 * scale, lineCap: .round, lineJoin: .round))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private static let path = Path { path in
        path.move(to: CGPoint(x: 7.5, y: 3.5))
        path.addLine(to: CGPoint(x: 16.5, y: 3.5))
        path.move(to: CGPoint(x: 8, y: 3.5))
        path.addLine(to: CGPoint(x: 8, y: 6.2))
        path.addCurve(to: CGPoint(x: 5.5, y: 11), control1: CGPoint(x: 8, y: 7.5), control2: CGPoint(x: 5.5, y: 8))
        path.addLine(to: CGPoint(x: 5.5, y: 18))
        path.addQuadCurve(to: CGPoint(x: 8, y: 20.5), control: CGPoint(x: 5.5, y: 20.5))
        path.addLine(to: CGPoint(x: 16, y: 20.5))
        path.addQuadCurve(to: CGPoint(x: 18.5, y: 18), control: CGPoint(x: 18.5, y: 20.5))
        path.addLine(to: CGPoint(x: 18.5, y: 11))
        path.addCurve(to: CGPoint(x: 16, y: 6.2), control1: CGPoint(x: 18.5, y: 8), control2: CGPoint(x: 16, y: 7.5))
        path.addLine(to: CGPoint(x: 16, y: 3.5))
        path.move(to: CGPoint(x: 12, y: 17.2))
        path.addCurve(to: CGPoint(x: 9, y: 13.5), control1: CGPoint(x: 12, y: 17.2), control2: CGPoint(x: 9, y: 15.4))
        path.addCurve(to: CGPoint(x: 12, y: 12.8), control1: CGPoint(x: 9, y: 11.6), control2: CGPoint(x: 11.2, y: 11.3))
        path.addCurve(to: CGPoint(x: 15, y: 13.5), control1: CGPoint(x: 12.8, y: 11.3), control2: CGPoint(x: 15, y: 11.6))
        path.addCurve(to: CGPoint(x: 12, y: 17.2), control1: CGPoint(x: 15, y: 15.4), control2: CGPoint(x: 12, y: 17.2))
    }
}
