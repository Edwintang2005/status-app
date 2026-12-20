import Foundation
import UserNotifications

/// What `DateTurnReminders` needs of the notification centre: a seam, so the
/// rules run in a host-less test (which has no centre to ask).
protocol ReminderCenter: Sendable {
    func pendingIdentifiers() async -> [String]
    func removePending(_ ids: [String])
    func add(_ request: UNNotificationRequest) async throws
}

struct SystemReminderCenter: ReminderCenter {
    func pendingIdentifiers() async -> [String] {
        await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier)
    }
    func removePending(_ ids: [String]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }
    func add(_ request: UNNotificationRequest) async throws {
        try await UNUserNotificationCenter.current().add(request)
    }
}

/// Schedules and removes the date-turn reminders (`DateTurnReminderPlan`) from
/// any process that reads the plan change — the app and the notification
/// service. Every attempt is recorded per process for Diagnostics.
enum DateTurnReminders {
    struct Record: Codable, Equatable, Sendable {
        /// The plan last asked for (`Plan.signature`); `nil` until one is.
        var signature: String?
        /// Each process's last attempt, by `SharedStore.processLabel`.
        var probes: [String: Probe] = [:]

        struct Probe: Codable, Equatable, Sendable {
            var at: Date
            var removed: Bool
            var scheduled: Int
            var failed: String?
        }

        init() {}

        private enum CodingKeys: String, CodingKey { case signature, probes }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            signature = try? container.decodeIfPresent(String.self, forKey: .signature)
            probes = (try? container.decodeIfPresent([String: Probe].self, forKey: .probes)) ?? [:]
        }
    }

    /// Re-plans from the store; does nothing when the plan didn't change.
    static func sync(store: SharedStore = .shared, center: (any ReminderCenter)? = nil,
                     now: Date = Date(), calendar: Calendar = DatePlanPolicy.localCalendar,
                     process: String = SharedStore.processLabel) async {
        let center = center ?? SystemReminderCenter()
        let level = store.notificationPreferences.dateTurns
        let (plan, held) = await MainActor.run { () -> (DateTurnReminderPlan.Plan, String?) in
            let snapshot = store.snapshot
            let plan = store.pairing.map { pairing in
                DateTurnReminderPlan.plan(snapshot.dateTurnState(me: pairing.role, now: now, calendar: calendar),
                                          pushedWeek: snapshot.dateTurnPushedWeek, now: now, calendar: calendar)
            } ?? DateTurnReminderPlan.Plan()
            return (plan, store.dateTurnReminders.signature)
        }
        let signature = plan.signature + "|" + level.rawValue
        guard signature != held else { return }

        let stale = await center.pendingIdentifiers().filter { $0.hasPrefix(DateTurnReminderPlan.prefix) }
        center.removePending(stale)
        let left = stale.isEmpty ? [] : await center.pendingIdentifiers().filter { $0.hasPrefix(DateTurnReminderPlan.prefix) }
        var final = plan
        if !left.isEmpty, let pairing = store.pairing {
            // Couldn't take them back: no repeating one that could outlive the plan.
            let snapshot = store.snapshot
            final = DateTurnReminderPlan.plan(snapshot.dateTurnState(me: pairing.role, now: now, calendar: calendar),
                                              pushedWeek: snapshot.dateTurnPushedWeek, repeating: false,
                                              now: now, calendar: calendar)
        }
        var scheduled = 0
        var failure: String?
        for request in final.requests {
            do {
                try await center.add(notificationRequest(request, level: level, calendar: calendar))
                scheduled += 1
            } catch {
                failure = error.localizedDescription
            }
        }
        let failed = failure
        let coverage = failed == nil ? final.coverage : nil
        let probe = Record.Probe(at: now, removed: left.isEmpty, scheduled: scheduled, failed: failed)
        let settled = failed == nil && left.isEmpty
        await MainActor.run {
            var record = store.dateTurnReminders
            record.signature = settled ? signature : nil
            record.probes[process] = probe
            store.dateTurnReminders = record
            let role = store.pairing?.role
            store.mutate {
                if let role, let rang = DateTurnReminderPlan.rang($0, me: role, now: now, calendar: calendar) {
                    $0.dateTurnAnnounced = rang
                }
                $0.dateTurnRemindersScheduled = coverage
            }
        }
    }

    static func notificationRequest(_ request: DateTurnReminderPlan.Request,
                                    level: NotificationPreferences.Level,
                                    calendar: Calendar) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = request.title
        content.body = request.body
        content.sound = .default
        content.categoryIdentifier = request.category
        content.threadIdentifier = DateTurnBanner.thread
        content.userInfo[NotificationCategory.dateTurnKey] = request.turn
        content.limit(to: level)
        let trigger: UNCalendarNotificationTrigger
        switch request.trigger {
        case .everyMonday:
            trigger = UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: DateTurnReminderPlan.noon, weekday: 2), repeats: true)
        case .once(let date):
            trigger = UNCalendarNotificationTrigger(
                dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date), repeats: false)
        }
        return UNNotificationRequest(identifier: request.id, content: content, trigger: trigger)
    }

    /// "It's your week" now, for the catch-up: claimed by the caller beforehand.
    static func postNow(_ turnWeek: TurnWeek, state: DateTurnState, level: NotificationPreferences.Level,
                        center: (any ReminderCenter)? = nil) async {
        let center = center ?? SystemReminderCenter()
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Your week to plan a date 🗓️")
        content.body = DateTurnReminderPlan.fancyLine(state)
        content.sound = .default
        content.categoryIdentifier = DateTurnBanner.category(for: state)
        content.threadIdentifier = DateTurnBanner.thread
        content.userInfo[NotificationCategory.dateTurnKey] = turnWeek.turn
        content.limit(to: level)
        let request = UNNotificationRequest(identifier: "dateturn-now-\(turnWeek.turn)-\(turnWeek.week)",
                                            content: content, trigger: nil)
        try? await center.add(request)
    }
}
