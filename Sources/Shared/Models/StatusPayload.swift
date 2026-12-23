import Foundation

/// One person's current status. Exactly one of these exists per partner in the
/// shared CloudKit zone.
struct StatusPayload: Codable, Hashable {
    var emoji: String
    var message: String
    /// What this person calls themselves.
    var displayName: String
    var updatedAt: Date

    /// Monotonic counter bumped per nudge; the receiver compares it to the last
    /// count seen, keeping nudge delivery idempotent across duplicate fetches.
    var nudgeCount: Int
    var lastNudgeAt: Date?

    /// Anniversary marker: the receiving device plays a full-screen animation on
    /// first open (see `Snapshot.pendingCelebration`). Rides on the status so a
    /// celebration still renders like any other status.
    var isCelebration: Bool = false
    /// Which animation (`celebration` reads the two together); `nil` on a
    /// celebration from a build before styles means confetti.
    var celebrationStyle: CelebrationStyle?

    /// Local only, never on the record: when these *words* began, if a rename
    /// has since restamped `updatedAt`. `nil` means the words are as new as the
    /// stamp. Reports, celebrations, receipts and history key on `wordsAt`.
    var wordsSince: Date?

    /// Local only: the record's server save time, whole seconds. Orders the
    /// partner's copies (`RefreshDelta`), since `updatedAt` is their phone's clock.
    var serverSavedAt: Date?

    /// The latest heart's place in its run (`Nudge.burst`, 0–50), only when its
    /// `burstAt` matched its `sentAt` — a stale place left by an older save is `nil`.
    var nudgeBurst: Int?

    private enum CodingKeys: String, CodingKey {
        case emoji, message, displayName, updatedAt, nudgeCount, lastNudgeAt
        case isCelebration, celebrationStyle, wordsSince, serverSavedAt, nudgeBurst
    }

    init(emoji: String,
         message: String,
         displayName: String,
         updatedAt: Date,
         nudgeCount: Int,
         lastNudgeAt: Date?,
         isCelebration: Bool = false,
         celebrationStyle: CelebrationStyle? = nil) {
        self.emoji = emoji
        self.message = message
        self.displayName = displayName
        self.updatedAt = updatedAt
        self.nudgeCount = nudgeCount
        self.lastNudgeAt = lastNudgeAt
        self.isCelebration = isCelebration
        self.celebrationStyle = celebrationStyle
    }

    /// Hand-written: synthesised decoding errors on missing keys, so a payload
    /// from an older build would fail and take the whole cached snapshot down.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        emoji = try container.decodeIfPresent(String.self, forKey: .emoji) ?? "💭"
        message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
        nudgeCount = try container.decodeIfPresent(Int.self, forKey: .nudgeCount) ?? 0
        lastNudgeAt = try container.decodeIfPresent(Date.self, forKey: .lastNudgeAt)
        isCelebration = try container.decodeIfPresent(Bool.self, forKey: .isCelebration) ?? false
        // A style from a newer build reads as plain confetti, not a broken snapshot.
        celebrationStyle = try? container.decodeIfPresent(CelebrationStyle.self, forKey: .celebrationStyle)
        // Absent for pre-field payloads: their words date from `updatedAt`.
        wordsSince = try container.decodeIfPresent(Date.self, forKey: .wordsSince)
        serverSavedAt = try container.decodeIfPresent(Date.self, forKey: .serverSavedAt)
        nudgeBurst = try? container.decodeIfPresent(Int.self, forKey: .nudgeBurst)
    }

    /// When the words shown were set — `updatedAt` minus any later renames.
    var wordsAt: Date { wordsSince ?? updatedAt }

    /// Same status, whatever the name on it: a rename changes neither.
    func sameWords(as other: StatusPayload) -> Bool {
        emoji == other.emoji && message == other.message && celebration == other.celebration
    }

    static let placeholder = StatusPayload(
        emoji: "💭",
        message: "no status yet",
        displayName: "Partner",
        updatedAt: .distantPast,
        nudgeCount: 0,
        lastNudgeAt: nil
    )

    /// A new status's (or rename's) `updatedAt`: now in whole seconds, but always
    /// after `previous` — within `statusStampLeeway`, the window `StatusSavePolicy`
    /// lets a newer server copy win in (another of our devices, its clock ahead).
    /// Further ahead is a clock change it would otherwise drag every stamp behind.
    static func nextStamp(after previous: Date?, now: Date = Date()) -> Date {
        let stamp = now.wholeSeconds
        guard let previous, previous >= stamp,
              previous.timeIntervalSince(stamp) <= AppConfig.statusStampLeeway else { return stamp }
        return previous.addingTimeInterval(1)
    }

    static func initial(displayName: String) -> StatusPayload {
        StatusPayload(
            emoji: "👋",
            message: "just joined",
            displayName: displayName,
            // Whole seconds, like every persisted date (invariant 14).
            updatedAt: Date().wholeSeconds,
            nudgeCount: 0,
            lastNudgeAt: nil
        )
    }
}

/// Which side of the pair this device is; the role decides the record names each
/// device writes, so neither phone needs the other's CloudKit user ID.
enum PairRole: String, Codable {
    case owner
    case participant

    var statusRecordName: String {
        switch self {
        case .owner: return "status-owner"
        case .participant: return "status-participant"
        }
    }

    /// Nudges are their own record type so a nudge can carry a visible push while
    /// a status change stays silent — `CKDatabaseSubscription` filters by type.
    var nudgeRecordName: String {
        switch self {
        case .owner: return "nudge-owner"
        case .participant: return "nudge-participant"
        }
    }

