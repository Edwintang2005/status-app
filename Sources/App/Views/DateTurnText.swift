import Foundation

/// The date-turn screens' words, apart from the views so they're testable.
enum DateTurnText {
    /// "Every week", "Twice a month"…; `nil` is "Off".
    static func rhythm(_ rhythm: Rhythm?) -> String {
        guard let rhythm else { return String(localized: "Off") }
        let summary = DateTurnBanner.summary(rhythm)
        return summary.prefix(1).uppercased() + summary.dropFirst()
    }

    /// "A date every week, a fancy one every month. Sam goes first, from Monday 4 January."
    /// `firstHolder`: who has the next turn when that isn't `firstTurn` (a restart carries the order on).
    static func plan(_ settings: DateTurnSettings, me: PairRole?, partnerName: String,
                     firstHolder: PairRole? = nil) -> String {
        var parts: [String] = []
        if let dates = settings.dates { parts.append(String(localized: "A date \(DateTurnBanner.summary(dates))")) }
        if let fancy = settings.fancy {
            parts.append(parts.isEmpty ? String(localized: "A fancy date \(DateTurnBanner.summary(fancy))")
                                       : String(localized: "a fancy one \(DateTurnBanner.summary(fancy))"))
        }
        let first = (firstHolder ?? settings.firstTurn) == me
            ? String(localized: "You go first, from \(monday(settings.startsWeek)).")
            : String(localized: "\(partnerName) goes first, from \(monday(settings.startsWeek)).")
        return parts.isEmpty ? first : parts.joined(separator: ", ") + ". " + first
    }

    /// Settings' Date turns row.
    static func settingsValue(_ state: DateTurnState?, partnerName: String) -> String {
        guard let state else { return String(localized: "Off") }
        switch state.phase {
        case .off: return String(localized: "Off")
        case .waiting: return String(localized: "Waiting for \(partnerName)")
        case .active:
            if let dates = state.settings?.dates { return rhythm(dates) }
            return String(localized: "Fancy dates only")
        }
    }

    /// "11 January".
    static func dayMonth(_ week: Week, calendar: Calendar = DatePlanPolicy.localCalendar) -> String {
        guard let date = week.date(hour: 12, calendar: calendar) else { return week.string }
        var style = Date.FormatStyle.dateTime.day().month(.wide)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// "Monday 11 January".
    static func monday(_ week: Week, calendar: Calendar = DatePlanPolicy.localCalendar) -> String {
        guard let date = week.date(hour: 12, calendar: calendar) else { return week.string }
        var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// The fancy period's month ("January") when fancy dates are monthly; else `nil`.
    static func fancyMonth(_ state: DateTurnState, calendar: Calendar = DatePlanPolicy.localCalendar) -> String? {
        guard let fancy = state.fancy, let rhythm = state.settings?.fancy,
              rhythm.unit == .month, rhythm.every == 1,
              let date = fancy.period.start.date(hour: 12, calendar: calendar) else { return nil }
        var style = Date.FormatStyle.dateTime.month(.wide)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// Under the Home row and in the sheet: what the period still needs, or `nil`.
    static func fancyNeed(_ state: DateTurnState) -> String? {
        guard let fancy = state.fancy, fancy.needed > 0 else { return nil }
        let month = fancyMonth(state)
        if fancy.lastChance {
            return month.map { String(localized: "Last chance for \($0)'s fancy date") }
                ?? String(localized: "Last chance for this round's fancy date")
        }
        if fancy.needed > 1 {
            return month.map { String(localized: "\(fancy.needed) fancy dates still to do in \($0)") }
                ?? String(localized: "\(fancy.needed) fancy dates still to do this round")
        }
        return month.map { String(localized: "\($0)'s fancy date is still to do") }
            ?? String(localized: "This round's fancy date is still to do")
    }

    /// Who planned the last fancy date, or `nil` before there's been one.
    static func lastFancy(_ state: DateTurnState, partnerName: String) -> String? {
        guard let last = state.recentFancy.first else { return nil }
        return last == state.me ? String(localized: "You planned the last one.")
                                : String(localized: "\(partnerName) planned the last one.")
    }

    /// The last two fancy dates were the partner's: "so this one's yours".
    static func fairness(_ state: DateTurnState, partnerName: String) -> String? {
        let recent = state.recentFancy.prefix(2)
        guard recent.count == 2, recent.allSatisfy({ $0 == state.me.other }) else { return nil }
        return String(localized: "\(partnerName) planned the last two fancy dates, so this one's yours.")
    }

    /// The sheet's eyebrow: "WEEK OF 11 JANUARY · PUSHED ONCE".
    static func eyebrow(_ state: DateTurnState) -> String {
        let week = String(localized: "Week of \(dayMonth(state.thisWeek))")
        let held = state.turn?.weeksHeld ?? 0
        switch held {
        case 0: return week
        case 1: return String(localized: "\(week) · pushed once")
        default:
            let ordinal = NumberFormatter.localizedString(from: NSNumber(value: held + 1), number: .ordinal)
            return String(localized: "\(week) · \(ordinal) week")
        }
    }

    /// The sheet's title.
    static func title(_ state: DateTurnState) -> String {
        if state.fancy?.lastChance == true, state.fancy?.needed ?? 0 > 0 {
            return fancyMonth(state).map { String(localized: "Last chance for \($0)'s fancy date") }
                ?? String(localized: "Last chance for this round's fancy date")
        }
        if state.turn?.canHandOver == true { return String(localized: "Still your turn to plan a date") }
        return String(localized: "It's your week to plan a date")
    }

    /// The line under the title.
    static func message(_ state: DateTurnState, partnerName: String) -> String {
        if state.fancy?.lastChance == true, state.fancy?.needed ?? 0 > 0 {
            let last = String(localized: "Yours is the last turn before it ends.")
            return fairness(state, partnerName: partnerName).map { "\(last) \($0)" } ?? last
        }
        if state.turn?.canHandOver == true {
            return String(localized: "Busy few weeks? Plan one this week, push again, or hand the turn to \(partnerName).")
        }
        return String(localized: "Plan something, then tap Planned it. \(partnerName)'s turn comes once you have.")
    }

    /// Under Push.
    static func pushNote(_ state: DateTurnState) -> String {
        if state.fancy?.lastChance == true, state.fancy?.needed ?? 0 > 0 {
            return fancyMonth(state).map { String(localized: "Push past it and \($0) may go without a fancy date.") }
                ?? String(localized: "Push past it and this round may go without a fancy date.")
        }
        return String(localized: "Pushing keeps the turn yours. We'll ask again next Monday.")
    }

    /// Home's row: title and the line under it, by whose turn it is.
    static func homeRow(_ state: DateTurnState, pushedThisWeek: Bool, partnerName: String) -> (title: String, detail: String?, mine: Bool)? {
        guard state.phase == .active, let turn = state.turn else { return nil }
        if turn.holder == state.me {
            if turn.isUpcoming {
                return (String(localized: "Your turn to plan a date is next"),
                        String(localized: "From \(monday(turn.startWeek))"), false)
            }
            let detail = pushedThisWeek ? String(localized: "Pushed to next week. We'll ask again Monday.") : fancyNeed(state)
            return (String(localized: "Your week to plan a date"), detail, true)
        }
        if turn.isUpcoming {
            return (String(localized: "\(partnerName)'s turn to plan a date is next"),
                    String(localized: "From \(monday(turn.startWeek))"), false)
        }
        return (String(localized: "\(partnerName)'s turn to plan a date"),
                String(localized: "Yours comes after \(partnerName)'s planned one"), false)
    }
}
