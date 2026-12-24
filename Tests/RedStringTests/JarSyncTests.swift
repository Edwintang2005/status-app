import CloudKit
import XCTest

/// The jar over `CloudSync`: a delta filed into the store, and what a publish
/// saves, deletes and refuses to write over.
final class JarSyncTests: XCTestCase {
    private var database: FakeCloudDatabase!
    private var stores: CloudStores!
    private var sync: CloudSync!

    override func setUp() {
        super.setUp()
        let store = SharedStore(defaults: temporaryDefaults())
        store.pairing = PairingInfo(role: .owner, zoneName: AppConfig.coupleZoneName,
                                    zoneOwnerName: CKCurrentUserDefaultName, pairedAt: Fixtures.t0)
        let folder = temporaryFile("folder").deletingLastPathComponent()
        stores = CloudStores(shared: store, index: MomentIndex(fileURL: temporaryFile("index.json"), onCorrupt: {}),
                             media: MomentStore(directory: folder.appendingPathComponent("Moments")),
                             statusLog: StatusHistoryLog(fileURL: temporaryFile("log.json"), onCorrupt: {}),
                             recaps: RecapStore(directory: folder.appendingPathComponent("Recaps")),
                             jar: JarStore(fileURL: temporaryFile("jar.json"), onCorrupt: {}))
        database = FakeCloudDatabase()
        sync = CloudSync(stores: stores, database: database, prefetchesMedia: false)
    }

    private func id(_ name: String) -> CKRecord.ID { CKRecord.ID(recordName: name, zoneID: Fixtures.zone) }

    private func record(_ role: PairRole, _ note: String, _ body: String = "hi", openWhen: String? = nil,
                        kind: JarNote.Kind = .text) -> CKRecord {
        CloudSync.jarNoteRecord(JarNote(id: note, body: body, openWhen: openWhen, kind: kind),
                                id: id(role.jarNoteRecordName(id: note)))
    }

    // MARK: Reading

    func testADeltaFilesBothSidesNotesAndWhatEachOpened() async throws {
        stores.shared.setChangeToken(FakeCloudDatabase.token("t0"), for: SharedStore.changeTokenKey(for: .owner))
        database.answer(.init(records: [
            record(.participant, "n1"), record(.participant, "n2", openWhen: "you miss me"), record(.owner, "m1"),
            CloudSync.jarRecord(JarOpened(opened: ["m1": Fixtures.t0]), id: id(PairRole.participant.jarRecordName)),
        ], token: FakeCloudDatabase.token("t1")))
        _ = try await sync.refresh()
        var jar = stores.jar.load()
        XCTAssertEqual(jar.slips.map(\.id), ["n1"])
        XCTAssertEqual(jar.letters.map(\.openWhen), ["you miss me"])
        XCTAssertEqual(jar.newCount, 2)
        XCTAssertEqual(jar.ownOpened(receipts: true).map(\.note.id), ["m1"])

        database.answer(.init(deletedIDs: [id(PairRole.participant.jarNoteRecordName(id: "n1"))],
                              token: FakeCloudDatabase.token("t2")))
        _ = try await sync.refresh()
        jar = stores.jar.load()
        XCTAssertTrue(jar.slips.isEmpty, "taken back while sealed")
        XCTAssertEqual(jar.letters.count, 1)
    }

    func testTheFirstSweepOfANewPhoneIsntNews() async throws {
        database.answer(.init(records: [record(.participant, "n1"),
                                        CloudSync.jarRecord(JarOpened(opened: ["n1": Fixtures.t0]), id: id(PairRole.owner.jarRecordName)),
                                        record(.participant, "n2")], token: FakeCloudDatabase.token("t1")))
        _ = try await sync.refresh()
        let jar = stores.jar.load()
        XCTAssertEqual(jar.newCount, 0)
        XCTAssertEqual(jar.openedNotes.map(\.note.id), ["n1"])
        XCTAssertEqual(jar.slips.map(\.id), ["n2"])
    }