    /// One read-receipt record per side, carrying that side's seen-map.
    var receiptRecordName: String {
        switch self {
        case .owner: return "receipt-owner"
        case .participant: return "receipt-participant"
        }
    }

    /// One `FreshStart` record per side — see `FreshStartPolicy`.
    var freshStartRecordName: String {
        switch self {
        case .owner: return "freshstart-owner"
        case .participant: return "freshstart-participant"
        }
    }

    /// Moment records are `moment-<role>-<uuid>`; the role in the name tells a
    /// device's own sends from its partner's without an extra field.
    var momentRecordPrefix: String { "moment-\(rawValue)-" }

    func momentRecordName(id: String) -> String { momentRecordPrefix + id }

    /// The moment id back out of a record name, or `nil` if it isn't ours.
    func momentID(fromRecordName name: String) -> String? {
        name.hasPrefix(momentRecordPrefix)
            ? String(name.dropFirst(momentRecordPrefix.count))
            : nil
    }

    /// One `StatusLog` record per status change, `statuslog-<role>-<seconds>`.
    /// Named by the status's whole-second `wordsAt`, so a republish of the
    /// same status overwrites rather than duplicates.
    var statusLogRecordPrefix: String { "statuslog-\(rawValue)-" }

    func statusLogRecordName(at date: Date) -> String {
        statusLogRecordPrefix + String(Int(date.timeIntervalSince1970.rounded(.down)))
    }

    /// The status timestamp back out of a log record name, or `nil` if it isn't ours.
    func statusLogDate(fromRecordName name: String) -> Date? {
        // `TimeInterval("inf")` parses; a non-finite date traps in `Int(...)` later.
        guard name.hasPrefix(statusLogRecordPrefix),
              let seconds = TimeInterval(name.dropFirst(statusLogRecordPrefix.count)),
              seconds.isFinite else {
            return nil
        }
        return Date(timeIntervalSince1970: seconds)
    }

    /// One `DatePlan` record per side: its date-turn settings, "I'm in" and closed turns.
    var datePlanRecordName: String { "dateplan-\(rawValue)" }

    /// One `Dates` record per side (the special days it added, changed or removed).
    var datesRecordName: String { "dates-\(rawValue)" }

    /// One `Jar` record per side: which of the partner's notes this side opened.
    var jarRecordName: String { "jar-\(rawValue)" }

    /// `JarNote` records are `jarnote-<role>-<uuid>`, written only by their author.
    var jarNoteRecordPrefix: String { "jarnote-\(rawValue)-" }

    func jarNoteRecordName(id: String) -> String { jarNoteRecordPrefix + id }

    /// The note id back out of a record name, or `nil` if it isn't this side's.
    func jarNoteID(fromRecordName name: String) -> String? {
        guard name.hasPrefix(jarNoteRecordPrefix) else { return nil }
        let id = String(name.dropFirst(jarNoteRecordPrefix.count))
        return CloudSync.isSafeMomentID(id) ? id : nil
    }

    var other: PairRole {
        self == .owner ? .participant : .owner
    }
}

/// Persisted once the pair is established; tells `CloudSync` which database
/// and zone to talk to.
struct PairingInfo: Codable, Hashable {
    var role: PairRole
    var zoneName: String
    /// `CKCurrentUserDefaultName` for the owner, otherwise the owner's CloudKit
    /// user record name taken from the accepted share metadata.
    var zoneOwnerName: String
    var pairedAt: Date
    /// iCloud user record name at pairing time, so "zone not found" can tell
    /// partner-unlinked from switched-account. `nil` on pairings made before
    /// this field existed (optional, so those still decode).
    var userRecordName: String?

    init(role: PairRole,
         zoneName: String,
         zoneOwnerName: String,
         pairedAt: Date,
         userRecordName: String? = nil) {
        self.role = role
        self.zoneName = zoneName
        self.zoneOwnerName = zoneOwnerName
        self.pairedAt = pairedAt
        self.userRecordName = userRecordName
    }

    /// The same shared space — what a mid-refresh guard should compare, since
    /// `pairedAt` differs between an in-memory value and its decoded copy.
    func sameZone(as other: PairingInfo) -> Bool {
        role == other.role && zoneName == other.zoneName && zoneOwnerName == other.zoneOwnerName
    }

    /// By hand (invariant 5): a field this build can't read must not make the
    /// pairing `nil` — the app would look unlinked. Only what names the zone is
    /// required; the encoder is synthesized (same keys, optionals omitted).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        role = try container.decode(PairRole.self, forKey: .role)
        zoneName = try container.decode(String.self, forKey: .zoneName)
        zoneOwnerName = try container.decode(String.self, forKey: .zoneOwnerName)
        pairedAt = (try? container.decodeIfPresent(Date.self, forKey: .pairedAt)) ?? .distantPast
        userRecordName = try? container.decodeIfPresent(String.self, forKey: .userRecordName)
    }
}

/// A read receipt for a status: which version (`statusUpdatedAt`, the
/// status's whole-second `wordsAt`) was on screen, and when.
struct StatusSeen: Codable, Hashable, Sendable {
    /// The status's `wordsAt`; a receipt from an older build may carry its
    /// `updatedAt`, which `Snapshot.myStatusSeenAt` still accepts.
    var statusUpdatedAt: Date
    var seenAt: Date

    init(statusUpdatedAt: Date, seenAt: Date) {
        // Whole seconds on both, like every persisted date — see `StatusHistoryEntry.at`.
        self.statusUpdatedAt = statusUpdatedAt.wholeSeconds
        self.seenAt = seenAt.wholeSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case statusUpdatedAt, seenAt
    }

