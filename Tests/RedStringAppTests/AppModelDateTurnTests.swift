import CloudKit
import XCTest

/// Date turns through `AppModel` over the fake backend: starting (one side's
/// confirm), the partner app's automatic acknowledgement, either side turning
/// them off, refusals, offline queueing, and schema coverage.
@MainActor
final class AppModelDateTurnTests: XCTestCase {
    private var thisWeek: Week { Week.containing(Date(), calendar: DatePlanPolicy.localCalendar) }

    private func rules(on: Bool = true, first: PairRole = .owner) -> DateTurnSettings {
        DateTurnSettings(dates: .weekly, fancy: nil, firstTurn: first, startsWeek: thisWeek)
            .with { $0.on = on }
    }

    private func joinedOps(_ operations: [DatePlanOperation]) -> Int {
        operations.filter { if case .joined = $0.change { true } else { false } }.count
    }

    func testStartingIsOneSidesConfirmAndWaitsForThePartnersApp() async {
        let (model, backend, stores) = makeModel()
        let outcome = await model.startDateTurns(rules())
        XCTAssertEqual(outcome, .done)
        XCTAssertEqual(backend.datePlanPublishes.count, 1)
        XCTAssertEqual(joinedOps(backend.datePlanPublishes[0]), 1, "this phone's app has date turns")
        XCTAssertTrue(stores.shared.snapshot.datePlanPending.isEmpty)
        XCTAssertEqual(model.dateTurnState?.phase, .waiting)
        XCTAssertTrue(model.dateTurnsWaitingForPartner)
        XCTAssertNil(model.dateTurnSwitchNotice, "our own start is no notice")
    }

    func testThePartnersAppAcknowledgesOnceWithoutATap() async {
        let (model, backend, stores) = makeModel(paired: .participant)
        var setter = rules()
        setter.rev = 1
        stores.shared.mutate {
            $0.datePlanTheirs = DatePlanSide(settings: .understood(setter), joinedAt: Fixtures.t0)
            $0.noteDatePlanUnderstood(me: .participant)
        }
        model.reload()
        await waitUntil { backend.datePlanPublishes.count == 1 }
        await model.dateTurnSync?.value
        XCTAssertEqual(joinedOps(backend.datePlanPublishes[0]), 1)
        XCTAssertTrue(stores.shared.snapshot.datePlanPending.isEmpty, "settled through the outbox")
        XCTAssertNotNil(stores.shared.snapshot.datePlanMine?.joinedAt)
        XCTAssertEqual(model.dateTurnState?.phase, .active)
        XCTAssertEqual(model.dateTurnSwitchNotice?.on, true, "Sam started date turns")
        model.reload()
        await model.dateTurnSync?.value
        XCTAssertEqual(backend.datePlanPublishes.count, 1, "not re-written")
    }

    func testAnAcknowledgementThatCantSendStaysOwedOnce() async {
        let (model, backend, stores) = makeModel(paired: .participant)
        backend.fail("datePlan", with: CKError(.networkUnavailable), times: 5)
        stores.shared.mutate { $0.datePlanTheirs = DatePlanSide(settings: .understood(self.rules()), joinedAt: Fixtures.t0) }
        model.reload()
        await model.dateTurnSync?.value
        model.reload()
        await model.dateTurnSync?.value
        XCTAssertEqual(joinedOps(stores.shared.snapshot.datePlanPending), 1, "queued once, not per re-read")
    }

    func testEitherSideTurnsThemOffForBothAndBackOn() async {
        let (model, backend, stores) = makeModel(paired: .participant)
        backend.datePlanServer = DatePlanSide(joinedAt: Fixtures.t0)
        var setter = rules()
        setter.rev = 4
        stores.shared.mutate {
            $0.datePlanTheirs = DatePlanSide(settings: .understood(setter), joinedAt: Fixtures.t0)
            $0.datePlanMine = DatePlanSide(joinedAt: Fixtures.t0)
            $0.noteDatePlanUnderstood(me: .participant)
        }
        model.reload()
        XCTAssertEqual(model.dateTurnState?.phase, .active)
        let off = await model.setDateTurnsOn(false)
        XCTAssertEqual(off, .done)
        XCTAssertEqual(stores.shared.snapshot.datePlanMine?.settings?.rev, 5, "past the partner's copy")
        XCTAssertEqual(model.dateTurnState?.phase, .off)
        XCTAssertEqual(model.dateTurnState?.settings?.dates, .weekly, "rhythms kept")
        let sent = backend.datePlanPublishes.count
        let again = await model.setDateTurnsOn(false)
        XCTAssertEqual(again, .done, "already off")
        XCTAssertEqual(backend.datePlanPublishes.count, sent, "nothing sent")
        let on = await model.setDateTurnsOn(true)
        XCTAssertEqual(on, .done)
        XCTAssertEqual(model.dateTurnState?.phase, .active)
        XCTAssertEqual(joinedOps(backend.datePlanPublishes.flatMap { $0 }), 0, "joined already")
    }

