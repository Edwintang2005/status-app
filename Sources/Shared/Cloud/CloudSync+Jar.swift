import CloudKit
import Foundation
import os

// The jar: each side writes its own `JarNote`s and its own `Jar` (which of the
// partner's it opened), so a note is only ever written by its author.
extension CloudSync {
    /// What a publish got through; the rest stays owed.
    struct JarPublished: Equatable, Sendable {
        var saved: [JarNote] = []
        var removed: Set<String> = []
    }

    /// Saves notes and deletes the ones taken back, each confirmed on its own.
    /// Change-tag checked, so a save given up on can't land over later words.
    /// Throws only when none went.
    func publishJarNotes(_ notes: [JarNote], removing ids: [String]) async throws -> JarPublished {
        let pairing = try await requirePairing()
        let database = cloudDatabase(for: pairing)
        let zone = zoneID(for: pairing)
        let recordID = { (id: String) in CKRecord.ID(recordName: pairing.role.jarNoteRecordName(id: id), zoneID: zone) }
        return try await withZoneRecovery(pairing) {
            var published = JarPublished()
            var failure: Error?
            for batch in ids.chunked(into: 100) {
                let result = try await database.modifyRecords(saving: [], deleting: batch.map(recordID),
                                                              savePolicy: .ifServerRecordUnchanged, atomically: false)
                for id in batch {
                    do {
                        try Self.confirmDeleted(result, recordID(id))
                        published.removed.insert(id)
                    } catch let error as CKError where Self.isUnknownItem(error) {
                        published.removed.insert(id)
                    } catch { failure = error }
                }
            }
            for batch in notes.chunked(into: 100) {
                var left = batch
                for _ in 0..<3 where !left.isEmpty {
                    let held = try await database.fetchRecords(left.map { recordID($0.id) }, desiredKeys: [])
                    var records: [CKRecord] = []
                    for note in left {
                        let id = recordID(note.id)
                        switch held[id] {
                        case .success(let record)?: records.append(Self.fill(record, with: note))
                        case .failure(let error as CKError)? where Self.isUnknownItem(error):
                            records.append(Self.jarNoteRecord(note, id: id))
                        case .failure(let error)?: failure = error
                        case nil: failure = SyncError.saveUnconfirmed
                        }
                    }
                    guard !records.isEmpty else { break }
                    let result = try await database.modifyRecords(saving: records, deleting: [],
                                                                  savePolicy: .ifServerRecordUnchanged, atomically: false)
                    let sent = Set(records.map(\.recordID))
                    let tried = left.filter { sent.contains(recordID($0.id)) }
                    left = []
                    for note in tried {
                        do {
                            try Self.confirmSaved(result, recordID(note.id))
                            published.saved.append(note)
                        } catch {
                            failure = error
                            if Self.isServerRecordChanged(error) { left.append(note) }
                        }
                    }
                }
            }
            if published == JarPublished(), let failure { throw failure }
            return published
        }
    }

    /// Our opened list, on top of what the server has: a reinstall's or another
    /// device's opens stay. An empty one retracts it. Returns what was saved.
    func publishJarOpened(_ opened: JarOpened) async throws -> JarOpened {
        let pairing = try await requirePairing()
        let database = cloudDatabase(for: pairing)
        let recordID = CKRecord.ID(recordName: pairing.role.jarRecordName, zoneID: zoneID(for: pairing))
        let metadata = recordMetadata
        return try await withZoneRecovery(pairing) {
            try await retryingConflicts("Jar") {
                let server: CKRecord?
                switch try await database.fetchRecords([recordID], desiredKeys: nil)[recordID] {
                case .success(let record)?: server = record
                case .failure(let error as CKError)? where Self.isUnknownItem(error): server = nil
                case .failure(let error)?: throw error
                case nil: throw SyncError.saveUnconfirmed
                }
                var merged = opened
                if let server, !opened.opened.isEmpty {
                    // A copy it can't read is no basis for a write.
                    guard let held = Self.jarOpened(from: server, serverTime: metadata.savedAt(server)) else {
                        throw SyncError.saveUnconfirmed
                    }
                    merged.opened.merge(held.opened) { min($0, $1) }
                }
                let record = server ?? CKRecord(recordType: RecordType.jar, recordID: recordID)
                record.encryptedValues[Field.opened] = merged.wire()
                let result = try await database.modifyRecords(saving: [record], deleting: [],
                                                              savePolicy: .ifServerRecordUnchanged, atomically: true)
                try Self.confirmSaved(result, recordID)
                return merged
            }
        }
    }
}
