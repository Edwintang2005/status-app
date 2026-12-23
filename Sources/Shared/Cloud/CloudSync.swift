import CloudKit
import Foundation
import os

/// Errors surfaced to the UI. Anything else is passed through as the raw
/// `CKError` so the message in Settings stays honest.
enum SyncError: LocalizedError {
    case notPaired
    /// The pairing file exists but can't be read yet (`SharedStore.PairingState.unreadable`).
    case storeUnreadable
    case iCloudUnavailable(CKAccountStatus)
    case shareURLMissing
    /// The invite-close handshake couldn't finish: the share was unreadable
    /// after the close, or the partner couldn't be re-added as a private
    /// participant. Carries which step failed, so the diagnostics report can say.
    case couldNotSecureShare(String)
    /// Accepted an invite, but the shared zone never appeared.
    case shareUnavailable
    /// The shared zone is gone: the other person unlinked, and this device has
    /// just found out.
    case linkEnded
    /// Different iCloud account than the pairing's: the zone looks missing,
    /// but wiping local state would destroy an intact pairing.
    case differentAccount
    /// Settings' plain close refused: someone has joined through the link, so
    /// closing here would evict them (that's the confirmed re-seat handshake).
    case inviteInUse
    /// A close failed and the link couldn't be reopened: the partner is off the
    /// share until the owner reopens it from Settings.
    case inviteLeftClosed(String)
    /// The invite comes from someone this device has blocked.
    case blocked
    /// An owner-only write (the anniversary) attempted from the participant side.
    case notOwner
    /// A participant-only write (the anniversary request) attempted by the owner.
    case notParticipant
    /// The zone looked gone once. Not acted on until it's seen again after
    /// `AppConfig.zoneGoneConfirmation` — the invite-close handshake makes it
    /// vanish for a few seconds — so this is transient, not a verdict.
    case zoneUnreachable
    /// The app's sweep filed some batches, then one failed: what it filed was
    /// announced, but the fetch didn't finish (`RefreshResult.interrupted`).
    case sweepInterrupted
    /// A save returned without a result for the record it was asked to save.
    /// Treated as a failure: a send marked delivered on a guess is lost for good.
    case saveUnconfirmed
    /// A new invite was asked for, but this account's zone is still there —
    /// with someone on it, or at least with records: reusing it would evict them,
    /// or hand the next joiner the history. Confirmed replacement deletes it.
    case existingPairing(someoneOnIt: Bool)
    /// More than one person joined through the link. The close handshake would
    /// re-seat them all, so it refuses rather than lock a stranger in.
    case tooManyOnShare(Int)
    /// The clear was due, but the zone's own `FreshStart` records don't show
    /// both sides committed (any more): nothing is deleted on a guess.
    case freshStartNotAgreed

    var errorDescription: String? {
        switch self {
        case .notPaired:
            return String(localized: "This device isn't paired yet.")
        case .storeUnreadable:
            return String(localized: "This iPhone's data can't be read until it's unlocked.")
        case .iCloudUnavailable(let status):
            switch status {
            case .noAccount:
                return String(localized: "Sign in to iCloud in Settings to use \(AppConfig.appName).")
            case .restricted:
                return String(localized: "iCloud is restricted on this device.")
            case .temporarilyUnavailable:
                return String(localized: "iCloud is temporarily unavailable. Try again shortly.")
            default:
                return String(localized: "iCloud isn't available right now.")
            }
        case .shareURLMissing:
            return String(localized: "CloudKit didn't return an invite link. Try again.")
        case .couldNotSecureShare(let detail):
            return String(localized: "Couldn't close the invite link safely, so it's open again. Your partner may have been taken off your shared space: ask them to tap the invite link now to get back in, before their app unlinks. (\(detail))")
        case .inviteLeftClosed(let detail):
            return String(localized: "Couldn't finish closing the invite link, and couldn't confirm it reopened. If your partner can't get back in, reopen it — Settings → Invite link → Reopen the invite link — and ask them to tap the link. (\(detail))")
        case .shareUnavailable:
            // Mismatched CloudKit environments look identical from here and
            // are covered by "the same build".
            return String(localized: "Couldn't open the shared space. Ask them to send a fresh invite link, and check you're both on the same build of \(AppConfig.appName).")
        case .linkEnded:
            // Doesn't assert why: an unlink and a never-reachable zone look
            // the same from here.
            return String(localized: "The shared space is no longer available. Everything shared has been removed from this device — pair again to start over.")
        case .differentAccount:
            return String(localized: "This device is signed into a different iCloud account than the one you paired with. Sign back into that account to see your shared space, or unlink from Settings.")
        case .inviteInUse:
            return String(localized: "Your partner joined through this link, so closing it re-seats them: they're briefly taken off and need to tap the link once more to get back in.")
        case .blocked:
            return String(localized: "This invite is from someone you've blocked.")
        case .notOwner:
            return String(localized: "Only the person who created the link can set this.")
        case .notParticipant:
            return String(localized: "Only the person who joined the link can ask for this.")
        case .zoneUnreachable:
            return String(localized: "Couldn't reach your shared space just now. Try again in a moment.")
        case .sweepInterrupted:
            return String(localized: "Only part of your shared space came through. The rest follows next time.")
        case .saveUnconfirmed:
            return String(localized: "iCloud didn't confirm the save. It will be retried.")
        case .existingPairing:
            return String(localized: "This iCloud account still has an earlier shared space. Rejoin it to carry on, or start a new one — which deletes the old one.")
        case .freshStartNotAgreed:
            return String(localized: "iCloud doesn't show the fresh start agreed by both of you, so nothing was cleared. It will be checked again next time you open the app.")
        case .tooManyOnShare(let count):
            return String(localized: "\(count) people besides you are on your shared space, so closing the invite link would keep all of them in. To be sure only your partner has access, unlink in Settings — which deletes the shared space for both of you — and send them a new link.")
        }
    }
}

