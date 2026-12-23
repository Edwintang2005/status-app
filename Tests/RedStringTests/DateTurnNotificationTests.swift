import CloudKit
import UserNotifications
import XCTest

/// What date turns and runs of hearts say, and when: the `dateplan-alerts`
/// push's rows, the reminders' plan and catch-up, the outbox, and the
/// strong-heart rows (invariant 10).
final class DateTurnNotificationTests: XCTestCase {
    private let utc = Week.gregorian(in: TimeZone(identifier: "UTC")!)
    private func w(_ string: String) -> Week { Week(string: string)! }
    private func noon(_ week: String, plus days: Int = 0) -> Date { w(week).date(plusDays: days, hour: 12, calendar: utc)! }

    private func rules(rev: Int = 1, on: Bool = true, dates: Rhythm? = .weekly, fancy: Rhythm? = nil,
                       first: PairRole = .owner) -> DateTurnSettings {
        DateTurnSettings(rev: rev, on: on, dates: dates, fancy: fancy, firstTurn: first, startsWeek: w("2027-01-04"))
    }

    private func decide(_ snapshot: inout Snapshot, result: RefreshResult = .empty, at date: Date,
                        me: PairRole = .owner) -> (row: PushBannerPolicy.Row, plan: PushBannerPolicy.Plan) {
        if let decided = DateTurnBanner.decide(in: &snapshot, me: me, name: "Sam", now: date, calendar: utc) {
            return decided
        }
        return PushBannerPolicy.decideRow(.dateTurns, result: result, reportedAt: nil, in: &snapshot, now: date,
                                          me: me, filterEnabled: false)
    }

    // MARK: The push

    func testThePartnerStartingDateTurnsIsSaidOnce() {
        var snapshot = Snapshot.empty
        snapshot.datePlanTheirs = DatePlanSide(settings: .understood(rules()), joinedAt: Fixtures.t0)
        snapshot.noteDatePlanUnderstood(me: .owner)
        let first = decide(&snapshot, at: noon("2027-01-04"))
        XCTAssertEqual(first.row, .dateTurnSwitch)
        XCTAssertEqual(first.plan.title, "Sam")
        XCTAssertEqual(first.plan.body, DateTurnBanner.switchBody(on: true))
        XCTAssertEqual(snapshot.lastSeenPartnerDatePlanRev, 1)
        let again = decide(&snapshot, at: noon("2027-01-04"))
        XCTAssertEqual(again.row, .dateTurnKnown)
        XCTAssertEqual(again.plan, .unchanged, "nothing new: CloudKit's words stand")
    }

    func testThePartnerTurningThemOffIsSaid() {
        var snapshot = Snapshot.empty
        snapshot.datePlanMine = DatePlanSide(settings: .understood(rules()), joinedAt: Fixtures.t0)
        snapshot.datePlanTheirs = DatePlanSide(joinedAt: Fixtures.t0)
        snapshot.noteDatePlanUnderstood(me: .owner)
        snapshot.lastSeenPartnerDatePlanRev = 1
        snapshot.datePlanTheirs?.settings = .understood(rules(rev: 2, on: false))
        snapshot.noteDatePlanUnderstood(me: .owner)
        let decided = decide(&snapshot, at: noon("2027-01-04"))
        XCTAssertEqual(decided.row, .dateTurnSwitch)
        XCTAssertEqual(decided.plan.body, "turned off date turns. Either of you can turn them back on in Settings.")
        XCTAssertEqual(snapshot.lastSeenPartnerDatePlanRev, 2)
        XCTAssertEqual(snapshot.dateTurnSwitchAnnounced, 2)
    }

    func testThePartnerTurningOffTheLastRhythmIsSaidAsOff() {
        var neither = rules(rev: 2)
        neither.dates = nil
        XCTAssertEqual(DateTurnBanner.settingsBody(.understood(neither)), DateTurnBanner.switchBody(on: false))
        var snapshot = Snapshot.empty
        snapshot.datePlanUnderstood = rules()
        snapshot.datePlanTheirs = DatePlanSide(settings: .understood(neither), joinedAt: Fixtures.t0)
        snapshot.noteDatePlanUnderstood(me: .owner, now: Fixtures.t0)
        XCTAssertEqual(snapshot.dateTurnSwitch?.on, false, "Home says Sam turned them off")
    }

