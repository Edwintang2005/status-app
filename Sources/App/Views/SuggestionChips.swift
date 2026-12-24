import SwiftUI

/// Words that fill a field at a tap, in a `WrappingRow`.
struct SuggestionChip: View {
    let word: String
    let chosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: word)
                .font(Theme.rounded(14, .semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(chosen ? Color.white : Theme.accentText)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(chosen ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.background.opacity(0.7)), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Left to right, onto another line when one is full.
struct WrappingRow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (_, size) = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, origin) in zip(subviews, arrange(subviews, width: bounds.width).origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (origins, CGSize(width: widest, height: y + rowHeight))
    }
}

#if DEBUG
#Preview("Special days") {
    NavigationStack { SpecialDaysView() }
        .environment(AppModel.previewModel())
        .tint(Theme.accent)
}
#endif
