import CloudKit
import Foundation
import os

// The heart. Claims the cooldown under the lock before any network call
// (CLAUDE.md invariant 7).
extension CloudSync {
    /// Writes the partner-visible nudge record. Its own record type, so its
    /// subscription can carry a real alert. Returns `false` if the cooldown hasn't elapsed.
    @discardableResult
    func sendNudge() async throws -> Bool {
        let store = self.stores.shared
        // Whole seconds: `now` is read back from the snapshot (ISO-8601, no
        // fraction) in the failure path and compared for equality.
        let now = Date().wholeSeconds

        // Check and claim inside one `mutate` under the cross-process lock: the
        // app and the widget intent run in different processes, and an unlocked
        // check let two nudges through one cooldown.
        let allowed = await MainActor.run { () -> Bool in
            var claimed = false
            _ = store.mutate { claimed = $0.claimNudgeCooldown(now: now) }
            return claimed
        }
        guard allowed else { return false }

        do {
            let pairing = try await requirePairing()
            let database = self.database(for: pairing)
            let recordID = CKRecord.ID(recordName: pairing.role.nudgeRecordName,
                                       zoneID: zoneID(for: pairing))

            return try await withZoneRecovery(pairing) {
                let sent = try await saveNudge(to: recordID, in: database, at: now)
                await MainActor.run {
                    _ = store.mutate { snapshot in
                        snapshot.mine?.nudgeCount = sent.count
                        snapshot.mine?.nudgeBurst = sent.burst
                        snapshot.mine?.lastNudgeAt = now
                        snapshot.lastNudgeFailedAt = nil
                    }
                }
                return true
            }
        } catch {
            // Release the cooldown for immediate retry and record the failure —
            // the lock-screen widget has no other way to show an offline tap
            // didn't send. Only if our own claim is still standing: another
            // process may have claimed (and sent) since, and clearing that
            // live cooldown would let a second nudge straight through.
            await MainActor.run {
                _ = store.mutate { snapshot in
                    guard snapshot.lastNudgeSentAt == now else { return }
                    snapshot.lastNudgeSentAt = nil
                    snapshot.lastNudgeFailedAt = Date()
                    // Handed over but refused: no ✓ beside the failure.
                    if let issued = snapshot.lastNudgeIssuedAt, issued >= now { snapshot.lastNudgeIssuedAt = nil }
                }
            }
            throw error
        }
    }

    /// Increments and saves the nudge record; returns what it wrote. Built on
    /// the cached copy (`SharedStore.nudgeRecordCache`), so the lock-screen
    /// heart's whole send is one round trip inside its budget; a conflict hands
    /// back the server's copy to count on (invariant 16, three attempts in all),
    /// and a cached record that's gone is fetched, not read as the zone gone.
    func saveNudge(to recordID: CKRecord.ID,
                   in database: CKDatabase,
                   at now: Date) async throws -> (count: Int, burst: Int) {
        var record: CKRecord
        var last: (burst: Int?, sentAt: Date?)
        var fromCache = false
        if let cached = await MainActor.run(body: { self.stores.shared.nudgeRecordCache }),
           let copy = Self.record(fromSystemFields: cached.systemFields), copy.recordID == recordID {
            copy[Field.count] = cached.count as CKRecordValue
            record = copy
            last = (cached.burst, cached.sentAt)
            fromCache = true
        } else {
            record = try await fetchRecord(recordID, in: database)
                ?? CKRecord(recordType: RecordType.nudge, recordID: recordID)
            last = Self.lastHeart(on: record)
        }
        for attempt in 1...3 {
            // The intent's deadline cancels rather than waits; the failure path
            // must get to release the cooldown before WidgetKit suspends us.
            try Task.checkCancellation()
            let next = Self.writeHeart(on: record, after: last, at: now)
            do {
                // Stamped before the hand-off, so a deadline after it never reads as a failure.
                await MainActor.run {
                    _ = self.stores.shared.mutate { $0.lastNudgeIssuedAt = Date().wholeSeconds }
                }
                let saved = try await Self.saveNudgeRecord(record, in: database)
                await MainActor.run {
                    self.stores.shared.nudgeRecordCache = .init(systemFields: Self.systemFields(of: saved), count: next.count,
                                                                burst: next.burst, sentAt: now)
                }
                return next
            } catch let error as CKError where attempt < 3 && Self.isServerRecordChanged(error) {
                log.notice("Nudge conflict (attempt \(attempt)); counting on the server copy.")
                if let server = error.serverRecord {
                    record = server
                } else if let fetched = try await fetchRecord(recordID, in: database) {
                    record = fetched
                } else {
                    throw error
                }
                last = Self.lastHeart(on: record)
            } catch let error as CKError where fromCache && Self.isUnknownItem(error) {
                fromCache = false
                record = try await fetchRecord(recordID, in: database)
                    ?? CKRecord(recordType: RecordType.nudge, recordID: recordID)
                last = Self.lastHeart(on: record)
            }
        }
        throw SyncError.saveUnconfirmed
    }