    /// Hand-written (invariant 5): it rides in two snapshot fields.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        statusUpdatedAt = try container.decode(Date.self, forKey: .statusUpdatedAt)
        seenAt = try container.decodeIfPresent(Date.self, forKey: .seenAt) ?? statusUpdatedAt
    }
}

/// Everything the widget needs, cached in the App Group so it can render
/// instantly and without network.
struct Snapshot: Codable, Hashable {
    var mine: StatusPayload?
    var theirs: StatusPayload?
    var isPaired = false
    var lastSyncedAt: Date?

    /// Highest `nudgeCount` already surfaced as a notification on this device.
    var lastSeenPartnerNudgeCount = 0
    /// When this device last *sent* a nudge, for cooldown enforcement.
    var lastNudgeSentAt: Date?
    /// When a nudge last failed, so the lock-screen heart can show it (the widget
    /// intent can't show an alert). Cleared on the next claim or success.
    var lastNudgeFailedAt: Date?
    /// When this device's last nudge was handed to iCloud: from there it lands
    /// on its own, so a deadline after it isn't a failure, and the heart shows
    /// ✓ for `nudgeSentNotice` from then rather than from the tap.
    var lastNudgeIssuedAt: Date?

    /// Whether `mine` has reached CloudKit; stays `false` offline and is
    /// republished on the next refresh — the status twin of `Moment.uploaded`.
    var myStatusPublished: Bool = true
    /// `wordsAt` of the own status whose `StatusLog` record is confirmed saved,
    /// so a republish logs exactly when that record is missing (invariant 16).
    var myStatusLoggedAt: Date?

    /// Only the newest in each direction; the full history lives in `MomentIndex`
    /// so widget renders stay small.
    var latestPartnerMoment: Moment?
    var latestOwnMoment: Moment?
    /// The partner moment the last moment banner was about (not the same as
    /// `Moment.seen`): a push that brings nothing new repeats it quietly.
    var lastNotifiedMomentID: String?
    /// Moments an announcer took (`owedMoments`), newest first, bounded: two
    /// passes can fold one delta at once, and the second must not owe again
    /// what the first already announced.
    var notifiedMomentIDs: [String] = []
    /// Partner moments that are news and no banner has announced yet, oldest
    /// first: filed by whichever process folds the delta (`RefreshDelta`), taken
    /// whole by whoever announces (`AnnouncementPolicy.takeOwedMoments`) — a
    /// burst is one banner. The copies carry the words a banner needs, so no
    /// announcer reads the index. Seen in the app, reported or deleted: dropped.
    var owedMoments: [Moment] = []
    /// The newest server save time a complete fetch has read: on a fetch without
    /// a token, only a moment the server created after it is news. The server's
    /// clock, never the partner's. `nil` (a new pairing, a reinstall): nothing is.
    var newsAfter: Date?

    /// Newest partner photo/doodle, ignoring voice memos. The widget draws this
    /// rather than `latestPartnerMoment` so a memo doesn't blank out the picture.
    var latestPartnerVisualMoment: Moment?
    /// Local only: pictures this phone took off the photo widget, newest first —
    /// cleared by the next picture to arrive (`WidgetPicture`).
    var widgetHiddenMomentIDs: [String] = []
    /// Starred pictures, either side's, oldest star first — the photo widget's
    /// Favourites setting draws one a day. Derived from the index, local only.
    var widgetFavourites: [Moment] = []
    /// Partner moments they deleted soon after sending, not yet announced: filed
    /// by whichever process folds the delta, claimed by the NSE or the app
    /// (`AnnouncementPolicy.claimRemovals`). The widget never announces.
    var removalNotices: [String] = []
    /// Partner voice memos not yet listened to. Derived from the index so it can
    /// be recomputed — see `SharedStore.refreshDerived`.
    var unheardVoiceMemoCount: Int = 0

    /// `updatedAt` of the last partner celebration this device has played.
    /// Stored so it survives relaunch; timestamp compare keeps it idempotent.
    var lastCelebratedAt: Date?

    /// `updatedAt` of the partner status last written onto a push banner by the
    /// notification extension — the status twin of `lastSeenPartnerNudgeCount`.
    /// Needed because the widget often consumes the change-token delta first.
    var lastAnnouncedPartnerStatusAt: Date?
    /// The words that banner carried, so the next push can tell a rename (same
    /// words, new name) from a new status whichever process consumed the delta.
    var lastAnnouncedPartnerStatus: StatusPayload?

    /// Whether this device's read-receipt record is behind its local seen-state.
    /// Set by `markSeen`, the status receipt, the Settings toggle, a launch after
    /// an unsettled write and a finished fresh start; claimed (cleared) before the
    /// publish and set again if it fails, so a change mid-flight is flushed too.
    var receiptsDirty: Bool = false
    /// A receipt write may have landed in an order this device can't vouch for:
    /// one in flight when the app last died, or one abandoned (a deadline, a
    /// failure) that can still land over a later one. The next launch re-sends
    /// (`rearmUnsettledReceipts`). True until a write is confirmed this pairing.
    var receiptsUnsettled: Bool = true

    /// The partner status this device has had on screen — what the receipt
    /// publishes as a status read receipt. Only ever moves forward.
    var partnerStatusSeen: StatusSeen?
    /// The partner's receipt for *our* status. Meaningful only while its
    /// `statusUpdatedAt` still matches `mine.updatedAt` or `mine.wordsAt` —
    /// see `myStatusSeenAt`.
    var myStatusSeenByPartner: StatusSeen?