    func testASettingsChangeIsWorded() {
        var snapshot = Snapshot.empty
        snapshot.datePlanMine = DatePlanSide(settings: .understood(rules()), joinedAt: Fixtures.t0)
        snapshot.datePlanTheirs = DatePlanSide(settings: .understood(rules(rev: 2, dates: .fortnightly)), joinedAt: Fixtures.t0)
        snapshot.lastSeenPartnerDatePlanRev = 1
        snapshot.partnerDateTurnsJoinSeen = Fixtures.t0
        let decided = decide(&snapshot, at: noon("2027-01-04"))
        XCTAssertEqual(decided.row, .dateTurnSettings)
        XCTAssertEqual(decided.plan.body, "changed date turns to \(DateTurnBanner.summary(.fortnightly))")
        XCTAssertTrue(decided.plan.sound, "the subscription is silent: the partner's news adds the sound")
        XCTAssertFalse(decided.plan.limited(to: .silent).sound, "unless the receiver chose silent")
        snapshot.datePlanTheirs?.settings = .notUnderstood(rev: 3)
        XCTAssertEqual(decide(&snapshot, at: noon("2027-01-04")).plan.body,
                       "changed date turns in a newer version — update Red String to see the change")
    }

    func testThePartnerPlanningSaysItsYourTurnAndClaimsTheWeek() {
        var snapshot = Snapshot.empty
        snapshot.datePlanMine = DatePlanSide(settings: .understood(rules(first: .participant)), joinedAt: Fixtures.t0)
        snapshot.datePlanTheirs = DatePlanSide(joinedAt: Fixtures.t0, events: [
            DateTurnEvent(turn: 0, week: w("2027-01-04"), kind: .planned, fancy: false, next: w("2027-01-11")),
        ])
        snapshot.lastSeenPartnerDatePlanRev = 1
        snapshot.partnerDateTurnsJoinSeen = Fixtures.t0
        // Planned in its week, read the next Monday: now it's mine.
        let decided = decide(&snapshot, at: noon("2027-01-11"))
        XCTAssertEqual(decided.row, .dateTurn)
        XCTAssertEqual(decided.plan.body, "planned this week's date\nIt's your turn this week")
        XCTAssertEqual(decided.plan.category, NotificationCategory.dateTurn)
        XCTAssertEqual(decided.plan.dateTurn, 1)
        XCTAssertEqual(snapshot.dateTurnAnnounced, TurnWeek(turn: 1, week: w("2027-01-11")))
        XCTAssertEqual(snapshot.lastSeenPartnerDateTurn, 0)
    }

    func testAHandOverReadBeforeTheTurnStartsSaysWhen() {
        var snapshot = Snapshot.empty
        snapshot.datePlanMine = DatePlanSide(settings: .understood(rules(first: .participant)), joinedAt: Fixtures.t0)
        snapshot.datePlanTheirs = DatePlanSide(joinedAt: Fixtures.t0, events: [
            DateTurnEvent(turn: 0, week: w("2027-01-04"), kind: .planned, fancy: true, next: w("2027-01-11")),
        ])
        snapshot.lastSeenPartnerDatePlanRev = 1
        snapshot.partnerDateTurnsJoinSeen = Fixtures.t0
        let decided = decide(&snapshot, at: noon("2027-01-04"))
        let monday = DateTurnBanner.mondayText(w("2027-01-11"), calendar: utc)
        XCTAssertEqual(decided.plan.body, "planned this week's date — the fancy one ✨\nYou're up from \(monday)")
        XCTAssertNil(snapshot.dateTurnAnnounced, "the Monday reminder still says it")
    }

    func testOurOtherDeviceSaysSo() {
        var snapshot = Snapshot.empty
        var result = RefreshResult.empty
        result.ownDatePlanChanged = true
        let decided = PushBannerPolicy.decideRow(.dateTurns, result: result, reportedAt: nil, in: &snapshot,
                                                 now: noon("2027-01-04"), me: .owner, filterEnabled: false)
        XCTAssertEqual(decided.row, .otherDevice)
    }

