import Foundation

/// Where the gallery goes when the page on screen is removed (reported, deleted,
/// cleared): the next page still there, else the one before; none left closes it.
enum GalleryPaging {
    /// - Parameters:
    ///   - selection: the page on screen.
    ///   - order: every page the gallery has had, in order.
    ///   - remaining: the pages still there.
    /// - Returns: the page to show, `selection` itself while it remains, or `nil` to close.
    static func settle(_ selection: String, order: [String], remaining: [String]) -> String? {
        let still = Set(remaining)
        guard !still.contains(selection) else { return selection }
        let gone = order.firstIndex(of: selection) ?? 0
        return order[gone...].first(where: still.contains) ?? order[..<gone].last(where: still.contains)
    }

    /// Home's gallery, its last card pulled on to the left: whether letting go
    /// brings the rest of the history. Distances are `CardStack.pull`'s.
    struct PullPastEnd: Equatable {
        /// Armed from here: a deliberate drag of about 72 pt.
        static let arming: CGFloat = 24
        /// Disarmed only back under this, so a finger resting at the line can't flicker it.
        static let easedBack: CGFloat = 12

        private(set) var distance: CGFloat = 0
        private(set) var armed = false

        /// 0 at rest, 1 at the arming line.
        var progress: Double { Double(min(max(distance / Self.arming, 0), 1)) }

        mutating func pulled(to distance: CGFloat) {
            self.distance = max(distance, 0)
            if self.distance >= Self.arming { armed = true } else if self.distance < Self.easedBack { armed = false }
        }
    }

    /// Home's gallery, continued into the history: every picture of theirs in
    /// history order, and the card to go on to — the first not yet open after the
    /// last that is. `history` is every moment, newest first.
    /// - Returns: `next == nil`: nothing more to show, the cards stay as they are.
    static func continuation(of opened: [Moment], history: [Moment]) -> (pages: [Moment], next: String?) {
        let pictures = history.filter { !$0.fromMe && $0.isPicture }
        let shown = Set(opened.map(\.id))
        guard let last = pictures.lastIndex(where: { shown.contains($0.id) }) else { return ([], nil) }
        let next = pictures[(last + 1)...].first { !shown.contains($0.id) }
            ?? pictures.first { !shown.contains($0.id) }
        return (pictures, next?.id)
    }
}
