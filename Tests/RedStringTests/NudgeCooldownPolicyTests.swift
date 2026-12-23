import XCTest

/// The lock-screen heart giving up at its deadline: only its own unlanded claim
/// is released (invariant 7).
final class NudgeCooldownPolicyTests: XCTestCase {
    private let started = Fixtures.t0
    private let now = Fixtures.date(8)

    private func snapshot(claim: Date?, landedAt: Date? = nil) -> Snapshot {
        var snapshot = Snapshot.empty
        var mine = Fixtures.status()
        mine.lastNudgeAt = landedAt
        snapshot.mine = mine
        snapshot.lastNudgeSentAt = claim
        return snapshot
    }

    /// The one claim both backends make: refused inside the cooldown, and a
    /// claim clears the last failure notice.
    func testTheClaimHoldsForTheCooldown() {
        var snapshot = snapshot(claim: nil)
        snapshot.lastNudgeFailedAt = Fixtures.t0
        XCTAssertTrue(snapshot.claimNudgeCooldown(now: started))
        XCTAssertEqual(snapshot.lastNudgeSentAt, started)
        XCTAssertNil(snapshot.lastNudgeFailedAt)

        XCTAssertFalse(snapshot.claimNudgeCooldown(now: started.addingTimeInterval(AppConfig.nudgeCooldown - 1)))
        XCTAssertEqual(snapshot.lastNudgeSentAt, started, "a refused claim changes nothing")
        XCTAssertTrue(snapshot.claimNudgeCooldown(now: started.addingTimeInterval(AppConfig.nudgeCooldown)))
    }

    func testADeadlineBeforeTheSaveReleasesTheClaim() {
        for claim in [started, Fixtures.date(1)] {
            var snapshot = snapshot(claim: claim)
            XCTAssertTrue(NudgeCooldownPolicy.releaseAbandoned(startedAt: started, in: &snapshot, now: now))
            XCTAssertNil(snapshot.lastNudgeSentAt, "the next tap retries at once")
            XCTAssertEqual(snapshot.lastNudgeFailedAt, now, "the heart's only error channel")
        }
    }

    /// Handed to iCloud before the deadline: it lands on its own, so no
    /// "didn't send" inviting a second tap.
    func testASaveHandedToICloudIsNeverAFailure() {
        var snapshot = snapshot(claim: started)
        snapshot.lastNudgeIssuedAt = Fixtures.date(2)
        XCTAssertFalse(NudgeCooldownPolicy.releaseAbandoned(startedAt: started, in: &snapshot, now: now))
        XCTAssertEqual(snapshot.lastNudgeSentAt, started)
        XCTAssertNil(snapshot.lastNudgeFailedAt)

        snapshot.lastNudgeIssuedAt = started.addingTimeInterval(-60)
        XCTAssertTrue(NudgeCooldownPolicy.releaseAbandoned(startedAt: started, in: &snapshot, now: now),
                      "an earlier tap's hand-off says nothing of this one")
    }

    func testASaveThatLandedKeepsTheCooldown() {
        var snapshot = snapshot(claim: started, landedAt: started)
        XCTAssertFalse(NudgeCooldownPolicy.releaseAbandoned(startedAt: started, in: &snapshot, now: now))
        XCTAssertEqual(snapshot.lastNudgeSentAt, started)
        XCTAssertNil(snapshot.lastNudgeFailedAt)
    }

    func testAnotherProcesssClaimIsLeftStanding() {
        // Claimed after our cooldown ran out: the app's tap, maybe still sending.
        var newer = snapshot(claim: started.addingTimeInterval(AppConfig.nudgeCooldown + 2))
        XCTAssertFalse(NudgeCooldownPolicy.releaseAbandoned(startedAt: started, in: &newer, now: now))
        XCTAssertNotNil(newer.lastNudgeSentAt)
        XCTAssertNil(newer.lastNudgeFailedAt)

        // Standing from before we started: our tap was refused by the cooldown.
        var older = snapshot(claim: started.addingTimeInterval(-1))
        XCTAssertFalse(NudgeCooldownPolicy.releaseAbandoned(startedAt: started, in: &older, now: now))
        XCTAssertNotNil(older.lastNudgeSentAt)
    }

    func testNoClaimNoStamp() {
        var snapshot = snapshot(claim: nil)
        XCTAssertFalse(NudgeCooldownPolicy.releaseAbandoned(startedAt: started, in: &snapshot, now: now))
        XCTAssertNil(snapshot.lastNudgeFailedAt)
    }

    // MARK: Runs

    func testAHeartsPlaceFollowsTheOneBefore() {
        func place(_ burst: Int?, _ sentAt: Date?, _ now: Date) -> Int {
            AnnouncementPolicy.nextHeartPlace(after: burst, sentAt: sentAt, now: now)
        }
        let gap = AnnouncementPolicy.heartRunGap
        XCTAssertEqual(place(nil, nil, Fixtures.t0), 1, "the first ever")
        XCTAssertEqual(place(2, Fixtures.t0, Fixtures.date(gap)), 3)
        XCTAssertEqual(place(2, Fixtures.t0, Fixtures.date(gap + 1)), 1)
        XCTAssertEqual(place(0, Fixtures.t0, Fixtures.date(5)), 1, "1.9 counted no runs")
        XCTAssertEqual(place(CloudSync.heartBurstCap, Fixtures.t0, Fixtures.date(5)), CloudSync.heartBurstCap)
        XCTAssertEqual(place(4, Fixtures.date(3600), Fixtures.t0), 1, "a time far ahead is no run")
    }
}
