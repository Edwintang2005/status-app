import XCTest

/// Whose turn it is to plan a date (`DatePlanPolicy`): weeks, `next`, turn
/// order, on/off and waiting, fancy dates — pure, every rule a row.
final class DatePlanPolicyTests: XCTestCase {
    private let utc = Week.gregorian(in: TimeZone(identifier: "UTC")!)

    private func w(_ string: String) -> Week { Week(string: string)! }

    /// Noon UTC on `week`'s Monday, plus `days`.
    private func noon(_ week: String, plus days: Int = 0) -> Date {
        w(week).date(plusDays: days, hour: 12, calendar: utc)!
    }

    private func settings(rev: Int = 1, on: Bool = true, dates: Rhythm? = .weekly, fancy: Rhythm? = nil,
                          first: PairRole = .owner, starts: String = "2027-01-04") -> DateTurnSettings {
        DateTurnSettings(rev: rev, on: on, dates: dates, fancy: fancy, firstTurn: first, startsWeek: w(starts))
    }

    private func planned(_ turn: Int, _ week: String, fancy: Bool = false, rhythm: Rhythm = .weekly) -> DateTurnEvent {
        DateTurnEvent(turn: turn, week: w(week), kind: .planned, fancy: fancy,
                      next: DatePlanPolicy.next(after: w(week), planned: rhythm))
    }

    private func derive(mine: DatePlanSide?, theirs: DatePlanSide?, me: PairRole = .owner,
                        understood: DateTurnSettings? = nil, at date: Date) -> DateTurnState {
        DatePlanPolicy.derive(mine: mine, theirs: theirs, me: me, understood: understood, now: date, calendar: utc)
    }

    private let joined = Fixtures.t0

    // MARK: Weeks

    func testAWeekIsARealMondayWrittenAsADate() {
        XCTAssertEqual(Week(string: "2027-01-04")?.string, "2027-01-04")
        XCTAssertNil(Week(string: "2027-01-05"), "a Tuesday")
        XCTAssertNil(Week(string: "2027-02-30"))
        XCTAssertNil(Week(string: "2027-1-04"))
        XCTAssertNil(Week(string: "２０２７-01-04"), "ASCII digits only")
        XCTAssertNil(Week(string: "1899-12-25"), "the 1900 floor")
        XCTAssertEqual(w("2027-01-04").adding(weeks: 4).string, "2027-02-01")
        XCTAssertEqual(w("2027-02-01").weeks(since: w("2027-01-04")), 4)
    }

    func testTwoTimeZonesAgreeOnTheWeekByTheirOwnCalendars() {
        // Sunday 23:30 in London, already Monday morning in Sydney.
        let instant = ISO8601DateFormatter().date(from: "2027-01-03T23:30:00Z")!
        let sydney = Week.gregorian(in: TimeZone(identifier: "Australia/Sydney")!)
        let losAngeles = Week.gregorian(in: TimeZone(identifier: "America/Los_Angeles")!)
        XCTAssertEqual(Week.containing(instant, calendar: utc), w("2026-12-28"))
        XCTAssertEqual(Week.containing(instant, calendar: sydney), w("2027-01-04"))
        XCTAssertEqual(Week.containing(instant, calendar: losAngeles), w("2026-12-28"))
    }

    func testAWeekStraddlingTwoMonthsBelongsToItsMondaysMonth() {
        XCTAssertEqual(w("2027-01-25").monthIndex, w("2027-01-04").monthIndex)
        XCTAssertEqual(w("2027-02-01").monthIndex, w("2027-01-04").monthIndex + 1)
    }

    func testNoonOnADaylightSavingSundayIsLocalNoon() {
        let london = Week.gregorian(in: TimeZone(identifier: "Europe/London")!)
        let sunday = w("2027-03-22").date(plusDays: 6, hour: 12, calendar: london)!
        XCTAssertEqual(sunday, ISO8601DateFormatter().date(from: "2027-03-28T11:00:00Z"), "BST began that morning")
    }

    // MARK: When the next turn starts

    func testWeekRhythmsStepByTheirWeeks() {
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-01-04"), planned: .weekly), w("2027-01-11"))
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-01-04"), planned: .fortnightly), w("2027-01-18"))
    }

    func testMonthlyIsTheFirstMondayOfTheNextMonth() {
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-01-04"), planned: .monthly), w("2027-02-01"))
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-01-25"), planned: .monthly), w("2027-02-01"))
    }

