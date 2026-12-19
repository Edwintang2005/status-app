import CloudKit
import UIKit
import UserNotifications
import os

final class AppDelegate: NSObject, UIApplicationDelegate {
    private let log = Logger(subsystem: AppConfig.appGroupID, category: "AppDelegate")

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NotificationManager.registerCategories()
        #if DEBUG
        DemoMode.noteAppLaunch()
        #endif
        // Background app refreshes on a locked phone lack the keys just like the
        // extensions; only an unlocked look may count toward giving up (invariant 2).
        SharedStore.protectedDataAvailable = application.isProtectedDataAvailable
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification,
                           object: nil, queue: .main) { _ in SharedStore.protectedDataAvailable = true }
        center.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
                           object: nil, queue: .main) { _ in SharedStore.protectedDataAvailable = false }
        // Required for CloudKit database subscriptions to reach us at all.
        application.registerForRemoteNotifications()
        CrashReporter.shared.start()
        Task.detached(priority: .utility) {
            RecapStore.clearStaging()
            RecapStore.shared.removeYears(except: RecapPlan.reviewYear())
        }
        return true
    }

    /// SwiftUI's `App` lifecycle has no scene delegate of its own, but accepted
    /// CloudKit shares are only delivered to one — so we attach ours here.
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil,
                                                 sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // Expected on the Simulator without a paid team; sync then falls back
        // to foreground refresh and the widget's own periodic fetch.
        log.error("Remote notification registration failed: \(error.localizedDescription)")
    }

    /// Background CloudKit push — in practice only the pre-1.1 silent subscription,
    /// kept so those devices keep refreshing until `registerSubscription` deletes it.
    /// Completion-handler form on purpose: `userInfo` isn't `Sendable`, so consume it synchronously.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard CKNotification(fromRemoteNotificationDictionary: userInfo) != nil else {
            completionHandler(.noData)
            return
        }
        Task { @MainActor in
            // Through the model's coordinator when there is one: one fetch at a time,
            // joining any running — and answered within iOS's ~30 s for a background push.
            if let model = AppModel.current {
                let fetched = (try? await withDeadline(25) { await model.sync.refresh(.join) }) ?? false
                completionHandler(fetched ? .newData : .noData)
                return
            }
            let changed = await SyncRunner(notifier: AppNotifier()).refreshQuietly()
            completionHandler(changed ? .newData : .noData)
        }
    }
}

extension AppDelegate: @preconcurrency UNUserNotificationCenterDelegate {
    // Main-actor witnesses (invariant 25): UIKit's completion runs where the body ends.