    /// When the two of them began — the owner sets it, the `Anniversary`
    /// record carries it over. `nil` until they do.
    var anniversary: Anniversary?
    /// Owner side: whether `anniversary` has reached CloudKit — the twin of
    /// `myStatusPublished`, republished on the next refresh.
    var anniversaryPublished: Bool = true
    /// Owner side: when the date was last edited here — the `Anniversary`
    /// record's stamp, so a late save never overwrites a newer edit.
    var anniversaryEditedAt: Date?
    /// Owner side: a delete of the date that timed out unconfirmed and may still
    /// land. Seen landing over a newer date, that date goes back up (`RefreshDelta`).
    var anniversaryDeleteInFlightSince: Date?

    /// The participant asking the owner for the date: when they last asked, as
    /// the `AnniversaryRequest` record carries it. Participant side it's the
    /// local copy awaiting publish; owner side it's what arrived. `nil` = never.
    var anniversaryRequestedAt: Date?
    /// Participant side: whether the request has reached CloudKit — same
    /// republish-on-refresh shape as `anniversaryPublished`.
    var anniversaryRequestPublished: Bool = true
    /// Owner side: the request this device has already answered or waved away,
    /// so the prompt shows once per ask.
    var anniversaryRequestDismissedAt: Date?

    /// Clearing the shared history, both agreeing — see `FreshStartPolicy`.
    /// Its `clearedBefore` keeps cleared history out of every later delta.
    var freshStart = FreshStart()

    /// Server creation time of the partner's nudge record, whole seconds. A
    /// different one is a new counter (they unlinked and rejoined), restarting at 1.
    var partnerNudgeCreatedAt: Date?
    /// Local only: when this device saw the partner's status record deleted —
    /// how a participant unlinks — and the name they went by then. Cleared if
    /// their status comes back (`RefreshDelta.fold`).
    var partnerLeftAt: Date?
    var partnerLeftName: String?
    /// A banner has said they left — the NSE's or the app's, whichever first.
    var partnerLeftAnnounced = false

    // Date turns (`DatePlanPolicy`).
    /// Our `DatePlan` record as the server last had it; the local view adds `datePlanPending`.
    var datePlanMine: DatePlanSide?
    var datePlanTheirs: DatePlanSide?
    /// Changes not yet carried by a confirmed save, oldest first; settled by id.
    var datePlanPending: [DatePlanOperation] = []
    /// The settings in force this build last understood: a newer build's copy
    /// keeps turns and reminders running on these.
    var datePlanUnderstood: DateTurnSettings?
    /// This phone's "Push to next week": the turn-week pushed. Never written to the zone.
    var dateTurnPushedWeek: TurnWeek?
    /// The turn sheet opened by itself for this turn-week (once per turn-week).
    var dateTurnScreenShown: TurnWeek?
    /// "It's your week" was said for this turn-week — the push's, or the app's catch-up.
    var dateTurnAnnounced: TurnWeek?
    /// What the scheduled reminders cover, so the catch-up knows one rang in time.
    var dateTurnRemindersScheduled: DateTurnCoverage?
    /// The partner's highest closed turn a banner has handled.
    var lastSeenPartnerDateTurn: Int?
    /// The partner's settings `rev` a banner has handled.
    var lastSeenPartnerDatePlanRev: Int?
    /// The partner's latest on/off flip; its `rev` once a banner said it, and once Home's notice was dismissed.
    var dateTurnSwitch: DateTurnSwitch?
    var dateTurnSwitchAnnounced: Int?
    var dateTurnSwitchDismissed: Int?
    /// The partner's `joinedAt` a banner (or the open app) has handled.
    var partnerDateTurnsJoinSeen: Date?
    /// The partner first wrote a record type only a newer build reads (`HomeNotice.partnerNewer`).
    var partnerUsesNewerSince: Date?
    /// Home's "using something newer" notice was waved away; it doesn't come back.
    var partnerNewerNoticeDismissed = false

    // Special days (`SpecialDaysPolicy`): the same shape as the date plan's.
    /// Our `Dates` record as the server last had it; the local view adds `specialDaysPending`.
    var specialDaysMine: SpecialDaysSide?
    var specialDaysTheirs: SpecialDaysSide?
    var specialDaysPending: [SpecialDayOperation] = []

    /// The last heart run honoured (`AnnouncementPolicy.heartRun`): its identity and the heart's time.
    var lastHonouredHeartRun: HeartRun?
    /// The run that last broke through Focus: each may, once.
    var lastBreakthroughHeartRun: Int?

    static let empty = Snapshot()

    init() {}

    /// Every stored property has one (`SnapshotCodableTests` checks).
    enum CodingKeys: String, CodingKey, CaseIterable {
        case mine, theirs, isPaired, lastSyncedAt, lastSeenPartnerNudgeCount
        case lastNudgeSentAt, latestPartnerMoment, latestOwnMoment
        case lastNotifiedMomentID, latestPartnerVisualMoment, widgetFavourites, unheardVoiceMemoCount
        case lastCelebratedAt, notifiedMomentIDs, owedMoments
        case lastNudgeFailedAt, lastNudgeIssuedAt, myStatusPublished
        case lastAnnouncedPartnerStatusAt
        case receiptsDirty, receiptsUnsettled
        case partnerStatusSeen, myStatusSeenByPartner
        case anniversary, anniversaryPublished, anniversaryEditedAt, anniversaryDeleteInFlightSince
        case lastAnnouncedPartnerStatus
        case anniversaryRequestedAt, anniversaryRequestPublished, anniversaryRequestDismissedAt
        case newsAfter
        case specialDaysMine, specialDaysTheirs, specialDaysPending
        case myStatusLoggedAt
        case freshStart
        case partnerNudgeCreatedAt
        case partnerLeftAt, partnerLeftName, partnerLeftAnnounced
        case widgetHiddenMomentIDs, removalNotices
        case datePlanMine, datePlanTheirs, datePlanPending, datePlanUnderstood
        case dateTurnPushedWeek, dateTurnScreenShown, dateTurnAnnounced, dateTurnRemindersScheduled
        case lastSeenPartnerDateTurn, lastSeenPartnerDatePlanRev
        case dateTurnSwitch, dateTurnSwitchAnnounced, dateTurnSwitchDismissed, partnerDateTurnsJoinSeen
        case partnerUsesNewerSince, partnerNewerNoticeDismissed
        case lastHonouredHeartRun, lastBreakthroughHeartRun
    }

