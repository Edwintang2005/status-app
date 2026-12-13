import XCTest

/// The gallery's deck: what a let-go drag does, and the progress bars.
final class CardStackTests: XCTestCase {
    private let width: CGFloat = 390

    private func release(_ translation: CGFloat, predicted: CGFloat? = nil, hasNext: Bool = true,
                         hasPrevious: Bool = true, armed: Bool = false) -> CardStack.Release {
        CardStack.release(translation: translation, predicted: predicted ?? translation, width: width,
                          hasNext: hasNext, hasPrevious: hasPrevious, pullArmed: armed)
    }

    func testALongOrFlungLeftDragSendsTheCardOff() {
        XCTAssertEqual(release(-130), .next)
        XCTAssertEqual(release(-60, predicted: -300), .next, "a flick goes even on a short drag")
        XCTAssertEqual(release(-60, predicted: -150), .springBack)
        XCTAssertEqual(release(-130, predicted: -40), .springBack, "dragged past the line, then flicked back: stays")
        XCTAssertEqual(release(-118), .next, "just past 30% of the width")
        XCTAssertEqual(release(-117), .springBack, "exactly 30% isn't past it")
    }

    func testARightDragBringsTheLastCardBack() {
        XCTAssertEqual(release(130), .back)
        XCTAssertEqual(release(130, hasPrevious: false), .springBack, "the first card has nothing to bring back")
        XCTAssertEqual(release(40, predicted: 100), .springBack)
        XCTAssertEqual(release(130, predicted: 60), .springBack, "flicked back to the left: stays")
        XCTAssertEqual(release(30, predicted: 260), .back, "a flick to the right")
    }

    func testTheLastCardOnlyGoesOnWhenThePullWasArmed() {
        XCTAssertEqual(release(-300, predicted: -900, hasNext: false), .springBack, "a flick never reaches the history")
        XCTAssertEqual(release(-95, predicted: -260, hasNext: false, armed: true), .springBack,
                       "armed by a flick on the way through: still a flick")
        XCTAssertEqual(release(-300, hasNext: false, armed: true), .continueIntoHistory, "held, then let go")
        XCTAssertEqual(release(-300, predicted: -330, hasNext: false, armed: true), .continueIntoHistory, "let go nearly still")
        XCTAssertEqual(release(-300, armed: true), .next, "armed means nothing while a card is underneath")
    }

    /// The pull's whole way, as the gallery runs it: drawn, armed, let go.
    func testAFlickThroughTheLastCardSpringsBackAndAHeldPullGoesOn() {
        var pull = GalleryPaging.PullPastEnd()
        for x in stride(from: CGFloat(-12), through: -95, by: -12) { pull.pulled(to: CardStack.pull(x)) }
        XCTAssertTrue(pull.armed, "a 95 pt flick passes the line on its way")
        XCTAssertEqual(release(-95, predicted: -260, hasNext: false, armed: pull.armed), .springBack)
        pull = GalleryPaging.PullPastEnd()

        for x in stride(from: CGFloat(-12), through: -110, by: -12) { pull.pulled(to: CardStack.pull(x)) }
        XCTAssertEqual(release(-110, predicted: -118, hasNext: false, armed: pull.armed), .continueIntoHistory)
        pull = GalleryPaging.PullPastEnd()

        for x in stride(from: CGFloat(-12), through: -110, by: -12) { pull.pulled(to: CardStack.pull(x)) }
        pull.pulled(to: CardStack.pull(-30))
        XCTAssertEqual(release(-30, hasNext: false, armed: pull.armed), .springBack, "eased back first")
    }

    func testADragIsSidewaysOnlyIfItStartsThatWay() {
        XCTAssertTrue(CardStack.isSideways(CGSize(width: -14, height: 5)))
        XCTAssertFalse(CardStack.isSideways(CGSize(width: 5, height: 14)), "down: the sheet's")
        XCTAssertFalse(CardStack.isSideways(CGSize(width: 10, height: -10)), "a tie isn't sideways")
    }

    func testTheTopCardFollowsTheFingerOnlyWhereThereIsACardToGoTo() {
        XCTAssertEqual(CardStack.drawn(-80, hasNext: true, hasPrevious: false), -80)
        XCTAssertEqual(CardStack.drawn(80, hasNext: true, hasPrevious: false), CardStack.resisted(80), "first card, to the right")
        XCTAssertEqual(CardStack.drawn(-80, hasNext: false, hasPrevious: true), CardStack.resisted(-80), "last card, to the left")
    }

