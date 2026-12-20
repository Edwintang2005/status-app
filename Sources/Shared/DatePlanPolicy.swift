import Foundation

/// Whose turn it is to plan a date, as both sides' `DatePlan` records say:
/// what Settings, the turn sheet, Home's row, the reminders and the push read.
struct DateTurnState: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// Never set up, or turned off — by either side, or both rhythms off (settings and history kept).
        case off
        /// On, but the partner's app hasn't said it has date turns (it may need updating).
        case waiting
        case active
    }

    var phase: Phase = .off
    var me: PairRole
    /// This week, on this phone.
    var thisWeek: Week
    /// The settings in force as this build understands them; `nil` before anyone set them up.
    var settings: DateTurnSettings?
    /// Whose copy they are.
    var settingsFrom: PairRole?
    /// The copy in force is a newer build's: the last understood one keeps
    /// turns running, and editing waits until this build can show every option.
    var newerSettings = false
    /// A turn has closed: who goes first and the starting week can't change.
    var startLocked = false
    /// Who holds the next turn to open, worked out even while off: a restart carries the order on.
    var nextHolder: PairRole?
    /// The settings in force are on.
    var isOn = false
    /// Each side's app has written `joinedAt`.
    var meJoined = false
    var partnerJoined = false
    /// On, and this side's app hasn't said so yet: the app queues it, no tap.
    var needsAcknowledging: Bool { isOn && !meJoined }
    /// When active.
    var turn: Turn?
    /// When fancy dates are on and a turn is running.
    var fancy: Fancy?
    /// Who planned the last three fancy dates, newest first.
    var recentFancy: [PairRole] = []

    var canEditSettings: Bool { !newerSettings }
    var isMyTurn: Bool { phase == .active && turn?.holder == me }
    /// Mine, started and not yet closed: what the sheet and the banner actions act on.
    var canPlan: Bool { isMyTurn && turn?.isUpcoming == false }

    struct Turn: Equatable, Sendable {
        var number: Int
        var holder: PairRole
        var startWeek: Week
        /// Starts after this week ("Your turn starts Monday 12 Jan"); can't be planned yet.
        var isUpcoming: Bool
        /// Weeks since it started; over 0, it was pushed.
        var weeksHeld: Int
        /// From the third week held, the holder may hand it over.
        var canHandOver: Bool { !isUpcoming && weeksHeld >= DatePlanPolicy.handOverAfterWeeks }
    }

    struct Fancy: Equatable, Sendable {
        var period: DatePlanPolicy.Period
        /// Fancy dates the period still needs, both sides counted.
        var needed: Int
        /// Turns from the current one that fall in the period, nobody pushing.
        var turnsLeft: Int
        /// You hold the turn, it still needs one, and none of your later turns falls in it.
        var lastChance: Bool
        /// Every turn left in the period must be fancy.
        var allFancy: Bool
    }
}

/// Pure: no I/O, so every rule runs under `make test`.
enum DatePlanPolicy {
    static let handOverAfterWeeks = 2
    /// A partner's closed turn older than this is history, not a banner.
    static let announceWithinWeeks = 1

    /// The rule's calendar: Gregorian, Monday first, in this phone's time zone.
    static var localCalendar: Calendar { Week.gregorian(in: .current) }

    /// An event with its writer.
    struct Counted: Equatable, Sendable {
        var event: DateTurnEvent
        var writer: PairRole
    }

    struct Period: Equatable, Sendable {
        var start: Week
        /// Exclusive.
        var end: Week
        func contains(_ week: Week) -> Bool { start <= week && week < end }
    }

    /// The copy in force: the higher `rev`, a tie to the owner's.
    static func effective(mine: DatePlanSide?, theirs: DatePlanSide?,
                          me: PairRole) -> (copy: DateTurnSettings.Copy, from: PairRole)? {
        let copies = [(mine?.settings, me), (theirs?.settings, me.other)]
            .compactMap { copy, role in copy.map { ($0, role) } }
        return copies.max { lhs, rhs in
            lhs.0.rev != rhs.0.rev ? lhs.0.rev < rhs.0.rev : rhs.1 == .owner
        }
    }

