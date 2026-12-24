import CoreGraphics

/// A sheet that opened with its toolbar but an empty body — the status picker,
/// intermittently, on a phone. The cause isn't known, and the simulator never
/// shows it; the picker rebuilds its body once.
enum LayoutGlitch {
    /// Nothing laid out, laid out with no width or height, or laid out wholly
    /// outside what the sheet shows. `content` is in the scroll view's space.
    static func isBlank(_ content: CGRect?, visible: CGSize?) -> Bool {
        guard let content else { return true }
        if content.width < 1 || content.height < 1 { return true }
        guard let visible, visible.width >= 1, visible.height >= 1 else { return false }
        return !CGRect(origin: .zero, size: visible).intersects(content)
    }
}
