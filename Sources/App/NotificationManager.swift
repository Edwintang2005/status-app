import Foundation
import UserNotifications
import os

/// Local notifications for events the app itself notices. The usual path is the
/// visible CloudKit push; these fire only when that was missed and a refresh finds the event first.
@MainActor
enum NotificationManager {
    private static let log = Logger(subsystem: AppConfig.appGroupID, category: "Notifications")

    static func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            log.error("Notification authorization failed: \(error.localizedDescription)")
        }
    }

    /// Actions on the banners: a heart back on all three, a text reply on a
    /// status, a photo back on a moment. Handled in
    /// `AppDelegate.userNotificationCenter(_:didReceive:)`.
    static func registerCategories() {
        let heart = UNNotificationAction(
            identifier: NotificationCategory.Action.heartBack,
            title: String(localized: "Send a heart back"),
            options: [],
            icon: UNNotificationActionIcon(systemImageName: "heart.fill"))
        // Face ID first: from a locked phone, anyone holding it could post as you.
        let reply = UNTextInputNotificationAction(
            identifier: NotificationCategory.Action.replyStatus,
            title: String(localized: "Reply with a status"),
            options: [.authenticationRequired],
            icon: UNNotificationActionIcon(systemImageName: "text.bubble"),
            textInputButtonTitle: String(localized: "Set"),
            textInputPlaceholder: String(localized: "Say anything"))
        // Foreground: the camera needs the app, and so an unlocked phone.
        let photo = UNNotificationAction(
            identifier: NotificationCategory.Action.replyPhoto,
            title: String(localized: "Reply with a photo"),
            options: [.foreground],
            icon: UNNotificationActionIcon(systemImageName: "camera.fill"))
        // They change what you both see: Face ID first.
        let planned = UNNotificationAction(
            identifier: NotificationCategory.Action.datePlanned,
            title: String(localized: "Planned it ✓"),
            options: [.authenticationRequired],
            icon: UNNotificationActionIcon(systemImageName: "checkmark"))
        let plannedFancy = UNNotificationAction(
            identifier: NotificationCategory.Action.datePlannedFancy,
            title: String(localized: "Planned — the fancy one ✨"),
            options: [.authenticationRequired],
            icon: UNNotificationActionIcon(systemImageName: "sparkles"))
        let push = UNNotificationAction(
            identifier: NotificationCategory.Action.datePush,
            title: String(localized: "Push to next week"),
            options: [.authenticationRequired],
            icon: UNNotificationActionIcon(systemImageName: "arrow.uturn.forward"))
        // With previews hidden on a locked phone, this instead of a bare
        // "Notification" — and nothing of what it says, nor whose it is.
        let hidden = String(localized: "Something new 💛")
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: NotificationCategory.status, actions: [heart, reply],
                                   intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: hidden),
            UNNotificationCategory(identifier: NotificationCategory.nudge, actions: [heart],
                                   intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: hidden),
            UNNotificationCategory(identifier: NotificationCategory.moment, actions: [heart, photo],
                                   intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: hidden),
            UNNotificationCategory(identifier: NotificationCategory.milestone, actions: [],
                                   intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: hidden),
            UNNotificationCategory(identifier: NotificationCategory.specialDay, actions: [],
                                   intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: hidden),
            UNNotificationCategory(identifier: NotificationCategory.recap, actions: [],
                                   intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: hidden),
            UNNotificationCategory(identifier: NotificationCategory.dateTurn, actions: [planned, push],
                                   intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: hidden),
            UNNotificationCategory(identifier: NotificationCategory.dateTurnFancy, actions: [planned, plannedFancy, push],
                                   intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: hidden),
            UNNotificationCategory(identifier: NotificationCategory.dateTurnNews, actions: [],
                                   intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: hidden),
        ])
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Whether CloudKit's visible pushes reach the notification service, which
    /// files each one: allowed, and shown somewhere (`AppFetchPolicy`).
    static func servicePushesArrive() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return [settings.alertSetting, settings.lockScreenSetting, settings.notificationCenterSetting]
                .contains(.enabled)
        default:
            return false
        }
    }

    /// Sweeps this app's delivered notifications. Called when the app becomes
    /// active — everything a banner said is then on screen. Except the milestone,
    /// special-day and Christmas notes: a tap is the way in (the count, the recap), or
    /// it's said nowhere else (a birthday in a week), and opening the app by its icon
    /// mustn't throw that away.
    static func clearDelivered() {
        UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
            let kept: Set<String> = [NotificationCategory.milestone, NotificationCategory.specialDay, NotificationCategory.recap]
            let ids = delivered.filter { !kept.contains($0.request.content.categoryIdentifier) }
                .map(\.request.identifier)
            if !ids.isEmpty { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids) }
        }
    }

    /// Removes delivered banners still wearing CloudKit's generic wording, or the
    /// locked-phone wording the service stamps — the local notification about to
    /// be posted supersedes them, and leaving both is a duplicate. Matched on the
    /// *body* (or stamp), not the app-name title alone: an unenriched status
    /// banner is never re-stated, so it must stay.
    /// `subject` also matches a banner `BannerUpkeep` already reworded for it.
    @discardableResult
    private static func removeGenericBanners(body: String, category: String,
                                             subject: BannerSubject? = nil) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let generic = await center.deliveredNotifications()
            .filter {
                let content = $0.request.content
                return (content.title == AppConfig.appName && content.body == body)
                    || content.userInfo[NotificationCategory.heldBannerKey] as? String == category
                    || (subject != nil && BannerSubject(userInfo: content.userInfo) == subject)
            }
            .map(\.request.identifier)
        guard !generic.isEmpty else { return false }
        center.removeDeliveredNotifications(withIdentifiers: generic)
        return true
    }

    static func postMoment(_ moment: Moment, from name: String) async {
        let superseded = await removeGenericBanners(body: CloudSync.GenericAlert.moment,
                                                    category: NotificationCategory.moment,
                                                    subject: .moment(moment.id))
        let content = MomentBanner.content(for: moment, from: name)
        // Replacing a banner that already alerted (generic or locked-phone
        // wording): the words get better, the phone doesn't buzz twice.
        if superseded {
            content.sound = nil
            content.interruptionLevel = .passive
        }
        content.limit(to: SharedStore.shared.notificationPreferences.level(forMoment: moment.kind))

        // If the refresh's best-effort media download failed, fetch here rather
        // than announcing a photo with no photo. Bounded: this can run inside a
        // background-fetch budget, which iOS ends silently when overrun.
        var attachment = MomentAttachment.make(for: moment, suffix: "notify")
        if attachment == nil {
            try? await withDeadline(AppConfig.widgetDeadline) { try await Backend.current.fetchMedia(for: moment) }
            attachment = MomentAttachment.make(for: moment, suffix: "notify")
        }
        if let attachment {
            content.attachments = [attachment]
        } else {
            content.userInfo[BannerSubject.wantsAttachmentKey] = true
        }

        let request = UNNotificationRequest(identifier: MomentBanner.identifier(for: moment.id),
                                            content: content,
                                            trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            log.error("Failed to post moment notification: \(error.localizedDescription)")
        }
    }

    /// The partner deleted moments soon after sending them; worded as the push would be.
    static func postRemoval(from name: String, count: Int) async {
        let content = UNMutableNotificationContent()
        content.title = name
        content.body = PushBannerPolicy.removalBody(count: count)
        content.threadIdentifier = "moment-removals"
        content.sound = .default
        content.limit(to: SharedStore.shared.notificationPreferences.level(for: .moment) ?? .sound)
        let request = UNNotificationRequest(identifier: "removal-\(UUID().uuidString)", content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            log.error("Failed to post removal notification: \(error.localizedDescription)")
        }
    }

    /// A banner action (a heart back, a reply) that didn't send: quiet, one at a time.
    static func postActionFailed(_ body: String) async {
        let content = UNMutableNotificationContent()
        content.title = AppConfig.appName
        content.body = body
        content.interruptionLevel = .passive
        let request = UNNotificationRequest(identifier: "action-failed", content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            log.error("Failed to post a failed-action notice: \(error.localizedDescription)")
        }
    }

    /// The partner unlinked and no push said so: quiet, since nothing can be
    /// done about it from a banner — Home's notice carries what to do next.
    static func postPartnerLeft(name: String) async {
        let content = UNMutableNotificationContent()
        content.title = name
        content.body = String(localized: "left your shared space")
        content.threadIdentifier = "partner-left"
        content.interruptionLevel = .passive
        let request = UNNotificationRequest(identifier: "partner-left", content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            log.error("Failed to post partner-left notification: \(error.localizedDescription)")
        }
    }

    /// Replaces every pending milestone reminder with `reminders` — empty
    /// removes them all (reminders off, the date cleared, unlinked).
    static func scheduleMilestoneReminders(_ reminders: [MilestoneReminderPlan.Reminder]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(MilestoneReminderPlan.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = AppConfig.appName
            // The lock screen may be seen by anyone; which milestone shows on opening.
            content.body = SpecialDayText.lockScreenDay
            content.sound = .default
            content.categoryIdentifier = NotificationCategory.milestone
            content.threadIdentifier = "milestones"
            let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.fireAt, repeats: false)
            let request = UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger)
            do {
                try await center.add(request)
            } catch {
                log.error("Failed to schedule a milestone reminder: \(error.localizedDescription)")
            }
        }
    }

    /// The same for the special days', which carry their own words.
    static func scheduleSpecialDayReminders(_ reminders: [SpecialDayReminderPlan.Reminder]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(SpecialDayReminderPlan.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = AppConfig.appName
            content.body = reminder.body
            content.sound = .default
            content.categoryIdentifier = NotificationCategory.specialDay
            content.threadIdentifier = "milestones"
            let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.fireAt, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger))
            } catch {
                log.error("Failed to schedule a special-day reminder: \(error.localizedDescription)")
            }
        }
    }

    /// Replaces any pending year-in-review note with `reminder`, or none.
    static func scheduleRecapReminder(_ reminder: RecapPlan.Reminder?) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(RecapPlan.reminderPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard let reminder else { return }
        let content = UNMutableNotificationContent()
        content.title = AppConfig.appName
        content.body = String(localized: "A little gift: your \(String(reminder.year)) together is ready to watch 🎁")
        content.sound = .default
        content.categoryIdentifier = NotificationCategory.recap
        content.userInfo[RecapPlan.reminderYearKey] = reminder.year
        let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.fireAt, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger))
        } catch {
            log.error("Failed to schedule the recap reminder: \(error.localizedDescription)")
        }
    }

    /// `sentAt` is when the nudge actually happened. This path can run hours late,
    /// and the wording must not claim a stale nudge is happening now.
    static func postNudge(from name: String, sentAt: Date?) async {
        await removeGenericBanners(body: CloudSync.GenericAlert.nudge, category: NotificationCategory.nudge)
        var interruption = AnnouncementPolicy.NudgeInterruption(stale: false, breaksThroughFocus: false)
        var run: AnnouncementPolicy.HeartRunVerdict?
        _ = SharedStore.shared.mutate {
            if let count = $0.theirs?.nudgeCount {
                run = AnnouncementPolicy.heartRun(count: count, burst: $0.theirs?.nudgeBurst, sentAt: sentAt, in: &$0)
            }
            interruption = AnnouncementPolicy.nudgeInterruption(sentAt: sentAt, run: run?.strong == true ? run?.identity : nil,
                                                                in: &$0)
        }
        let strong = run?.strong == true
        if strong, let run { await HeartRunBanners.removeEarlier(of: run.identity) }

        let content = UNMutableNotificationContent()
        content.title = name
        content.body = PushBannerPolicy.heartBody(stale: interruption.stale, strong: strong)
        if let run { content.userInfo[NotificationCategory.heartRunKey] = run.identity }
        content.sound = .default
        content.categoryIdentifier = NotificationCategory.nudge
        content.userInfo[BannerSubject.key] = BannerSubject.hearts.stamp
        content.threadIdentifier = NotificationThread.hearts
        // Only a fresh strong run breaks through Focus, once.
        content.interruptionLevel = interruption.breaksThroughFocus ? .timeSensitive : .active
        content.limit(to: SharedStore.shared.notificationPreferences.hearts)

        let request = UNNotificationRequest(identifier: "nudge-\(UUID().uuidString)",
                                            content: content,
                                            trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            log.error("Failed to post nudge notification: \(error.localizedDescription)")
        }
    }
}

/// The app's posts after a refresh, for `SyncRunner`.
struct AppNotifier: SyncNotifier {
    func postPartnerLeft(name: String) async { await NotificationManager.postPartnerLeft(name: name) }
    func postNudge(from name: String, sentAt: Date?) async { await NotificationManager.postNudge(from: name, sentAt: sentAt) }
    func postMoment(_ moment: Moment, from name: String) async { await NotificationManager.postMoment(moment, from: name) }
    func postRemoval(from name: String, count: Int) async { await NotificationManager.postRemoval(from: name, count: count) }
}