    /// The heart a record holds, for the next one's place. Read before `writeHeart` overwrites it.
    static func lastHeart(on record: CKRecord) -> (burst: Int?, sentAt: Date?) {
        (heartBurst(of: record), record[Field.sentAt] as? Date)
    }

    /// One more heart. All four fields on every save, the cached copy's too, so
    /// the place a receiver reads is always this save's (`heartBurst(of:)`).
    static func writeHeart(on record: CKRecord, after last: (burst: Int?, sentAt: Date?),
                           at now: Date) -> (count: Int, burst: Int) {
        // Clamped: the share lets the partner write this record too, and a
        // planted `Int.max` would trap the increment on every tap.
        let count = min(max(record[Field.count] as? Int ?? 0, 0), AppConfig.nudgeCountCeiling) + 1
        let burst = AnnouncementPolicy.nextHeartPlace(after: last.burst, sentAt: last.sentAt, now: now)
        record[Field.count] = count as CKRecordValue
        record[Field.sentAt] = now as CKRecordValue
        record[Field.burst] = burst as CKRecordValue
        record[Field.burstAt] = now as CKRecordValue
        return (count, burst)
    }

    /// Long-lived and never cancelled once handed over: iCloud finishes it even
    /// if the widget's process is suspended or ended, so a tap lands promptly
    /// instead of when the extension next wakes. Confirmed by the record's own
    /// result (invariant 22); change-tag checked, as two racing taps would
    /// otherwise write the same count and the second heart arrive silent.
    static func saveNudgeRecord(_ record: CKRecord, in database: CKDatabase) async throws -> CKRecord {
        let operation = nudgeOperation(record)
        return try await withCheckedThrowingContinuation { continuation in
            attachNudge(operation, recordID: record.recordID) { continuation.resume(with: $0) }
            database.add(operation)
        }
    }

    static func nudgeOperation(_ record: CKRecord) -> CKModifyRecordsOperation {
        let operation = CKModifyRecordsOperation(recordsToSave: [record], recordIDsToDelete: nil)
        operation.savePolicy = .ifServerRecordUnchanged
        operation.configuration.isLongLived = true
        operation.configuration.qualityOfService = .userInitiated
        return operation
    }

    static func attachNudge(_ operation: CKModifyRecordsOperation,
                            recordID: CKRecord.ID,
                            completion: @escaping @Sendable (Result<CKRecord, Error>) -> Void) {
        let saved = SavedNudge()
        operation.perRecordSaveBlock = { id, result in
            if id == recordID { saved.set(result) }
        }
        operation.modifyRecordsResultBlock = { result in
            switch (saved.get(), result) {
            case (let own?, _): completion(own)
            case (nil, .failure(let error)): completion(.failure(error))
            case (nil, .success): completion(.failure(SyncError.saveUnconfirmed))
            }
        }
    }

    static func systemFields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    static func record(fromSystemFields data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    /// Our nudge record arrived in a delta (another device of ours saved it):
    /// the cache follows, so the next tap's save doesn't start with a conflict.
    func cacheNudgeRecord(_ record: CKRecord) async {
        let count = min(max(record[Field.count] as? Int ?? 0, 0), AppConfig.nudgeCountCeiling)
        let last = Self.lastHeart(on: record)
        await MainActor.run {
            self.stores.shared.nudgeRecordCache = .init(systemFields: Self.systemFields(of: record), count: count,
                                                        burst: last.burst, sentAt: last.sentAt)
        }
    }

    private final class SavedNudge: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<CKRecord, Error>?
        func set(_ result: Result<CKRecord, Error>) { lock.withLock { self.result = result } }
        func get() -> Result<CKRecord, Error>? { lock.withLock { result } }
    }
}