    /// Hand-written: synthesised `Codable` errors on missing keys, so a snapshot
    /// from an earlier build would reset the widget to blank. Every field falls back.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Field by field, `try?`: one unreadable value (a crafted date from the
        // zone, a type from a newer build) costs that field, never the whole
        // snapshot and every watermark with it.
        func value<T: Decodable>(_ type: T.Type, _ key: CodingKeys) -> T? {
            (try? container.decodeIfPresent(type, forKey: key)) ?? nil
        }
        mine = value(StatusPayload.self, .mine)
        theirs = value(StatusPayload.self, .theirs)
        isPaired = value(Bool.self, .isPaired) ?? false
        lastSyncedAt = value(Date.self, .lastSyncedAt)
        lastSeenPartnerNudgeCount = value(Int.self, .lastSeenPartnerNudgeCount) ?? 0
        lastNudgeSentAt = value(Date.self, .lastNudgeSentAt)
        latestPartnerMoment = value(Moment.self, .latestPartnerMoment)
        latestOwnMoment = value(Moment.self, .latestOwnMoment)
        lastNotifiedMomentID = value(String.self, .lastNotifiedMomentID)
        // Absent key = legacy snapshot; explicit null = the only picture was
        // deleted, which the fallback below would bring back.
        if container.contains(.latestPartnerVisualMoment) {
            latestPartnerVisualMoment = value(Moment.self, .latestPartnerVisualMoment)
        } else {
            // Legacy fallback: pre-voice-memo, every moment was a picture.
            latestPartnerVisualMoment = latestPartnerMoment.flatMap { $0.isVoice ? nil : $0 }
        }
        widgetFavourites = value([Moment].self, .widgetFavourites) ?? []
        unheardVoiceMemoCount = value(Int.self, .unheardVoiceMemoCount) ?? 0
        lastCelebratedAt = value(Date.self, .lastCelebratedAt)
        notifiedMomentIDs = value([String].self, .notifiedMomentIDs) ?? []
        owedMoments = value(LossyArray<Moment>.self, .owedMoments)?.elements ?? []
        lastNudgeFailedAt = value(Date.self, .lastNudgeFailedAt)
        lastNudgeIssuedAt = value(Date.self, .lastNudgeIssuedAt)
        // Assume published for pre-field snapshots to avoid re-pushing an old status.
        myStatusPublished = value(Bool.self, .myStatusPublished) ?? true
        lastAnnouncedPartnerStatusAt = value(Date.self, .lastAnnouncedPartnerStatusAt)
        receiptsDirty = value(Bool.self, .receiptsDirty) ?? false
        // Pre-field: the old build re-sent every launch; one more does no harm.
        receiptsUnsettled = value(Bool.self, .receiptsUnsettled) ?? true
        partnerStatusSeen = value(StatusSeen.self, .partnerStatusSeen)
        myStatusSeenByPartner = value(StatusSeen.self, .myStatusSeenByPartner)
        anniversary = value(Anniversary.self, .anniversary)
        anniversaryPublished = value(Bool.self, .anniversaryPublished) ?? true
        anniversaryEditedAt = value(Date.self, .anniversaryEditedAt)
        anniversaryDeleteInFlightSince = value(Date.self, .anniversaryDeleteInFlightSince)
        lastAnnouncedPartnerStatus = value(StatusPayload.self, .lastAnnouncedPartnerStatus)
        // Pre-field: a published status was logged by the old build (or was a
        // rename it deliberately didn't log) — either way, don't log it again.
        // Unpublished, it's still owed, and the republish logs it.
        // A written null means "owed" (a first status whose log didn't land).
        myStatusLoggedAt = container.contains(.myStatusLoggedAt)
            ? value(Date.self, .myStatusLoggedAt)
            : (myStatusPublished ? mine?.wordsAt : nil)
        anniversaryRequestedAt = value(Date.self, .anniversaryRequestedAt)
        anniversaryRequestPublished = value(Bool.self, .anniversaryRequestPublished) ?? true
        anniversaryRequestDismissedAt = value(Date.self, .anniversaryRequestDismissedAt)
        // Pre-field: the last complete sync, on this phone's clock — close enough
        // for the one full resync that might come before the next complete fetch.
        newsAfter = container.contains(.newsAfter) ? value(Date.self, .newsAfter) : lastSyncedAt
        freshStart = value(FreshStart.self, .freshStart) ?? FreshStart()
        partnerNudgeCreatedAt = value(Date.self, .partnerNudgeCreatedAt)
        partnerLeftAt = value(Date.self, .partnerLeftAt)
        partnerLeftName = value(String.self, .partnerLeftName)
        partnerLeftAnnounced = value(Bool.self, .partnerLeftAnnounced) ?? false
        widgetHiddenMomentIDs = value([String].self, .widgetHiddenMomentIDs) ?? []
        removalNotices = value([String].self, .removalNotices) ?? []
        datePlanMine = value(DatePlanSide.self, .datePlanMine)
        datePlanTheirs = value(DatePlanSide.self, .datePlanTheirs)
        datePlanPending = value(LossyArray<DatePlanOperation>.self, .datePlanPending)?.elements ?? []
        datePlanUnderstood = value(DateTurnSettings.self, .datePlanUnderstood)
        dateTurnPushedWeek = value(TurnWeek.self, .dateTurnPushedWeek)
        dateTurnScreenShown = value(TurnWeek.self, .dateTurnScreenShown)
        dateTurnAnnounced = value(TurnWeek.self, .dateTurnAnnounced)
        dateTurnRemindersScheduled = value(DateTurnCoverage.self, .dateTurnRemindersScheduled)
        lastSeenPartnerDateTurn = value(Int.self, .lastSeenPartnerDateTurn)
        lastSeenPartnerDatePlanRev = value(Int.self, .lastSeenPartnerDatePlanRev)
        dateTurnSwitch = value(DateTurnSwitch.self, .dateTurnSwitch)
        dateTurnSwitchAnnounced = value(Int.self, .dateTurnSwitchAnnounced)
        dateTurnSwitchDismissed = value(Int.self, .dateTurnSwitchDismissed)
        partnerDateTurnsJoinSeen = value(Date.self, .partnerDateTurnsJoinSeen)
        partnerUsesNewerSince = value(Date.self, .partnerUsesNewerSince)
        partnerNewerNoticeDismissed = value(Bool.self, .partnerNewerNoticeDismissed) ?? false
        specialDaysMine = value(SpecialDaysSide.self, .specialDaysMine)
        specialDaysTheirs = value(SpecialDaysSide.self, .specialDaysTheirs)
        specialDaysPending = value(LossyArray<SpecialDayOperation>.self, .specialDaysPending)?.elements ?? []
        lastHonouredHeartRun = value(HeartRun.self, .lastHonouredHeartRun)
        lastBreakthroughHeartRun = value(Int.self, .lastBreakthroughHeartRun)
    }

    /// Hand-written: `latestPartnerVisualMoment`'s nil must be written as an
    /// explicit null — see the decoder above.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(mine, forKey: .mine)
        try container.encodeIfPresent(theirs, forKey: .theirs)
        try container.encode(isPaired, forKey: .isPaired)
        try container.encodeIfPresent(lastSyncedAt, forKey: .lastSyncedAt)
        try container.encode(lastSeenPartnerNudgeCount, forKey: .lastSeenPartnerNudgeCount)
        try container.encodeIfPresent(lastNudgeSentAt, forKey: .lastNudgeSentAt)
        try container.encodeIfPresent(latestPartnerMoment, forKey: .latestPartnerMoment)
        try container.encodeIfPresent(latestOwnMoment, forKey: .latestOwnMoment)
        try container.encodeIfPresent(lastNotifiedMomentID, forKey: .lastNotifiedMomentID)
        if !widgetFavourites.isEmpty { try container.encode(widgetFavourites, forKey: .widgetFavourites) }
        if let latestPartnerVisualMoment {
            try container.encode(latestPartnerVisualMoment, forKey: .latestPartnerVisualMoment)
        } else {
            try container.encodeNil(forKey: .latestPartnerVisualMoment)
        }
        try container.encode(unheardVoiceMemoCount, forKey: .unheardVoiceMemoCount)
        try container.encodeIfPresent(lastCelebratedAt, forKey: .lastCelebratedAt)
        try container.encode(notifiedMomentIDs, forKey: .notifiedMomentIDs)
        try container.encode(owedMoments, forKey: .owedMoments)
        try container.encodeIfPresent(lastNudgeFailedAt, forKey: .lastNudgeFailedAt)
        try container.encodeIfPresent(lastNudgeIssuedAt, forKey: .lastNudgeIssuedAt)
        try container.encode(myStatusPublished, forKey: .myStatusPublished)
        try container.encodeIfPresent(lastAnnouncedPartnerStatusAt,
                                      forKey: .lastAnnouncedPartnerStatusAt)
        try container.encode(receiptsDirty, forKey: .receiptsDirty)
        try container.encode(receiptsUnsettled, forKey: .receiptsUnsettled)
        try container.encodeIfPresent(partnerStatusSeen, forKey: .partnerStatusSeen)
        try container.encodeIfPresent(myStatusSeenByPartner, forKey: .myStatusSeenByPartner)
        try container.encodeIfPresent(anniversary, forKey: .anniversary)
        try container.encode(anniversaryPublished, forKey: .anniversaryPublished)
        try container.encodeIfPresent(anniversaryEditedAt, forKey: .anniversaryEditedAt)
        try container.encodeIfPresent(anniversaryDeleteInFlightSince, forKey: .anniversaryDeleteInFlightSince)
        try container.encodeIfPresent(lastAnnouncedPartnerStatus, forKey: .lastAnnouncedPartnerStatus)
        try container.encodeIfPresent(anniversaryRequestedAt, forKey: .anniversaryRequestedAt)
        try container.encode(anniversaryRequestPublished, forKey: .anniversaryRequestPublished)
        try container.encodeIfPresent(anniversaryRequestDismissedAt, forKey: .anniversaryRequestDismissedAt)
        // Always written, null included: an absent key is the pre-field upgrade, seeded at decode.
        try container.encode(newsAfter, forKey: .newsAfter)
        // Always written, null included: only a missing key is the pre-field upgrade.
        if let myStatusLoggedAt {
            try container.encode(myStatusLoggedAt, forKey: .myStatusLoggedAt)
        } else {
            try container.encodeNil(forKey: .myStatusLoggedAt)
        }
        try container.encode(freshStart, forKey: .freshStart)
        try container.encodeIfPresent(partnerNudgeCreatedAt, forKey: .partnerNudgeCreatedAt)
        try container.encodeIfPresent(partnerLeftAt, forKey: .partnerLeftAt)
        try container.encodeIfPresent(partnerLeftName, forKey: .partnerLeftName)
        try container.encode(partnerLeftAnnounced, forKey: .partnerLeftAnnounced)
        try container.encode(widgetHiddenMomentIDs, forKey: .widgetHiddenMomentIDs)
        try container.encode(removalNotices, forKey: .removalNotices)
        try container.encodeIfPresent(datePlanMine, forKey: .datePlanMine)
        try container.encodeIfPresent(datePlanTheirs, forKey: .datePlanTheirs)
        try container.encode(datePlanPending, forKey: .datePlanPending)
        try container.encodeIfPresent(datePlanUnderstood, forKey: .datePlanUnderstood)
        try container.encodeIfPresent(dateTurnPushedWeek, forKey: .dateTurnPushedWeek)
        try container.encodeIfPresent(dateTurnScreenShown, forKey: .dateTurnScreenShown)
        try container.encodeIfPresent(dateTurnAnnounced, forKey: .dateTurnAnnounced)
        try container.encodeIfPresent(dateTurnRemindersScheduled, forKey: .dateTurnRemindersScheduled)
        try container.encodeIfPresent(lastSeenPartnerDateTurn, forKey: .lastSeenPartnerDateTurn)
        try container.encodeIfPresent(lastSeenPartnerDatePlanRev, forKey: .lastSeenPartnerDatePlanRev)
        try container.encodeIfPresent(dateTurnSwitch, forKey: .dateTurnSwitch)
        try container.encodeIfPresent(dateTurnSwitchAnnounced, forKey: .dateTurnSwitchAnnounced)
        try container.encodeIfPresent(dateTurnSwitchDismissed, forKey: .dateTurnSwitchDismissed)
        try container.encodeIfPresent(partnerDateTurnsJoinSeen, forKey: .partnerDateTurnsJoinSeen)
        try container.encodeIfPresent(partnerUsesNewerSince, forKey: .partnerUsesNewerSince)
        try container.encode(partnerNewerNoticeDismissed, forKey: .partnerNewerNoticeDismissed)
        try container.encodeIfPresent(specialDaysMine, forKey: .specialDaysMine)
        try container.encodeIfPresent(specialDaysTheirs, forKey: .specialDaysTheirs)
        try container.encode(specialDaysPending, forKey: .specialDaysPending)
        try container.encodeIfPresent(lastHonouredHeartRun, forKey: .lastHonouredHeartRun)
        try container.encodeIfPresent(lastBreakthroughHeartRun, forKey: .lastBreakthroughHeartRun)
    }

    /// Most owed moments kept: a burst is one banner, and a tampered zone can't grow it.
    static let owedMomentLimit = 50

    /// Files moments as owed a banner, and refreshes the words of any already
    /// owed (a caption edited before it was announced).
    mutating func owe(_ news: [Moment], refreshing delivered: [Moment] = []) {
        for moment in delivered {
            if let index = owedMoments.firstIndex(where: { $0.id == moment.id }) { owedMoments[index] = moment }
        }
        for moment in news where !owedMoments.contains(where: { $0.id == moment.id })
                                 && !hasTaken(moment.id) {
            owedMoments.append(moment)
        }
        if owedMoments.count > Self.owedMomentLimit {
            owedMoments.removeFirst(owedMoments.count - Self.owedMomentLimit)
        }
    }

    /// An announcer took it already: a concurrent pass re-folding the same delta owes nothing.
    func hasTaken(_ momentID: String) -> Bool {
        lastNotifiedMomentID == momentID || notifiedMomentIDs.contains(momentID)
    }

    /// Records moments as taken, newest first, bounded like the owed list.
    mutating func recordTaken(_ ids: [String]) {
        for id in ids where !notifiedMomentIDs.contains(id) { notifiedMomentIDs.insert(id, at: 0) }
        if notifiedMomentIDs.count > Self.owedMomentLimit {
            notifiedMomentIDs.removeLast(notifiedMomentIDs.count - Self.owedMomentLimit)
        }
    }

    /// No banner is owed for these any more: seen in the app, reported, deleted.
    mutating func settleOwed(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        owedMoments.removeAll { ids.contains($0.id) }
    }

    /// When the partner saw the status currently in `mine`, or `nil` if the
    /// receipt refers to an older one (a new status starts unseen again).
    var myStatusSeenAt: Date? {
        // Either stamp: a receipt taken before a rename still means these words were seen.
        guard let mine, let seen = myStatusSeenByPartner,
              seen.statusUpdatedAt == mine.updatedAt || seen.statusUpdatedAt == mine.wordsAt else { return nil }
        return seen.seenAt
    }

    /// The partner's celebration status that hasn't been played yet; `nil` once
    /// shown, and always `nil` for your own celebration.
    var pendingCelebration: StatusPayload? {
        guard let theirs, theirs.isCelebration else { return nil }
        // By the words' own date, so a rename doesn't replay it; a mark stuck in
        // the future (a skewed clock) no longer blocks every later celebration.
        if let lastCelebratedAt, !TrustedTime.isFuture(lastCelebratedAt),
           theirs.wordsAt <= lastCelebratedAt { return nil }
        return theirs
    }

    /// The name as it may be shown — a name the word filter hides falls back
    /// like an unset one. Every surface that prints it uses this. Once they've
    /// left, the name they went by.
    var moderatedPartnerName: String {
        partnerName(filterEnabled: SharedStore.shared.contentFilterEnabled)
    }

    /// The partner unlinked from their side and hasn't come back.
    var partnerHasLeft: Bool { partnerLeftAt != nil && theirs == nil }

    /// Owner side: the partner has asked for the date and this device hasn't
    /// answered or dismissed that ask; moot once a date is set.
    var anniversaryRequestPending: Bool {
        guard anniversary == nil, let asked = anniversaryRequestedAt else { return false }
        return asked > (anniversaryRequestDismissedAt ?? .distantPast)
    }

    // MARK: Date turns

    /// Our side as this phone sees it: the server's copy with what's still pending on top.
    func datePlanMineView(me: PairRole) -> DatePlanSide? {
        guard !datePlanPending.isEmpty else { return datePlanMine }
        return (datePlanMine ?? DatePlanSide()).applying(datePlanPending, theirs: datePlanTheirs?.settings, me: me)
    }

    func dateTurnState(me: PairRole, now: Date = Date(),
                       calendar: Calendar = DatePlanPolicy.localCalendar) -> DateTurnState {
        DatePlanPolicy.derive(mine: datePlanMineView(me: me), theirs: datePlanTheirs, me: me,
                              understood: datePlanUnderstood, now: now, calendar: calendar)
    }

    /// Keeps `datePlanUnderstood` on the copy in force whenever this build reads
    /// it, and notes the partner turning date turns on or off (`dateTurnSwitch`).
    mutating func noteDatePlanUnderstood(me: PairRole, now: Date = Date()) {
        guard let chosen = DatePlanPolicy.effective(mine: datePlanMineView(me: me), theirs: datePlanTheirs, me: me),
              let settings = chosen.copy.settings else { return }
        let wasOn = datePlanUnderstood?.isOn ?? false
        if chosen.from == me.other, settings.rev != datePlanUnderstood?.rev, settings.isOn != wasOn {
            dateTurnSwitch = DateTurnSwitch(on: settings.isOn, rev: settings.rev, at: now.wholeSeconds)
        }
        datePlanUnderstood = settings
    }

    /// A save carried these operations and the server now holds `saved`: only
    /// they settle (invariant 16), anything added meanwhile goes next.
    mutating func settleDatePlanPublish(carried: Set<String>, saved: DatePlanSide, me: PairRole) {
        datePlanPending.removeAll { carried.contains($0.id) }
        datePlanMine = saved
        noteDatePlanUnderstood(me: me)
    }

    /// Paired, with nothing from the other side yet.
    static let previewWaiting: Snapshot = {
        var snapshot = Snapshot()
        snapshot.mine = StatusPayload(emoji: "💼", message: "working", displayName: "Me",
                                      updatedAt: Date(), nudgeCount: 0, lastNudgeAt: nil)
        snapshot.isPaired = true
        snapshot.lastSyncedAt = Date()
        return snapshot
    }()

    /// A snapshot with plausible content, for widget galleries and previews.
    static let preview: Snapshot = {
        var snapshot = previewWaiting
        snapshot.theirs = StatusPayload(emoji: "🥰", message: "missing you", displayName: "Sam",
                                        updatedAt: Date().addingTimeInterval(-1_200), nudgeCount: 3,
                                        lastNudgeAt: Date().addingTimeInterval(-3_600))
        snapshot.lastSeenPartnerNudgeCount = 3
        snapshot.latestPartnerMoment = .previewPhoto
        snapshot.lastNotifiedMomentID = Moment.previewPhoto.id
        snapshot.latestPartnerVisualMoment = .previewPhoto
        snapshot.unheardVoiceMemoCount = 1
        return snapshot
    }()
}

