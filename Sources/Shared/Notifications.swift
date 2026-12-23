import Foundation

/// Thread identifiers iOS stacks banners by.
enum NotificationThread {
    /// Hearts stack apart from statuses and pictures; each stays its own banner,
    /// so someone asleep wakes to every time they were thought of.
    static let hearts = "hearts"
}

/// Notification categories and actions. Shared because the app registers and
/// handles them while the notification service stamps them on rewritten banners.
enum NotificationCategory {
    static let status = "status"
    static let nudge = "nudge"
    static let moment = "moment"
    /// A local milestone reminder (`MilestoneReminderPlan`); opens the count.
    static let milestone = "milestone"
    /// A special day's reminder (`SpecialDayReminderPlan`); opens Home, whose card has the day.
    static let specialDay = "specialDay"
    /// The local Christmas note (`RecapPlan.reminder`); opens that year's recap.
    static let recap = "recap"
    /// "Your week to plan a date", from a reminder or the partner's push.
    static let dateTurn = "dateTurn"
    /// The same, when this turn's fancy date is still to do: one more action.
    static let dateTurnFancy = "dateTurnFancy"
    /// Other date-turn news (settings, joining): opens the turn screen, no actions.
    static let dateTurnNews = "dateTurnNews"

    /// userInfo key the notification service stamps (value: the category) on a
    /// banner worded from unencrypted fields alone, so the app's sweep supersedes it.
    static let heldBannerKey = "held-banner"
    /// userInfo key on a notification quietened to "list only" by this phone's
    /// preferences: the open app files it rather than showing a banner.
    static let listOnlyKey = "list-only"
    /// userInfo key on a banner `BannerUpkeep` rewrote: already seen once, so the
    /// open app files it rather than showing it again.
    static let revisedKey = "revised"
    /// userInfo key on a heart banner: its run's identity (`AnnouncementPolicy.heartRun`).
    static let heartRunKey = "heart-run"
    /// userInfo key on a date-turn banner: the turn it's about, so an action acts on that one only.
    static let dateTurnKey = "date-turn"

    enum Action {
        /// One-tap heart back, offered on every category.
        static let heartBack = "heart-back"
        /// Text reply on a status banner; the words become this device's status.
        static let replyStatus = "reply-status"
        /// On a moment banner: opens the composer straight into the camera.
        static let replyPhoto = "reply-photo"
        /// On a date-turn banner: "Planned it ✓", "Planned — the fancy one ✨", "Push to next week".
        static let datePlanned = "date-planned"
        static let datePlannedFancy = "date-planned-fancy"
        static let datePush = "date-push"
    }
}

/// What a banner is about, stamped in its userInfo by whoever words it (the
/// service's `PushBannerPolicy.Plan`, `NotificationManager`), so a later pass
/// can find it again (`BannerUpkeep`). Moment IDs are plaintext in the record
/// name already, and userInfo never leaves the phone.
enum BannerSubject: Equatable, Sendable {
    case moment(String)
    /// The partner's status; every one stays, but only the newest held one takes the latest words.
    case status
    case hearts
    /// A moment push left in CloudKit's words: which moment, if any, isn't known.
    case newMoments

    static let key = "subject"
    /// The banner wanted its moment's thumbnail or recording and went out without it.
    static let wantsAttachmentKey = "wants-attachment"

    var stamp: String {
        switch self {
        case .moment(let id): "moment:\(id)"
        case .status: "status"
        case .hearts: "hearts"
        case .newMoments: "new-moments"
        }
    }

    init?(stamp: String) {
        switch stamp {
        case "status": self = .status
        case "hearts": self = .hearts
        case "new-moments": self = .newMoments
        default:
            guard stamp.hasPrefix("moment:") else { return nil }
            let id = String(stamp.dropFirst("moment:".count))
            guard !id.isEmpty else { return nil }
            self = .moment(id)
        }
    }

    init?(userInfo: [AnyHashable: Any]) {
        guard let stamp = userInfo[Self.key] as? String else { return nil }
        self.init(stamp: stamp)
    }
}

extension Notification.Name {
    /// Something outside the model changed the store (the lock-screen intent, a
    /// link that ended): re-read it *and* refresh.
    static let pairingDidChange = Notification.Name("RedStringPairingDidChange")
    /// The store changed and the poster handles any fetch (the model's own
    /// refresh, `refreshQuietly`, a foreground banner): re-read it only.
    static let snapshotDidChange = Notification.Name("RedStringSnapshotDidChange")
    static let pairingDidFail = Notification.Name("RedStringPairingDidFail")
    /// Object is the `CKShare.Metadata` from the tapped link.
    static let inviteDidArrive = Notification.Name("RedStringInviteDidArrive")
}
