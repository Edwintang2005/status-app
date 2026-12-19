import Foundation

/// What a CloudKit push's banner says and how loudly: the notification
/// service's branch table, pure so every row runs under `make test`. `decide`
/// claims against the watermarks, so it runs inside one `SharedStore.mutate`
/// (invariant 1); `NotificationService` only applies the plan.
enum PushBannerPolicy {
    /// Which subscription fired. Dispatch is by subscription, never by the
    /// delta: whichever process refreshes first consumes it.
    enum Push: Equatable, Sendable {
        case status, nudge, moment, dateTurns, other

        init(subscriptionID: String?) {
            switch subscriptionID {
            case CloudSync.SubscriptionID.status?: self = .status
            case CloudSync.SubscriptionID.nudge?: self = .nudge
            case CloudSync.SubscriptionID.moment?: self = .moment
            case CloudSync.SubscriptionID.dateTurns?: self = .dateTurns
            default: self = .other
            }
        }

        /// Stamped up front, so every exit carries the banner actions.
        var category: String {
            switch self {
            case .status: NotificationCategory.status
            case .nudge: NotificationCategory.nudge
            case .moment: NotificationCategory.moment
            // Set per banner (`Plan.category`): only "your turn" has actions.
            case .dateTurns, .other: ""
            }
        }

        /// What a banner still in CloudKit's words is about (the fetch failed, ran
        /// out of time or couldn't read): stamped held, so a later refresh rewords
        /// or withdraws it (`BannerUpkeep`). A moment push doesn't name its
        /// moment: withdrawn once nothing is left unannounced (an edit, a
        /// deletion), else the app's sweep replaces it when it posts the moment.
        var unwordedSubject: BannerSubject? {
            switch self {
            case .status: .status
            case .moment: .newMoments
            case .nudge, .dateTurns, .other: nil
            }
        }
    }

    enum Volume: Equatable, Sendable {
        /// As CloudKit sent it.
        case asSent
        /// No sound, `.passive`: the push can't be dropped, but it isn't news.
        case quiet
        /// A banner with no sound that never breaks through Focus: the
        /// receiver's choice (`NotificationPreferences`).
        case silent
        case active
        case timeSensitive
    }

    /// `nil` fields keep what CloudKit sent.
    struct Plan: Equatable, Sendable {
        var title: String?
        var body: String?
        var thread: String?
        var volume: Volume = .asSent
        /// Worded from unencrypted fields alone: stamped under
        /// `NotificationCategory.heldBannerKey` so the app's sweep supersedes it.
        var heldCategory: String?
        /// Nobody to send a heart back to.
        var dropsCategory = false
        /// The moment whose thumbnail or recording the banner attaches.
        var attachment: Moment?
        /// What the banner is about, for `BannerUpkeep` to find it again.
        var subject: BannerSubject?
        /// Adds the default sound: the status subscription was registered silent
        /// and can't change in place. Only once the plan knows it's the partner's
        /// status — an unworded or failed pass may be our own save coming back.
        var sound = false
        /// Replaces the push's category: a date-turn banner's actions.
        var category: String?
        /// Stamped `NotificationCategory.dateTurnKey`: the turn its actions act on.
        var dateTurn: Int?
        /// Stamped `NotificationCategory.heartRunKey`: the run of hearts it's part of.
        var heartRun: Int?
        /// A strong heart: the run's earlier banners go, so one stronger one stands.
        var replacesHeartRun: Int?

        static let unchanged = Plan()
    }

    /// No pairing on this phone — an offline block, a local-only reset — while
    /// the old subscriptions are still registered: whoever wrote it is no one
    /// this phone is linked with any more.
    static var unpaired: Plan {
        Plan(title: AppConfig.appName,
             body: String(localized: "From a shared space you've left."),
             thread: "unlinked",
             volume: .quiet,
             dropsCategory: true)
    }

    /// Claims and words one push. An unclaimed push is never credited to the
    /// partner: it's our own write from another device on this account, the
    /// partner leaving, deletions, or something another process announced —
    /// unless this process couldn't read the delta (a locked phone, one batch
    /// of a large one): then the event is real and unannounced, and keeps
    /// CloudKit's words at full volume.
    static func decide(_ push: Push,
                       result: RefreshResult,
                       reportedAt: Date?,
                       in snapshot: inout Snapshot,
                       now: Date = Date(),
                       me: PairRole? = nil,
                       filterEnabled: Bool = SharedStore.shared.contentFilterEnabled) -> Plan {
        decideRow(push, result: result, reportedAt: reportedAt, in: &snapshot, now: now, me: me,
                  filterEnabled: filterEnabled).plan
    }

