import Foundation

/// The "your week to plan a date" reminders this phone should have pending.
/// Pure; `DateTurnReminders` asks iOS for them.
enum DateTurnReminderPlan {
    static let prefix = "dateturn-"
    static let noon = 12

    enum Trigger: Hashable, Sendable {
        /// Once, at this date.
        case once(Date)
        /// Every Monday at noon, until the plan replaces it.
        case everyMonday
    }

    struct Request: Hashable, Sendable {
        var id: String
        var trigger: Trigger
        var title: String
        var body: String
        var category: String
        var turn: Int
    }

    struct Plan: Hashable, Sendable {
        var requests: [Request] = []
        /// What a rung reminder covers, for the catch-up (`Snapshot.dateTurnRemindersScheduled`).
        var coverage: DateTurnCoverage?

        /// Equal plans need no rescheduling.
        var signature: String {
            requests.map { "\($0.id)|\($0.trigger)|\($0.title)|\($0.body)|\($0.category)|\($0.turn)" }
                .joined(separator: "\n")
        }
    }

    /// Only the holder, only while active. Upcoming: that Monday noon, once.
    /// Started: every Monday noon (`repeating`; one-shot for the next Monday
    /// when a process can't take pending ones back), and this Sunday noon
    /// unless pushed this week. At most three.
    static func plan(_ state: DateTurnState, pushedWeek: TurnWeek?, repeating: Bool = true,
                     now: Date = Date(), calendar: Calendar = DatePlanPolicy.localCalendar) -> Plan {
        guard state.phase == .active, let turn = state.turn, turn.holder == state.me else { return Plan() }
        let category = DateTurnBanner.category(for: state)
        let monday = String(localized: "Your week to plan a date 🗓️")
        func request(_ id: String, _ trigger: Trigger, _ title: String, _ body: String = "") -> Request {
            Request(id: prefix + id, trigger: trigger, title: title, body: body, category: category, turn: turn.number)
        }
        var plan = Plan()
        if turn.isUpcoming {
            guard let at = turn.startWeek.date(hour: noon, calendar: calendar), at > now else { return plan }
            plan.requests = [request("start", .once(at), monday, fancyLine(state))]
            plan.coverage = DateTurnCoverage(turn: turn.number, from: turn.startWeek, repeating: false, scheduledAt: now)
            return plan
        }
        let thisNoon = state.thisWeek.date(hour: noon, calendar: calendar) ?? now
        let firstWeek = now < thisNoon ? state.thisWeek : state.thisWeek.adding(weeks: 1)
        if repeating {
            // Fixed words: it rings unchanged for every unplanned week.
            plan.requests.append(request("monday", .everyMonday, monday))
        } else if let at = firstWeek.date(hour: noon, calendar: calendar) {
            plan.requests.append(request("monday", .once(at), monday, fancyLine(state)))
        }
        plan.coverage = DateTurnCoverage(turn: turn.number, from: firstWeek, repeating: repeating, scheduledAt: now)
        if pushedWeek != TurnWeek(turn: turn.number, week: state.thisWeek),
           let sunday = state.thisWeek.date(plusDays: 6, hour: noon, calendar: calendar), sunday > now {
            plan.requests.append(request("sunday", .once(sunday), String(localized: "Did you plan a date this week?"),
                                         String(localized: "Mark it planned, or push it to next week.")))
        }
        return plan
    }

    /// "— this month's fancy one is still to do", or the last chance; empty otherwise.
    static func fancyLine(_ state: DateTurnState) -> String {
        guard let fancy = state.fancy, fancy.needed > 0 else { return "" }
        if fancy.lastChance { return String(localized: "Your last chance for this round's fancy date ✨") }
        let monthly = state.settings?.fancy.map { $0.unit == .month && $0.every == 1 } ?? false
        return monthly ? String(localized: "This month's fancy one is still to do ✨")
                       : String(localized: "This round's fancy one is still to do ✨")
    }

    /// The turn-week whose Monday reminder already rang under the coverage held:
    /// claimed before a re-plan replaces it, so the catch-up doesn't say it twice.
    static func rang(_ snapshot: Snapshot, me: PairRole,
                     now: Date = Date(), calendar: Calendar = DatePlanPolicy.localCalendar) -> TurnWeek? {
        let state = snapshot.dateTurnState(me: me, now: now, calendar: calendar)
        guard state.canPlan, let turn = state.turn,
              let noon = state.thisWeek.date(hour: noon, calendar: calendar), now >= noon else { return nil }
        let turnWeek = TurnWeek(turn: turn.number, week: state.thisWeek)
        return snapshot.dateTurnRemindersScheduled?.covers(turnWeek, ringingAt: noon) == true ? turnWeek : nil
    }

    /// After a refresh: this turn-week's Monday noon has passed and no reminder
    /// was scheduled in time for it — "your week" is said now, once (the caller
    /// claims `dateTurnAnnounced` in the same `mutate`).
    static func catchUp(_ state: DateTurnState, snapshot: Snapshot,
                        now: Date = Date(), calendar: Calendar = DatePlanPolicy.localCalendar) -> TurnWeek? {
        guard state.phase == .active, state.canPlan, let turn = state.turn,
              let noon = state.thisWeek.date(hour: noon, calendar: calendar), now >= noon else { return nil }
        let turnWeek = TurnWeek(turn: turn.number, week: state.thisWeek)
        guard snapshot.dateTurnAnnounced != turnWeek, snapshot.dateTurnPushedWeek != turnWeek else { return nil }
        if snapshot.dateTurnRemindersScheduled?.covers(turnWeek, ringingAt: noon) == true { return nil }
        return turnWeek
    }
}
