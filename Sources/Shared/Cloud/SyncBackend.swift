import CloudKit
import Foundation

/// What a refresh turned up, so the caller can decide what deserves a
/// notification.
struct RefreshResult: Sendable {
    var partnerStatus: StatusPayload?
    /// New partner moments, oldest first. Often several at once — a fresh
    /// install's change fetch returns the whole zone.
    var newPartnerMoments: [Moment] = []
    /// Records this pass couldn't decrypt; `CloudSync.refresh` then keeps the
    /// change token so they come round again.
    var unreadableRecordNames: [String] = []
    /// This device's own records changed on the server — written by another
    /// device on the same iCloud account. The notification service words its
    /// banner accordingly rather than crediting the partner.
    var ownRecordsChanged = false
    /// An extension took one batch of a larger delta and left the rest for the
    /// app (`CloudSync.fetchZoneChanges`); the pushed record may not be in it.
    var incomplete = false
    /// The app's sweep stopped at a failed batch, not its budget: the next pass
    /// waits for the next refresh rather than running straight on (`SyncRunner`).
    var interrupted = false
    /// A whole-zone sweep ran `requeueMissingUploads`: "nothing missing" was checked.
    var checkedWholeZone = false
    /// New partner moments this pass couldn't decrypt, oldest first. Only the
    /// kind travels unencrypted — all a locked phone's banner may say.
    var heldPartnerMomentKinds: [Moment.Kind] = []
    /// Their IDs, in the same order: the banner's subject, so a later pass can reword it.
    var heldPartnerMomentIDs: [String] = []
    /// Partner moments already held whose caption arrived changed: an edit, never news.
    var editedPartnerMoments: [Moment] = []
    /// One of ours came back with a caption another of our devices edited.
    var ownMomentEdited = false
    /// One of ours came back carrying this phone's own caption edit.
    var ownCaptionEditSent = false
    /// The partner's status record arrived unreadable.
    var heldPartnerStatus = false
    /// Moment records deleted in this delta (either side's) — a fresh start
    /// clearing, an unlink, never news.
    var removedMoments = 0
    /// Fetched from no token: the whole zone came back, so "not stored here"
    /// isn't "new" (`AnnouncementPolicy.isNews`).
    var fullResync = false
    /// The partner's status record was deleted in this delta — how a
    /// participant unlinks. Never news to announce loudly.
    var partnerLeft = false
    /// Our own nudge record's `sentAt`, when it's in this delta: a tap of ours,
    /// from this phone (the lock-screen heart) or another device.
    var ownNudgeSentAt: Date?
    /// The partner's nudge record is in this delta.
    var partnerNudgeArrived = false
    /// A moment of ours this phone already held is in an incremental delta:
    /// its upload landing (a retry included), the push of our own send.
    var ownMomentSent = false
    /// Any readable moment record is in this delta.
    var momentsArrived = false
    /// A `DatePlan` record arrived readable or was deleted: reminders are re-planned.
    var datePlanArrived = false
    /// Our own `DatePlan` moved on the server: another of our devices did it.
    var ownDatePlanChanged = false

    static let empty = RefreshResult(partnerStatus: nil, newPartnerMoments: [])

    /// Every change up to now filed and readable: another fetch would find nothing.
    var isWholeDelta: Bool { !incomplete && unreadableRecordNames.isEmpty }

    /// Another batch filed in the same pass (owed records fetched by ID): its
    /// news, edits and status join this pass's, for the announcements after it.
    mutating func absorb(_ other: RefreshResult) {
        if let status = other.partnerStatus { partnerStatus = status }
        newPartnerMoments += other.newPartnerMoments
        editedPartnerMoments += other.editedPartnerMoments
        momentsArrived = momentsArrived || other.momentsArrived
        datePlanArrived = datePlanArrived || other.datePlanArrived
        // Still unreadable: not caught up (`isWholeDelta`).
        unreadableRecordNames += other.unreadableRecordNames
    }