    /// Nudges are the whole point, so show them even with the app open.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // Whoever posted it already filed the change: re-read now, or Home lags the banner.
        NotificationCenter.default.post(name: .snapshotDidChange, object: nil)
        // A push is the open app's only word that something arrived, and the
        // service extension may have taken one batch of it: fetch the rest. The
        // app's own local notifications come from inside a refresh.
        if notification.request.trigger is UNPushNotificationTrigger {
            let id = notification.request.identifier
            Task { await AppModel.current?.refreshAfterPush(id) }
        }
        // A quiet push (an echo, something already announced) only files itself, as on
        // the lock screen; so does anything this phone's preferences set to "list only".
        // The app's other passive posts still show: they're its only banner.
        // A banner `BannerUpkeep` rewrote was shown once already.
        let content = notification.request.content
        if content.interruptionLevel == .passive,
           notification.request.trigger is UNPushNotificationTrigger
            || content.userInfo[NotificationCategory.listOnlyKey] != nil
            || content.userInfo[NotificationCategory.revisedKey] != nil {
            return [.list]
        }
        return [.banner, .sound]
    }

    /// A banner's reply that didn't reach iCloud: it's kept and sent later either way.
    private static func replyNotSent(_ failure: SendFailure) -> String {
        switch failure {
        case .offline: String(localized: "Your reply is saved and sends once you're back online.")
        case .storageFull: String(localized: "Your reply is saved, but iCloud is full. It sends once there's space.")
        case .throttled: String(localized: "iCloud is busy. Your reply is saved and sends shortly.")
        case .rejected: String(localized: "Your reply didn't send. Open \(AppConfig.appName) to try again.")
        case .transient: String(localized: "Your reply is saved and sends the next time \(AppConfig.appName) syncs.")
        }
    }

    /// Banner actions. The app may be launched into the background for these,
    /// so the work goes through the model (created in `RedStringApp.init`, ahead
    /// of any delegate callback) and is awaited — returning early would suspend
    /// the process mid-publish.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        let text = (response as? UNTextInputNotificationResponse)?.userText
        switch action {
        // Answered from a banner, the app may never come to the front: a send
        // that didn't go says so where the tap was, quietly.
        case NotificationCategory.Action.heartBack:
            if await AppModel.current?.sendNudge() == false {
                await NotificationManager.postActionFailed(String(localized: "Your heart didn't send. Open \(AppConfig.appName) to try again."))
            }
        case NotificationCategory.Action.replyStatus:
            let message = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !message.isEmpty else { return }
            if let failure = await AppModel.current?.setStatus(emoji: "💬", message: message, routine: false) {
                await NotificationManager.postActionFailed(Self.replyNotSent(failure))
            }
        case NotificationCategory.Action.replyPhoto:
            if let model = AppModel.current, model.isPaired { model.pendingRoute = .replyWithPhoto }
        case NotificationCategory.Action.datePlanned, NotificationCategory.Action.datePlannedFancy,
             NotificationCategory.Action.datePush:
            // On the turn the banner was about: one closed or moved on since is refused.
            guard let model = AppModel.current,
                  let turn = response.notification.request.content.userInfo[NotificationCategory.dateTurnKey] as? Int
            else { return }
            let outcome: AppModel.DateTurnActionOutcome
            switch action {
            case NotificationCategory.Action.datePush: outcome = model.pushDateTurn(turn: turn)
            case NotificationCategory.Action.datePlannedFancy: outcome = await model.planDate(turn: turn, fancy: true)
            default: outcome = await model.planDate(turn: turn, fancy: nil)
            }
            if let message = outcome.failureMessage { await NotificationManager.postActionFailed(message) }
        case UNNotificationDefaultActionIdentifier:
            // Tapping a moment's banner opens that moment (or the new arrivals,
            // for one worded before it knew which); the route waits for Home.
            let content = response.notification.request.content
            if let model = AppModel.current, model.isPaired {
                if content.categoryIdentifier == NotificationCategory.moment {
                    if case .moment(let id)? = BannerSubject(userInfo: content.userInfo) {
                        model.pendingRoute = .moment(id)
                    } else {
                        model.pendingRoute = .newMoments
                    }
                }
                if content.categoryIdentifier == NotificationCategory.milestone { model.pendingRoute = .anniversary }
                if [NotificationCategory.dateTurn, NotificationCategory.dateTurnFancy,
                    NotificationCategory.dateTurnNews].contains(content.categoryIdentifier) {
                    model.pendingRoute = .dateTurn
                }
                if content.categoryIdentifier == NotificationCategory.recap,
                   let year = content.userInfo[RecapPlan.reminderYearKey] as? Int {
                    model.pendingRoute = .recap(year)
                }
            }
        default:
            break
        }
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    private let log = Logger(subsystem: AppConfig.appGroupID, category: "SceneDelegate")

    /// Cold launch straight from tapping the invite link.
    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            accept(metadata)
        }
    }

    /// App already running when the link is tapped.
    func windowScene(_ windowScene: UIWindowScene,
                     userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        accept(cloudKitShareMetadata)
    }

    /// Hands the invite to the UI rather than accepting here: the join needs a
    /// display name, and `WelcomeView` asks first, then calls `AppModel.acceptInvite(name:)`.
    private func accept(_ metadata: CKShare.Metadata) {
        log.notice("Invite link opened; waiting on a name before joining.")
        Task { @MainActor in
            // Both the box and the notification: a cold launch delivers the share before
            // any view can hear a notification, so `onLaunch` drains the box instead.
            InviteInbox.shared.metadata = metadata
            NotificationCenter.default.post(name: .inviteDidArrive, object: metadata)
        }
    }
}

/// Holds an invite between the scene delegate and the first view that can act on it.
/// Not in `SharedStore`: `CKShare.Metadata` isn't `Codable`, and the link survives a relaunch anyway.
@MainActor
final class InviteInbox {
    static let shared = InviteInbox()
    var metadata: CKShare.Metadata?

    func take() -> CKShare.Metadata? {
        defer { metadata = nil }
        return metadata
    }
}
