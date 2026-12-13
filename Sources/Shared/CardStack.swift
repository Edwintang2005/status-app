import CoreGraphics

/// The gallery's deck of cards: what a let-go drag does to the top card, and
/// what the progress bars under it show.
enum CardStack {
    enum Release: Equatable {
        /// Off to the left: the card under it comes up.
        case next
        /// The card swiped away last comes back on top.
        case back
        case springBack
        /// The last card, pulled past `GalleryPaging.PullPastEnd.arming` and let go still: the rest of the history follows.
        case continueIntoHistory
    }

    /// A drag let go. Distances are horizontal points, negative to the left;
    /// `predicted` is where the fling would have come to rest.
    static func release(translation: CGFloat, predicted: CGFloat, width: CGFloat,
                        hasNext: Bool, hasPrevious: Bool, pullArmed: Bool) -> Release {
        let far = max(width, 1) * flingShare
        // Far enough and not flicked back, or flung far enough.
        func goes(_ distance: CGFloat, _ coasting: CGFloat) -> Bool {
            (distance > far && coasting > far) || coasting > far * 2
        }
        if translation < 0 {
            if hasNext { return goes(-translation, -predicted) ? .next : .springBack }
            // Held, not flicked: a swipe through the new cards at the same rhythm stops at the last.
            return pullArmed && abs(predicted - translation) < heldFling ? .continueIntoHistory : .springBack
        }
        return hasPrevious && goes(translation, predicted) ? .back : .springBack
    }

    /// Which way a drag goes, decided at its first move and kept: one that
    /// starts up or down is never the card's, however it bends.
    static func isSideways(_ translation: CGSize) -> Bool {
        abs(translation.width) > abs(translation.height)
    }

    /// Where the top card is drawn for a finger `translation` away: with it, or
    /// stretching (`resisted`) where there's no card to go to.
    static func drawn(_ translation: CGFloat, hasNext: Bool, hasPrevious: Bool) -> CGFloat {
        let canGo = translation < 0 ? hasNext : hasPrevious
        return canGo ? translation : resisted(translation)
    }

    /// The cards built around the top one at `index`: the one swiped away last,
    /// waiting off to the left to come back, and the two under it.
    static func window(index: Int, count: Int) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let top = min(max(index, 0), count - 1)
        return max(top - 1, 0)..<min(top + 3, count)
    }

    /// Past this share of the width, or flung past twice it, a card goes.
    static let flingShare: CGFloat = 0.3
    /// Let go with less momentum than this (where it would coast on to), a pull was held.
    static let heldFling: CGFloat = 40

    /// Where a card that can't go is drawn for a finger `translation` away: it
    /// follows less and less, so a long pull reads as a stretch.
    static func resisted(_ translation: CGFloat) -> CGFloat {
        let reach: CGFloat = 140
        let pulled = abs(translation)
        return (translation < 0 ? -1 : 1) * reach * pulled / (pulled + reach)
    }

    /// How far the last card's pull has gone, for `GalleryPaging.PullPastEnd`:
    /// a third of the finger's travel left, so it arms at about 72 pt and eases back under 36.
    static func pull(_ translation: CGFloat) -> CGFloat {
        max(-translation, 0) / 3
    }

    struct Progress: Equatable {
        enum Bars: Equatable {
            /// One per card; `filled` of them red.
            case segments(count: Int, filled: Int)
            /// Too many for segments: one bar, filled this far.
            case bar(Double)
        }
        let bars: Bars
        /// "2 of 3"; `nil` once past the cards the gallery opened with.
        let position: (index: Int, count: Int)?

        static func == (lhs: Progress, rhs: Progress) -> Bool {
            lhs.bars == rhs.bars && lhs.position?.index == rhs.position?.index && lhs.position?.count == rhs.position?.count
        }
    }

    /// The bars for the top card `selection` among `pages`. Continued into the
    /// history (`openedWith` the cards it opened with): counted while among those
    /// still there, full and uncounted past them.
    static func progress(of selection: String, pages: [String], openedWith opened: [String]?) -> Progress? {
        guard let opened else { return progress(index: pages.firstIndex(of: selection) ?? 0, count: pages.count) }
        let still = Set(pages)
        let remaining = opened.filter(still.contains)
        return progress(index: remaining.firstIndex(of: selection) ?? remaining.count, count: remaining.count)
    }

    /// Segments up to this many cards; past it, one bar.
    static let maxSegments = 8

    /// - Parameters:
    ///   - index: the top card's place in the deck.
    ///   - count: the cards the gallery opened with; continued into the history, the deck goes on past them.
    /// - Returns: `nil` for a single card, which has nowhere to go.
    static func progress(index: Int, count: Int) -> Progress? {
        guard count > 1 else { return nil }
        guard index < count else {
            return Progress(bars: count > maxSegments ? .bar(1) : .segments(count: count, filled: count), position: nil)
        }
        let at = max(index, 0)
        let bars: Progress.Bars = count > maxSegments
            ? .bar(Double(at + 1) / Double(count))
            : .segments(count: count, filled: at + 1)
        return Progress(bars: bars, position: (at + 1, count))
    }
}