    func testTwiceAMonthSplitsTheMonthsMondaysInTwoRuns() {
        // February 2027 has four Mondays, March five.
        XCTAssertEqual(DatePlanPolicy.runStarts(period: w("2027-02-01").monthIndex, rhythm: .twiceAMonth),
                       [w("2027-02-01"), w("2027-02-15")])
        XCTAssertEqual(DatePlanPolicy.runStarts(period: w("2027-03-01").monthIndex, rhythm: .twiceAMonth),
                       [w("2027-03-01"), w("2027-03-15")])
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-02-01"), planned: .twiceAMonth), w("2027-02-15"))
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-02-15"), planned: .twiceAMonth), w("2027-03-01"))
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-03-22"), planned: .twiceAMonth), w("2027-04-05"))
    }

    func testEveryFiveMonthsAlignsToJanuary() {
        let rhythm = Rhythm(every: 5, unit: .month)
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-01-04"), planned: rhythm), w("2027-02-01"))
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-02-01"), planned: rhythm), w("2027-07-05"))
    }

    func testAPushMovesAWeekScheduleButNotAMonthOne() {
        // Weekly, planned a week late: the next turn is a week after that.
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-01-11"), planned: .weekly), w("2027-01-18"))
        // Monthly, planned two weeks into February: March still starts on its first Monday.
        XCTAssertEqual(DatePlanPolicy.next(after: w("2027-02-15"), planned: .monthly), w("2027-03-01"))
    }

    // MARK: On, off, waiting

