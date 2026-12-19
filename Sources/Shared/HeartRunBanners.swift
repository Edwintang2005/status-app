import Foundation
import UserNotifications

/// A strong heart's banner replaces the banners of the same run still showing,
/// so one stronger one stands. As far as the process can list them (the banner
/// probes); where it can't, they stack.
enum HeartRunBanners {
    static func removeEarlier(of run: Int) async {
        let center = UNUserNotificationCenter.current()
        let ids = await center.deliveredNotifications()
            .filter { ($0.request.content.userInfo[NotificationCategory.heartRunKey] as? Int) == run }
            .map(\.request.identifier)
        if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
    }
}