    /// The next batch of the same fetch (the app's sweep): everything adds up,
    /// later copies win, and it's incomplete only if the last batch was.
    mutating func append(_ next: RefreshResult) {
        absorb(next)
        heldPartnerStatus = next.partnerStatus != nil ? next.heldPartnerStatus : heldPartnerStatus || next.heldPartnerStatus
        incomplete = next.incomplete
        interrupted = next.interrupted
        ownRecordsChanged = ownRecordsChanged || next.ownRecordsChanged
        heldPartnerMomentKinds += next.heldPartnerMomentKinds
        heldPartnerMomentIDs += next.heldPartnerMomentIDs
        ownMomentEdited = ownMomentEdited || next.ownMomentEdited
        ownCaptionEditSent = ownCaptionEditSent || next.ownCaptionEditSent
        removedMoments += next.removedMoments
        fullResync = fullResync || next.fullResync
        partnerLeft = partnerLeft || next.partnerLeft
        ownNudgeSentAt = next.ownNudgeSentAt ?? ownNudgeSentAt
        partnerNudgeArrived = partnerNudgeArrived || next.partnerNudgeArrived
        ownMomentSent = ownMomentSent || next.ownMomentSent
        ownDatePlanChanged = ownDatePlanChanged || next.ownDatePlanChanged
    }
}

/// What `discoverExistingPairing` found. A look that failed is `unknown`, never
/// "nothing there": a new phone on a bad connection would lose its Rejoin.
enum PairingDiscovery: Sendable {
    case found(role: PairRole, zoneID: CKRecordZone.ID)
    case none
    case unknown
}

/// Whether the backend can actually do anything right now.
enum BackendReadiness: Equatable, Sendable {
    case ready
    case unavailable(String)
}

/// What an anniversary publish found in the zone.
enum AnniversaryPublishOutcome: Equatable, Sendable {
    /// Written or deleted. `foundRecord: false`: there was none — so any earlier
    /// delete of ours has landed.
    case done(foundRecord: Bool)
    /// A newer edit was already there and stands (another of the owner's
    /// devices): its date and stamp. A cleared date has no record to hold one.
    case superseded(Anniversary, editedAt: Date)
}

