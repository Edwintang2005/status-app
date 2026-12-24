import Foundation
import Observation
import os

/// The offline-send recovery loops (CLAUDE.md invariants 11, 13, 16): status,
/// anniversary and request republishes, uploads and their retries, the receipt
/// flush, and the fresh start's steps (its record's writes and this device's clear).
/// Every collaborator is injected so the loops run against a fake backend and
/// throwaway stores under `make test`; `AppModel` owns one over the real ones.
/// Each method returns whether local state changed, so the caller can re-read.
@MainActor
@Observable
final class Outbox {
    @ObservationIgnored private let store: SharedStore
    @ObservationIgnored private let index: MomentIndex
    @ObservationIgnored private let statusLog: StatusHistoryLog
    @ObservationIgnored private let jar: JarStore
    @ObservationIgnored private let backend: () -> any SyncBackend
    @ObservationIgnored private let hasMedia: (Moment) -> Bool
    /// Bytes a moment's upload carries, for the retry order: `MomentStore.uploadSize` in the app.
    @ObservationIgnored private let uploadSize: (Moment) -> Int
    /// Wraps each upload: the app's UIKit background task, a pass-through in tests.
    @ObservationIgnored private let protect: @MainActor (String, @MainActor () async throws -> Void) async throws -> Void
    /// Runs after the index lost an entry: `SharedStore.refreshDerived` in the app.
    @ObservationIgnored private let indexChanged: () -> Void
    /// Drops a moment's files: `MomentStore.delete` in the app.
    @ObservationIgnored private let deleteMedia: (String) -> Void
    /// Drops kept recaps (`RecapStore`) when what they show is deleted or cleared.
    @ObservationIgnored private let clearRecaps: () -> Void
    /// A moment reached iCloud, first time or on a retry: Home's "Sent to …".
    @ObservationIgnored var uploaded: (Moment) -> Void
    /// An upload landed with nothing else running and no pass under way: a
    /// pass stands aside while one runs, so `AppModel` sends the rest now.
    @ObservationIgnored var linkFreed: () -> Void = {}
    @ObservationIgnored private let log = Logger(subsystem: AppConfig.appGroupID, category: "Outbox")

    /// The home footer shows "Sending…" while it runs.
    var isRetryingUploads: Bool { uploadGate.isRunning }
    /// Moments being uploaded right now, by id — until the upload itself ends,
    /// not when its caller stops waiting. Observed: they aren't "waiting to
    /// send", and a retry pass must not send them a second time.
    private(set) var uploadsInFlight: Set<String> = []
    /// Background uploads from before a relaunch: adopted once, ahead of the
    /// first retry pass or clear, every caller awaiting the same look.
    @ObservationIgnored private var adoptedBackgroundUploads = false
    @ObservationIgnored private var adoption: Task<Void, Never>?
    /// Every automatic retry's holds: a full iCloud, a throttle, a send refused
    /// outright, the status's backoff. Observed: the footer words a full iCloud.
    private(set) var pacing = RetryPacing()
    /// When a send last failed on a full iCloud (`SendFailure.storageFull`).
    var storageFullAt: Date? { pacing.storageFullAt }
    /// Until when CloudKit asked us to hold off (`SendFailure.throttled`).
    var throttledUntil: Date? { pacing.throttledUntil }

    /// One run of each loop at a time; a caller arriving mid-run is dropped
    /// (`.skipIfBusy`) — the run in progress sends what it was asked to.
    @ObservationIgnored private let statusGate = RunGate()
    @ObservationIgnored private let historyGate = RunGate()
    @ObservationIgnored private let anniversaryGate = RunGate()
    @ObservationIgnored private let requestGate = RunGate()
    @ObservationIgnored private let captionGate = RunGate()
    @ObservationIgnored private let deletionGate = RunGate()
    @ObservationIgnored private let receiptGate = RunGate()
    @ObservationIgnored private let freshStartGate = RunGate()
    @ObservationIgnored private let datePlanGate = RunGate()
    @ObservationIgnored private let specialDaysGate = RunGate()
    @ObservationIgnored private let jarGate = RunGate()
    @ObservationIgnored private let jarOpenedGate = RunGate()
    /// Observed (`RunGate` is): the home footer shows "Sending…" while it runs.
    @ObservationIgnored private let uploadGate = RunGate()
    /// Deletes still owed to iCloud: the footer's "waiting to send" counts them.
    private(set) var owedDeletionCount = 0
    /// Edited captions being sent right now: not "waiting to send".
    private(set) var captionsInFlight: Set<String> = []
    @ObservationIgnored private var receiptFlushTask: Task<Void, Never>?
    /// A receipt write this process gave up on may still land, over any later
    /// one: none settles the receipts until the next launch re-sends.
    @ObservationIgnored private var receiptWriteAbandoned = false

    /// Observed: the fresh start sheet shows "Clearing…" while it runs.
    private(set) var isClearingHistory = false
    /// Why this device's last clear stopped short; `nil` once one finishes.
    private(set) var freshStartFailure: String?

    init(store: SharedStore,
         index: MomentIndex,
         statusLog: StatusHistoryLog,
         jar: JarStore,
         backend: @escaping () -> any SyncBackend,
         hasMedia: @escaping (Moment) -> Bool,
         uploadSize: @escaping (Moment) -> Int = { _ in 0 },
         deleteMedia: @escaping (String) -> Void,
         clearRecaps: @escaping () -> Void,
         protect: @escaping @MainActor (String, @MainActor () async throws -> Void) async throws -> Void,
         indexChanged: @escaping () -> Void,
         uploaded: @escaping (Moment) -> Void = { _ in }) {
        self.store = store
        self.index = index
        self.statusLog = statusLog
        self.jar = jar
        self.backend = backend
        self.hasMedia = hasMedia
        self.uploadSize = uploadSize
        self.deleteMedia = deleteMedia
        self.clearRecaps = clearRecaps
        self.protect = protect
        self.indexChanged = indexChanged
        self.uploaded = uploaded
        self.owedDeletionCount = store.pendingMomentDeletions.count
    }

