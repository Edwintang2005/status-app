import SwiftUI

/// The toolbar's and Home card's jar: SF Symbols has none. In the current style's colour.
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

/// The glass jar, with a picture of what's in it: a few notes, never the count.
struct JarIllustration: View {
    enum Piece: Hashable { case slip, letter }

    @Environment(\.colorScheme) private var colorScheme
    var pieces: [Piece] = []
    /// Lid off and on its side, for the draw.
    var tipped = false
    var height: CGFloat = 170

    /// The artwork's own coordinates.
    private static let canvas = CGSize(width: 220, height: 216)

    /// Slips and letters turn about, as many as the picture holds.
    static func pieces(slips: Int, letters: Int) -> [Piece] {
        var (slips, letters, pieces) = (slips, letters, [Piece]())
        while pieces.count < spots.count, slips + letters > 0 {
            let takesSlip = letters == 0 || (slips > 0 && pieces.count.isMultiple(of: 2))
            pieces.append(takesSlip ? .slip : .letter)
            if takesSlip { slips -= 1 } else { letters -= 1 }
        }
        return pieces
    }

    private typealias Spot = (x: CGFloat, y: CGFloat, turn: Double)
    private static let spots: [Spot] = [
        (64, 188, -6), (108, 186, 4), (152, 188, -6), (86, 166, 12), (130, 163, -9), (149, 164, 12), (66, 161, -13), (104, 146, 8),
    ]
    private static let tippedSpots: [Spot] = [
        (56, 150, 84), (60, 112, 80), (76, 132, 100), (84, 96, 64), (80, 160, 96), (98, 118, 82), (104, 150, 100), (110, 100, 76),
    ]

    var body: some View {
        let scale = height / Self.canvas.height
        artwork
            .frame(width: Self.canvas.width, height: Self.canvas.height)
            .rotationEffect(.degrees(tipped ? -112 : 0))
            .scaleEffect(scale)
            .frame(width: Self.canvas.width * scale, height: height)
            .accessibilityHidden(true)
    }

