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

    /// How far past its last page, as a share of its width, Home's carousel is
    /// pulled and held before the rest of the history follows. The rubber band
    /// gives about a third of the finger's travel: 0.12 is a ~130 pt drag.
    static let pullPastEndShare: CGFloat = 0.12

    /// Home's carousel, continued into the history: every picture of theirs, and
    /// the page to go on to — the first not yet open after the last that is.
    /// `history` is every moment, newest first.
    /// - Parameter inPlace: the opened pages keep their places and the rest follow
    ///   them, so a page under the finger never moves; otherwise all in history order.
    /// - Returns: `next == nil`: nothing more to show, the pages stay as they are.
    static func continuation(of opened: [Moment], history: [Moment], inPlace: Bool) -> (pages: [Moment], next: String?) {
        let pictures = history.filter { !$0.fromMe && $0.isPicture }
        let shown = Set(opened.map(\.id))
        guard let last = pictures.lastIndex(where: { shown.contains($0.id) }) else { return ([], nil) }
        let next = pictures[(last + 1)...].first { !shown.contains($0.id) }
            ?? pictures.first { !shown.contains($0.id) }
        return (inPlace ? opened + pictures.filter { !shown.contains($0.id) } : pictures, next?.id)
    }
}