    func testOffUntilSetUpAndAfterEitherSideTurnsItOff() {
        XCTAssertEqual(derive(mine: nil, theirs: nil, at: noon("2027-01-04")).phase, .off)
        let on = DatePlanSide(settings: .understood(settings()), joinedAt: joined)
        XCTAssertEqual(derive(mine: on, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-04")).phase, .active)
        // The partner turns it off for both: a higher rev.
        let off = DatePlanSide(settings: .understood(settings(rev: 2, on: false)), joinedAt: joined)
        XCTAssertEqual(derive(mine: on, theirs: off, at: noon("2027-01-04")).phase, .off)
        // Back on from this side.
        let again = DatePlanSide(settings: .understood(settings(rev: 3)), joinedAt: joined)
        XCTAssertEqual(derive(mine: again, theirs: off, at: noon("2027-01-04")).phase, .active)
    }

    func testWaitingForThePartnersAppUntilItHasDateTurns() {
        let mine = DatePlanSide(settings: .understood(settings()), joinedAt: joined)
        let state = derive(mine: mine, theirs: nil, at: noon("2027-01-04"))
        XCTAssertEqual(state.phase, .waiting, "a 1.8 partner would stall on their turn")
        XCTAssertNil(state.turn)
        // Their app acknowledges without a tap: active.
        XCTAssertEqual(derive(mine: mine, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-04")).phase, .active)
    }

    func testThePartnerSeeingSettingsOnNeedsToAcknowledgeThem() {
        let setter = DatePlanSide(settings: .understood(settings()), joinedAt: joined)
        let state = derive(mine: nil, theirs: setter, me: .participant, at: noon("2027-01-04"))
        XCTAssertTrue(state.needsAcknowledging)
        XCTAssertEqual(state.phase, .waiting)
        let off = DatePlanSide(settings: .understood(settings(on: false)), joinedAt: joined)
        XCTAssertFalse(derive(mine: nil, theirs: off, me: .participant, at: noon("2027-01-04")).needsAcknowledging)
    }

    func testBothRhythmsOffIsOffAndFancyAloneStaysOn() {
        let theirs = DatePlanSide(joinedAt: joined)
        let neither = DatePlanSide(settings: .understood(settings(dates: nil)), joinedAt: joined)
        let state = derive(mine: neither, theirs: theirs, at: noon("2027-01-04"))
        XCTAssertEqual(state.phase, .off)
        XCTAssertFalse(state.needsAcknowledging)
        let fancyOnly = DatePlanSide(settings: .understood(settings(dates: nil, fancy: .monthly)), joinedAt: joined)
        XCTAssertEqual(derive(mine: fancyOnly, theirs: theirs, at: noon("2027-01-04")).phase, .active)
    }

    // MARK: Settings in force

    func testTheHigherRevWinsAndATieGoesToTheOwner() {
        let ownerCopy = DatePlanSide(settings: .understood(settings(rev: 2, dates: .fortnightly)), joinedAt: joined)
        let participantCopy = DatePlanSide(settings: .understood(settings(rev: 2, dates: .weekly)), joinedAt: joined)
        let state = derive(mine: participantCopy, theirs: ownerCopy, me: .participant, at: noon("2027-01-04"))
        XCTAssertEqual(state.settings?.dates, .fortnightly)
        XCTAssertEqual(state.settingsFrom, .owner)
        var higher = participantCopy
        higher.settings = .understood(settings(rev: 3, dates: .monthly))
        XCTAssertEqual(derive(mine: higher, theirs: ownerCopy, me: .participant, at: noon("2027-01-04")).settings?.dates, .monthly)
    }

    func testANewerCopyNotUnderstoodKeepsTheLastUnderstoodRunning() {
        let understood = settings(rev: 1)
        let mine = DatePlanSide(settings: .understood(understood), joinedAt: joined, events: [planned(0, "2027-01-04")])
        let theirs = DatePlanSide(settings: .notUnderstood(rev: 5), joinedAt: joined)
        let state = derive(mine: mine, theirs: theirs, understood: understood, at: noon("2027-01-11"))
        XCTAssertTrue(state.newerSettings)
        XCTAssertFalse(state.canEditSettings, "an edit would overwrite what this build can't show")
        XCTAssertEqual(state.phase, .active)
        XCTAssertEqual(state.turn?.number, 1)
        XCTAssertEqual(state.turn?.startWeek, w("2027-01-11"), "from `next`, which needs no settings")
    }

    // MARK: Turns

    func testTurnsAlternateFromWhoeverGoesFirst() {
        let both = DatePlanSide(settings: .understood(settings(first: .participant)), joinedAt: joined)
        var state = derive(mine: both, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-04"))
        XCTAssertEqual(state.turn?.number, 0)
        XCTAssertEqual(state.turn?.holder, .participant)
        XCTAssertFalse(state.isMyTurn)
        let theirs = DatePlanSide(joinedAt: joined, events: [planned(0, "2027-01-04")])
        state = derive(mine: both, theirs: theirs, at: noon("2027-01-11"))
        XCTAssertEqual(state.turn?.number, 1)
        XCTAssertEqual(state.turn?.holder, .owner)
        XCTAssertTrue(state.canPlan)
    }

    func testAStaleWritersEventDoesntTakeATurn() {
        let mine = DatePlanSide(settings: .understood(settings(first: .owner)), joinedAt: joined,
                                events: [planned(0, "2027-01-04")])
        // The participant's phone, stale, also "planned" turn 1 and turn 2 — turn 2 was the owner's.
        let theirs = DatePlanSide(joinedAt: joined, events: [planned(1, "2027-01-11"), planned(2, "2027-01-11")])
        let state = derive(mine: mine, theirs: theirs, at: noon("2027-01-18"))
        XCTAssertEqual(state.turn?.number, 2)
        XCTAssertEqual(state.turn?.holder, .owner)
    }

    func testOwnTwoDevicesDuplicateKeepsTheEarlierWeek() {
        let mine = DatePlanSide(settings: .understood(settings()), joinedAt: joined,
                                events: [planned(0, "2027-01-11"), planned(0, "2027-01-04")])
        let state = derive(mine: mine, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-11"))
        XCTAssertEqual(state.turn?.startWeek, w("2027-01-11"), "from the 4 January event's next")
        XCTAssertEqual(DatePlanBounds.pruned(mine.events).map(\.week), [w("2027-01-04")])
    }

    func testParityIsFrozenOnceAnEventExists() {
        // Turn 0 was the owner's; a later edit names the participant first.
        let mine = DatePlanSide(settings: .understood(settings(rev: 2, first: .participant)), joinedAt: joined,
                                events: [planned(0, "2027-01-04")])
        let state = derive(mine: mine, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-11"))
        XCTAssertEqual(state.turn?.holder, .participant, "turn 1 is still the other side's")
        XCTAssertTrue(state.startLocked)
    }

    func testARestartKeepsTheOrderAndCarriesOnFromItsWeek() {
        // Two turns, then off in January; turned back on from 5 April, naming the participant first.
        let restarted = settings(rev: 4, first: .participant, starts: "2027-04-05")
        let mine = DatePlanSide(settings: .understood(restarted), joinedAt: joined, events: [planned(0, "2027-01-04")])
        let theirs = DatePlanSide(joinedAt: joined, events: [planned(1, "2027-01-11")])
        let state = derive(mine: mine, theirs: theirs, at: noon("2027-04-05"))
        XCTAssertEqual(state.turn?.number, 2)
        XCTAssertEqual(state.turn?.holder, .owner, "the order from before the break")
        XCTAssertEqual(state.turn?.startWeek, w("2027-04-05"), "not from January's next")
        XCTAssertEqual(state.turn?.weeksHeld, 0)
        XCTAssertFalse(state.turn?.canHandOver ?? true)
        // While off, Settings still knows who's next.
        let off = DatePlanSide(settings: .understood(settings(rev: 3, on: false)), joinedAt: joined, events: mine.events)
        XCTAssertEqual(derive(mine: off, theirs: theirs, at: noon("2027-04-05")).nextHolder, .owner)
    }

    func testAnUpcomingTurnCantBePlannedEarly() {
        let mine = DatePlanSide(settings: .understood(settings(starts: "2027-01-11")), joinedAt: joined)
        let state = derive(mine: mine, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-04"))
        XCTAssertEqual(state.turn?.isUpcoming, true)
        XCTAssertFalse(state.canPlan)
        XCTAssertNil(DatePlanPolicy.close(.planned(fancy: nil), shownTurn: 0, state: state))
    }

    func testPlanningCarriesTheTurnShownAndItsNext() {
        let mine = DatePlanSide(settings: .understood(settings()), joinedAt: joined)
        let state = derive(mine: mine, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-04"))
        let event = DatePlanPolicy.close(.planned(fancy: nil), shownTurn: 0, state: state)
        XCTAssertEqual(event?.next, w("2027-01-11"))
        XCTAssertEqual(event?.fancy, false)
        XCTAssertNil(DatePlanPolicy.close(.planned(fancy: nil), shownTurn: 1, state: state), "not the turn shown")
    }

    func testHandingOverFromTheThirdWeekHeld() {
        let mine = DatePlanSide(settings: .understood(settings()), joinedAt: joined)
        let second = derive(mine: mine, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-11"))
        XCTAssertEqual(second.turn?.weeksHeld, 1)
        XCTAssertNil(DatePlanPolicy.close(.handedOver, shownTurn: 0, state: second))
        let third = derive(mine: mine, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-18"))
        let event = DatePlanPolicy.close(.handedOver, shownTurn: 0, state: third)
        XCTAssertEqual(event?.kind, .handedOver)
        XCTAssertEqual(event?.next, w("2027-01-18"), "theirs starts this week")
    }

    func testDatesOffMakesEveryTurnFancyByDefault() {
        let mine = DatePlanSide(settings: .understood(settings(dates: nil, fancy: .monthly)), joinedAt: joined)
        let state = derive(mine: mine, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-04"))
        XCTAssertEqual(state.phase, .active)
        let event = DatePlanPolicy.close(.planned(fancy: nil), shownTurn: 0, state: state)
        XCTAssertEqual(event?.fancy, true)
        XCTAssertEqual(event?.next, w("2027-02-01"))
    }

    // MARK: Fancy dates

    func testLastChanceWhenNoLaterTurnOfYoursFallsInThePeriod() {
        // Weekly dates, one fancy a month; January 2027's Mondays: 4, 11, 18, 25.
        let rules = settings(fancy: .monthly, starts: "2027-01-25")
        let mine = DatePlanSide(settings: .understood(rules), joinedAt: joined)
        let state = derive(mine: mine, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-25"))
        XCTAssertEqual(state.fancy?.needed, 1)
        XCTAssertEqual(state.fancy?.turnsLeft, 1)
        XCTAssertEqual(state.fancy?.lastChance, true)
        XCTAssertEqual(state.fancy?.allFancy, true)

        let early = DatePlanSide(settings: .understood(settings(fancy: .monthly)), joinedAt: joined)
        let first = derive(mine: early, theirs: DatePlanSide(joinedAt: joined), at: noon("2027-01-04"))
        XCTAssertEqual(first.fancy?.turnsLeft, 4)
        XCTAssertEqual(first.fancy?.lastChance, false, "the 18th is yours too")
        XCTAssertEqual(first.fancy?.allFancy, false)
    }

    func testAFancyDateEitherSidePlannedCountsForThePeriodOnly() {
        let rules = settings(fancy: .monthly, first: .participant)
        let mine = DatePlanSide(settings: .understood(rules), joinedAt: joined)
        let theirs = DatePlanSide(joinedAt: joined, events: [planned(0, "2027-01-04", fancy: true)])
        let january = derive(mine: mine, theirs: theirs, at: noon("2027-01-11"))
        XCTAssertEqual(january.fancy?.needed, 0)
        XCTAssertEqual(january.recentFancy, [.participant])
        // Across the boundary, February needs its own.
        var february = theirs
        february.events = [planned(0, "2027-01-04", fancy: true), planned(2, "2027-01-18"), planned(4, "2027-02-01")]
        var mineLater = mine
        mineLater.events = [planned(1, "2027-01-11"), planned(3, "2027-01-25")]
        XCTAssertEqual(derive(mine: mineLater, theirs: february, at: noon("2027-02-08")).fancy?.needed, 1)
    }

    func testAWarningWhenFancyNeedsMoreThanAPeriodsTurns() {
        XCTAssertTrue(DatePlanPolicy.fancyOutpacesTurns(dates: .monthly, fancy: .twiceAMonth, startsWeek: w("2027-01-04")))
        XCTAssertFalse(DatePlanPolicy.fancyOutpacesTurns(dates: .weekly, fancy: .twiceAMonth, startsWeek: w("2027-01-04")))
    }
}
