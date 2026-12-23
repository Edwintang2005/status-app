import Foundation

/// The special days' reminders on this phone, under the milestone ones' switch:
/// that morning, and a week before the partner's birthday. Your own birthday has
/// none, and nothing follows one that was missed. Pure — `NotificationManager` schedules them.
enum SpecialDayReminderPlan {
    static let identifierPrefix = "specialday-"
    /// Beside the milestones' 12 and the date turns' 3, well inside iOS's 64.
    static let limit = 24
    static let weekBefore = 7

    struct Reminder: Equatable, Sendable {
        var identifier: String
        var body: String
        /// This phone's wall-clock time.
        var fireAt: DateComponents
    }

    /// `taken`: mornings a milestone reminder already rings on; a named day there
    /// (or two on one day) would only say the same thing twice.
    static func reminders(for days: [SpecialDaysPolicy.Shared], me: PairRole, partnerName: String,
                          taken: [DateComponents] = [], now: Date = Date(),
                          calendar: Calendar = DatePlanPolicy.localCalendar) -> [Reminder] {
        var named = Set(taken.compactMap { calendar.date(from: $0) }.map(calendar.startOfDay))
        var plan: [(at: Date, reminder: Reminder)] = []
        func add(_ id: String, _ body: String, on day: Date) -> Bool {
            guard let at = calendar.date(bySettingHour: MilestoneReminderPlan.hour, minute: 0, second: 0, of: day),
                  at > now else { return false }
            let fireAt = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            plan.append((at, Reminder(identifier: identifierPrefix + id, body: body, fireAt: fireAt)))
            return true
        }
        for shared in days where !SpecialDaysPolicy.isOwnBirthday(shared.day, me: me) {
            // Today's, unless its morning has passed: then next year's.
            var next = SpecialDaysPolicy.next(shared, from: now, calendar: calendar)
            if let today = next, today.isToday,
               let morning = calendar.date(bySettingHour: MilestoneReminderPlan.hour, minute: 0, second: 0, of: today.date),
               morning <= now, let tomorrow = calendar.date(byAdding: .day, value: 1, to: today.date) {
                next = SpecialDaysPolicy.next(shared, from: tomorrow, calendar: calendar)
            }
            guard let next else { continue }
            if case .birthday = shared.day.kind {
                _ = add(shared.id, SpecialDayText.birthdayToday(partnerName), on: next.date)
                if let before = calendar.date(byAdding: .day, value: -weekBefore, to: next.date) {
                    _ = add("\(shared.id)-week", SpecialDayText.birthdayInAWeek(partnerName, on: next.date, calendar: calendar),
                            on: before)
                }
            } else if named.insert(next.date).inserted {
                _ = add(shared.id, SpecialDayText.lockScreenDay, on: next.date)
            }
        }
        return plan.sorted { ($0.at, $0.reminder.identifier) < ($1.at, $1.reminder.identifier) }
            .prefix(limit).map(\.reminder)
    }
}