    static func derive(mine: DatePlanSide?, theirs: DatePlanSide?, me: PairRole,
                       understood: DateTurnSettings? = nil,
                       now: Date = Date(), calendar: Calendar = localCalendar) -> DateTurnState {
        let thisWeek = Week.containing(now, calendar: calendar)
        var state = DateTurnState(me: me, thisWeek: thisWeek)
        state.meJoined = mine?.joinedAt != nil
        state.partnerJoined = theirs?.joinedAt != nil
        if let chosen = effective(mine: mine, theirs: theirs, me: me) {
            state.settingsFrom = chosen.from
            if let settings = chosen.copy.settings {
                state.settings = settings
            } else {
                state.newerSettings = true
                // What this phone last understood keeps turns running: every start comes from `next`.
                state.settings = understood ?? [mine?.settings?.settings, theirs?.settings?.settings]
                    .compactMap { $0 }.max { $0.rev < $1.rev }
            }
        }
        let counted = countedEvents(mine: mine, theirs: theirs, me: me, firstTurn: state.settings?.firstTurn)
        state.startLocked = !counted.isEmpty
        state.recentFancy = counted.filter(\.event.isFancy).sorted { $0.event.turn > $1.event.turn }
            .prefix(3).map(\.writer)

        state.isOn = state.settings?.isOn == true
        if !state.isOn {
            state.phase = .off
        } else {
            // This side's own acknowledgement is queued by the app as soon as it reads this.
            state.phase = state.partnerJoined && state.meJoined ? .active : .waiting
        }
        guard let settings = state.settings else { return state }
        let holder = holders(of: counted, firstTurn: settings.firstTurn)
        let top = counted.max { $0.event.turn < $1.event.turn }
        state.nextHolder = holder((top?.event.turn ?? -1) + 1)
        guard state.phase == .active else { return state }

        let number: Int
        let start: Week
        if let top {
            number = top.event.turn + 1
            // A restart moves `startsWeek` on: turns carry on from there, not from before the break.
            start = max(top.event.next, settings.startsWeek)
        } else {
            number = 0
            start = settings.startsWeek
        }
        let turn = DateTurnState.Turn(number: number, holder: holder(number), startWeek: start,
                                      isUpcoming: start > thisWeek,
                                      weeksHeld: max(0, thisWeek.weeks(since: start)))
        state.turn = turn
        state.fancy = fancy(settings: settings, turn: turn, counted: counted, me: me, thisWeek: thisWeek)
        return state
    }

    /// Who held turn `n`. With no events, `firstTurn` the even ones; once any
    /// exists, the lowest-turn event's writer held it (both wrote it: `firstTurn`
    /// decides), so a late or stale settings edit can't flip the order.
    static func holders(of events: [Counted], firstTurn: PairRole) -> (Int) -> PairRole {
        guard let lowest = events.map(\.event.turn).min() else {
            return { $0 % 2 == 0 ? firstTurn : firstTurn.other }
        }
        let writers = Set(events.filter { $0.event.turn == lowest }.map(\.writer))
        let anchor = writers.count == 1 ? writers.first ?? firstTurn
            : (lowest % 2 == 0 ? firstTurn : firstTurn.other)
        return { abs($0 - lowest) % 2 == 0 ? anchor : anchor.other }
    }

    /// Both sides' events that count: one whose writer held its turn (a stale
    /// phone can't take one), one per turn, the earlier week on a duplicate.
    static func countedEvents(mine: DatePlanSide?, theirs: DatePlanSide?, me: PairRole,
                              firstTurn: PairRole?) -> [Counted] {
        let all = (mine?.events ?? []).map { Counted(event: $0, writer: me) }
            + (theirs?.events ?? []).map { Counted(event: $0, writer: me.other) }
        let holder = holders(of: all, firstTurn: firstTurn ?? .owner)
        var byTurn: [Int: Counted] = [:]
        for counted in all where holder(counted.event.turn) == counted.writer {
            if let held = byTurn[counted.event.turn], held.event.week <= counted.event.week { continue }
            byTurn[counted.event.turn] = counted
        }
        return byTurn.values.sorted { $0.event.turn < $1.event.turn }
    }

    // MARK: - When the next turn starts

    /// Written into each event by its writer: a week rhythm, `every` weeks on; a
    /// month one, the next run start after `week` — each period of `every` months
    /// (aligned to January) split into `times` equal runs of its Mondays.
    static func next(after week: Week, planned rhythm: Rhythm) -> Week {
        switch rhythm.unit {
        case .week:
            return week.adding(weeks: max(1, rhythm.every))
        case .month:
            let period = floorDiv(week.monthIndex, max(1, rhythm.every))
            if let start = runStarts(period: period, rhythm: rhythm).first(where: { $0 > week }) { return start }
            return runStarts(period: period + 1, rhythm: rhythm).first ?? week.adding(weeks: 1)
        }
    }