    // MARK: - Send outcomes

    /// Stamps a full iCloud or a throttle, which hold automatic retries (and a
    /// full iCloud changes the wording).
    @discardableResult
    func noteSendFailed(_ error: Error, sending: RetryPacing.Send = .write, now: Date = Date()) -> SendFailure {
        pacing.noteFailure(error, sending: sending, now: now)
    }

    /// What its landing proves about throttles and space (`RetryPacing.noteSuccess`).
    func noteSendSucceeded(_ sent: RetryPacing.Send = .write) {
        pacing.noteSuccess(sent)
    }

    private func automaticRetryAllowed(now: Date) -> Bool {
        pacing.allowsAutomatic(now: now)
    }

    // MARK: - Republishes

    /// The local status, if its last publish never landed — or only its
    /// `StatusLog` record didn't, which is then all that's sent (the status
    /// save finds its own copy already there and skips). Safe to re-run:
    /// fixed record names, and only this device's role writes them. Automatic
    /// passes back off after repeated failures, and wait out a full iCloud or a throttle.
    @discardableResult
    func republishStatus(automatic: Bool = false, now: Date = Date()) async -> Bool {
        await statusGate.run(.skipIfBusy) { await self.republishStatusPass(automatic: automatic, now: now) } ?? false
    }

    private func republishStatusPass(automatic: Bool, now: Date) async -> Bool {
        guard store.pairing != nil, let owed = store.snapshot.owedStatus else { return false }
        if automatic {
            guard pacing.allowsAutomatic(.status, now: now) else { return false }
        }
        do {
            try await QuickStatus.resend(owed, store: store, backend: backend(), deadline: AppConfig.publishDeadline)
            noteSendSucceeded()
            pacing.clear(.status)
            log.info("Republished the offline status update")
            return true
        } catch {
            if noteSendFailed(error, now: now) != .offline { pacing.backOff(.status, now: now) }
            log.error("Status republish failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Our statuses set offline and replaced before they could send: their
    /// `StatusLog` records, so both histories and a reinstall keep them. Newest
    /// first, `AppConfig.statusLogBackfillBatch` a pass; history, never news.
    @discardableResult
    func republishStatusHistory(automatic: Bool = false, now: Date = Date()) async -> Bool {
        await historyGate.run(.skipIfBusy) { await self.republishStatusHistoryPass(automatic: automatic, now: now) } ?? false
    }

    private func republishStatusHistoryPass(automatic: Bool, now: Date) async -> Bool {
        guard store.pairing != nil else { return false }
        let snapshot = store.snapshot
        // A clear judges records by when they were created: one made now for an
        // older status would outlive a fresh start under way.
        let freshStart = snapshot.freshStart
        guard (freshStart.mine?.stage ?? .idle) == .idle, (freshStart.theirs?.stage ?? .idle) == .idle else { return false }
        let owed = statusLog.unloggedOwn(limit: AppConfig.statusLogBackfillBatch,
                                         excluding: snapshot.mine?.wordsAt,
                                         after: snapshot.freshStart.clearedBefore)
        guard !owed.isEmpty else { return false }
        if automatic, !pacing.allowsAutomatic(.history, now: now) { return false }
        let backend = backend()
        do {
            let saved = try await withDeadline(AppConfig.publishDeadline) { try await backend.publishStatusLogs(owed) }
            statusLog.markLogged(at: saved)
            noteSendSucceeded()
            pacing.clear(.history)
            log.info("Logged \(saved.count) earlier status(es)")
            return !saved.isEmpty
        } catch {
            if noteSendFailed(error, now: now) != .offline { pacing.backOff(.history, now: now) }
            log.error("Status history publish failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Owner only: one fixed record name, and only the owner writes it.
    @discardableResult
    func republishAnniversary(automatic: Bool = false, now: Date = Date()) async -> Bool {
        await anniversaryGate.run(.skipIfBusy) { await self.republishAnniversaryPass(automatic: automatic, now: now) } ?? false
    }

    private func republishAnniversaryPass(automatic: Bool, now: Date) async -> Bool {
        guard store.pairing?.role == .owner else { return false }
        let snapshot = store.snapshot
        guard !snapshot.anniversaryPublished else { return false }
        if automatic, !automaticRetryAllowed(now: now) { return false }
        let backend = backend()
        var current = snapshot
        // A date set while a send is in flight is skipped by this loop's gate, so
        // it goes out here once that send lands (bounded: a slow, busy editor).
        for _ in 0..<Self.supersededResendLimit where !current.anniversaryPublished {
            let anniversary = current.anniversary
            let editedAt = current.anniversaryEditedAt
            // A delete that times out may still land, after a newer date: noted
            // before it goes, so the refresh that sees it land can put that date back.
            if anniversary == nil { store.mutate { $0.anniversaryDeleteInFlightSince = now } }
            let outcome: AnniversaryPublishOutcome
            do {
                outcome = try await withDeadline(AppConfig.publishDeadline) {
                    try await backend.publishAnniversary(anniversary, editedAt: editedAt)
                }
            } catch {
                noteSendFailed(error, now: now)
                // Only a timeout leaves a delete that may still be on its way.
                if anniversary == nil, !(error is CancellationError) {
                    store.mutate { $0.anniversaryDeleteInFlightSince = nil }
                }
                log.error("Anniversary republish failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
            current = store.mutate { $0.settleAnniversaryPublish(anniversary, outcome: outcome) }
            guard store.pairing?.role == .owner else { break }
        }
        log.info("Republished the offline anniversary update")
        return true
    }

    /// Sends a republish makes back to back when the value changed under it.
    static let supersededResendLimit = 3

    /// This side's `DatePlan` operations, oldest first. Only the ones a confirmed
    /// save carried settle (invariant 16); any added meanwhile go next.
    @discardableResult
    func republishDatePlan(automatic: Bool = false, now: Date = Date()) async -> Bool {
        await datePlanGate.run(.skipIfBusy) { await self.republishDatePlanPass(automatic: automatic, now: now) } ?? false
    }

    private func republishDatePlanPass(automatic: Bool, now: Date) async -> Bool {
        guard let role = store.pairing?.role else { return false }
        var current = store.snapshot
        guard !current.datePlanPending.isEmpty else { return false }
        if automatic, !automaticRetryAllowed(now: now) { return false }
        let backend = backend()
        for _ in 0..<Self.supersededResendLimit where !current.datePlanPending.isEmpty {
            let carried = current.datePlanPending
            let theirs = current.datePlanTheirs?.settings
            let saved: DatePlanSide
            do {
                saved = try await withDeadline(AppConfig.publishDeadline) {
                    try await backend.publishDatePlan(carried, theirs: theirs, me: role)
                }
            } catch {
                noteSendFailed(error, now: now)
                log.error("Date plan publish failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
            current = store.mutate {
                $0.settleDatePlanPublish(carried: Set(carried.map(\.id)), saved: saved, me: role)
            }
            guard store.pairing?.role == role else { break }
        }
        noteSendSucceeded()
        log.info("Published date-turn changes")
        return true
    }

    /// This side's special days, as `republishDatePlan`.
    @discardableResult
    func republishSpecialDays(automatic: Bool = false, now: Date = Date()) async -> Bool {
        await specialDaysGate.run(.skipIfBusy) { await self.republishSpecialDaysPass(automatic: automatic, now: now) } ?? false
    }

    private func republishSpecialDaysPass(automatic: Bool, now: Date) async -> Bool {
        guard let role = store.pairing?.role else { return false }
        var current = store.snapshot
        guard !current.specialDaysPending.isEmpty else { return false }
        if automatic, !automaticRetryAllowed(now: now) { return false }
        let backend = backend()
        for _ in 0..<Self.supersededResendLimit where !current.specialDaysPending.isEmpty {
            let carried = current.specialDaysPending
            let theirs = current.specialDaysTheirs
            let saved: SpecialDaysSide
            do {
                saved = try await withDeadline(AppConfig.publishDeadline) {
                    try await backend.publishSpecialDays(carried, theirs: theirs, me: role)
                }
            } catch {
                noteSendFailed(error, now: now)
                log.error("Special days publish failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
            current = store.mutate { $0.settleSpecialDaysPublish(carried: Set(carried.map(\.id)), saved: saved) }
            guard store.pairing?.role == role else { break }
        }
        noteSendSucceeded()
        log.info("Published special days")
        return true
    }

    /// Our jar notes: written, changed or taken back and not yet in iCloud. One
    /// changed mid-flight stays owed, and goes in the next lap.
    @discardableResult
    func republishJar(automatic: Bool = false, now: Date = Date()) async -> Bool {
        await jarGate.run(.skipIfBusy) { await self.republishJarPass(automatic: automatic, now: now) } ?? false
    }

    private func republishJarPass(automatic: Bool, now: Date) async -> Bool {
        guard let pairing = store.pairing else { return false }
        if automatic, !automaticRetryAllowed(now: now) { return false }
        let backend = backend()
        var changed = false
        for _ in 0..<Self.supersededResendLimit {
            let contents = jar.load()
            let (notes, removals) = (contents.unsentNotes, contents.owedRemovals)
            guard !notes.isEmpty || !removals.isEmpty else { break }
            let published: CloudSync.JarPublished
            do {
                published = try await withDeadline(AppConfig.publishDeadline) {
                    try await backend.publishJarNotes(notes, removing: removals)
                }
            } catch {
                noteSendFailed(error, now: now)
                log.error("Jar publish failed: \(error.localizedDescription, privacy: .public)")
                return changed
            }
            // Unlinked meanwhile: this jar is someone else's now.
            guard store.pairing?.sameZone(as: pairing) == true else { return changed }
            jar.mutate { $0.settle(saved: published.saved, removed: published.removed) }
            changed = true
            guard published.saved.count == notes.count, published.removed.count == removals.count else { break }
        }
        if changed { noteSendSucceeded() }
        return changed
    }

    /// Participant only; re-asking overwrites.
    @discardableResult
    func republishAnniversaryRequest(automatic: Bool = false, now: Date = Date()) async -> Bool {
        await requestGate.run(.skipIfBusy) { await self.republishAnniversaryRequestPass(automatic: automatic, now: now) } ?? false
    }

    private func republishAnniversaryRequestPass(automatic: Bool, now: Date) async -> Bool {
        guard store.pairing?.role == .participant else { return false }
        let snapshot = store.snapshot
        guard !snapshot.anniversaryRequestPublished, let asked = snapshot.anniversaryRequestedAt else { return false }
        if automatic, !automaticRetryAllowed(now: now) { return false }
        let backend = backend()
        var date = asked
        for _ in 0..<Self.supersededResendLimit {
            let sending = date
            do {
                try await withDeadline(AppConfig.publishDeadline) { try await backend.publishAnniversaryRequest(at: sending) }
            } catch {
                noteSendFailed(error, now: now)
                log.error("Anniversary request publish failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
            let current = store.mutate { $0.markAnniversaryRequestPublished(sending) }
            guard !current.anniversaryRequestPublished, let newer = current.anniversaryRequestedAt,
                  store.pairing?.role == .participant else { break }
            date = newer
        }
        log.info("Republished the offline anniversary request")
        return true
    }

    // MARK: - Captions

    /// Filed before any network call, like every send (invariant 11);
    /// `republishCaptions` takes it out. `false` when it isn't an own moment here.
    @discardableResult
    func editCaption(of id: String, to caption: String, now: Date = Date()) -> Bool {
        guard index.editCaption(id: id, to: caption, at: now) != nil else { return false }
        clearRecaps()
        indexChanged()
        return true
    }

    /// Own moments whose edited caption hasn't reached CloudKit. One still
    /// uploading waits: it lands with whatever it was sent with, then goes
    /// here. Safe to re-run — the newest words overwrite. Stops at no route, a
    /// full iCloud or a throttle, as the upload retry does.
    @discardableResult
    func republishCaptions(automatic: Bool = false, now: Date = Date()) async -> Bool {
        await captionGate.run(.skipIfBusy) { await self.republishCaptionsPass(automatic: automatic, now: now) } ?? false
    }

    private func republishCaptionsPass(automatic: Bool, now: Date) async -> Bool {
        guard store.pairing != nil else { return false }
        if automatic, !automaticRetryAllowed(now: now) { return false }
        let owed = index.load().filter { moment in
            guard moment.fromMe, moment.uploaded, !moment.captionPublished else { return false }
            return !automatic || pacing.allowsAutomatic(.caption(moment.id), now: now)
        }
        guard !owed.isEmpty else { return false }
        let backend = backend()
        var changed = false
        for moment in owed {
            captionsInFlight.insert(moment.id)
            defer { captionsInFlight.remove(moment.id) }
            do {
                try await withDeadline(AppConfig.publishDeadline) { try await backend.updateCaption(of: moment) }
            } catch {
                log.error("Caption publish failed: \(error.localizedDescription, privacy: .public)")
                switch noteSendFailed(error, now: now) {
                case .storageFull, .offline, .throttled: return changed
                case .rejected:
                    pacing.hold(.caption(moment.id), for: AppConfig.rejectedUploadRetryInterval, now: now)
                    continue
                case .transient: continue
                }
            }
            pacing.clear(.caption(moment.id))
            // Only the words that went: an edit made meanwhile stays owed.
            index.markCaptionPublished(id: moment.id, caption: moment.caption)
            noteSendSucceeded()
            changed = true
        }
        return changed
    }

    // MARK: - Deletions

    /// Off this phone at once — index, files, every surface — and owed to
    /// iCloud until `sendDeletions` confirms it (invariant 11). Own moments,
    /// inside `momentDeleteWindow` or still unsent.
    @discardableResult
    func deleteMoment(_ moment: Moment, now: Date = Date()) -> Bool {
        guard moment.canDelete(now: now) else { return false }
        store.pendingMomentDeletions.insert(moment.id)
        owedDeletionCount = store.pendingMomentDeletions.count
        index.remove(id: moment.id)
        deleteMedia(moment.id)
        clearRecaps()
        indexChanged()
        return true
    }

    /// The owed deletes. One still uploading — last launch's included, or the
    /// share sheet's (`ShareIntake.isClaimed`) — waits for its landing or its
    /// claim to lapse, or the record would come back after the delete. Never
    /// sent is fine: "already gone" counts as done.
    @discardableResult
    func sendDeletions(automatic: Bool = false, now: Date = Date()) async -> Bool {
        await deletionGate.run(.skipIfBusy) { await self.sendDeletionsPass(automatic: automatic, now: now) } ?? false
    }

    private func sendDeletionsPass(automatic: Bool, now: Date) async -> Bool {
        guard store.pairing != nil, !store.pendingMomentDeletions.isEmpty else { return false }
        if automatic, !pacing.allowsAutomaticDeletes(now: now) { return false }
        await adoptBackgroundUploads()
        let shared = store.shareUploadClaims
        let owed = store.pendingMomentDeletions.subtracting(uploadsInFlight)
            .filter { !ShareIntake.isClaimed($0, in: shared, now: now) }
        guard !owed.isEmpty else { return false }
        let backend = backend()
        do {
            let done = try await withDeadline(AppConfig.publishDeadline) {
                try await backend.deleteMoments(ids: owed.sorted())
            }
            store.pendingMomentDeletions.subtract(done)
            owedDeletionCount = store.pendingMomentDeletions.count
            noteSendSucceeded(.delete)
            return !done.isEmpty
        } catch {
            log.error("Moment delete failed: \(error.localizedDescription, privacy: .public)")
            _ = noteSendFailed(error, sending: .delete, now: now)
            return false
        }
    }

    // MARK: - Uploads

    /// Sends one moment already filed in the index with its media on disk, and
    /// marks it uploaded once the record is confirmed. While it runs, a retry
    /// pass leaves it alone (`uploadsInFlight`). Throws without noting the
    /// failure: the caller words it (`AppModel.presentSendFailure`) or the retry
    /// pass notes it. A moment already in flight returns at once.
    ///
    /// The caller waits at most `wait`; the upload runs on while it moves,
    /// stays in flight until it ends, confirms itself if it lands, and notes
    /// its own failure if nobody is waiting for it any more.
    /// Held before a new send is filed, so no retry pass takes it in between;
    /// its `upload(reserved: true)` follows.
    func reserveUpload(_ id: String) {
        uploadsInFlight.insert(id)
    }

    func upload(_ moment: Moment, taskName: String = "moment-upload",
                waitAtMost wait: TimeInterval = AppConfig.uploadDeadline,
                reserved: Bool = false) async throws {
        guard reserved || uploadsInFlight.insert(moment.id).inserted else { return }
        let backend = backend()
        let pairing = store.pairing
        let caller = CallerWaiting()
        let work = Task { @MainActor in
            do {
                let landed = try await land(moment.id, pairing: pairing, taskName: taskName) {
                    try await withStallWatch { progress in try await backend.send(moment, progress: progress) }
                }
                uploadsInFlight.remove(moment.id)
                if landed != nil { confirm(moment) }
            } catch {
                uploadsInFlight.remove(moment.id)
                if caller.isWaiting { caller.failure = error } else { noteSendFailed(error, sending: .upload) }
                throw error
            }
        }
        do {
            try await withDeadline(wait) { try await work.value }
        } catch {
            caller.isWaiting = false
            // The upload failed just as the wait ran out: its reason, not the timeout's.
            if error is CancellationError, let failure = caller.failure { throw failure }
            throw error
        }
    }

    /// Runs `transfer`, then marks the moment uploaded and says whether it was
    /// still pending (a refresh may have filed it first) — or `nil` when the
    /// pairing moved meanwhile: a landing in the old zone isn't a send to this one.
    /// Bookkeeping inside `protect`: ending the assertion lets iOS suspend,
    /// and a file lock taken after it is a 0xdead10cc kill.
    private func land(_ id: String, pairing: PairingInfo?, taskName: String,
                      _ transfer: @escaping @MainActor () async throws -> Void) async throws -> Bool? {
        var wasPending: Bool?
        try await protect(taskName) { [index, store] in
            try await transfer()
            guard let pairing, store.pairing?.sameZone(as: pairing) == true else { return }
            wasPending = index.load().contains { $0.id == id && !$0.uploaded }
            index.markUploaded(ids: [id])
        }
        return wasPending
    }

    private func confirm(_ moment: Moment) {
        noteSendSucceeded(.upload)
        // Deleted while it flew: no "Sent", and the freed link sends the delete.
        if !store.pendingMomentDeletions.contains(moment.id) { uploaded(moment) }
        freeLinkIfIdle()
    }

    /// After a landing, never a failure: re-sending a failed upload at once would loop.
    private func freeLinkIfIdle() {
        if uploadsInFlight.isEmpty, !isRetryingUploads { linkFreed() }
    }

    /// Adopts uploads iCloud carried on with while the app was closed, so a
    /// retry pass doesn't send them again and a clear waits for them. A look
    /// that failed is tried again by the next caller.
    func adoptBackgroundUploads() async {
        guard !adoptedBackgroundUploads else { return }
        if let adoption { return await adoption.value }
        let look = Task { @MainActor in await lookForBackgroundUploads() }
        adoption = look
        await look.value
        adoption = nil
    }

    private func lookForBackgroundUploads() async {
        guard let pairing = store.pairing, let uploads = await backend().resumeUploads() else { return }
        guard store.pairing?.sameZone(as: pairing) == true else {
            // Unlinked during the look: these belong to the old zone.
            uploads.forEach { $0.handle.cancel() }
            return
        }
        adoptedBackgroundUploads = true
        for upload in uploads {
            let id = upload.momentID
            guard uploadsInFlight.insert(id).inserted else {
                // Already being sent again here: iCloud's copy would only double it.
                upload.handle.cancel()
                continue
            }
            Task { @MainActor in
                do {
                    let landed = try await land(id, pairing: pairing, taskName: "moment-resume") {
                        try await withStallWatch { progress in
                            upload.handle.observe(progress)
                            try await upload.handle.value()
                        }
                    }
                    uploadsInFlight.remove(id)
                    // Only a first landing says "Sent"; any landing frees the link.
                    if landed == true, let moment = index.load().first(where: { $0.id == id }) {
                        confirm(moment)
                    } else if landed != nil {
                        // Landed, if not first: still proof a photo fits.
                        noteSendSucceeded(.upload)
                        freeLinkIfIdle()
                    }
                } catch {
                    uploadsInFlight.remove(id)
                    noteSendFailed(error, sending: .upload)
                    log.error("Background upload of \(id, privacy: .public) didn't finish: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    /// Re-sends own moments whose upload never completed; quiet on failure (the
    /// footer says so). Safe to re-run — `send` overwrites a deterministic
    /// record name. `automatic` passes are held off for a while after a full
    /// iCloud or a throttle. Smallest first, one at a time: a pass stops while
    /// any other upload is running, rather than splitting a weak link.
    @discardableResult
    func retryPendingUploads(automatic: Bool, now: Date = Date()) async -> Bool {
        // Not while clearing: a send the clear is deleting would come straight back.
        guard store.pairing != nil, !isRetryingUploads, !isClearingHistory else { return false }
        if automatic, !pacing.allowsAutomaticUploads(now: now) { return false }
        await adoptBackgroundUploads()
        guard !isRetryingUploads, !isClearingHistory else { return false }
        let salvaged = !index.salvagePendingUploads(hasMedia: hasMedia).isEmpty
        // The gate only once there's something to send: "Sending…" means sending,
        // and an empty pass never stands in a clear's or a landing's way.
        guard !pendingUploads(automatic: automatic, now: now).isEmpty else { return salvaged }
        let sent = await uploadGate.run(.skipIfBusy) { await self.retryPendingUploadsPass(automatic: automatic, now: now) }
        return salvaged || sent == true
    }

    /// Own unsent moments a pass may send, smallest first.
    private func pendingUploads(automatic: Bool, now: Date) -> [Moment] {
        let shared = store.shareUploadClaims
        return UploadOrder.smallestFirst(
            index.load().filter { moment in
                guard moment.fromMe, !moment.uploaded, !uploadsInFlight.contains(moment.id) else { return false }
                // A tap sends it anyway: the sheet may be long gone, and a second save only overwrites.
                if automatic, ShareIntake.isClaimed(moment.id, in: shared, now: now) { return false }
                return !automatic || pacing.allowsAutomatic(.upload(moment.id), now: now)
            },
            size: uploadSize)
    }

    private func retryPendingUploadsPass(automatic: Bool, now: Date) async -> Bool {
        guard !isClearingHistory else { return false }
        // Looked at again: a hop has passed since the look that opened the gate.
        let pending = pendingUploads(automatic: automatic, now: now)
        var changed = false

        for moment in pending {
            // Another upload owns the link (or this one) until it ends.
            guard uploadsInFlight.isEmpty else { return changed }
            // Pruned/wiped media can never be delivered; drop the ghost entry
            // rather than retrying forever or falsely marking it uploaded.
            guard hasMedia(moment) else {
                log.error("Dropping pending moment \(moment.id, privacy: .public): its media is gone.")
                index.remove(id: moment.id)
                indexChanged()
                changed = true
                continue
            }
            do {
                try await upload(moment, taskName: "moment-retry")
                pacing.clear(.upload(moment.id))
                changed = true
                log.info("Retried upload of \(moment.id, privacy: .public) successfully")
            } catch {
                log.error("Retry upload of \(moment.id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                // The rest would hit the same full iCloud, throttle or missing route.
                switch noteSendFailed(error, sending: .upload, now: now) {
                case .storageFull, .offline, .throttled: return changed
                case .rejected:
                    pacing.hold(.upload(moment.id), for: AppConfig.rejectedUploadRetryInterval, now: now)
                    continue
                case .transient: continue
                }
            }
        }
        return changed
    }

    /// The media "Clear downloaded media" must leave: own sends not yet in
    /// iCloud (their files are the only copy, and the retry pass drops a
    /// pending entry whose media is gone), uploads in flight, the index's
    /// `newest` (the app would fetch them straight back), favourites (they
    /// open offline) and the widget's picture. Own sends inside the usual cache window stay too: one marked
    /// sent that iCloud never got can be re-sent only while its media is here
    /// (`MomentIndex.requeueMissingUploads`). A corrupt index's unsent sends are
    /// re-queued first, so they count. `nil` for an unreadable index.
    func mediaToKeep(newest: Int = MediaPrefetchPlan.appLimit,
                     ownWindow: Int = AppConfig.momentImageCacheLimit) -> Set<String>? {
        if !index.salvagePendingUploads(hasMedia: hasMedia).isEmpty { indexChanged() }
        guard let all = index.loadReadable() else { return nil }
        var keep = Set(all.prefix(newest).map(\.id))
            .union(all.lazy.filter { $0.fromMe && !$0.uploaded }.map(\.id))
            .union(all.prefix(ownWindow).lazy.filter(\.fromMe).map(\.id))
            .union(all.lazy.filter(\.isFavourite).map(\.id))
            .union(uploadsInFlight)
        if let drawn = store.snapshot.latestPartnerVisualMoment { keep.insert(drawn.id) }
        return keep
    }

    // MARK: - Fresh start

    /// Sent now or not at all — never queued: the epoch is when the ask reaches
    /// iCloud, so an ask sent hours later would clear what arrived meanwhile.
    /// `false` when something else is still waiting to send, or the record moved on.
    func askForFreshStart() async throws -> Bool {
        guard store.pairing != nil, store.snapshot.freshStart.pendingIntent == nil else { return false }
        let backend = backend()
        let result = try await withDeadline(AppConfig.publishDeadline) { try await backend.publishFreshStart(.ask) }
        store.mutate { $0.freshStart.asked(result) }
        if case .refused = result { return false }
        return true
    }

    /// Applies `intent` to the local copy and sends it; a failure leaves it
    /// queued for the next pass. `nil` when it can't apply to what's held or
    /// didn't land; a refusal comes back with the server's copy already adopted.
    @discardableResult
    func publishFreshStart(_ intent: FreshStartIntent) async -> FreshStartPublishResult? {
        guard store.pairing != nil else { return nil }
        var began = false
        store.mutate { began = $0.freshStart.begin(intent) }
        guard began else { return nil }
        let backend = backend()
        do {
            let result = try await withDeadline(AppConfig.publishDeadline) { try await backend.publishFreshStart(intent) }
            store.mutate { $0.freshStart.published(intent, result) }
            return result
        } catch {
            noteSendFailed(error)
            log.error("Fresh start publish failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Moves the fresh start on a step at a time (`FreshStartPolicy.nextStep`):
    /// a queued write, the asker's commit, a both-asked conversion, this
    /// device's clear and its completion. App only. `true` when anything moved.
    /// `automatic` (the recovery pass) waits out a throttle or a full iCloud.
    @discardableResult
    func advanceFreshStart(automatic: Bool = false, now: Date = Date()) async -> Bool {
        await freshStartGate.run(.skipIfBusy) { await self.advanceFreshStartPass(automatic: automatic, now: now) } ?? false
    }

    private func advanceFreshStartPass(automatic: Bool, now: Date) async -> Bool {
        if automatic, !automaticRetryAllowed(now: now) { return false }
        guard let role = store.pairing?.role else { return false }
        var changed = false
        // Bounded: every step either moves the state on or ends the pass.
        for _ in 0..<6 {
            guard let step = FreshStartPolicy.nextStep(store.snapshot.freshStart, role: role) else { break }
            switch step {
            case .publish(let intent):
                guard await publishFreshStart(intent) != nil else { return changed }
            case .clear(let epoch):
                guard await clearHistory(before: epoch) else { return changed }
            }
            changed = true
        }
        return changed
    }

    /// The zone half first; this device's own copy only once it's done, so a
    /// failed pass leaves nothing half-cleared here and simply runs again.
    /// Never on a locked phone: without the keys the commit can't be re-read.
    private func clearHistory(before epoch: Date) async -> Bool {
        guard !isClearingHistory else { return false }
        // Claimed before the look below, so a retry pass can't slip in during it.
        isClearingHistory = true
        defer { isClearingHistory = false }
        // No upload running either, last launch's or the share sheet's included: one
        // could land mid-clear. Standing aside here, the clear runs again once the
        // link frees (`linkFreed`), or at the next recovery pass once the claim lapses.
        await adoptBackgroundUploads()
        guard let pairing = store.pairing, SharedStore.protectedDataAvailable,
              !isRetryingUploads, uploadsInFlight.isEmpty,
              !ShareIntake.anyClaimed(in: store.shareUploadClaims) else { return false }
        let keep = store.snapshot.mine?.wordsAt
        let backend = backend()
        var cleared = false
        do {
            // Bookkeeping inside `protect` too (invariant 19): locking the phone
            // right after agreeing mustn't suspend this between its file writes.
            try await protect("fresh-start") { [self] in
                let zone = try await withDeadline(AppConfig.freshStartDeadline) {
                    try await backend.clearHistory(before: epoch, keepingStatusLogAt: keep)
                }
                guard store.pairing?.sameZone(as: pairing) == true else { return }
                // Unreadable isn't empty (invariant 15): nothing is judged against a blank list.
                guard let moments = index.loadReadable(), let statuses = statusLog.loadReadable() else {
                    freshStartFailure = String(localized: "This iPhone's history couldn't be read just now.")
                    return
                }
                let snapshot = store.snapshot
                let keeping = Set([snapshot.mine.map { FreshStartPolicy.LogKey(fromMe: true, at: $0.wordsAt) },
                                   snapshot.theirs.map { FreshStartPolicy.LogKey(fromMe: false, at: $0.wordsAt) }]
                    .compactMap { $0 })
                let purge = FreshStartPolicy.purge(moments: moments, log: statuses, zone: zone,
                                                   epoch: epoch, keeping: keeping)
                index.remove(ids: Set(purge.momentIDs))
                purge.momentIDs.forEach(deleteMedia)
                statusLog.remove(fromMe: true, at: purge.myLogs)
                statusLog.remove(fromMe: false, at: purge.theirLogs)
                // The quick-status widget's recents come from the log, not `WidgetContent`.
                if !purge.myLogs.isEmpty { store.requestWidgetReload() }
                indexChanged()
                // A recap shows the cleared history.
                clearRecaps()
                // The receipt record went with the clear; what's left is published afresh.
                store.mutate {
                    $0.freshStart.finished(epoch)
                    $0.receiptsDirty = true
                    // Cleared before anyone said so: there's nothing left to announce.
                    $0.settleOwed(Set(purge.momentIDs))
                }
                freshStartFailure = nil
                cleared = true
                log.notice("Fresh start: cleared \(purge.momentIDs.count) moments and \(purge.myLogs.count + purge.theirLogs.count) statuses here.")
            }
        } catch {
            freshStartFailure = error is CancellationError
                ? String(localized: "iCloud took too long to answer.")
                : (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            log.error("Fresh start clear failed: \(error.localizedDescription, privacy: .public)")
        }
        return cleared
    }

    // MARK: - Read receipts

    /// Seen-state of the partner's moments, newest first, capped. `.distantPast`
    /// marks entries seen before per-moment timestamps existed ("seen", no time).
    nonisolated static func seenMap(from history: [Moment], limit: Int = AppConfig.receiptMapLimit) -> [String: Date] {
        var map: [String: Date] = [:]
        for moment in history where !moment.fromMe && moment.seen {
            map[moment.id] = moment.seenAt ?? .distantPast
            if map.count >= limit { break }
        }
        return map
    }

    /// Flushes the receipts `delay` after the last call: paging through new
    /// photos marks each seen, and one write covers them all.
    func scheduleReceiptFlush(after delay: TimeInterval = AppConfig.receiptDebounce) {
        receiptFlushTask?.cancel()
        receiptFlushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.flushReceipts()
        }
    }

    /// Now, not after the debounce — going to the background.
    func flushReceiptsNow() async {
        receiptFlushTask?.cancel()
        receiptFlushTask = nil
        await flushReceipts()
    }

    /// Which of the partner's jar notes we opened, under the receipts' rules
    /// (invariant 13): receipts off retracts. The save is change-tag checked, so
    /// one given up on can't land over a later one and nothing stays unsettled.
    func flushJarOpened(automatic: Bool = false, now: Date = Date()) async {
        if automatic, !automaticRetryAllowed(now: now) { return }
        await jarOpenedGate.run(.skipIfBusy) {
            await self.flushJarOpenedPass()
            return true
        }
    }

    private func flushJarOpenedPass() async {
        guard let pairing = store.pairing else { return }
        let backend = backend()
        for _ in 0..<Self.supersededResendLimit {
            var claimed: (list: JarOpened, revision: Int)?
            let receipts = store.readReceiptsEnabled
            // On the server from here, whatever this call reports: a retraction must follow it.
            jar.mutate {
                guard let list = $0.openedToPublish(receipts: receipts) else { return }
                claimed = (list, $0.openedRevision)
                if !list.opened.isEmpty { $0.openedOnServer = true }
            }
            guard let claimed else { return }
            do {
                let landed = try await withDeadline(AppConfig.publishDeadline) {
                    try await backend.publishJarOpened(claimed.list)
                }
                guard store.pairing?.sameZone(as: pairing) == true else { return }
                jar.mutate { $0.settleOpened(landed, revision: claimed.revision) }
            } catch {
                noteSendFailed(error, now: Date())
                log.error("Jar opened publish failed: \(error.localizedDescription, privacy: .public)")
                return
            }
        }
    }

    /// Publishes this device's receipts while they're dirty. The flag is claimed
    /// before the network call, like the nudge cooldown: a `markSeen` or toggle
    /// landing mid-flight re-dirties it and the loop publishes that too; a
    /// failure re-sets it for the next refresh. Disabled publishes an empty map.
    /// The claim marks the receipts unsettled; only a confirmed write, with none
    /// abandoned in this process, settles them. `automatic` (the recovery pass)
    /// waits out a throttle or a full iCloud, leaving them dirty.
    func flushReceipts(automatic: Bool = false, now: Date = Date()) async {
        if automatic, !automaticRetryAllowed(now: now) { return }
        await receiptGate.run(.skipIfBusy) {
            await self.flushReceiptsPass()
            return true
        }
    }

    private func flushReceiptsPass() async {
        guard store.pairing != nil else { return }
        let backend = backend()
        while store.claimReceiptsDirty() {
            let enabled = store.readReceiptsEnabled
            let map = enabled ? Self.seenMap(from: index.load()) : [:]
            let statusSeen = enabled ? store.snapshot.partnerStatusSeen : nil
            do {
                try await withDeadline(AppConfig.publishDeadline) {
                    try await backend.publishReceipts(map, statusSeen: statusSeen)
                }
            } catch {
                // Only a write that may have reached iCloud (a timeout, an unknown
                // failure) can land late over a newer one; offline, refused, full
                // or throttled, it never went.
                if noteSendFailed(error) == .transient { receiptWriteAbandoned = true }
                log.error("Receipt publish failed: \(error.localizedDescription, privacy: .public)")
                store.mutate { $0.receiptsDirty = true }
                return
            }
            if !receiptWriteAbandoned {
                store.mutate { $0.receiptsUnsettled = false }
            }
        }
    }
}

// MARK: - The flags' rules

extension Snapshot {
    /// Invariant 16: a late-finishing publish must not mark a newer offline edit delivered.
    mutating func markStatusPublished(_ payload: StatusPayload) {
        guard mine?.updatedAt == payload.updatedAt else { return }
        myStatusPublished = true
    }

    mutating func markAnniversaryPublished(_ published: Anniversary?) {
        guard anniversary == published else { return }
        anniversaryPublished = true
    }

    /// What publishing `sent` found. Written or deleted: published, and — written
    /// onto nothing, or a delete done — no delete of ours is still on its way.
    /// A newer edit already there: taken in place of ours, unless ours moved on since.
    mutating func settleAnniversaryPublish(_ sent: Anniversary?, outcome: AnniversaryPublishOutcome) {
        switch outcome {
        case .done(let foundRecord):
            if sent == nil || !foundRecord { anniversaryDeleteInFlightSince = nil }
            markAnniversaryPublished(sent)
        case .superseded(let newer, let stamp):
            if sent == nil { anniversaryDeleteInFlightSince = nil }
            guard anniversary == sent else { return }
            anniversary = newer
            anniversaryEditedAt = stamp
            anniversaryPublished = true
        }
    }

    mutating func markAnniversaryRequestPublished(_ date: Date) {
        guard anniversaryRequestedAt == date else { return }
        anniversaryRequestPublished = true
    }

    /// Own records changed here that haven't reached iCloud yet — counted in the
    /// home footer beside pending moments. Mirrors the republish guards.
    func unpublishedCount(role: PairRole) -> Int {
        var count = myStatusPublished || mine == nil ? 0 : 1
        if role == .owner, !anniversaryPublished { count += 1 }
        if role == .participant, !anniversaryRequestPublished, anniversaryRequestedAt != nil { count += 1 }
        if freshStart.pendingIntent != nil { count += 1 }
        if !datePlanPending.isEmpty { count += 1 }
        if !specialDaysPending.isEmpty { count += 1 }
        return count
    }

    /// `true` (and cleared) when receipts were waiting to publish.
    mutating func claimReceiptsDirty() -> Bool {
        guard receiptsDirty else { return false }
        receiptsDirty = false
        receiptsUnsettled = true
        return true
    }

    /// Launch: the last process may have died mid-write or left one abandoned,
    /// which can land late over a newer one — publish once more. Called before
    /// any await, so the scene's own recovery pass picks it up.
    mutating func rearmUnsettledReceipts() {
        if receiptsUnsettled { receiptsDirty = true }
    }

    /// The status read receipt for the status `shown` on screen, forward only:
    /// a re-delivered older status must not re-stamp. Keyed by the words' date,
    /// so a rename neither re-stamps "seen just now" nor loses the receipt.
    /// `true` when it moved (and receipts are now dirty).
    mutating func stampPartnerStatusSeen(_ shown: StatusPayload?, at now: Date) -> Bool {
        guard let theirs = shown, theirs.updatedAt > .distantPast,
              (partnerStatusSeen?.statusUpdatedAt ?? .distantPast) < theirs.wordsAt else { return false }
        partnerStatusSeen = StatusSeen(statusUpdatedAt: theirs.wordsAt, seenAt: now)
        receiptsDirty = true
        return true
    }
}

extension SharedStore {
    /// `Snapshot.claimReceiptsDirty` under the snapshot lock.
    func claimReceiptsDirty() -> Bool {
        var claimed = false
        mutate { claimed = $0.claimReceiptsDirty() }
        return claimed
    }
}

/// Whether `Outbox.upload`'s caller is still waiting: once it isn't, the
/// upload words its own failure.
@MainActor
private final class CallerWaiting {
    var isWaiting = true
    /// What the upload failed with while still awaited.
    var failure: Error?
}