/// The sync surface — what the send loops, the runner and the extensions call.
/// Pairing and the invite link are `PairingBackend`'s; the app holds both
/// (`AppBackend`), so demo mode and previews never reach the real share.
protocol SyncBackend: Sendable {
    func readiness() async -> BackendReadiness
    /// `logged: false` for a rename — the status didn't change, so no `StatusLog` record.
    func publish(_ payload: StatusPayload, logged: Bool) async throws
    /// `StatusLog` records for these of ours that never got one; returns the dates confirmed saved.
    func publishStatusLogs(_ entries: [StatusHistoryEntry]) async throws -> [Date]
    @discardableResult func refresh() async throws -> RefreshResult
    /// `false` when the cooldown blocked it.
    @discardableResult func sendNudge() async throws -> Bool
    /// Media files are already on disk in the App Group under `moment.id`.
    /// `progress` reports the upload's fraction; cancelling the task cancels it.
    func send(_ moment: Moment, progress: @escaping @Sendable (Double) -> Void) async throws
    /// Rewrites a sent moment's caption with `moment.caption`. A record that's
    /// gone (deleted, cleared) has nothing left to edit: no error.
    func updateCaption(of moment: Moment) async throws
    /// Deletes own moments' records; returns the IDs confirmed gone ("already
    /// gone" included). Throws only when none went; the rest stay owed.
    func deleteMoments(ids: [String]) async throws -> Set<String>
    /// Uploads iCloud kept running after the app last closed, re-attached so
    /// they confirm here instead of being sent a second time; `nil` when the
    /// look itself failed.
    func resumeUploads() async -> [ResumedUpload]?
    /// Pulls the media files for a history entry whose photo or recording
    /// isn't cached locally any more. No-op for backends that never evict.
    func fetchMedia(for moment: Moment) async throws
    /// Several moments' full media in one request (the recap's next slides);
    /// a record that fails is skipped, not the batch.
    func fetchMedia(for moments: [Moment]) async throws
    /// The memories archive's files, one request for the lot: each written straight
    /// to `destinations[moment.id]`, every moment answered (`ArchiveMedia`).
    func fetchArchiveMedia(_ moments: [Moment], to destinations: [String: URL]) async throws -> [String: ArchiveMedia]
    /// Pulls only the thumbnails — what library tiles need when they scroll into
    /// view past the cache window, batched by `ThumbnailFetcher`. Skips voice
    /// memos; a no-op for backends that never evict.
    func fetchThumbnails(for moments: [Moment]) async throws
    /// The app's media top-up without a change fetch: the index's newest moments
    /// whose files aren't here (`MediaPrefetchPlan`). No-op for backends that never evict.
    func prefetchRecentMedia() async
    /// Every readable moment and status log in the zone, for the memories
    /// archive. Touches no local state or change token.
    func archiveZone() async throws -> ArchiveContents.Zone
    /// Publishes this device's read-receipt seen-map ({momentID: seenAt}) and
    /// which partner status it has had on screen; an empty map and `nil`
    /// retract. No-op for backends without a partner.
    func publishReceipts(_ seen: [String: Date], statusSeen: StatusSeen?) async throws
    /// Owner only: writes the pair's anniversary, or deletes it with `nil`.
    /// `editedAt` stamps the edit: a newer one already in the zone wins.
    func publishAnniversary(_ anniversary: Anniversary?, editedAt: Date?) async throws -> AnniversaryPublishOutcome
    /// Participant only: asks the owner to set the date. Fixed record name,
    /// so re-asking overwrites.
    func publishAnniversaryRequest(at date: Date) async throws
    /// Applies a fresh-start step to this side's `FreshStart` record, judged
    /// against the server copy (`FreshStartPolicy.transition`).
    func publishFreshStart(_ intent: FreshStartIntent) async throws -> FreshStartPublishResult
    /// Applies the operations to the server's copy of this side's `DatePlan` and
    /// saves it, change-tag checked; returns what was saved. `theirs`: the
    /// partner's settings as held, so an edit goes one past both, onto the copy in force.
    func publishDatePlan(_ operations: [DatePlanOperation], theirs: DateTurnSettings.Copy?,
                         me: PairRole) async throws -> DatePlanSide
    /// The same for this side's `Dates` record; `theirs`: the partner's days as held.
    func publishSpecialDays(_ operations: [SpecialDayOperation], theirs: SpecialDaysSide?,
                            me: PairRole) async throws -> SpecialDaysSide
    /// Saves our jar notes and deletes the ones taken back; what isn't in the answer stays owed.
    func publishJarNotes(_ notes: [JarNote], removing ids: [String]) async throws -> CloudSync.JarPublished
    /// Which of the partner's notes we opened, merged onto the server's copy and
    /// returned as saved; empty retracts it (receipts off).
    func publishJarOpened(_ opened: JarOpened) async throws -> JarOpened
    /// Once both sides committed: deletes this side's own history from before
    /// `epoch`, after re-checking the commit on the server. Returns the zone's
    /// classification for the local clear.
    func clearHistory(before epoch: Date, keepingStatusLogAt keep: Date?) async throws -> FreshStartPolicy.Zone
    func registerSubscription() async throws
    /// The system said the iCloud account changed; the next `readiness()` must
    /// re-check it for real rather than trust its cache.
    func noteAccountChanged() async
    /// Takes this device's data out of the shared space (the owner removes the space
    /// itself). Throws rather than swallowing — claiming the photos are gone when the
    /// delete never landed is the one lie this app must not tell. The caller clears
    /// local state only after success.
    func unpair() async throws
}

/// Pairing and the invite link: the app's own flows (`CloudSync+Pairing`).
protocol PairingBackend: Sendable {
    func createPairInvite(displayName: String, replacingExisting: Bool) async throws -> URL
    func acceptShare(_ metadata: CKShare.Metadata, displayName: String) async throws
    /// Our own share's link tapped again: confirms a pending private seat.
    func reacceptShare(_ metadata: CKShare.Metadata) async throws
    func discoverExistingPairing() async -> PairingDiscovery
    func rejoin(role: PairRole, zoneID: CKRecordZone.ID, displayName: String) async throws
    func shareCheck() async throws -> ShareCheck
    func closeUnusedInvite() async throws
    func lockIfPartnerOnShare(_ pairing: PairingInfo) async throws -> CloudSync.LockOutcome
    func lockPairing() async throws
    func reopenInvite() async throws
    /// Diagnostics' promote-and-close; returns the report line.
    func secureInviteIfPartnerJoined() async -> String?
    /// Records the partner as blocked before the pairing is cleared; returns their record names.
    func recordBlockedPartner() async -> [String]
    func deleteAllSubscriptions(ownedBy userRecordName: String?) async throws
}

