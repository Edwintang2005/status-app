import CloudKit
import Foundation
import os

// Date turns: each side writes only its own `DatePlan` record and reads both.
extension CloudSync {
    /// One side as its record says, every value bounded (invariant 23), each
    /// event on its own; `nil` when it's unreadable (no `events`, the probe).
    static func datePlanSide(from record: CKRecord, serverTime: Date?, now: Date = Date()) -> DatePlanSide? {
        guard let eventsData = record.encryptedValues[Field.events] as? Data else { return nil }
        let parsed = DatePlanSide.parseEvents(eventsData, serverTime: serverTime, now: now)
        if parsed.dropped > 0 {
            datePlanLog.notice("Dropped \(parsed.dropped) date-turn event(s) out of bounds in \(record.recordID.recordName, privacy: .public).")
        }
        let settings = (record.encryptedValues[Field.settings] as? Data)
            .flatMap { DateTurnSettings.parse($0, serverTime: serverTime, now: now) }
        let joinedAt = (record.encryptedValues[Field.joinedAt] as? Date)
            .flatMap { $0.timeIntervalSince1970.isFinite ? TrustedTime.plausible($0, serverTime: serverTime, now: now) : nil }
        let saved = serverTime.flatMap { $0.timeIntervalSince1970.isFinite ? $0.wholeSeconds : nil }
        return DatePlanSide(settings: settings, joinedAt: joinedAt, events: parsed.events, savedAt: saved)
    }

    /// Writes onto `record` only what `operations` changed — a copy another
    /// build wrote keeps the rest — and `events` whenever the record is new.
    static func write(_ side: DatePlanSide, changedBy operations: [DatePlanOperation],
                      onto record: CKRecord, isNew: Bool) {
        var settings = false, joined = false, events = isNew
        for operation in operations {
            switch operation.change {
            case .settings, .edit: settings = true
            case .joined: joined = true
            case .close: events = true
            }
        }
        if settings, let copy = side.settings?.settings { record.encryptedValues[Field.settings] = copy.wire() }
        if joined { record.encryptedValues[Field.joinedAt] = side.joinedAt }
        if events { record.encryptedValues[Field.events] = DatePlanSide.wireEvents(side.events) }
    }

    /// A new record with every field set: what the schema seeding saves.
    static func datePlanRecord(_ side: DatePlanSide, id: CKRecord.ID) -> CKRecord {
        let record = CKRecord(recordType: RecordType.datePlan, recordID: id)
        record.encryptedValues[Field.settings] = side.settings?.settings?.wire()
        record.encryptedValues[Field.joinedAt] = side.joinedAt
        record.encryptedValues[Field.events] = DatePlanSide.wireEvents(side.events)
        return record
    }

    /// Applies `operations` to the server's copy of our record and saves it,
    /// change-tag checked, refetching on a conflict (invariant 16) — so another
    /// of our devices' save is built on, never overwritten. Returns what it saved.
    func publishDatePlan(_ operations: [DatePlanOperation], theirs: DateTurnSettings.Copy?,
                         me: PairRole) async throws -> DatePlanSide {
        let pairing = try await requirePairing()
        let database = cloudDatabase(for: pairing)
        let recordID = CKRecord.ID(recordName: pairing.role.datePlanRecordName, zoneID: zoneID(for: pairing))
        let theirID = CKRecord.ID(recordName: pairing.role.other.datePlanRecordName, zoneID: zoneID(for: pairing))
        let metadata = recordMetadata
        return try await withZoneRecovery(pairing) {
            try await retryingConflicts("Date plan") {
                let fetched = try await database.fetchRecords([recordID, theirID], desiredKeys: nil)
                // The partner's latest too, so an edit lands on the copy really in force; unreadable, as held.
                var theirs = theirs
                if case .success(let record)? = fetched[theirID],
                   let copy = Self.datePlanSide(from: record, serverTime: metadata.savedAt(record))?.settings,
                   copy.rev > theirs?.rev ?? -1 {
                    theirs = copy
                }
                let server: CKRecord?
                switch fetched[recordID] {
                case .success(let record)?: server = record
                case .failure(let error as CKError)? where Self.isUnknownItem(error): server = nil
                case .failure(let error)?: throw error
                case nil: throw SyncError.saveUnconfirmed
                }
                let held: DatePlanSide?
                if let server {
                    // The app holds the share's keys: a copy it can't read is no basis for a write.
                    guard let side = Self.datePlanSide(from: server, serverTime: metadata.savedAt(server)) else {
                        throw SyncError.saveUnconfirmed
                    }
                    held = side
                } else {
                    held = nil
                }
                let side = (held ?? DatePlanSide()).applying(operations, theirs: theirs, me: pairing.role)
                let record = server ?? CKRecord(recordType: RecordType.datePlan, recordID: recordID)
                Self.write(side, changedBy: operations, onto: record, isNew: server == nil)
                let result = try await database.modifyRecords(saving: [record], deleting: [],
                                                              savePolicy: .ifServerRecordUnchanged, atomically: true)
                let saved = try Self.confirmSaved(result, recordID)
                var confirmed = side
                confirmed.savedAt = metadata.savedAt(saved).map { $0.wholeSeconds }
                return confirmed
            }
        }
    }

    static let datePlanLog = Logger(subsystem: AppConfig.appGroupID, category: "DatePlan")
}