    /// Which row of the table a banner came from, for Diagnostics' banner pass.
    enum Row: String, Sendable {
        case momentNews = "new moment", momentHeld = "moment, held", momentRemoved = "moment removed"
        case captionEdited = "caption edited", momentKnown = "moment already known", cleared = "moments cleared"
        case heart = "heart", heartOwn = "own heart", heartRepeat = "heart already announced"
        case statusUpdate = "status", statusRename = "rename", statusHeld = "status, held"
        case statusKnown = "status already known"
        case strongHeart = "really thinking of you"
        case dateTurn = "date turn", dateTurnSettings = "date-turn settings", dateTurnJoin = "date turns on their phone"
        case dateTurnSwitch = "date turns on or off"
        case dateTurnKnown = "date turns already known"
        case otherDevice = "another of our devices", partnerLeft = "partner left", spaceChanged = "space changed"
        case unreadable = "couldn't read", other = "other push"
    }

    /// `decide`, with the row it took.
    static func decideRow(_ push: Push,
                          result: RefreshResult,
                          reportedAt: Date?,
                          in snapshot: inout Snapshot,
                          now: Date = Date(),
                          me: PairRole? = nil,
                          filterEnabled: Bool = SharedStore.shared.contentFilterEnabled) -> (row: Row, plan: Plan) {
        let name = snapshot.partnerName(filterEnabled: filterEnabled)
        let couldNotRead = !result.unreadableRecordNames.isEmpty || result.incomplete
        switch push {
        case .moment:
            if let moment = AnnouncementPolicy.takeOwedMoments(in: &snapshot) {
                // `name` covers records written before the sender set a name.
                return (.momentNews, Plan(title: moment.displaySenderName(fallback: name, filterEnabled: filterEnabled),
                                          body: moment.displayCaption(filterEnabled: filterEnabled)
                                              ?? moment.arrivalSummary,
                                          attachment: moment,
                                          subject: .moment(moment.id)))
            }
            if let body = AnnouncementPolicy.heldMomentBody(kinds: result.heldPartnerMomentKinds) {
                var plan = held(body, category: NotificationCategory.moment, name: name)
                // The newest of a burst: once readable, the banner names it, as a claim would.
                plan.subject = result.heldPartnerMomentIDs.last.map(BannerSubject.moment)
                return (.momentHeld, plan)
            }
            // Announced like the moment was: they took back something you may have seen.
            let removed = AnnouncementPolicy.claimRemovals(in: &snapshot)
            if removed > 0 {
                return (.momentRemoved, Plan(title: name, body: removalBody(count: removed), thread: "moment-removals"))
            }
            // Quiet: the moment was announced when it came. Its subject replaces
            // the banner still showing the old words (`BannerUpkeep`).
            if let edited = result.editedPartnerMoments.last {
                return (.captionEdited, Plan(title: edited.displaySenderName(fallback: name, filterEnabled: filterEnabled),
                                             body: editedCaptionBody(edited, filterEnabled: filterEnabled),
                                             volume: .quiet,
                                             subject: .moment(edited.id)))
            }
            if result.ownMomentEdited {
                return (.otherDevice, own(String(localized: "You edited a caption from another device.")))
            }
            if result.ownRecordsChanged {
                return (.otherDevice, own(String(localized: "You sent something from another device.")))
            }
            if let left = partnerLeft(result, name: name, in: &snapshot) { return (.partnerLeft, left) }
            // Deletions fire the moment subscription too (a fresh start, an
            // unlink): with nothing new from the partner in the delta, say so quietly.
            if result.removedMoments > 0, result.newPartnerMoments.isEmpty, !result.heldPartnerStatus {
                let freshStart = snapshot.freshStart.clearedBefore != nil
                return (.cleared, Plan(title: AppConfig.appName,
                                       body: freshStart
                                           ? String(localized: "Moments were cleared for your fresh start.")
                                           : String(localized: "Moments were removed from your shared space."),
                                       thread: "fresh-start",
                                       volume: .quiet))
            }
            return couldNotRead ? (.unreadable, .unchanged)
                : (.momentKnown, momentAlreadyKnown(result, snapshot, name: name, now: now,
                                                       filterEnabled: filterEnabled))

        case .nudge:
            let count = result.partnerStatus?.nudgeCount ?? snapshot.theirs?.nudgeCount
            let sentAt = result.partnerStatus?.lastNudgeAt ?? snapshot.theirs?.lastNudgeAt
            if let count, AnnouncementPolicy.claimNudgeBanner(count: count, in: &snapshot) {
                let burst = result.partnerStatus.map(\.nudgeBurst) ?? snapshot.theirs?.nudgeBurst
                let run = AnnouncementPolicy.heartRun(count: count, burst: burst, sentAt: sentAt, in: &snapshot)
                let strong = run?.strong == true
                let interruption = AnnouncementPolicy.nudgeInterruption(sentAt: sentAt, run: strong ? run?.identity : nil,
                                                                        in: &snapshot, now: now)
                var plan = heart(name: name, interruption: interruption, strong: strong)
                plan.heartRun = run?.identity
                if strong { plan.replacesHeartRun = run?.identity }
                return (strong ? .strongHeart : .heart, plan)
            }
            // Our tap, never their heart: only our record moved, or nothing new
            // was read (the widget's own refresh took our save before its push
            // came) and the latest heart in the space is ours.
            if !result.partnerNudgeArrived,
               let sentAt = result.ownNudgeSentAt ?? (couldNotRead ? nil : ourLatestHeart(in: snapshot)) {
                return isThisPhones(sentAt, snapshot)
                    ? (.heartOwn, own(String(localized: "Your heart was sent to \(name).")))
                    : (.otherDevice, own(String(localized: "You sent a heart from another device.")))
            }
            if result.ownRecordsChanged {
                return (.otherDevice, own(String(localized: "You sent a heart from another device.")))
            }
            if let left = partnerLeft(result, name: name, in: &snapshot) { return (.partnerLeft, left) }
            // The nudge record wasn't in what this process could read.
            if couldNotRead { return (.unreadable, .unchanged) }
            // No count is no information — a deletion, not a tap — and never a heart.
            guard count != nil else { return (.spaceChanged, spaceChanged) }
            // Already announced by the app or a sibling instance: the words
            // stay, the interruption goes, so it doesn't read as a second tap.
            var plan = heart(name: name, interruption: .init(stale: false, breaksThroughFocus: false))
            plan.volume = .quiet
            return (.heartRepeat, plan)

        case .status:
            var banner: AnnouncementPolicy.StatusBanner?
            // An unreadable status record leaves `partnerStatus` at the *previous*
            // status; claiming that would announce old words as news.
            if let status = result.partnerStatus, !result.heldPartnerStatus {
                banner = AnnouncementPolicy.claimStatusBanner(for: status, in: &snapshot, now: now)
            }
            switch (banner, result.partnerStatus) {
            case (.rename(let previousName)?, let status?):
                let fallback = String(localized: "Your partner")
                let newName = ContentFilter.displayName(status.displayName, fallback: String(localized: "a new name"),
                                                        enabled: filterEnabled)
                // No subject: it's about a name, not words, so status upkeep leaves it be.
                return (.statusRename, Plan(title: ContentFilter.displayName(previousName, fallback: fallback, enabled: filterEnabled),
                                            body: String(localized: "is now going by \(newName)"),
                                            thread: "status-updates",
                                            sound: true))
            case (.update?, let status?):
                return (.statusUpdate, Plan(title: name,
                                            body: statusBody(status, reportedAt: reportedAt,
                                                             sealed: snapshot.partnerStatusSealed,
                                                             filterEnabled: filterEnabled),
                                            thread: "status-updates",
                                            subject: .status,
                                            sound: true))
            default:
                if result.heldPartnerStatus {
                    var plan = held(String(localized: "updated their status"),
                                    category: NotificationCategory.status, name: name)
                    plan.thread = "status-updates"
                    plan.subject = .status
                    plan.sound = true
                    return (.statusHeld, plan)
                }
                if result.ownRecordsChanged {
                    return (.otherDevice, own(String(localized: "You changed your status from another device.")))
                }
                if let left = partnerLeft(result, name: name, in: &snapshot) { return (.partnerLeft, left) }
                return couldNotRead ? (.unreadable, .unchanged)
                    : (.statusKnown, statusAlreadyKnown(snapshot, name: name, reportedAt: reportedAt,
                                                         filterEnabled: filterEnabled))
            }

        case .dateTurns:
            if let left = partnerLeft(result, name: name, in: &snapshot) { return (.partnerLeft, left) }
            if let me, let decided = DateTurnBanner.decide(in: &snapshot, me: me, name: name, now: now) {
                return decided
            }
            if result.ownDatePlanChanged {
                return (.otherDevice, own(String(localized: "You changed date turns from another device.")))
            }
            // Nothing new of theirs, or nothing readable: CloudKit's words stand.
            return couldNotRead ? (.unreadable, .unchanged) : (.dateTurnKnown, .unchanged)

        case .other:
            // Legacy silent push or unknown subscription — the refresh already ran.
            return (.other, .unchanged)
        }
    }