extension SyncBackend {
    func publish(_ payload: StatusPayload) async throws {
        try await publish(payload, logged: true)
    }

    func send(_ moment: Moment) async throws {
        try await send(moment, progress: { _ in })
    }
}

/// One upload already running when the app came back to it.
struct ResumedUpload: Sendable {
    let momentID: String
    let handle: UploadHandle
}

/// An upload's progress and outcome, from CloudKit's callbacks to whoever
/// awaits it — before or after it lands.
final class UploadHandle: @unchecked Sendable {
    private let lock = NSLock()
    private let cancelOperation: @Sendable () -> Void
    private var result: Result<Void, Error>?
    private var waiters: [CheckedContinuation<Void, Error>] = []
    private var onProgress: (@Sendable (Double) -> Void)?

    init(cancel: @escaping @Sendable () -> Void) {
        cancelOperation = cancel
    }

    func observe(_ progress: @escaping @Sendable (Double) -> Void) {
        lock.withLock { onProgress = progress }
    }

    func progressed(_ fraction: Double) {
        lock.withLock { onProgress }?(fraction)
    }

    /// The first outcome wins.
    func settle(_ outcome: Result<Void, Error>) {
        let waiting: [CheckedContinuation<Void, Error>] = lock.withLock {
            guard result == nil else { return [] }
            result = outcome
            defer { waiters = [] }
            return waiters
        }
        waiting.forEach { $0.resume(with: outcome) }
    }

    func cancel() { cancelOperation() }

    /// Cancelling the waiting task cancels the upload.
    func value() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let settled: Result<Void, Error>? = lock.withLock {
                    if result == nil { waiters.append(continuation) }
                    return result
                }
                if let settled { continuation.resume(with: settled) }
            }
        } onCancel: {
            cancel()
        }
    }
}

/// The upload stopped moving for `AppConfig.uploadStallTimeout` (`UploadWatch`).
struct UploadStalled: Error {}

/// Runs an upload until it lands or stops moving. On a stall the upload is
/// cancelled — CloudKit operations honour that, unlike the async API — and
/// the caller resumes at once rather than waiting on the cancellation.
func withStallWatch(interval: TimeInterval = AppConfig.uploadTickInterval,
                    timeout: TimeInterval = AppConfig.uploadStallTimeout,
                    _ body: @escaping @Sendable (_ progress: @escaping @Sendable (Double) -> Void) async throws -> Void) async throws {
    let watch = LockedWatch(UploadWatch(startedAt: Date()))
    let settled = DeadlineSettled()
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        let work = Task {
            let result: Result<Void, Error>
            do {
                try await body { fraction in watch.update { $0.progressed(to: fraction, at: Date()) } }
                result = .success(())
            } catch {
                result = .failure(error)
            }
            if settled.claim() { continuation.resume(with: result) }
        }
        Task {
            while !settled.isDone {
                try? await Task.sleep(for: .seconds(interval))
                guard watch.update({ $0.tick(at: Date(), interval: interval, timeout: timeout) }) == .stalled,
                      settled.claim() else { continue }
                work.cancel()
                continuation.resume(throwing: UploadStalled())
            }
        }
    }
}

private final class LockedWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var watch: UploadWatch

    init(_ watch: UploadWatch) { self.watch = watch }

    func update<T>(_ change: (inout UploadWatch) -> T) -> T {
        lock.withLock { change(&watch) }
    }
}

/// Runs `body` or gives up after `seconds`. For the widget and its intent:
/// WidgetKit kills the process past its budget, and a kill mid-write leaves
/// claims (the nudge cooldown) unreleased. On the deadline `body` is cancelled
/// and left to finish on its own — a task group would wait for it, and the
/// auto-imported CloudKit calls ignore cancellation — so the caller returns on
/// time while `body`'s own cancellation checks take its failure path.
func withDeadline<T: Sendable>(_ seconds: TimeInterval,
                               _ body: @escaping @Sendable () async throws -> T) async throws -> T {
    let settled = DeadlineSettled()
    return try await withCheckedThrowingContinuation { continuation in
        let work = Task {
            let result: Result<T, Error>
            do { result = .success(try await body()) } catch { result = .failure(error) }
            if settled.claim() { continuation.resume(with: result) }
        }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard settled.claim() else { return }
            work.cancel()
            // The body finishing first leaves this sleeper to run out; harmless.
            continuation.resume(throwing: CancellationError())
        }
    }
}