    func testTheDateTurnsLevelSoundsByDefault() {
        XCTAssertEqual(NotificationPreferences().level(for: .dateTurns), .sound)
        XCTAssertEqual(PushBannerPolicy.Push(subscriptionID: CloudSync.SubscriptionID.dateTurns), .dateTurns)
        XCTAssertTrue(CloudSync.SubscriptionID.all.contains(CloudSync.SubscriptionID.dateTurns))
        let legacy = try? JSONDecoder.shared.decode(NotificationPreferences.self, from: Data(#"{"hearts":"list"}"#.utf8))
        XCTAssertEqual(legacy?.dateTurns, .sound)
    }

    // MARK: Reminders

    private func state(at date: Date, first: PairRole = .owner, events: [DateTurnEvent] = []) -> DateTurnState {
        DatePlanPolicy.derive(mine: DatePlanSide(settings: .understood(rules(first: first)), joinedAt: Fixtures.t0, events: events),
                              theirs: DatePlanSide(joinedAt: Fixtures.t0), me: .owner, now: date, calendar: utc)
    }

    func testOnlyTheHolderIsReminded() {
        XCTAssertTrue(DateTurnReminderPlan.plan(state(at: noon("2027-01-04"), first: .participant), pushedWeek: nil,
                                                now: noon("2027-01-04"), calendar: utc).requests.isEmpty)
    }

    func testAStartedTurnRepeatsEveryMondayAndChecksInOnSunday() {
        let now = noon("2027-01-04").addingTimeInterval(-3_600)
        let plan = DateTurnReminderPlan.plan(state(at: now), pushedWeek: nil, now: now, calendar: utc)
        XCTAssertEqual(plan.requests.map(\.trigger), [.everyMonday, .once(noon("2027-01-04", plus: 6))])
        XCTAssertEqual(plan.coverage, DateTurnCoverage(turn: 0, from: w("2027-01-04"), repeating: true, scheduledAt: now))
        XCTAssertTrue(plan.requests.allSatisfy { $0.id.hasPrefix(DateTurnReminderPlan.prefix) })
        // Pushed this week: no Sunday check-in.
        let pushed = DateTurnReminderPlan.plan(state(at: now), pushedWeek: TurnWeek(turn: 0, week: w("2027-01-04")),
                                               now: now, calendar: utc)
        XCTAssertEqual(pushed.requests.map(\.trigger), [.everyMonday])
        // A process that couldn't take pending ones back: next Monday once, never repeating.
        let afterNoon = noon("2027-01-04").addingTimeInterval(60)
        let single = DateTurnReminderPlan.plan(state(at: afterNoon), pushedWeek: nil, repeating: false, now: afterNoon, calendar: utc)
        XCTAssertEqual(single.requests.first?.trigger, .once(noon("2027-01-11")))
    }

    func testAnUpcomingTurnIsRemindedOnItsMonday() {
        // Theirs went first and planned on Monday 4 January: mine starts on the 11th.
        let theirs = DateTurnEvent(turn: 0, week: w("2027-01-04"), kind: .planned, fancy: false, next: w("2027-01-11"))
        let now = noon("2027-01-04", plus: 2)
        let upcoming = DatePlanPolicy.derive(
            mine: DatePlanSide(settings: .understood(rules(first: .participant)), joinedAt: Fixtures.t0),
            theirs: DatePlanSide(joinedAt: Fixtures.t0, events: [theirs]), me: .owner, now: now, calendar: utc)
        XCTAssertEqual(upcoming.turn?.isUpcoming, true)
        let plan = DateTurnReminderPlan.plan(upcoming, pushedWeek: nil, now: now, calendar: utc)
        XCTAssertEqual(plan.requests.map(\.trigger), [.once(noon("2027-01-11"))])
        XCTAssertEqual(plan.coverage, DateTurnCoverage(turn: 1, from: w("2027-01-11"), repeating: false, scheduledAt: now))
    }

    func testTheCatchUpSaysItOnceWhenNoReminderRangInTime() {
        let snapshotState = state(at: noon("2027-01-04", plus: 1))
        var snapshot = Snapshot.empty
        XCTAssertEqual(DateTurnReminderPlan.catchUp(snapshotState, snapshot: snapshot, now: noon("2027-01-04", plus: 1), calendar: utc),
                       TurnWeek(turn: 0, week: w("2027-01-04")))
        snapshot.dateTurnRemindersScheduled = DateTurnCoverage(turn: 0, from: w("2027-01-04"), repeating: true,
                                                               scheduledAt: noon("2027-01-04").addingTimeInterval(-60))
        XCTAssertNil(DateTurnReminderPlan.catchUp(snapshotState, snapshot: snapshot, now: noon("2027-01-04", plus: 1), calendar: utc),
                     "the Monday reminder rang")
        snapshot.dateTurnRemindersScheduled?.scheduledAt = noon("2027-01-04").addingTimeInterval(60)
        snapshot.dateTurnAnnounced = TurnWeek(turn: 0, week: w("2027-01-04"))
        XCTAssertNil(DateTurnReminderPlan.catchUp(snapshotState, snapshot: snapshot, now: noon("2027-01-04", plus: 1), calendar: utc),
                     "claimed already")
        XCTAssertNil(DateTurnReminderPlan.catchUp(state(at: noon("2027-01-04").addingTimeInterval(-60)), snapshot: .empty,
                                                  now: noon("2027-01-04").addingTimeInterval(-60), calendar: utc),
                     "before Monday noon")
    }

    func testARePlanAfterTheReminderRangLeavesNoCatchUp() async {
        let store = SharedStore(defaults: temporaryDefaults())
        store.pairing = PairingInfo(role: .owner, zoneName: AppConfig.coupleZoneName,
                                    zoneOwnerName: CKCurrentUserDefaultName, pairedAt: Fixtures.t0)
        store.mutate {
            $0.datePlanMine = DatePlanSide(settings: .understood(self.rules()), joinedAt: Fixtures.t0)
            $0.datePlanTheirs = DatePlanSide(joinedAt: Fixtures.t0)
        }
        let center = FakeReminderCenter()
        await DateTurnReminders.sync(store: store, center: center, now: noon("2027-01-04").addingTimeInterval(-3_600),
                                     calendar: utc, process: "test")
        // Monday's reminder rang at noon; a wake that afternoon re-plans from next week.
        let afternoon = noon("2027-01-04").addingTimeInterval(3_600)
        store.dateTurnReminders = DateTurnReminders.Record()
        await DateTurnReminders.sync(store: store, center: center, now: afternoon, calendar: utc, process: "test")
        XCTAssertEqual(store.snapshot.dateTurnRemindersScheduled?.from, w("2027-01-11"))
        XCTAssertEqual(store.snapshot.dateTurnAnnounced, TurnWeek(turn: 0, week: w("2027-01-04")))
        let state = store.snapshot.dateTurnState(me: .owner, now: afternoon, calendar: utc)
        XCTAssertNil(DateTurnReminderPlan.catchUp(state, snapshot: store.snapshot, now: afternoon, calendar: utc))
    }

    func testRemindersAreScheduledAndRemovedThroughTheCenter() async {
        let store = SharedStore(defaults: temporaryDefaults())
        store.pairing = PairingInfo(role: .owner, zoneName: AppConfig.coupleZoneName,
                                    zoneOwnerName: CKCurrentUserDefaultName, pairedAt: Fixtures.t0)
        store.mutate {
            $0.datePlanMine = DatePlanSide(settings: .understood(self.rules()), joinedAt: Fixtures.t0)
            $0.datePlanTheirs = DatePlanSide(joinedAt: Fixtures.t0)
        }
        let center = FakeReminderCenter()
        let now = noon("2027-01-04").addingTimeInterval(-3_600)
        await DateTurnReminders.sync(store: store, center: center, now: now, calendar: utc, process: "test")
        XCTAssertEqual(center.pending.sorted(), ["dateturn-monday", "dateturn-sunday"])
        XCTAssertEqual(store.snapshot.dateTurnRemindersScheduled?.turn, 0)
        XCTAssertEqual(store.dateTurnReminders.probes["test"]?.scheduled, 2)
        // Unchanged: nothing asked of the center.
        await DateTurnReminders.sync(store: store, center: center, now: now, calendar: utc, process: "test")
        XCTAssertEqual(center.adds, 2)
        // The plan ends (they turned it off): every pending one goes.
        store.mutate { $0.datePlanTheirs?.settings = .understood(self.rules(rev: 2, on: false)) }
        await DateTurnReminders.sync(store: store, center: center, now: now, calendar: utc, process: "test")
        XCTAssertTrue(center.pending.isEmpty)
        XCTAssertNil(store.snapshot.dateTurnRemindersScheduled)
    }

    // MARK: Runs of hearts

    func testARunsIdentityStaysPutAsItGrows() {
        var snapshot = Snapshot.empty
        let third = AnnouncementPolicy.heartRun(count: 10, burst: 3, sentAt: Fixtures.t0, in: &snapshot)
        XCTAssertEqual(third, .init(identity: 7, strong: true))
        let fourth = AnnouncementPolicy.heartRun(count: 11, burst: 4, sentAt: Fixtures.date(20), in: &snapshot)
        XCTAssertEqual(fourth?.identity, 7)
        // At the cap the count moves on but the run is the one already seen.
        let capped = AnnouncementPolicy.heartRun(count: 60, burst: CloudSync.heartBurstCap, sentAt: Fixtures.date(300), in: &snapshot)
        XCTAssertEqual(capped?.identity, 7)
        XCTAssertNil(AnnouncementPolicy.heartRun(count: 61, burst: nil, sentAt: Fixtures.date(400), in: &snapshot))
        XCTAssertEqual(AnnouncementPolicy.heartRun(count: 61, burst: 1, sentAt: Fixtures.date(400), in: &snapshot)?.strong, false)
    }

    func testAStrongRunBreaksThroughFocusOnce() {
        var snapshot = Snapshot.empty
        let now = Fixtures.t0
        XCTAssertTrue(AnnouncementPolicy.nudgeInterruption(sentAt: now, run: 7, in: &snapshot, now: now).breaksThroughFocus,
                      "a strong run, once")
        XCTAssertFalse(AnnouncementPolicy.nudgeInterruption(sentAt: now, run: 7, in: &snapshot, now: now).breaksThroughFocus)
        XCTAssertTrue(AnnouncementPolicy.nudgeInterruption(sentAt: now, run: 12, in: &snapshot, now: now).breaksThroughFocus,
                      "the next run may again")
    }

    func testTheHeartRowSaysAStrongRunAndReplacesItsBanners() {
        var snapshot = Snapshot.empty
        snapshot.lastSeenPartnerNudgeCount = 9
        var theirs = Fixtures.status(nudges: 10)
        theirs.lastNudgeAt = Fixtures.t0
        theirs.nudgeBurst = 3
        var result = RefreshResult(partnerStatus: theirs, newPartnerMoments: [])
        result.partnerNudgeArrived = true
        let decided = PushBannerPolicy.decideRow(.nudge, result: result, reportedAt: nil, in: &snapshot,
                                                 now: Fixtures.t0, filterEnabled: false)
        XCTAssertEqual(decided.row, .strongHeart)
        XCTAssertEqual(decided.plan.body, "is really thinking of you ❤️‍🔥")
        XCTAssertEqual(decided.plan.replacesHeartRun, 7)
        XCTAssertEqual(decided.plan.volume, .timeSensitive)
        // A stale place (`burstAt` didn't match, so not honoured): an ordinary heart.
        theirs.nudgeCount = 11
        theirs.nudgeBurst = nil
        result.partnerStatus = theirs
        let plain = PushBannerPolicy.decideRow(.nudge, result: result, reportedAt: nil, in: &snapshot,
                                               now: Fixtures.t0, filterEnabled: false)
        XCTAssertEqual(plain.row, .heart)
        XCTAssertNil(plain.plan.replacesHeartRun)
        XCTAssertEqual(plain.plan.volume, .active)
    }
}

/// The notification centre's pending requests, in memory.
final class FakeReminderCenter: ReminderCenter, @unchecked Sendable {
    private let lock = NSLock()
    private var _pending: [String] = []
    private var _adds = 0
    var pending: [String] { lock.withLock { _pending } }
    var adds: Int { lock.withLock { _adds } }

    func pendingIdentifiers() async -> [String] { pending }
    func removePending(_ ids: [String]) { lock.withLock { _pending.removeAll { ids.contains($0) } } }
    func add(_ request: UNNotificationRequest) async throws {
        lock.withLock {
            _pending.removeAll { $0 == request.identifier }
            _pending.append(request.identifier)
            _adds += 1
        }
    }
}
