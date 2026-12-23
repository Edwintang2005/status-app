import CloudKit
import Foundation
import os

// Special days: each side writes only its own `Dates` record and reads both. A
// record exists only once someone changes a day: a 1.9 partner is told
// something newer is in use the moment one does.
extension CloudSync {
    /// One side as its record says, each entry bounded on its own (invariant 23);
    /// `nil` when it can't be read.
    static func specialDaysSide(from record: CKRecord, serverTime: Date?) -> SpecialDaysSide? {
        guard let data = record.encryptedValues[Field.entries] as? Data, let parsed = SpecialDaysSide.parse(data) else { return nil }
        if parsed.dropped > 0 {
            datePlanLog.notice("Dropped \(parsed.dropped) special day(s) out of bounds in \(record.recordID.recordName, privacy: .public).")
        }
        let saved = serverTime.flatMap { $0.timeIntervalSince1970.isFinite ? $0.wholeSeconds : nil }
        return SpecialDaysSide(entries: parsed.entries, savedAt: saved)
    }

    /// As `publishDatePlan`: onto the server's copy of ours, against the
    /// partner's latest, change-tag checked and refetched on a conflict (invariant 16).
    func publishSpecialDays(_ operations: [SpecialDayOperation], theirs: SpecialDaysSide?,
                            me: PairRole) async throws -> SpecialDaysSide {
        let pairing = try await requirePairing()
        let database = cloudDatabase(for: pairing)
        let recordID = CKRecord.ID(recordName: pairing.role.datesRecordName, zoneID: zoneID(for: pairing))
        let theirID = CKRecord.ID(recordName: pairing.role.other.datesRecordName, zoneID: zoneID(for: pairing))
        let metadata = recordMetadata
        return try await withZoneRecovery(pairing) {
            try await retryingConflicts("Special days") {
                let fetched = try await database.fetchRecords([recordID, theirID], desiredKeys: nil)
                var theirs = theirs
                if case .success(let record)? = fetched[theirID],
                   let side = Self.specialDaysSide(from: record, serverTime: metadata.savedAt(record)) {
                    theirs = side
                }
                let server: CKRecord?
                switch fetched[recordID] {
                case .success(let record)?: server = record
                case .failure(let error as CKError)? where Self.isUnknownItem(error): server = nil
                case .failure(let error)?: throw error
                case nil: throw SyncError.saveUnconfirmed
                }
                var held = SpecialDaysSide()
                if let server {
                    // A copy it can't read is no basis for a write.
                    guard let side = Self.specialDaysSide(from: server, serverTime: metadata.savedAt(server)) else {
                        throw SyncError.saveUnconfirmed
                    }
                    held = side
                }
                var side = held.applying(operations, theirs: theirs, me: pairing.role)
                // Nothing left to say (a save of a day the partner removed): no write.
                if side == held { return held }
                let record = server ?? CKRecord(recordType: RecordType.dates, recordID: recordID)
                record.encryptedValues[Field.entries] = side.wire()
                let result = try await database.modifyRecords(saving: [record], deleting: [],
                                                              savePolicy: .ifServerRecordUnchanged, atomically: true)
                let saved = try Self.confirmSaved(result, recordID)
                side.savedAt = metadata.savedAt(saved).map { $0.wholeSeconds }
                return side
            }
        }
    }
}