    func testStartingWithNoRhythmDoesNothingAndOnNeedsOne() async {
        let (model, backend, stores) = makeModel()
        var neither = rules()
        neither.dates = nil
        let outcome = await model.startDateTurns(neither)
        XCTAssertEqual(outcome, .done)
        XCTAssertTrue(backend.datePlanPublishes.isEmpty)
        stores.shared.mutate { $0.datePlanMine = DatePlanSide(settings: .understood(neither.with { $0.on = false }),
                                                              joinedAt: Fixtures.t0) }
        model.reload()
        _ = await model.setDateTurnsOn(true)
        XCTAssertTrue(backend.datePlanPublishes.isEmpty, "on needs a rhythm")
        XCTAssertEqual(model.dateTurnState?.phase, .off)
    }

    func testARestartKeepsWhoIsNextAndTakesTheNewWeek() async {
        let (model, backend, stores) = makeModel()
        let old = thisWeek.adding(weeks: -10)
        let closed = DateTurnEvent(turn: 0, week: old, kind: .planned, fancy: false, next: old.adding(weeks: 1))
        var held = rules(on: false)
        held.rev = 2
        held.startsWeek = old
        let mine = DatePlanSide(settings: .understood(held), joinedAt: Fixtures.t0, events: [closed])
        backend.datePlanServer = mine
        stores.shared.mutate {
            $0.datePlanMine = mine
            $0.datePlanTheirs = DatePlanSide(joinedAt: Fixtures.t0)
        }
        model.reload()
        XCTAssertEqual(model.dateTurnState?.nextHolder, .participant)
        var chosen = rules(first: .owner)
        chosen.startsWeek = thisWeek.adding(weeks: 1)
        let outcome = await model.startDateTurns(chosen)
        XCTAssertEqual(outcome, .done)
        XCTAssertEqual(backend.datePlanServer?.settings?.settings?.startsWeek, thisWeek.adding(weeks: 1))
        let turn = model.dateTurnState?.turn
        XCTAssertEqual(turn?.number, 1)
        XCTAssertEqual(turn?.holder, .participant, "the order carries on")
        XCTAssertEqual(turn?.startWeek, thisWeek.adding(weeks: 1))
        XCTAssertEqual(turn?.isUpcoming, true)
    }

    func testATurnNotShownOrNotMineIsRefused() async {
        let (model, _, stores) = makeModel()
        stores.shared.mutate {
            $0.datePlanMine = DatePlanSide(settings: .understood(self.rules(first: .participant)), joinedAt: Fixtures.t0)
            $0.datePlanTheirs = DatePlanSide(joinedAt: Fixtures.t0)
        }
        model.reload()
        let theirs = await model.planDate(turn: 0, fancy: nil)
        XCTAssertEqual(theirs, .refused)
        XCTAssertEqual(model.pushDateTurn(turn: 0), .refused)
        XCTAssertFalse(model.claimDateTurnSheet())
    }

    func testPlanningOfflineIsQueuedThenSent() async {
        let (model, backend, stores) = makeModel()
        stores.shared.mutate {
            $0.datePlanMine = DatePlanSide(settings: .understood(self.rules()), joinedAt: Fixtures.t0)
            $0.datePlanTheirs = DatePlanSide(joinedAt: Fixtures.t0)
        }
        model.reload()
        XCTAssertTrue(model.claimDateTurnSheet())
        XCTAssertFalse(model.claimDateTurnSheet(), "once a turn-week")
        backend.fail("datePlan", with: CKError(.networkUnavailable))
        let outcome = await model.planDate(turn: 0, fancy: nil)
        XCTAssertEqual(outcome, .queued)
        XCTAssertNotNil(outcome.failureMessage)
        XCTAssertEqual(stores.shared.snapshot.datePlanPending.count, 1)
        XCTAssertEqual(model.dateTurnState?.turn?.number, 1, "shown as planned at once")
        let sent = await model.outbox.republishDatePlan()
        XCTAssertTrue(sent)
        XCTAssertTrue(stores.shared.snapshot.datePlanPending.isEmpty)
        XCTAssertEqual(stores.shared.snapshot.datePlanMine?.events.map(\.turn), [0])
    }

    func testUpdatingFromAnOlderBuildFetchesEverythingAgainOnce() {
        let (model, _, stores) = makeModel()
        stores.shared.schemaCoverage = 2
        let key = SharedStore.changeTokenKey(for: .owner)
        stores.shared.setChangeToken(Data([1]), for: key)
        stores.shared.mutate { $0.partnerUsesNewerSince = Fixtures.t0 }
        model.sweepForSchemaIfNeeded()
        XCTAssertNil(stores.shared.changeToken(for: key), "the 1.9 token had moved past the jar's notes")
        XCTAssertNil(stores.shared.snapshot.partnerUsesNewerSince, "this build reads it now")
        XCTAssertEqual(stores.shared.schemaCoverage, SchemaCoverage.required)
        stores.shared.setChangeToken(Data([2]), for: key)
        model.sweepForSchemaIfNeeded()
        XCTAssertEqual(stores.shared.changeToken(for: key), Data([2]), "stored: once")
    }
}

private extension DateTurnSettings {
    func with(_ change: (inout DateTurnSettings) -> Void) -> DateTurnSettings {
        var copy = self
        change(&copy)
        return copy
    }
}