/// Deliberately not behind `#if DEBUG`: the widget gallery renders
/// `Snapshot.preview`, so this ships in Release too.
extension Moment {
    static let previewPhoto = Moment(id: "preview-moment",
                                     kind: .photo,
                                     caption: "morning ☕️",
                                     senderName: "Sam",
                                     sentAt: Date().addingTimeInterval(-5_400),
                                     fromMe: false)
}

/// A run of hearts as the receiver judged it (`AnnouncementPolicy.heartRun`).
struct HeartRun: Codable, Hashable, Sendable {
    /// `count − burst` when the run was first honoured; kept past the cap.
    var identity: Int
    /// The latest honoured heart's `sentAt`.
    var at: Date
}

/// Dates a sender's clock wrote (`updatedAt`, `sentAt`) can run ahead, or be
/// crafted; the server's own save time can't. Everything ingested is capped to
/// it, and a stored mark that is still in the future is treated as stale.
enum TrustedTime {
    /// At most the server's save time plus the skew allowance, never before
    /// 1970 (ISO-8601 can't read a negative year back), in whole seconds.
    static func plausible(_ date: Date, serverTime: Date?, now: Date = Date()) -> Date {
        let ceiling = (serverTime ?? now).addingTimeInterval(AppConfig.clockSkewAllowance)
        let bounded = max(min(date, ceiling), Date(timeIntervalSince1970: 0))
        return bounded.wholeSeconds
    }

    static func isFuture(_ date: Date, now: Date = Date()) -> Bool {
        date > now.addingTimeInterval(AppConfig.clockSkewAllowance)
    }
}