    func testOnlyTheCardsAroundTheTopAreBuilt() {
        XCTAssertEqual(CardStack.window(index: 0, count: 5000), 0..<3)
        XCTAssertEqual(CardStack.window(index: 10, count: 5000), 9..<13, "the one swiped away last, the top, two under")
        XCTAssertEqual(CardStack.window(index: 4, count: 5), 3..<5)
        XCTAssertEqual(CardStack.window(index: 0, count: 1), 0..<1)
        XCTAssertEqual(CardStack.window(index: 9, count: 3), 1..<3, "clamped")
        XCTAssertEqual(CardStack.window(index: 0, count: 0), 0..<0)
    }

    func testAResistedCardFollowsLessTheFurtherItIsPulledAndAPullArmsAt72Points() {
        XCTAssertEqual(CardStack.resisted(0), 0)
        let near = CardStack.resisted(-50), far = CardStack.resisted(-400)
        XCTAssertLessThan(far, near)
        XCTAssertGreaterThan(far, -140, "never past its reach")
        XCTAssertEqual(CardStack.resisted(50), -near, accuracy: 0.001)
        // A deliberate pull arms; a nudge or a pull to the right doesn't.
        XCTAssertGreaterThanOrEqual(CardStack.pull(-72), GalleryPaging.PullPastEnd.arming)
        XCTAssertLessThan(CardStack.pull(-60), GalleryPaging.PullPastEnd.arming)
        XCTAssertEqual(CardStack.pull(80), 0)
    }

    func testFewCardsGetASegmentEach() throws {
        XCTAssertNil(CardStack.progress(index: 0, count: 1))
        XCTAssertNil(CardStack.progress(index: 0, count: 0))
        XCTAssertEqual(CardStack.progress(index: -1, count: 3)?.position?.index, 1, "clamped to the first")
        let second = try XCTUnwrap(CardStack.progress(index: 1, count: 3))
        XCTAssertEqual(second.bars, .segments(count: 3, filled: 2))
        XCTAssertEqual(second.position?.index, 2)
        XCTAssertEqual(second.position?.count, 3)
        XCTAssertEqual(CardStack.progress(index: 7, count: 8)?.bars, .segments(count: 8, filled: 8))
    }

    func testManyCardsShareOneBar() {
        XCTAssertEqual(CardStack.progress(index: 3, count: 15)?.bars, .bar(4.0 / 15.0))
        XCTAssertEqual(CardStack.progress(index: 3, count: 15)?.position?.index, 4)
    }

    func testPastTheOpenedCardsTheBarsStayFullWithNoCount() throws {
        let past = try XCTUnwrap(CardStack.progress(index: 5, count: 3))
        XCTAssertEqual(past.bars, .segments(count: 3, filled: 3))
        XCTAssertNil(past.position)
        XCTAssertEqual(CardStack.progress(index: 20, count: 12)?.bars, .bar(1))
    }

    func testAContinuedStackCountsOnlyTheCardsItOpenedWithThatRemain() throws {
        let pages = ["new1", "new2", "old1", "old2", "old3"]
        XCTAssertEqual(CardStack.progress(of: "new2", pages: pages, openedWith: nil)?.position?.count, 5, "not continued")
        let back = try XCTUnwrap(CardStack.progress(of: "new2", pages: pages, openedWith: ["new1", "new2"]))
        XCTAssertEqual(back.bars, .segments(count: 2, filled: 2))
        XCTAssertEqual(back.position?.index, 2, "swiped back among them: counted again")
        XCTAssertNil(CardStack.progress(of: "old2", pages: pages, openedWith: ["new1", "new2"])?.position,
                     "past them: no count")
        let pruned = CardStack.progress(of: "new3", pages: ["new1", "new3", "old1"], openedWith: ["new1", "new2", "new3"])
        XCTAssertEqual(pruned?.position?.count, 2, "one deleted since: not drawn")
        XCTAssertNil(CardStack.progress(of: "old1", pages: pages, openedWith: ["new1"]), "opened with one: no bars")
    }
}
