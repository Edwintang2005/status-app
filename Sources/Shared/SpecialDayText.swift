import Foundation

/// The special days' words. Names come in already filtered; a named day's title
/// only through `displayTitle` (invariant 20).
enum SpecialDayText {
    // MARK: Lock screen

    /// Anyone may read it: a named day isn't named there.
    static var lockScreenDay: String { String(localized: "Something to celebrate today 💛") }

    static func birthdayToday(_ name: String) -> String { String(localized: "It's \(name)'s birthday today 🎂") }

    static func birthdayInAWeek(_ name: String, on date: Date, calendar: Calendar) -> String {
        let day = date.formatted(style(calendar).weekday(.wide).day().month(.wide))
        return String(localized: "\(name)'s birthday is in a week, on \(day) 🎁")
    }

    // MARK: The app

    static func title(_ shared: SpecialDaysPolicy.Shared, me: PairRole?, partnerName: String, filterEnabled: Bool) -> String {
        guard case .birthday(let role) = shared.day.kind else { return shared.displayTitle(filterEnabled: filterEnabled) }
        return role == me ? String(localized: "Your birthday") : String(localized: "\(partnerName)'s birthday")
    }

    /// "In 10 days", "Turns 30 in 10 days", "4 years tomorrow". One day is
    /// always "tomorrow", so a count of days is never 1.
    static func when(_ next: SpecialDaysPolicy.Occurrence) -> String {
        let away = next.daysAway
        guard let years = next.years else {
            return switch away {
            case 0: String(localized: "Today")
            case 1: String(localized: "Tomorrow")
            default: String(localized: "In \(away) days")
            }
        }
        if case .birthday = next.shared.day.kind {
            return switch away {
            case 0: String(localized: "Turns \(years) today")
            case 1: String(localized: "Turns \(years) tomorrow")
            default: String(localized: "Turns \(years) in \(away) days")
            }
        }
        return yearsWhen(years, away: away)
    }

    static func yearsWhen(_ years: Int, away: Int) -> String {
        switch (years == 1, away) {
        case (true, 0): String(localized: "1 year today")
        case (true, 1): String(localized: "1 year tomorrow")
        case (true, _): String(localized: "1 year in \(away) days")
        case (false, 0): String(localized: "\(years) years today")
        case (false, 1): String(localized: "\(years) years tomorrow")
        case (false, _): String(localized: "\(years) years in \(away) days")
        }
    }

    /// The together date's next yearly mark (its owner's calendar): "4 years in 67 days", and "12 Mar".
    static func nextYear(of anniversary: Anniversary, from now: Date) -> (when: String, date: String, away: Int)? {
        let today = anniversary.calendar.startOfDay(for: now)
        guard let mark = anniversary.milestones().first(where: { ($0.months ?? 1) % 12 == 0 && $0.date >= today }),
              let months = mark.months else { return nil }
        let away = anniversary.daysUntil(mark.date, from: now)
        return (yearsWhen(months / 12, away: away), shortDate(mark.date, calendar: anniversary.calendar), away)
    }

    /// "in 10 days", for a pill.
    static func away(_ days: Int) -> String {
        switch days {
        case 0: String(localized: "today")
        case 1: String(localized: "tomorrow")
        default: String(localized: "in \(days) days")
        }
    }

    /// "14 January", or "3 Feb 2023" with its year.
    static func date(_ day: CalendarDay, calendar: Calendar = DatePlanPolicy.localCalendar) -> String {
        guard let date = day.date(inYear: day.year ?? 2000, calendar: calendar) else { return "" }
        return day.year == nil ? date.formatted(style(calendar).day().month(.wide))
            : date.formatted(style(calendar).day().month(.abbreviated).year())
    }

    /// Under the count: "3 February, 4 years"; a birthday's is only the date.
    static func countDetail(_ next: SpecialDaysPolicy.Occurrence, calendar: Calendar = DatePlanPolicy.localCalendar) -> String {
        let day = next.date.formatted(style(calendar).day().month(.wide))
        guard next.shared.day.kind == .named, let years = next.years else { return day }
        return years == 1 ? String(localized: "\(day), 1 year") : String(localized: "\(day), \(years) years")
    }

    /// "3 February 2023", or without the year.
    static func longDate(_ day: CalendarDay, calendar: Calendar = DatePlanPolicy.localCalendar) -> String {
        guard let date = day.date(inYear: day.year ?? 2000, calendar: calendar) else { return "" }
        let style = style(calendar).day().month(.wide)
        return date.formatted(day.year == nil ? style : style.year())
    }

    static func shortDate(_ date: Date, calendar: Calendar = DatePlanPolicy.localCalendar) -> String {
        date.formatted(style(calendar).day().month(.abbreviated))
    }

    /// Home's card on a named day: "First date, 4 years ago today 💛".
    static func homeTitle(_ title: String, years: Int?) -> String {
        switch years {
        case nil: String(localized: "\(title) today 💛")
        case 1?: String(localized: "\(title), 1 year ago today 💛")
        case let years?: String(localized: "\(title), \(years) years ago today 💛")
        }
    }

    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    }
}
