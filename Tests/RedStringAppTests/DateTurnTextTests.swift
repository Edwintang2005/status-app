import XCTest

/// The date-turn screens' words: Settings' row, Home's row and the sheet's lines.
final class DateTurnTextTests: XCTestCase {
    private let week = Week(year: 2027, month: 1, day: 11)!

    private func state(_ phase: DateTurnState.Phase = .active, holder: PairRole = .owner, upcoming: Bool = false,
                       weeksHeld: Int = 0, settings: DateTurnSettings? = nil) -> DateTurnState {
        var state = DateTurnState(me: .owner, thisWeek: week)
        state.phase = phase
        state.settings = settings ?? DateTurnSettings(dates: .weekly, fancy: .monthly, firstTurn: .owner, startsWeek: week)
        state.turn = .init(number: 3, holder: holder, startWeek: week, isUpcoming: upcoming, weeksHeld: weeksHeld)
        return state
    }

    func testOnlyADraftsPastStartMovesOn() {
        let past = Week(year: 2025, month: 1, day: 6)!
        var state = state(settings: DateTurnSettings(dates: .weekly, fancy: nil, firstTurn: .owner, startsWeek: past))
        state.isOn = true
        XCTAssertEqual(DateTurnsSettingsView.initial(state).startsWeek, past, "on: the start in force is kept")
        state.isOn = false
        XCTAssertGreaterThan(DateTurnsSettingsView.initial(state).startsWeek, past, "off: a new start, from next Monday")
    }

    func testSettingsRowSaysOffWaitingOrTheRhythm() {
        XCTAssertEqual(DateTurnText.settingsValue(nil, partnerName: "Sam"), String(localized: "Off"))
        XCTAssertEqual(DateTurnText.settingsValue(state(.waiting), partnerName: "Sam"), String(localized: "Waiting for Sam"))
        XCTAssertEqual(DateTurnText.settingsValue(state(), partnerName: "Sam"), DateTurnText.rhythm(.weekly))
        XCTAssertTrue(DateTurnText.rhythm(.weekly).first?.isUppercase == true)
    }

    func testHomeRowIsTappableOnlyForTheHolderOnceStarted() {
        XCTAssertEqual(DateTurnText.homeRow(state(), pushedThisWeek: false, partnerName: "Sam")?.mine, true)
        XCTAssertEqual(DateTurnText.homeRow(state(upcoming: true), pushedThisWeek: false, partnerName: "Sam")?.mine, false)
        let theirs = DateTurnText.homeRow(state(holder: .participant), pushedThisWeek: false, partnerName: "Sam")
        XCTAssertEqual(theirs?.mine, false)
        XCTAssertEqual(theirs?.title, String(localized: "Sam's turn to plan a date"))
    }

    func testNothingOnHomeWhileOffOrWaiting() {
        XCTAssertNil(DateTurnText.homeRow(state(.off), pushedThisWeek: false, partnerName: "Sam"))
        XCTAssertNil(DateTurnText.homeRow(state(.waiting), pushedThisWeek: false, partnerName: "Sam"))
    }

    func testAPushedWeekSaysSoInsteadOfTheFancyLine() {
        let row = DateTurnText.homeRow(state(), pushedThisWeek: true, partnerName: "Sam")
        XCTAssertEqual(row?.detail, String(localized: "Pushed to next week. We'll ask again Monday."))
    }

    func testTheThirdWeekOffersTheHandOverInTheTitle() {
        XCTAssertEqual(DateTurnText.title(state()), String(localized: "It's your week to plan a date"))
        XCTAssertEqual(DateTurnText.title(state(weeksHeld: DatePlanPolicy.handOverAfterWeeks)),
                       String(localized: "Still your turn to plan a date"))
    }

    func testFairnessOnlyWhenThePartnerPlannedTheLastTwo() {
        var mine = state()
        mine.recentFancy = [.participant, .participant, .owner]
        XCTAssertNotNil(DateTurnText.fairness(mine, partnerName: "Sam"))
        mine.recentFancy = [.participant, .owner]
        XCTAssertNil(DateTurnText.fairness(mine, partnerName: "Sam"))
    }

    func testThePlanNamesWhoGoesFirst() {
        let settings = DateTurnSettings(dates: .weekly, fancy: nil, firstTurn: .participant, startsWeek: week)
        let plan = DateTurnText.plan(settings, me: .owner, partnerName: "Sam")
        XCTAssertTrue(plan.contains(DateTurnText.monday(week)))
        XCTAssertTrue(plan.contains("Sam"))
    }
}