/// One resume per continuation, whichever of the body and the deadline lands first.
private final class DeadlineSettled: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return false }
        done = true
        return true
    }

    var isDone: Bool { lock.withLock { done } }
}

/// The backend the app talks to.
typealias AppBackend = SyncBackend & PairingBackend

enum Backend {
    static var current: any AppBackend {
        #if DEBUG
        if DemoMode.isActive { return DemoBackend() }
        #endif
        return CloudSync.shared
    }
}

#if DEBUG
/// Screenshot mode: `REDSTRING_DEMO=1` swaps CloudKit for an always-succeeding
/// backend so the app runs on a Simulator with no iCloud account. Debug-only and
/// environment-gated — a normal launch never comes near it.
enum DemoMode {
    /// The share sheet has no launch environment of its own: it follows the
    /// app's last launch (`noteAppLaunch`), so a demo sheet never reaches iCloud.
    static let isActive = ProcessInfo.processInfo.environment["REDSTRING_DEMO"] == "1"
        || (SharedStore.processLabel == "share sheet" && marker.map { FileManager.default.fileExists(atPath: $0.path) } == true)

    static func noteAppLaunch() {
        guard let marker else { return }
        if isActive {
            FileManager.default.createFile(atPath: marker.path, contents: Data())
        } else {
            try? FileManager.default.removeItem(at: marker)
        }
    }

    private static var marker: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupID)?
            .appendingPathComponent("demo-mode")
    }
}