    /// A heart or status push whose pass also filed partner moments: their own
    /// push may never come (APNs keeps one notification per app for an offline
    /// phone), so what's owed is taken here — in the same `mutate` as `decide` —
    /// for the service to announce beside this push's own banner.
    static func carriedMoment(_ push: Push, in snapshot: inout Snapshot) -> Moment? {
        guard push == .nudge || push == .status else { return nil }
        return AnnouncementPolicy.takeOwedMoments(in: &snapshot)
    }

    /// Same rule as every screen: a reported or filtered status shows no words,
    /// and an unopened surprise keeps them for the app.
    static func statusBody(_ status: StatusPayload, reportedAt: Date?, sealed: Bool = false,
                           filterEnabled: Bool) -> String {
        if sealed, status.moderation(reportedAt: reportedAt, sealed: true, filterEnabled: filterEnabled) == .sealed {
            return String(localized: "🎁 has a surprise for you — open \(AppConfig.appName) to see it")
        }
        let shown = status.moderated(reportedAt: reportedAt, filterEnabled: filterEnabled)
        if shown.message != status.message { return String(localized: "updated their status") }
        return shown.message.isEmpty ? shown.emoji : "\(shown.emoji) \(shown.message)"
    }

    /// The service's window is about 30 s from `didReceive`. What the banner's
    /// attachment download may take: the widget deadline at most, and never the
    /// last few seconds — the words must go out either way. `nil`: skip it.
    static let serviceWindow: TimeInterval = 30
    static func attachmentDeadline(elapsed: TimeInterval) -> TimeInterval? {
        let left = serviceWindow - 5 - elapsed
        guard left >= 1 else { return nil }
        return min(AppConfig.widgetDeadline, left)
    }

