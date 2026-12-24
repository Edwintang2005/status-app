import Foundation

/// The jar's worded dates and counts, apart from the views so they're testable.
enum JarText {
    /// "3 December", with the year once it isn't this one.
    static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        var style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.wide)
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
        return date.formatted(style)
    }

    enum Near: Equatable { case today, yesterday, on(String) }

    static func near(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Near {
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: before) {
            return .yesterday
        }
        return .on(day(date, now: now, calendar: calendar))
    }

    static func added(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch near(date, now: now, calendar: calendar) {
        case .today: String(localized: "Added today")
        case .yesterday: String(localized: "Added yesterday")
        case .on(let day): String(localized: "Added \(day)")
        }
    }

    static func opened(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch near(date, now: now, calendar: calendar) {
        case .today: String(localized: "Opened today")
        case .yesterday: String(localized: "Opened yesterday")
        case .on(let day): String(localized: "Opened \(day)")
        }
    }

    /// The opened list's second line, which says which kind it was.
    static func opened(_ note: JarHeld, at date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch (near(date, now: now, calendar: calendar), note.isLetter) {
        case (.today, false): String(localized: "Slip, opened today")
        case (.yesterday, false): String(localized: "Slip, opened yesterday")
        case (.on(let day), false): String(localized: "Slip, opened \(day)")
        case (.today, true): String(localized: "Letter, opened today")
        case (.yesterday, true): String(localized: "Letter, opened yesterday")
        case (.on(let day), true): String(localized: "Letter, opened \(day)")
        }
    }

    static func waiting(_ count: Int) -> String {
        count == 1 ? String(localized: "1 note waiting") : String(localized: "\(count) notes waiting")
    }

    /// Under the draw button.
    static func slips(_ count: Int, drawnToday: Bool, hasLetters: Bool) -> String {
        if !drawnToday {
            return switch count {
            case 0: String(localized: "No slips in here, just letters.")
            case 1: String(localized: "1 slip in here. You can draw one a day.")
            default: String(localized: "\(count) slips in here. You can draw one a day.")
            }
        }
        let left = switch count {
        case 0: String(localized: "No slips left.")
        case 1: String(localized: "1 slip left.")
        default: String(localized: "\(count) slips left.")
        }
        return hasLetters ? left + " " + String(localized: "Letters open any time.") : left
    }

    /// The Home button, for VoiceOver.
    static func button(new count: Int) -> String {
        switch count {
        case 0: String(localized: "The jar")
        case 1: String(localized: "The jar, 1 new note")
        default: String(localized: "The jar, \(count) new notes")
        }
    }

    static func openWhen(_ label: String) -> String { String(localized: "Open when \(label)") }

    static var suggestions: [String] {
        [String(localized: "you can't sleep"), String(localized: "you miss me"), String(localized: "you've had a bad day"),
         String(localized: "you need a laugh"), String(localized: "it's a big day tomorrow")]
    }
}