/// Mirrors what `CloudSync` stamps locally, so callers behave the same over either.
struct DemoBackend: AppBackend {
    func readiness() async -> BackendReadiness { .ready }
    func publish(_ payload: StatusPayload, logged: Bool) async throws {
        SharedStore.shared.mutate {
            $0.recordPublished(payload, savedAt: Date().wholeSeconds)
            if logged, $0.mine?.wordsAt == payload.wordsAt { $0.myStatusLoggedAt = payload.wordsAt }
        }
    }
    @discardableResult func refresh() async throws -> RefreshResult { .empty }
    @discardableResult func sendNudge() async throws -> Bool {
        let now = Date().wholeSeconds
        var claimed = false
        SharedStore.shared.mutate { snapshot in
            // The real claim, so demo mode can't drift from it.
            guard snapshot.claimNudgeCooldown(now: now) else { return }
            snapshot.lastNudgeIssuedAt = now
            var mine = snapshot.mine ?? .initial(displayName: "")
            mine.nudgeCount += 1
            mine.nudgeBurst = AnnouncementPolicy.nextHeartPlace(after: mine.nudgeBurst, sentAt: mine.lastNudgeAt, now: now)
            mine.lastNudgeAt = now
            snapshot.mine = mine
            claimed = true
        }
        return claimed
    }
    func send(_ moment: Moment, progress: @escaping @Sendable (Double) -> Void) async throws {}
    func updateCaption(of moment: Moment) async throws {}
    func deleteMoments(ids: [String]) async throws -> Set<String> { Set(ids) }
    func resumeUploads() async -> [ResumedUpload]? { [] }
    func fetchMedia(for moment: Moment) async throws {}
    func fetchMedia(for moments: [Moment]) async throws {}
    /// Never evicts: what's on this phone is all there is; the rest is gone.
    func fetchArchiveMedia(_ moments: [Moment], to destinations: [String: URL]) async throws -> [String: ArchiveMedia] {
        var results: [String: ArchiveMedia] = [:]
        for moment in moments {
            guard let source = MomentStore.shared.mediaURL(for: moment), let destination = destinations[moment.id],
                  (try? FileManager.default.copyItem(at: source, to: destination)) != nil else {
                results[moment.id] = .gone
                continue
            }
            results[moment.id] = .saved
        }
        return results
    }
    func fetchThumbnails(for moments: [Moment]) async throws {}
    func prefetchRecentMedia() async {}
    func archiveZone() async throws -> ArchiveContents.Zone {
        ArchiveContents.Zone(moments: [], statuses: [], unreadable: 0)
    }
    func publishReceipts(_ seen: [String: Date], statusSeen: StatusSeen?) async throws {}
    func publishStatusLogs(_ entries: [StatusHistoryEntry]) async throws -> [Date] { entries.map(\.at) }
    func publishAnniversary(_ anniversary: Anniversary?, editedAt: Date?) async throws -> AnniversaryPublishOutcome {
        .done(foundRecord: true)
    }
    func publishAnniversaryRequest(at date: Date) async throws {}
    /// No partner to agree: an ask simply stands, stamped now.
    func publishFreshStart(_ intent: FreshStartIntent) async throws -> FreshStartPublishResult {
        let held = await MainActor.run { SharedStore.shared.snapshot.freshStart.mine }
        switch FreshStartPolicy.transition(intent, from: held) {
        case .write(var record):
            if record.stage == .asking { record.epoch = TrustedTime.plausible(Date(), serverTime: nil) }
            return .saved(record)
        case .unchanged(let record): return .saved(record)
        case .refused(let record): return .refused(record)
        }
    }
    func clearHistory(before epoch: Date, keepingStatusLogAt keep: Date?) async throws -> FreshStartPolicy.Zone {
        FreshStartPolicy.Zone()
    }
    func publishDatePlan(_ operations: [DatePlanOperation], theirs: DateTurnSettings.Copy?,
                         me: PairRole) async throws -> DatePlanSide {
        let held = await MainActor.run { SharedStore.shared.snapshot.datePlanMine }
        var side = (held ?? DatePlanSide()).applying(operations, theirs: theirs, me: me)
        side.savedAt = Date().wholeSeconds
        return side
    }
    func publishSpecialDays(_ operations: [SpecialDayOperation], theirs: SpecialDaysSide?,
                            me: PairRole) async throws -> SpecialDaysSide {
        let held = await MainActor.run { SharedStore.shared.snapshot.specialDaysMine }
        var side = (held ?? SpecialDaysSide()).applying(operations, theirs: theirs, me: me)
        side.savedAt = Date().wholeSeconds
        return side
    }
    func publishJarNotes(_ notes: [JarNote], removing ids: [String]) async throws -> CloudSync.JarPublished {
        CloudSync.JarPublished(saved: notes, removed: Set(ids))
    }
    func publishJarOpened(_ opened: JarOpened) async throws -> JarOpened { opened }
    func registerSubscription() async throws {}
    func noteAccountChanged() async {}
    func unpair() async throws {}

    // The seeded pairing is fake: there is no share to create, join or close.
    /// The pairing `CloudSync` commits locally; the link itself goes nowhere.
    func createPairInvite(displayName: String, replacingExisting: Bool) async throws -> URL {
        SharedStore.shared.pairing = PairingInfo(role: .owner, zoneName: AppConfig.coupleZoneName,
                                                 zoneOwnerName: CKCurrentUserDefaultName, pairedAt: Date())
        return URL(string: "https://www.icloud.com/share/demo-invite")!
    }
    func acceptShare(_ metadata: CKShare.Metadata, displayName: String) async throws {
        throw SyncError.shareUnavailable
    }
    func reacceptShare(_ metadata: CKShare.Metadata) async throws {}
    func discoverExistingPairing() async -> PairingDiscovery { .none }
    func rejoin(role: PairRole, zoneID: CKRecordZone.ID, displayName: String) async throws {
        throw SyncError.shareUnavailable
    }
    func shareCheck() async throws -> ShareCheck { ShareCheck(memberCount: nil, invite: .missing) }
    func closeUnusedInvite() async throws { throw SyncError.shareUnavailable }
    func lockIfPartnerOnShare(_ pairing: PairingInfo) async throws -> CloudSync.LockOutcome {
        throw SyncError.shareUnavailable
    }
    func lockPairing() async throws { throw SyncError.shareUnavailable }
    func reopenInvite() async throws { throw SyncError.shareUnavailable }
    func secureInviteIfPartnerJoined() async -> String? { "Demo mode: the share isn't touched." }
    func recordBlockedPartner() async -> [String] { [] }
    func deleteAllSubscriptions(ownedBy userRecordName: String?) async throws {}
}
#endif