    private var artwork: some View {
        ZStack {
            Self.glass.fill(Color.white.opacity(colorScheme == .dark ? 0.10 : 0.5))
            ForEach(Array(pieces.enumerated()), id: \.offset) { index, piece in
                let spot = tipped ? Self.tippedSpots[index] : Self.spots[index]
                Group {
                    switch piece {
                    case .slip: JarSlip(paper: index)
                    case .letter: JarEnvelope()
                    }
                }
                .rotationEffect(.degrees(spot.turn))
                .position(x: spot.x, y: spot.y)
            }
            Self.glass.stroke(outline, lineWidth: 2.5)
            Path { path in
                path.move(to: CGPoint(x: 49, y: 92))
                path.addLine(to: CGPoint(x: 49, y: 166))
            }
            .stroke(Color.white.opacity(colorScheme == .dark ? 0.35 : 0.85), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            lid.offset(y: tipped ? -60 : 0).opacity(tipped ? 0 : 1)
            Self.string.stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            Self.bow.stroke(Theme.accent, style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
        }
    }

    private var outline: Color {
        colorScheme == .dark ? Color.white.opacity(0.45) : Color(red: 0.55, green: 0.14, blue: 0.20).opacity(0.45)
    }

    private var lid: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(Color(red: 0.725, green: 0.541, blue: 0.369))
            .overlay(alignment: .top) { Color(red: 0.796, green: 0.627, blue: 0.467).frame(height: 9) }
            .clipShape(.rect(cornerRadius: 8))
            .frame(width: 116, height: 26)
            .position(x: 110, y: 21)
    }

    private static let glass = Path { path in
        path.move(to: CGPoint(x: 62, y: 34))
        path.addLine(to: CGPoint(x: 158, y: 34))
        path.addLine(to: CGPoint(x: 158, y: 48))
        path.addCurve(to: CGPoint(x: 184, y: 86), control1: CGPoint(x: 158, y: 56), control2: CGPoint(x: 184, y: 62))
        path.addLine(to: CGPoint(x: 184, y: 184))
        path.addCurve(to: CGPoint(x: 161, y: 207), control1: CGPoint(x: 184, y: 198), control2: CGPoint(x: 175, y: 207))
        path.addLine(to: CGPoint(x: 59, y: 207))
        path.addCurve(to: CGPoint(x: 36, y: 184), control1: CGPoint(x: 45, y: 207), control2: CGPoint(x: 36, y: 198))
        path.addLine(to: CGPoint(x: 36, y: 86))
        path.addCurve(to: CGPoint(x: 62, y: 48), control1: CGPoint(x: 36, y: 62), control2: CGPoint(x: 62, y: 56))
        path.closeSubpath()
    }

    private static let string = Path { path in
        path.move(to: CGPoint(x: 61, y: 45))
        path.addCurve(to: CGPoint(x: 159, y: 45), control1: CGPoint(x: 89, y: 50), control2: CGPoint(x: 131, y: 50))
    }

    private static let bow = Path { path in
        let knot = CGPoint(x: 110, y: 49)
        path.move(to: knot)
        path.addCurve(to: CGPoint(x: 84, y: 47), control1: CGPoint(x: 96, y: 36), control2: CGPoint(x: 83, y: 39))
        path.addCurve(to: knot, control1: CGPoint(x: 85, y: 54), control2: CGPoint(x: 99, y: 54))
        path.addCurve(to: CGPoint(x: 136, y: 47), control1: CGPoint(x: 124, y: 36), control2: CGPoint(x: 137, y: 39))
        path.addCurve(to: knot, control1: CGPoint(x: 135, y: 54), control2: CGPoint(x: 121, y: 54))
        path.addCurve(to: CGPoint(x: 95, y: 68), control1: CGPoint(x: 107, y: 58), control2: CGPoint(x: 101, y: 64))
        path.move(to: knot)
        path.addCurve(to: CGPoint(x: 125, y: 66), control1: CGPoint(x: 113, y: 58), control2: CGPoint(x: 118, y: 63))
    }
}

/// A folded slip, in one of four papers.
struct JarSlip: View {
    var paper = 0

    private static let papers: [(Color, Color)] = [
        (Color(red: 1, green: 0.973, blue: 0.914), Color(red: 0.937, green: 0.886, blue: 0.776)),
        (Color(red: 0.984, green: 0.867, blue: 0.878), Color(red: 0.929, green: 0.753, blue: 0.776)),
        (Color(red: 0.992, green: 0.902, blue: 0.8), Color(red: 0.945, green: 0.812, blue: 0.663)),
        (Color(red: 0.89, green: 0.929, blue: 0.969), Color(red: 0.776, green: 0.847, blue: 0.914)),
    ]

    var body: some View {
        let (light, shade) = Self.papers[paper % Self.papers.count]
        VStack(spacing: 0) { light; shade }
            .clipShape(.rect(cornerRadius: 2.5))
            .overlay { RoundedRectangle(cornerRadius: 2.5).stroke(.black.opacity(0.10), lineWidth: 0.8) }
            .frame(width: 38, height: 24)
    }
}

/// A heart-sealed envelope, as small as it is in the jar.
struct JarEnvelope: View {
    static let paper = Color(red: 1, green: 0.992, blue: 0.973)
    private let width: CGFloat = 52, height: CGFloat = 35

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3).fill(Self.paper)
            Path { path in
                path.move(to: CGPoint(x: width * 0.02, y: height * 0.03))
                path.addLine(to: CGPoint(x: width / 2, y: height * 0.5))
                path.addLine(to: CGPoint(x: width * 0.98, y: height * 0.03))
            }
            .stroke(Theme.accent.opacity(0.45), lineWidth: 1)
            RoundedRectangle(cornerRadius: 3).stroke(Theme.accent.opacity(0.25), lineWidth: 0.8)
            Image(systemName: "heart.fill")
                .font(.system(size: width * 0.2))
                .foregroundStyle(Theme.accent)
                .position(x: width / 2, y: height * 0.5)
        }
        .frame(width: width, height: height)
    }
}

