import CloudKit
import Foundation

// The record types 1.9 deployed for 2.0: their builders and parsers. Fixed: a
// Production field can't change its type or encryption.
extension CloudSync {
    /// A `Dates` record: its entries as JSON, always written (`[]` empty), the probe.
    static func datesRecord(entries: Data, id: CKRecord.ID) -> CKRecord {
        let record = CKRecord(recordType: RecordType.dates, recordID: id)
        record.encryptedValues[Field.entries] = entries
        return record
    }

    /// A `JarNote`: its words (the probe), a letter's label, its kind in plaintext.
    static func jarNoteRecord(_ note: JarNote, id: CKRecord.ID) -> CKRecord {
        fill(CKRecord(recordType: RecordType.jarNote, recordID: id), with: note)
    }

    static func fill(_ record: CKRecord, with note: JarNote) -> CKRecord {
        record.encryptedValues[Field.body] = note.body
        record.encryptedValues[Field.openWhen] = note.openWhen
        record[Field.kind] = note.kind.raw as CKRecordValue
        return record
    }

    /// A note as read, capped (invariant 23); `nil` unreadable or not a note.
    static func jarNote(from record: CKRecord, role: PairRole) -> JarNote? {
        guard record.recordType == RecordType.jarNote,
              let id = role.jarNoteID(fromRecordName: record.recordID.recordName),
              isSafeMomentID(id),
              let body = record.encryptedValues[Field.body] as? String else { return nil }
        let label = (record.encryptedValues[Field.openWhen] as? String).map { String($0.prefix(JarNote.labelLimit)) }
        let kind = (record[Field.kind] as? String).map(JarNote.Kind.init(raw:)) ?? .text
        return JarNote(id: id, body: String(body.prefix(JarNote.bodyLimit)), openWhen: label, kind: kind)
    }

    /// A `Jar` record: which of the partner's notes were opened, and when.
    static func jarRecord(_ opened: JarOpened, id: CKRecord.ID) -> CKRecord {
        let record = CKRecord(recordType: RecordType.jar, recordID: id)
        record.encryptedValues[Field.opened] = opened.wire()
        return record
    }

    static func jarOpened(from record: CKRecord, serverTime: Date?) -> JarOpened? {
        guard let data = record.encryptedValues[Field.opened] as? Data else { return nil }
        return JarOpened.parse(data, serverTime: serverTime)
    }
}

#if DEBUG
extension CloudSync {
    static let schemaSeedZoneName = "SchemaSeedZone"

    /// Diagnostics' "Create schema records": one record of each new type, every
    /// field set through the real builders, saved in a throwaway private zone so
    /// the Development schema gains them; each confirmed, then the zone deleted.
    /// - Returns: a line per step.
    func seedSchema(now: Date = Date()) async throws -> [String] {
        let database = container.privateCloudDatabase
        let zoneID = CKRecordZone.ID(zoneName: Self.schemaSeedZoneName, ownerName: CKCurrentUserDefaultName)
        let zones = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
        guard let zone = zones.saveResults[zoneID] else { throw SyncError.saveUnconfirmed }
        _ = try zone.get()
        let week = Week.containing(now, calendar: DatePlanPolicy.localCalendar)
        let settings = DateTurnSettings(rev: 1, dates: .fortnightly, fancy: .monthly, firstTurn: .owner, startsWeek: week)
        let event = DateTurnEvent(turn: 0, week: week, kind: .planned, fancy: true,
                                  next: DatePlanPolicy.next(after: week, planned: .fortnightly))
        let side = DatePlanSide(settings: .understood(settings), joinedAt: now.wholeSeconds, events: [event])
        let nudge = CKRecord(recordType: RecordType.nudge, recordID: CKRecord.ID(recordName: "seed-nudge", zoneID: zoneID))
        nudge[Field.count] = 1 as CKRecordValue
        nudge[Field.sentAt] = now.wholeSeconds as CKRecordValue
        nudge[Field.burst] = 0 as CKRecordValue
        nudge[Field.burstAt] = now.wholeSeconds as CKRecordValue
        let records = [
            Self.datePlanRecord(side, id: CKRecord.ID(recordName: "seed-dateplan", zoneID: zoneID)),
            Self.datesRecord(entries: Data("[]".utf8), id: CKRecord.ID(recordName: "seed-dates", zoneID: zoneID)),
            Self.jarNoteRecord(JarNote(id: "seed", body: "Seed", openWhen: "you miss me"),
                               id: CKRecord.ID(recordName: "seed-jarnote", zoneID: zoneID)),
            Self.jarRecord(JarOpened(opened: ["seed": now]), id: CKRecord.ID(recordName: "seed-jar", zoneID: zoneID)),
            nudge,
        ]
        var lines: [String] = []
        let result = try await database.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys, atomically: false)
        for record in records {
            do {
                _ = try Self.confirmSaved(result, record.recordID)
                lines.append("\(record.recordType): saved")
            } catch {
                lines.append("\(record.recordType): \(error.localizedDescription)")
            }
        }
        let deleted = try await database.modifyRecordZones(saving: [], deleting: [zoneID])
        do {
            try Self.confirmZoneDeleted(deleted.deleteResults, zoneID)
            lines.append("Seed zone deleted")
        } catch {
            lines.append("Seed zone not deleted: \(error.localizedDescription)")
        }
        return lines
    }
}
#endif