/// What the server says about the owner's invite link.
enum InviteState: Sendable, Equatable {
    /// Still joinable, carrying the link to hand over.
    case open(URL)
    /// The share is there but no longer accepts joins from the link — either
    /// the partner arrived or the owner closed it by hand. Still carries the
    /// URL: the same link re-admits the existing partner on a new phone,
    /// while staying useless to anyone else.
    case closed(URL?)
    /// No share at all: not the owner, or the zone is gone. Distinct from
    /// `closed` — nothing here says anyone joined, and the UI must not claim so.
    case missing
}

/// The owner's share as one lookup reads it. `memberCount` is `nil` when
/// there's no share to look at.
struct ShareCheck: Sendable, Equatable {
    var memberCount: Int?
    var invite: InviteState
}

/// All CloudKit access, shared by the app, the widget and the notification
/// service extension. Pairing is a zone-wide `CKShare`; each side writes only
/// records named after its own role, so the two phones can never conflict.
actor CloudSync: AppBackend {
    static let shared = CloudSync()

    /// Not `private`: `CloudDiagnostics.swift` extends this actor from another file.
    /// A test passing its own database has none: reaching it there is a test's mistake.
    nonisolated var container: CKContainer { optionalContainer! }
    private let optionalContainer: CKContainer?
    /// Where everything is filed: the App Group's stores, or a test's.
    let stores: CloudStores
    /// A test's stand-in for iCloud (`cloudDatabase(for:)`); `nil` is the container's.
    let databaseOverride: (any CloudDatabase)?
    /// Off in tests: media downloads go through operations a fake can't run.
    let prefetchesMedia: Bool
    /// Which process this is (`SharedStore.processLabel`): a test can be the widget.
    let processLabel: String
    var isExtension: Bool { processLabel != "app" }
    /// The server's dates on a record; a test's records carry none, so it passes its own.
    let recordMetadata: RecordMetadata
    /// A test's bound on the by-ID retry, in place of `owedRetryDeadline`.
    let retryDeadlineOverride: TimeInterval?
    /// `AppConfig.sweepBudget`, or a test's.
    let sweepBudget: TimeInterval
    /// The signed-in account, cached so `requirePairing` can verify it on every
    /// call without a network round trip each time. Dropped when the system
    /// reports an account change (`noteAccountChanged`), else after the lifetime.
    /// `own`: this process looked it up (it hears account changes, if it's the
    /// app); a copy of another's lookup is judged by `accountCacheLifetime` only.
    var cachedUserRecordName: (name: String, fetchedAt: Date, own: Bool)?
    var accountCheckPending = false
    static let accountCacheLifetime: TimeInterval = 5 * 60
    /// The app's own lookup lasts longer: it hears `CKAccountChanged` and drops
    /// it then (`noteAccountChanged`); an extension hears nothing, so it doesn't.
    static let appAccountCacheLifetime: TimeInterval = 60 * 60
    let log = Logger(subsystem: AppConfig.appGroupID, category: "CloudSync")
    /// A whole-zone sweep the budget (or a failed batch) cut short, for the
    /// refresh that continues it (`Sweep.carry`); app only, in memory.
    var unfinishedSweep: Sweep.Carry?
    /// Uploads this process started: `resumeUploads` lists every long-lived
    /// operation, running ones included, and must leave these to their sender.
    var startedUploads: Set<CKOperation.ID> = []

    enum RecordType {
        static let status = "Status"
        static let nudge = "Nudge"
        static let moment = "Moment"
        static let receipt = "Receipt"
        /// One per status change, alongside the overwritten `Status` — the
        /// durable history that a reinstall gets back.
        static let statusLog = "StatusLog"
        /// One per pair, written by the owner: when the two of them began.
        static let anniversary = "Anniversary"
        /// One per pair, written by the participant: "please set the date".
        static let anniversaryRequest = "AnniversaryRequest"
        /// One per side: asking for, agreeing to or committing a fresh start.
        static let freshStart = "FreshStart"
        /// One per side: date-turn settings, joining, and the turns this side closed.
        static let datePlan = "DatePlan"
        /// One per side: the special days it added, changed or removed (2.0). 1.9 fetches and drops it.
        static let dates = "Dates"
        /// One per note, written by its author: the jar (2.0). 1.9 fetches and drops it.
        static let jarNote = "JarNote"
        /// One per side: which jar notes it opened (2.0). 1.9 fetches and drops it.
        static let jar = "Jar"

        /// Types a newer build writes that this one only acknowledges (`HomeNotice.partnerNewer`).
        static let newer: Set<String> = [jarNote, jar]
    }

    /// The pair's one `Anniversary` record. Not role-derived: there is only
    /// ever one, and only the owner writes it.
    static let anniversaryRecordName = "anniversary"
    /// Likewise one per pair, only the participant writes it; re-asking overwrites.
    static let anniversaryRequestRecordName = "anniversary-request"

    /// Every record field, by its name in the schema. `CaseIterable`: the change
    /// fetch asks for every one that isn't an asset (`changeFetchKeys`).
    enum Field: String, CaseIterable, Sendable {
        // Status. The human-readable parts are encrypted.
        case emoji
        case message
        case displayName
        case updatedAt
        /// CloudKit has no boolean type: Int64 (1/0), encrypted with the message.
        case isCelebration
        /// `CelebrationStyle`'s raw value, encrypted; only on the `Status` record.
        case celebrationStyle

        // Nudge.
        case count

        // Moment. `image`/`thumb`/`audio` are CKAssets, which CloudKit
        // encrypts by default — they must NOT go through `encryptedValues`.
        case momentID
        case kind
        case caption
        case senderName
        case sentAt
        case image
        case thumb
        // Voice memos only. `waveform` is a speech loudness envelope, so it
        // goes through `encryptedValues` like the caption.
        case audio
        case duration
        case waveform

        // Receipt. A JSON blob of {momentID: seenAt}; which moments someone
        // read is behavioural, so it's encrypted like the captions. The status
        // receipt is two dates: when, and which status (`wordsAt`) it was.
        case seenMap
        case statusSeenAt
        case statusSeenFor

        // Anniversary. A date is personal even if it isn't words, so both go
        // through `encryptedValues`.
        case startsAt
        case timeZone

        // AnniversaryRequest. Encrypted for the same reason, and it doubles as
        // the type's readability probe.
        case requestedAt

        // FreshStart. Who asked to clear the history is behavioural, so every
        // field is encrypted; `stage` is always written and is the type's probe.
        case stage
        case epoch
        case clearedBefore

        // Nudge, plaintext so a locked phone's service reads them: this heart's
        // place in its run, and the `sentAt` of the save that wrote it (`burstAt
        // == sentAt` or the place is stale).
        case burst
        case burstAt

        // DatePlan. JSON and a date, all encrypted; `events` is always written: the probe.
        case settings
        case events
        case joinedAt

        // Dates: one encrypted JSON field (`SpecialDayEntry`), always written: the probe.
        case entries

        // JarNote (with `kind`, plaintext: the type's own field). `body` is the probe.
        case body
        case openWhen

        // Jar: `{noteID: openedAt}` as encrypted JSON, the probe.
        case opened

        /// Media, encrypted by CloudKit itself: fetched on demand, never with a delta.
        var isAsset: Bool { [.image, .thumb, .audio].contains(self) }
    }

    /// One subscription per record type — each wants a different payload.
    /// Not `private`: the notification extension routes on the push's
    /// `subscriptionID`; inferring from the sync delta misfires when another
    /// process consumed the delta first.
    enum SubscriptionID {
        /// A subscription's configuration can't be edited in place; a new ID
        /// forces every device onto the visible payload. The old one is deleted on sight.
        static let status = "status-alerts"
        static let legacySilentStatus = "status-changes"
        static let nudge = "nudge-alerts"
        static let moment = "moment-alerts"
        static let dateTurns = "dateplan-alerts"

        static let all = [status, legacySilentStatus, nudge, moment, dateTurns]
    }

    /// Server-composed fallback wording. Not `private`: `NotificationManager`
    /// matches on these to sweep a generic banner it is about to supersede.
    enum GenericAlert {
        static let status = "Updated their status"
        static let nudge = "Thinking of you 💭"
        static let moment = "Sent you something 📷"
        static let dateTurns = "Date turns updated 🗓️"
    }

    /// `CKContainer(identifier:)` traps when the identifier isn't in the
    /// binary's entitlements — fail here rather than limp on. Injectable for tests.
    init(container: CKContainer? = nil,
         stores: CloudStores = .live,
         database: (any CloudDatabase)? = nil,
         prefetchesMedia: Bool = true,
         processLabel: String = SharedStore.processLabel,
         recordMetadata: RecordMetadata = .server,
         owedRetryDeadline: TimeInterval? = nil,
         sweepBudget: TimeInterval = AppConfig.sweepBudget) {
        // Not built for a test: `CKContainer(identifier:)` traps without the entitlement.
        self.optionalContainer = container ?? (database == nil ? CKContainer(identifier: AppConfig.cloudContainerID) : nil)
        self.stores = stores
        self.databaseOverride = database
        self.prefetchesMedia = prefetchesMedia
        self.processLabel = processLabel
        self.recordMetadata = recordMetadata
        self.retryDeadlineOverride = owedRetryDeadline
        self.sweepBudget = sweepBudget
    }

    // MARK: - Account

    func accountStatus() async throws -> CKAccountStatus {
        try await container.accountStatus()
    }

    func noteAccountChanged() async {
        accountCheckPending = true
        cachedUserRecordName = nil
        // Extensions trust the shared copy for a few minutes; not past a switch.
        await MainActor.run { self.stores.shared.verifiedAccount = nil }
    }

    func readiness() async -> BackendReadiness {
        // Called on every refresh; the account lookup is a network round trip,
        // so it's re-done only when the system said the account changed (or
        // the cache aged out — see `currentUserRecordName`).
        if accountCheckPending {
            cachedUserRecordName = nil
            await MainActor.run { self.stores.shared.verifiedAccount = nil }
            accountCheckPending = false
        }
        do {
            let status = try await accountStatus()
            guard status == .available else {
                return .unavailable(SyncError.iCloudUnavailable(status).errorDescription ?? "")
            }
            // A *different* account also reports available; zone operations
            // then fail in ways that look like the partner unlinking.
            if let pairing = await MainActor.run(body: { self.stores.shared.pairing }),
               await !isPairingAccount(pairing) {
                return .unavailable(SyncError.differentAccount.errorDescription ?? "")
            }
            return .ready
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return .unavailable(message)
        }
    }

    func requireAvailableAccount() async throws {
        let status = try await container.accountStatus()
        guard status == .available else { throw SyncError.iCloudUnavailable(status) }
    }

    /// The signed-in account's user record name, or `nil` when it can't be
    /// fetched (offline, no account). A process without a lookup of its own first
    /// uses one another process made within the cache lifetime
    /// (`SharedStore.verifiedAccount`). That's safe: a failed lookup counts as a match anyway.
    /// `fresh`: a real lookup first (before anything is wiped), the caches only if it fails.
    func currentUserRecordName(fresh: Bool = false) async -> String? {
        let now = Date()
        if fresh, let name = await lookUpUserRecordName(now: now) { return name }
        if let cached = cachedUserRecordName,
           Self.isFresh(cached.fetchedAt, now: now,
                        lifetime: cached.own && !isExtension ? Self.appAccountCacheLifetime : Self.accountCacheLifetime) {
            return cached.name
        }
        if !accountCheckPending,
           let shared = await MainActor.run(body: { self.stores.shared.verifiedAccount }),
           Self.isFresh(shared.verifiedAt, now: now) {
            // Another process's lookup: it may predate a switch this one never heard of.
            cachedUserRecordName = (shared.name, shared.verifiedAt, false)
            return shared.name
        }
        return fresh ? nil : await lookUpUserRecordName(now: now)
    }

    private func lookUpUserRecordName(now: Date) async -> String? {
        // A test's fake iCloud has no account to look up: unknown, which counts as a match.
        guard let container = optionalContainer,
              let name = try? await container.configuredWith(configuration: .waited, body: {
                  try await $0.userRecordID().recordName
              }) else { return nil }
        cachedUserRecordName = (name, now, true)
        await MainActor.run { self.stores.shared.verifiedAccount = .init(name: name, verifiedAt: now) }
        return name
    }

    /// A lookup no older than the lifetime, and not stamped in the future.
    static func isFresh(_ verifiedAt: Date, now: Date, lifetime: TimeInterval = accountCacheLifetime) -> Bool {
        verifiedAt <= now && now.timeIntervalSince(verifiedAt) < lifetime
    }

    /// `false` only on positive proof of a different account. Errors and legacy
    /// pairings count as a match — destroying local state needs proof, not a network hiccup.
    func isPairingAccount(_ pairing: PairingInfo, fresh: Bool = false) async -> Bool {
        guard let expected = pairing.userRecordName,
              let current = await currentUserRecordName(fresh: fresh) else { return true }
        return current == expected
    }

    // MARK: - Helpers

    func requirePairing() async throws -> PairingInfo {
        let pairing: PairingInfo
        switch await MainActor.run(body: { self.stores.shared.pairingState }) {
        case .paired(let info): pairing = info
        case .unpaired: throw SyncError.notPaired
        // Not knowing isn't unlinked (invariant 15).
        case .unreadable: throw SyncError.storeUnreadable
        }
        // The owner's zone ID names *whoever is signed in*: under another
        // account every write would land in a stranger's zone. Cached lookup,
        // and only positive proof of a mismatch refuses (see `isPairingAccount`).
        guard await isPairingAccount(pairing) else { throw SyncError.differentAccount }
        return pairing
    }

    func database(for pairing: PairingInfo) -> CKDatabase {
        pairing.role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
    }

    /// The database syncing and unlinking go through: the pairing's, or a test's fake.
    func cloudDatabase(for pairing: PairingInfo) -> any CloudDatabase {
        databaseOverride ?? database(for: pairing)
    }

    func zoneID(for pairing: PairingInfo) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: pairing.zoneName, ownerName: pairing.zoneOwnerName)
    }

    func fetchRecord(_ id: CKRecord.ID, in database: CKDatabase) async throws -> CKRecord? {
        do {
            return try await database.waited { try await $0.record(for: id) }
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    /// Merges whichever record changed into what we knew — the status record
    /// and its nudge counter often arrive separately.
    /// `fromPartner: false` for our own records (our devices wrote them): their
    /// text isn't capped, or a long name would be truncated on its own phone.
    /// `savedAt` is the status record's server save time (injectable for tests).
    static func payload(from record: CKRecord?,
                        nudge: CKRecord?,
                        existing: StatusPayload?,
                        fromPartner: Bool = true,
                        savedAt: Date? = nil) -> StatusPayload? {
        guard record != nil || nudge != nil else { return nil }

        var payload = existing ?? StatusPayload(emoji: "💭",
                                                message: "",
                                                displayName: "",
                                                updatedAt: .distantPast,
                                                nudgeCount: 0,
                                                lastNudgeAt: nil)

        if let record {
            // Capped on the way in: text a modified client (or an older build)
            // wrote has no length limit of its own.
            if let emoji = record.encryptedValues[Field.emoji] as? String {
                payload.emoji = fromPartner ? String(emoji.prefix(AppConfig.statusEmojiMaxLength)) : emoji
            }
            if let message = record.encryptedValues[Field.message] as? String {
                payload.message = fromPartner ? String(message.prefix(AppConfig.statusMessageMaxLength)) : message
            }
            if let name = record.encryptedValues[Field.displayName] as? String {
                payload.displayName = fromPartner ? String(name.prefix(AppConfig.displayNameMaxLength)) : name
            }
            // Whole seconds (`TrustedTime` truncates): local persistence is
            // ISO-8601, and equality against stored copies — the announce
            // watermark, celebration replay guard, history dedup — must hold.
            // Capped to the server's save time: a clock that ran ahead must
            // not pin this status as "newest" for good.
            let updated = [record[Field.updatedAt] as? Date, record.modificationDate]
                .compactMap { $0 }
                .first { $0.timeIntervalSince1970.isFinite }
                ?? payload.updatedAt
            payload.updatedAt = TrustedTime.plausible(updated, serverTime: record.modificationDate)
            // Fallback must be `false`, not the previous value — otherwise a
            // celebration would stick to the next status.
            payload.isCelebration =
                (record.encryptedValues[Field.isCelebration] as? Int).map { $0 != 0 } ?? false
            // Unknown (a newer build's) or absent reads as confetti; nothing to cap.
            payload.celebrationStyle = (record.encryptedValues[Field.celebrationStyle] as? String)
                .flatMap(CelebrationStyle.init(rawValue:))
            // A rename restamps the record without new words; keep when they began.
            // Same words *and* a new name: re-picking the same status is a new
            // status (a fresh "3 min ago", a celebration that plays again). The
            // same stamp is the same version — a rename's own echo, a resync —
            // and keeps what was known about it.
            if let existing, existing.sameWords(as: payload), existing.updatedAt == payload.updatedAt {
                payload.wordsSince = existing.wordsSince
            } else if let existing, existing.sameWords(as: payload), existing.displayName != payload.displayName {
                payload.wordsSince = existing.wordsAt
            } else {
                payload.wordsSince = nil
            }
            payload.serverSavedAt = (savedAt ?? record.modificationDate)
                .flatMap { $0.timeIntervalSince1970.isFinite ? $0 : nil }
                .map { $0.wholeSeconds }
        }

        if let nudge {
            if let count = nudge[Field.count] as? Int {
                payload.nudgeCount = min(max(count, 0), AppConfig.nudgeCountCeiling)
            }
            if let sentAt = nudge[Field.sentAt] as? Date, sentAt.timeIntervalSince1970.isFinite {
                payload.lastNudgeAt = TrustedTime.plausible(sentAt, serverTime: nudge.modificationDate)
            }
            payload.nudgeBurst = heartBurst(of: nudge)
        }

        return payload
    }

    /// The highest place in a run of hearts, sent or read.
    static let heartBurstCap = 50

    /// The record's `burst`, clamped, only when it was written by the save that
    /// wrote `sentAt` (`burstAt == sentAt`): a 1.8 device saves changed keys only
    /// and leaves an earlier save's place behind.
    static func heartBurst(of nudge: CKRecord) -> Int? {
        guard let burst = nudge[Field.burst] as? Int,
              let burstAt = nudge[Field.burstAt] as? Date,
              let sentAt = nudge[Field.sentAt] as? Date, burstAt == sentAt else { return nil }
        return min(max(burst, 0), heartBurstCap)
    }

    typealias ModifyResult = (saveResults: [CKRecord.ID: Result<CKRecord, Error>],
                              deleteResults: [CKRecord.ID: Result<Void, Error>])

    /// The saved record, or the error CloudKit filed against it. Every save goes
    /// through this: the async API throws for the operation as a whole, but a
    /// zone without the atomic capability reports a failed record *inside* the
    /// result — and a participant who marks that "sent" has lost it.
    @discardableResult
    static func confirmSaved(_ result: ModifyResult, _ id: CKRecord.ID) throws -> CKRecord {
        guard let saved = result.saveResults[id] else { throw SyncError.saveUnconfirmed }
        return try saved.get()
    }

    /// Same for a deletion; "never existed" is a success the callers decide on.
    static func confirmDeleted(_ result: ModifyResult, _ id: CKRecord.ID) throws {
        guard let deleted = result.deleteResults[id] else { throw SyncError.saveUnconfirmed }
        try deleted.get()
    }

    /// Same for a zone: a failed zone can sit inside a result that didn't throw,
    /// and an unlink that trusts the call alone reports the space gone while it stands.
    static func confirmZoneDeleted(_ results: [CKRecordZone.ID: Result<Void, Error>], _ id: CKRecordZone.ID) throws {
        guard let deleted = results[id] else { throw SyncError.saveUnconfirmed }
        try deleted.get()
    }
}

/// Record fields by `CloudSync.Field`, so call sites read as the schema does
/// (a `CKRecord` and its `encryptedValues` alike).
extension CKRecordKeyValueSetting {
    subscript(_ field: CloudSync.Field) -> CKRecordValue? {
        get { self[field.rawValue] }
        set { self[field.rawValue] = newValue }
    }

    subscript<T: CKRecordValueProtocol>(_ field: CloudSync.Field) -> T? {
        get { self[field.rawValue] }
        set { self[field.rawValue] = newValue }
    }
}
