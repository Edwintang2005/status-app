import XCTest

final class ReviewPromptPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func ask(_ occasion: ReviewPromptPolicy.Occasion, daysPaired: Double?, sent: Int = 0,
                     asked: String? = nil, version: String = "1.8.4") -> Bool {
        ReviewPromptPolicy.shouldAsk(occasion, pairedAt: daysPaired.map { now.addingTimeInterval(-$0 * 86_400) },
                                     momentsSent: sent, askedVersion: asked, version: version, now: now)
    }

    func testAMilestoneAsksOnceThePairIsAWeekOld() {
        XCTAssertFalse(ask(.milestoneDay, daysPaired: 6.9))
        XCTAssertTrue(ask(.milestoneDay, daysPaired: 7))
    }

    func testASendAsksOnlyOnceSettledIn() {
        XCTAssertFalse(ask(.sent, daysPaired: 29, sent: 50))
        XCTAssertFalse(ask(.sent, daysPaired: 90, sent: 19))
        XCTAssertTrue(ask(.sent, daysPaired: 30, sent: 20))
    }

    func testOncePerVersion() {
        XCTAssertFalse(ask(.milestoneDay, daysPaired: 100, asked: "1.8.4"))
        XCTAssertTrue(ask(.milestoneDay, daysPaired: 100, asked: "1.8.3"))
        XCTAssertFalse(ask(.sent, daysPaired: 100, sent: 100, asked: "1.8.4"))
    }

    func testNeverUnpaired() {
        XCTAssertFalse(ask(.milestoneDay, daysPaired: nil))
        XCTAssertFalse(ask(.sent, daysPaired: nil, sent: 100))
    }
}