    // MARK: - The app's own announcements

    /// What `SyncRunner` posts after its claims — only what the user hasn't
    /// been told: a push already on screen claimed it first.
    enum AppAnnouncement: Equatable, Sendable {
        case nudge(sentAt: Date?)
        case moment(Moment)
        case partnerLeft
        case removed(count: Int)
    }

    static func appAnnouncements(_ claims: AnnouncementPolicy.Claims,
                                 result: RefreshResult,
                                 announce: Bool) -> [AppAnnouncement] {
        guard announce else { return [] }
        var posts: [AppAnnouncement] = []
        if claims.partnerLeft { posts.append(.partnerLeft) }
        if claims.nudge { posts.append(.nudge(sentAt: result.partnerStatus?.lastNudgeAt)) }
        if let moment = claims.moment { posts.append(.moment(moment)) }
        if claims.removals > 0 { posts.append(.removed(count: claims.removals)) }
        return posts
    }

    // MARK: - Rows

    /// Nothing new from the partner in what this process read: this phone's own
    /// send coming back, or something already announced. Quiet, never CloudKit's
    /// "sent you something" for our own send. "Sent" needs our record in the
    /// delta — or, with nothing read (another process took it), our newest
    /// moment uploaded, just now, and newer than theirs.
    private static func momentAlreadyKnown(_ result: RefreshResult, _ snapshot: Snapshot,
                                           name: String, now: Date, filterEnabled: Bool) -> Plan {
        let sent = own(String(localized: "Your moment was sent to \(name)."))
        if result.ownMomentSent { return sent }
        if result.ownCaptionEditSent { return own(String(localized: "Your caption edit was sent to \(name).")) }
        let theirs = snapshot.latestPartnerMoment
        if !result.momentsArrived, let ours = snapshot.latestOwnMoment, ours.uploaded,
           ours.sentAt > (theirs?.sentAt ?? .distantPast),
           now.timeIntervalSince(ours.sentAt) <= AppConfig.nudgeEchoWindow {
            return sent
        }
        // Taken by an announcer — its own banner, a burst's, or a reworded held one.
        guard let theirs, snapshot.hasTaken(theirs.id) else { return spaceChanged }
        // With its picture: by subject it replaces the banner that showed it.
        return Plan(title: theirs.displaySenderName(fallback: name, filterEnabled: filterEnabled),
                    body: theirs.displayCaption(filterEnabled: filterEnabled) ?? theirs.arrivalSummary,
                    volume: .quiet,
                    attachment: theirs,
                    subject: .moment(theirs.id))
    }