    /// Run *i* starts at Monday ⌊i·M/times⌋ of the period's M.
    static func runStarts(period: Int, rhythm: Rhythm) -> [Week] {
        let every = max(1, rhythm.every)
        let start = Week.firstMonday(ofMonth: period * every)
        let mondays = Week.firstMonday(ofMonth: (period + 1) * every).weeks(since: start)
        let times = max(1, rhythm.times)
        var starts: [Week] = []
        for run in 0..<times {
            let week = start.adding(weeks: run * mondays / times)
            if starts.last != week { starts.append(week) }
        }
        return starts
    }

    // MARK: - Fancy dates

    /// Months aligned to January; a week rhythm counts blocks from the start week.
    static func fancyPeriod(containing week: Week, rhythm: Rhythm, startsWeek: Week) -> Period {
        let every = max(1, rhythm.every)
        switch rhythm.unit {
        case .week:
            let block = floorDiv(week.weeks(since: startsWeek), every)
            let start = startsWeek.adding(weeks: block * every)
            return Period(start: start, end: start.adding(weeks: every))
        case .month:
            let period = floorDiv(week.monthIndex, every)
            return Period(start: Week.firstMonday(ofMonth: period * every),
                          end: Week.firstMonday(ofMonth: (period + 1) * every))
        }
    }

    /// The projection assumes nobody pushes: the current turn planned this week
    /// (or when it starts), each later one in its own start week.
    static func fancy(settings: DateTurnSettings, turn: DateTurnState.Turn, counted: [Counted],
                      me: PairRole, thisWeek: Week) -> DateTurnState.Fancy? {
        guard let rhythm = settings.fancy, let driving = settings.drivingRhythm else { return nil }
        let planWeek = max(turn.startWeek, thisWeek)
        let period = fancyPeriod(containing: planWeek, rhythm: rhythm, startsWeek: settings.startsWeek)
        let done = counted.filter { $0.event.isFancy && period.contains($0.event.week) }.count
        let needed = max(0, rhythm.times - done)
        var projected: [PairRole] = []
        var week = planWeek
        var holder = turn.holder
        while period.contains(week), projected.count < 200 {
            projected.append(holder)
            week = next(after: week, planned: driving)
            holder = holder.other
        }
        let mineLater = projected.dropFirst().contains(me)
        return DateTurnState.Fancy(period: period, needed: needed, turnsLeft: projected.count,
                                   lastChance: turn.holder == me && needed > 0 && !mineLater,
                                   allFancy: needed > 0 && needed >= projected.count)
    }

    // MARK: - Closing a turn

    enum Close: Equatable, Sendable {
        /// `fancy` `nil`: the default — fancy when every turn is.
        case planned(fancy: Bool?)
        case handedOver
    }

    /// The event closing the turn shown as `shownTurn`, or `nil` when that's no
    /// longer possible: closed, upcoming, or not mine. `next` is worked out here.
    static func close(_ close: Close, shownTurn: Int, state: DateTurnState) -> DateTurnEvent? {
        guard state.canPlan, let turn = state.turn, turn.number == shownTurn,
              let settings = state.settings, let driving = settings.drivingRhythm else { return nil }
        let week = state.thisWeek
        switch close {
        case .handedOver:
            guard turn.canHandOver else { return nil }
            return DateTurnEvent(turn: turn.number, week: week, kind: .handedOver, fancy: false, next: week)
        case .planned(let fancy):
            return DateTurnEvent(turn: turn.number, week: week, kind: .planned,
                                 fancy: fancy ?? settings.everyTurnFancy, next: next(after: week, planned: driving))
        }
    }

    /// A Settings warning: fancy needs more than a period's turns could give.
    static func fancyOutpacesTurns(dates: Rhythm?, fancy: Rhythm?, startsWeek: Week) -> Bool {
        guard let dates, let fancy else { return false }
        let period = fancyPeriod(containing: startsWeek, rhythm: fancy, startsWeek: startsWeek)
        var turns = 0
        var week = period.start
        while period.contains(week), turns < 200 {
            turns += 1
            week = next(after: week, planned: dates)
        }
        return fancy.times > turns
    }

    static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let quotient = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? quotient - 1 : quotient
    }
}