    func testANoteItCantReadIsOwedNotFiledBlank() {
        let sealed = CKRecord(recordType: CloudSync.RecordType.jarNote, recordID: id(PairRole.participant.jarNoteRecordName(id: "n1")))
        XCTAssertFalse(CloudSync.isReadable(sealed))
        XCTAssertFalse(CloudSync.isReadable(CKRecord(recordType: CloudSync.RecordType.jar, recordID: id(PairRole.participant.jarRecordName))))
        XCTAssertTrue(CloudSync.isReadable(record(.participant, "n1")))
    }

    func testARecordThatExistsBeatsItsOwnDeletion() {
        let delta = ParsedDelta.parse(records: [record(.participant, "n1"), record(.owner, "m1")],
                                      deletedIDs: [id(PairRole.participant.jarNoteRecordName(id: "n1")),
                                                   id(PairRole.owner.jarNoteRecordName(id: "m1"))],
                                      mineRole: .owner, hidden: [])
        XCTAssertEqual(delta.jar.theirs.map(\.id), ["n1"])
        XCTAssertTrue(delta.jar.removedTheirs.isEmpty)
        XCTAssertTrue(delta.jar.removedOwn.isEmpty)
    }

    // MARK: Writing

    func testAPublishWritesOnlyOurRecordsAndDeletesWhatWasTakenBack() async throws {
        database.keepsSaves = true
        let missing = CKError(.unknownItem)
        database.byName["jarnote-owner-a"] = .failure(missing)
        database.byName["jarnote-owner-b"] = .success(record(.owner, "b", "old", openWhen: "you miss me"))
        let notes = [JarNote(id: "a", body: "new", openWhen: nil), JarNote(id: "b", body: "changed", openWhen: "you're sad")]
        let published = try await sync.publishJarNotes(notes, removing: ["c"])
        XCTAssertEqual(published, CloudSync.JarPublished(saved: notes, removed: ["c"]))
        XCTAssertEqual(Set(database.saved.map(\.recordID.recordName)), ["jarnote-owner-a", "jarnote-owner-b"])
        XCTAssertEqual(database.deletedRecords.map(\.recordName), ["jarnote-owner-c"])
        XCTAssertEqual(database.saved.last.flatMap { CloudSync.jarNote(from: $0, role: .owner) }?.body, "changed")
    }

    func testAConflictingSaveIsTriedAgainOnTheLatestCopy() async throws {
        database.keepsSaves = true
        database.byName["jarnote-owner-a"] = .success(record(.owner, "a", "old"))
        database.conflictsLeft = 1
        let note = JarNote(id: "a", body: "new", openWhen: nil)
        let published = try await sync.publishJarNotes([note], removing: [])
        XCTAssertEqual(published.saved, [note])
        XCTAssertEqual(database.fetchedByID.count, 2)
    }

    func testANoteTheFetchDoesntAnswerForStaysOwed() async {
        do {
            _ = try await sync.publishJarNotes([JarNote(id: "a", body: "new", openWhen: nil)], removing: [])
            XCTFail("reported saved")
        } catch {
            XCTAssertTrue(database.saved.isEmpty)
        }
    }

    func testOurOpenedListBuildsOnTheServersAndRetractsWhole() async throws {
        database.keepsSaves = true
        let name = PairRole.owner.jarRecordName
        database.byName[name] = .success(CloudSync.jarRecord(JarOpened(opened: ["old": Fixtures.t0]), id: id(name)))
        let landed = try await sync.publishJarOpened(JarOpened(opened: ["new": Fixtures.date(60)]))
        XCTAssertEqual(Set(landed.opened.keys), ["old", "new"])
        let retracted = try await sync.publishJarOpened(JarOpened())
        XCTAssertTrue(retracted.opened.isEmpty)
        XCTAssertEqual(database.saved.last.flatMap { CloudSync.jarOpened(from: $0, serverTime: nil) }, JarOpened())

        database.byName[name] = .success(CKRecord(recordType: CloudSync.RecordType.jar, recordID: id(name)))
        do {
            _ = try await sync.publishJarOpened(JarOpened(opened: ["new": Fixtures.t0]))
            XCTFail("saved over a copy it couldn't read")
        } catch {
            XCTAssertEqual(database.saved.count, 2)
        }
    }
}