    /// The status twin: our own save coming back, or their status already announced.
    /// Server save times order the two when both carry them (`claimStatusBanner`).
    private static func statusAlreadyKnown(_ snapshot: Snapshot, name: String, reportedAt: Date?,
                                           filterEnabled: Bool) -> Plan {
        let theirs = snapshot.theirs
        if let mine = snapshot.mine, mine.updatedAt > .distantPast {
            let oursIsNewer: Bool
            if let saved = mine.serverSavedAt, let theirSaved = theirs?.serverSavedAt {
                oursIsNewer = saved > theirSaved
            } else {
                oursIsNewer = mine.updatedAt > (theirs?.updatedAt ?? .distantPast)
            }
            if oursIsNewer { return own(String(localized: "Your status was sent to \(name).")) }
        }
        guard let theirs else { return spaceChanged }
        return Plan(title: name,
                    body: statusBody(theirs, reportedAt: reportedAt, sealed: snapshot.partnerStatusSealed,
                                     filterEnabled: filterEnabled),
                    thread: "status-updates",
                    volume: .quiet,
                    subject: .status)
    }

    private static var spaceChanged: Plan {
        Plan(title: AppConfig.appName, body: String(localized: "Your shared space changed."), volume: .quiet,
             dropsCategory: true)
    }

    private static func held(_ body: String, category: String, name: String) -> Plan {
        Plan(title: name, body: body, heldCategory: category)
    }

    private static func ourLatestHeart(in snapshot: Snapshot) -> Date? {
        guard let ours = snapshot.mine?.lastNudgeAt else { return nil }
        if let theirs = snapshot.theirs?.lastNudgeAt, theirs >= ours { return nil }
        return ours
    }

    /// At or up to `nudgeEchoWindow` before this phone's latest tap: the push of
    /// one of a burst of slow taps lands after the later taps moved the claim.
    private static func isThisPhones(_ sentAt: Date, _ snapshot: Snapshot) -> Bool {
        guard let latest = snapshot.lastNudgeSentAt ?? snapshot.lastNudgeIssuedAt else { return false }
        let gap = latest.wholeSeconds.timeIntervalSince(sentAt.wholeSeconds)
        return gap >= 0 && gap <= AppConfig.nudgeEchoWindow
    }

    static func removalBody(count: Int) -> String {
        count == 1 ? String(localized: "removed a moment") : String(localized: "removed \(count) moments")
    }

    /// Through the moderation helpers like every caption: a filtered one shows no words.
    static func editedCaptionBody(_ moment: Moment, filterEnabled: Bool) -> String {
        guard let shown = moment.moderatedCaption(revealed: false, filterEnabled: filterEnabled) else { return String(localized: "removed a caption") }
        return shown.isPlaceholder ? String(localized: "edited a caption") : String(localized: "edited a caption: \(shown.text)")
    }

    /// Our own doing: nothing of the partner's to reply to or heart back.
    private static func own(_ body: String) -> Plan {
        Plan(title: AppConfig.appName, body: body, volume: .quiet, dropsCategory: true)
    }

    /// Same wording rules as `NotificationManager.postNudge`.
    static func heart(name: String, interruption: AnnouncementPolicy.NudgeInterruption, strong: Bool = false) -> Plan {
        Plan(title: name,
             body: heartBody(stale: interruption.stale, strong: strong),
             thread: NotificationThread.hearts,
             volume: interruption.breaksThroughFocus ? .timeSensitive : .active,
             subject: .hearts)
    }

    static func heartBody(stale: Bool, strong: Bool) -> String {
        if strong { return String(localized: "is really thinking of you ❤️‍🔥") }
        return stale ? String(localized: "sent you a heart earlier ❤️") : String(localized: "sent you a heart ❤️")
    }

    /// The partner unlinked — in this delta, or in one another process already
    /// filed. Every push it fires says so, quietly; the first claims it, so the
    /// app doesn't post it again.
    private static func partnerLeft(_ result: RefreshResult, name: String, in snapshot: inout Snapshot) -> Plan? {
        guard result.partnerLeft || snapshot.partnerHasLeft else { return nil }
        _ = AnnouncementPolicy.claimPartnerLeft(in: &snapshot)
        return Plan(title: name,
                    body: String(localized: "left your shared space"),
                    thread: "partner-left",
                    volume: .quiet,
                    dropsCategory: true)
    }
}