/// A sealed letter's envelope, wax seal and all, in the parts it opens by.
struct JarLetterEnvelope: View {
    enum Stage: Int, Comparable {
        case sealed, flapUp, letterOut

        static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
    }

    let width: CGFloat
    /// Who it's for, on the front.
    let label: String
    var stage = Stage.sealed

    private static let lining = Color(red: 0.965, green: 0.898, blue: 0.878)

    var body: some View {
        let height = width * 35 / 52, radius = width / 30
        let edge = Theme.accent.opacity(0.45), line = max(1, width / 160)
        ZStack {
            RoundedRectangle(cornerRadius: radius).fill(Self.lining)
            sheet
                .frame(width: width * 0.9, height: height * 0.88)
                .offset(y: stage == .letterOut ? -height * 0.62 : 0)
                .zIndex(1)
            Pocket().fill(JarEnvelope.paper)
                .overlay { Pocket().stroke(edge, lineWidth: line) }
                .clipShape(.rect(cornerRadius: radius))
                .overlay(alignment: .bottom) {
                    Text(verbatim: label)
                        .font(Theme.rounded(20, .bold))
                        .foregroundStyle(Color(red: 0.55, green: 0.14, blue: 0.20))
                        .lineLimit(1)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 18)
                }
                .zIndex(2)
            Flap().fill(stage == .sealed ? JarEnvelope.paper : Self.lining)
                .overlay { Flap().stroke(edge, lineWidth: line) }
                .rotation3DEffect(.degrees(stage == .sealed ? 0 : 180), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.35)
                // Over the pocket until it's up, then behind the letter coming out.
                .zIndex(stage == .letterOut ? 0 : 3)
            Image(systemName: "heart.fill")
                .font(.system(size: width * 0.085))
                .foregroundStyle(.white)
                .background { Circle().fill(Theme.accent).frame(width: width * 0.165, height: width * 0.165) }
                .scaleEffect(stage == .sealed ? 1 : 1.5)
                .opacity(stage == .sealed ? 1 : 0)
                .animation(.easeOut(duration: 0.25), value: stage)
                .zIndex(4)
        }
        .frame(width: width, height: height)
    }

    /// The folded letter: ruled, never its words.
    private var sheet: some View {
        RoundedRectangle(cornerRadius: 5).fill(JarInk.cream)
            .overlay(alignment: .top) {
                VStack(spacing: width * 0.045) {
                    ForEach(0..<3, id: \.self) { _ in
                        Capsule().fill(JarInk.mutedInk.opacity(0.18)).frame(height: 3)
                    }
                }
                .padding(.horizontal, width * 0.08)
                .padding(.top, width * 0.09)
            }
            .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
    }

    private struct Pocket: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: rect.origin)
                path.addLine(to: CGPoint(x: rect.midX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }

    private struct Flap: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: rect.origin)
                path.addLine(to: CGPoint(x: rect.midX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                path.closeSubpath()
            }
        }
    }
}

/// Paper and ink, the same in either appearance.
enum JarInk {
    static let cream = Color(red: 1, green: 0.984, blue: 0.945)
    static let ink = Color(red: 0.16, green: 0.11, blue: 0.11)
    static let mutedInk = Color(red: 0.42, green: 0.37, blue: 0.36)
}

/// A note's paper: cream with a fold in it, dark ink in either appearance.
struct JarPaper<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .foregroundStyle(JarInk.ink)
            .padding(26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    JarInk.cream
                    LinearGradient(stops: [.init(color: .clear, location: 0.42),
                                           .init(color: Color(red: 0.5, green: 0.38, blue: 0.25).opacity(0.045), location: 0.5),
                                           .init(color: .clear, location: 0.505)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .clipShape(.rect(cornerRadius: 6))
                .shadow(color: .black.opacity(0.16), radius: 14, y: 8)
            }
    }
}
