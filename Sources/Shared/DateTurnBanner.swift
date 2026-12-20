import Foundation

/// The `dateplan-alerts` push's words, each claimed against a `Snapshot`
/// watermark inside the caller's `mutate` (invariant 10). Pure.
enum DateTurnBanner {
    static let thread = "date-turns"

    /// What moved on the partner's side, newest-first in importance: a closed
    /// turn, date turns switched on or off, their app joining, a settings edit.
    /// Every watermark is claimed, whichever wording wins; `nil` when nothing
    /// of theirs is new.
    static func decide(in snapshot: inout Snapshot, me: PairRole, name: String,
                       now: Date = Date(), calendar: Calendar = DatePlanPolicy.localCalendar)
        -> (row: PushBannerPolicy.Row, plan: PushBannerPolicy.Plan)? {
        let state = snapshot.dateTurnState(me: me, now: now, calendar: calendar)
        var chosen: (PushBannerPolicy.Row, PushBannerPolicy.Plan)?
        let plan = { (body: String) in
            PushBannerPolicy.Plan(title: name, body: body, thread: thread, volume: .active, sound: true,
                                  category: NotificationCategory.dateTurnNews)
        }

        if let closed = claimClosedTurn(in: &snapshot, me: me, state: state) {
            var body = closedBody(closed.event)
            var banner = plan(body)
            if let turn = state.turn, state.phase == .active, turn.holder == me, turn.number == closed.event.turn + 1 {
                if turn.isUpcoming {
                    body += "\n" + String(localized: "You're up from \(mondayText(turn.startWeek, calendar: calendar))")
                } else {
                    body += "\n" + String(localized: "It's your turn this week")
                    snapshot.dateTurnAnnounced = TurnWeek(turn: turn.number, week: state.thisWeek)
                    banner.category = category(for: state)
                    banner.dateTurn = turn.number
                }
                banner.body = body
            }
            chosen = (.dateTurn, banner)
        }

        // Settings, on and off included, claimed through one watermark.
        if let effective = DatePlanPolicy.effective(mine: snapshot.datePlanMineView(me: me), theirs: snapshot.datePlanTheirs, me: me),
           effective.from == me.other, effective.copy.rev > (snapshot.lastSeenPartnerDatePlanRev ?? 0) {
            snapshot.lastSeenPartnerDatePlanRev = effective.copy.rev
            let flip = snapshot.dateTurnSwitch.flatMap { $0.rev == effective.copy.rev ? $0 : nil }
            if let flip {
                snapshot.dateTurnSwitchAnnounced = flip.rev
                // Their app wrote it alongside: nothing more to say of that.
                if let joined = snapshot.datePlanTheirs?.joinedAt { snapshot.partnerDateTurnsJoinSeen = joined }
            }
            if chosen == nil {
                chosen = flip.map { (.dateTurnSwitch, plan(switchBody(on: $0.on))) }
                    ?? (.dateTurnSettings, plan(settingsBody(effective.copy)))
            }
        }

        if let joined = snapshot.datePlanTheirs?.joinedAt, joined != snapshot.partnerDateTurnsJoinSeen {
            snapshot.partnerDateTurnsJoinSeen = joined
            if chosen == nil, state.isOn, snapshot.datePlanMineView(me: me)?.joinedAt != nil {
                chosen = (.dateTurnJoin, plan(String(localized: "has date turns now — you're all set 🗓️")))
            }
        }
        return chosen
    }

    /// The open app read it all on screen: every watermark moves, silently, so
    /// a later push doesn't announce what was already seen.
    static func absorbSeen(in snapshot: inout Snapshot, me: PairRole) {
        let state = snapshot.dateTurnState(me: me)
        _ = claimClosedTurn(in: &snapshot, me: me, state: state)
        if let flip = snapshot.dateTurnSwitch { snapshot.dateTurnSwitchAnnounced = flip.rev }
        if let joined = snapshot.datePlanTheirs?.joinedAt { snapshot.partnerDateTurnsJoinSeen = joined }
        if let rev = snapshot.datePlanTheirs?.settings?.rev {
            snapshot.lastSeenPartnerDatePlanRev = max(snapshot.lastSeenPartnerDatePlanRev ?? 0, rev)
        }
    }

    /// The partner's highest counted turn past the watermark; history (older
    /// than `announceWithinWeeks`, or not while active) moves it without a banner.
    private static func claimClosedTurn(in snapshot: inout Snapshot, me: PairRole,
                                        state: DateTurnState) -> DatePlanPolicy.Counted? {
        let counted = DatePlanPolicy.countedEvents(mine: snapshot.datePlanMineView(me: me), theirs: snapshot.datePlanTheirs,
                                                   me: me, firstTurn: state.settings?.firstTurn)
        guard let latest = counted.filter({ $0.writer == me.other }).max(by: { $0.event.turn < $1.event.turn }),
              latest.event.turn > (snapshot.lastSeenPartnerDateTurn ?? -1) else { return nil }
        snapshot.lastSeenPartnerDateTurn = latest.event.turn
        let recent = latest.event.week >= state.thisWeek.adding(weeks: -DatePlanPolicy.announceWithinWeeks)
        return recent && state.phase == .active ? latest : nil
    }

    static func category(for state: DateTurnState) -> String {
        (state.fancy?.needed ?? 0) > 0 ? NotificationCategory.dateTurnFancy : NotificationCategory.dateTurn
    }

    static func closedBody(_ event: DateTurnEvent) -> String {
        switch event.kind {
        case .handedOver: String(localized: "handed you this week's date")
        case .planned where event.fancy: String(localized: "planned this week's date — the fancy one ✨")
        case .planned, .other: String(localized: "planned this week's date")
        }
    }

    static func settingsBody(_ copy: DateTurnSettings.Copy) -> String {
        guard let settings = copy.settings else {
            return String(localized: "changed date turns in a newer version — update Red String to see the change")
        }
        guard settings.isOn else { return switchBody(on: false) }
        switch (settings.dates, settings.fancy) {
        case (let dates?, _):
            return String(localized: "changed date turns to \(summary(dates))")
        case (nil, let fancy?):
            return String(localized: "changed date turns to fancy dates only, \(summary(fancy))")
        case (nil, nil):
            return switchBody(on: false)
        }
    }

    /// After the partner's name, as the banner's title.
    static func switchBody(on: Bool) -> String {
        on ? String(localized: "started date turns 🗓️")
           : String(localized: "turned off date turns. Either of you can turn them back on in Settings.")
    }

    /// "every 2 weeks", "twice a month", "3 times every 2 months".
    static func summary(_ rhythm: Rhythm) -> String {
        switch (rhythm.unit, rhythm.times, rhythm.every) {
        case (.week, 1, 1): String(localized: "every week")
        case (.week, 1, let every): String(localized: "every \(every) weeks")
        case (.week, let times, 1): String(localized: "\(times) times a week")
        case (.week, let times, let every): String(localized: "\(times) times every \(every) weeks")
        case (.month, 1, 1): String(localized: "every month")
        case (.month, 1, let every): String(localized: "every \(every) months")
        case (.month, 2, 1): String(localized: "twice a month")
        case (.month, let times, 1): String(localized: "\(times) times a month")
        case (.month, let times, let every): String(localized: "\(times) times every \(every) months")
        }
    }

    /// "Monday 12 Jan", in the phone's own order.
    static func mondayText(_ week: Week, calendar: Calendar = DatePlanPolicy.localCalendar) -> String {
        guard let date = week.date(hour: 12, calendar: calendar) else { return week.string }
        var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.abbreviated)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}
