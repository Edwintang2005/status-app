import CloudKit
import XCTest

/// The `DatePlan` record and the 2.0 types 1.9 ships: wire JSON, per-event
/// bounds (invariant 23), operations, ingest, and the zone's other new names.
final class DatePlanRecordTests: XCTestCase {
    private func w(_ string: String) -> Week { Week(string: string)! }
    private let server = ISO8601DateFormatter().date(from: "2027-01-06T12:00:00Z")!

    private func parse(_ json: String) -> DateTurnSettings.Copy? {
        DateTurnSettings.parse(Data(json.utf8), serverTime: server)
    }

    // MARK: Settings

    func testSettingsReadWithUnknownKeysIgnoredAndOnByDefault() {
        let copy = parse("""
            {"rev":2,"dates":{"times":1,"every":2,"unit":"week"},"firstTurn":"owner",
             "startsWeek":"2027-01-04","somethingNew":{"x":1}}
            """)
        XCTAssertEqual(copy?.settings?.dates, .fortnightly)
        XCTAssertEqual(copy?.settings?.on, true, "absent reads as on")
        XCTAssertNil(copy?.settings?.fancy)
        XCTAssertEqual(parse("""
            {"rev":3,"on":false,"firstTurn":"participant","startsWeek":"2027-01-04"}
            """)?.settings?.on, false)
    }

    func testAValueThisBuildCantTakeIsNotUnderstoodAsAWhole() {
        XCTAssertEqual(parse("""
            {"rev":4,"dates":{"times":1,"every":1,"unit":"day"},"firstTurn":"owner","startsWeek":"2027-01-04"}
            """), .notUnderstood(rev: 4))
        XCTAssertEqual(parse("""
            {"rev":4,"dates":{"times":2,"every":1,"unit":"week"},"firstTurn":"owner","startsWeek":"2027-01-04"}
            """), .notUnderstood(rev: 4), "a dates turn is one week")
        XCTAssertEqual(parse("""
            {"rev":4,"firstTurn":"owner","startsWeek":"2027-01-05"}
            """), .notUnderstood(rev: 4), "not a Monday")
        XCTAssertEqual(parse("""
            {"rev":4,"firstTurn":"owner","startsWeek":"2029-01-01"}
            """), .notUnderstood(rev: 4), "more than a year past server time")
        XCTAssertNil(parse("not json"))
    }

    func testRevSaturatesAtTheLimit() {
        XCTAssertEqual(parse("""
            {"rev":1e12,"firstTurn":"owner","startsWeek":"2027-01-04"}
            """)?.rev, DateTurnSettings.revLimit)
        let side = DatePlanSide(settings: .understood(DateTurnSettings(rev: DateTurnSettings.revLimit, dates: .weekly,
                                                                       fancy: nil, firstTurn: .owner, startsWeek: w("2027-01-04"))))
        let edited = side.applying([DatePlanOperation(.settings(DateTurnSettings(dates: .monthly, fancy: nil, firstTurn: .owner,
                                                                                 startsWeek: w("2027-01-04"))))],
                                   theirs: .notUnderstood(rev: DateTurnSettings.revLimit), me: .owner)
        XCTAssertEqual(edited.settings?.rev, DateTurnSettings.revLimit, "stays at the limit; the owner's tie rule decides")
    }

    // MARK: Events, per event

    private func event(_ turn: Int, _ week: String, kind: String = "planned", next: String) -> String {
        "{\"turn\":\(turn),\"week\":\"\(week)\",\"kind\":\"\(kind)\",\"fancy\":false,\"next\":\"\(next)\"}"
    }

    func testEachEventIsBoundedOnItsOwn() {
        let events = [
            event(0, "2025-01-06", next: "2025-01-13"),            // two years old: history, kept
            event(1, "2027-01-04", kind: "handedOver", next: "2027-01-04"), // next = week: accepted
            event(2, "2027-01-04", kind: "skipped", next: "2027-01-11"),    // a newer kind: kept
            event(100_001, "2027-01-04", next: "2027-01-11"),      // turn past the cap
            event(3, "2027-01-11", next: "2027-01-04"),            // next before its week
            event(4, "2027-01-11", next: "2028-03-06"),            // next past 13 months
            event(5, "2029-01-01", next: "2029-01-08"),            // a year past server time
            "{\"turn\":6}",                                        // not an event
        ]
        let parsed = DatePlanSide.parseEvents(Data("[\(events.joined(separator: ","))]".utf8), serverTime: server)
        XCTAssertEqual(parsed.events.map(\.turn), [0, 1, 2])
        XCTAssertEqual(parsed.events[2].kind, .other("skipped"))
        XCTAssertFalse(parsed.events[2].isFancy)
        XCTAssertEqual(parsed.dropped, 5)
    }

    func testAtMostSixtyEventsTheHighestTurnsKept() {
        let events = (0..<70).map { turn in
            DateTurnEvent(turn: turn, week: w("2027-01-04"), kind: .planned, fancy: false, next: w("2027-01-11"))
        }
        let parsed = DatePlanSide.parseEvents(DatePlanSide.wireEvents(events), serverTime: server)
        XCTAssertEqual(parsed.events.count, DatePlanBounds.eventLimit)
        XCTAssertEqual(parsed.events.first?.turn, 10)
    }

    // MARK: Operations

    func testOperationsApplyEditsJoiningAndEvents() {
        let start = DateTurnSettings(rev: 3, dates: .weekly, fancy: nil, firstTurn: .owner, startsWeek: w("2027-01-04"))
        var side = DatePlanSide(settings: .understood(start))
        let edit = DateTurnSettings(dates: .fortnightly, fancy: nil, firstTurn: .owner, startsWeek: w("2027-01-04"))
        let first = Fixtures.date(0)
        side = side.applying([DatePlanOperation(.settings(edit)), DatePlanOperation(.joined(first)),
                              DatePlanOperation(.joined(Fixtures.date(60)))], theirs: .notUnderstood(rev: 5), me: .owner)
        XCTAssertEqual(side.settings?.rev, 6, "one past the higher of the two copies")
        XCTAssertEqual(side.joinedAt, first, "written once")
        let event = DateTurnEvent(turn: 0, week: w("2027-01-04"), kind: .planned, fancy: true, next: w("2027-01-18"))
        side = side.applying([DatePlanOperation(.close(event))], theirs: nil, me: .owner)
        XCTAssertEqual(side.events, [event])
    }

    func testAStaleEditChangesOnlyItsFieldSoATurnOffStays() {
        let off = DateTurnSettings(rev: 5, on: false, dates: .weekly, fancy: .monthly, firstTurn: .owner,
                                   startsWeek: w("2027-01-04"))
        // Our iPad turned them off; this phone, not caught up, changes the dates.
        let mine = DatePlanSide(settings: .understood(off))
        let edited = mine.applying([DatePlanOperation(.edit(.dates(.fortnightly)))], theirs: nil, me: .owner)
        XCTAssertEqual(edited.settings?.settings?.on, false)
        XCTAssertEqual(edited.settings?.settings?.dates, .fortnightly)
        XCTAssertEqual(edited.settings?.rev, 6)
        // The partner turned them off: the edit lands on their copy, one past it.
        let stale = DatePlanSide(settings: .understood(DateTurnSettings(rev: 4, dates: .weekly, fancy: nil, firstTurn: .owner,
                                                                         startsWeek: w("2027-01-04"))))
        let onTheirs = stale.applying([DatePlanOperation(.edit(.dates(.fortnightly)))], theirs: .understood(off), me: .participant)
        XCTAssertEqual(onTheirs.settings?.settings?.on, false)
        XCTAssertEqual(onTheirs.settings?.settings?.fancy, .monthly, "their other fields kept")
        XCTAssertEqual(onTheirs.settings?.rev, 6)
    }

    func testAnEditWithNothingToChangeOrNothingToChangeOnIsDropped() {
        let held = DateTurnSettings(rev: 2, dates: .weekly, fancy: nil, firstTurn: .owner, startsWeek: w("2027-01-04"))
        let side = DatePlanSide(settings: .understood(held))
        XCTAssertEqual(side.applying([DatePlanOperation(.edit(.dates(.weekly)))], theirs: nil, me: .owner), side, "no new rev")
        XCTAssertNil(DatePlanSide().applying([DatePlanOperation(.edit(.on(true)))], theirs: nil, me: .owner).settings,
                     "never set up: only Start sets a whole plan")
        XCTAssertEqual(side.applying([DatePlanOperation(.edit(.on(false)))], theirs: .notUnderstood(rev: 7), me: .owner), side,
                       "a newer build's copy is no basis")
    }

    func testOperationsAndSidesRoundTrip() throws {
        let settings = DateTurnSettings(rev: 2, on: false, dates: .twiceAMonth, fancy: .monthly, firstTurn: .participant,
                                        startsWeek: w("2027-01-04"))
        let event = DateTurnEvent(turn: 1, week: w("2027-01-04"), kind: .handedOver, fancy: false, next: w("2027-01-04"))
        let edits: [DateTurnEdit] = [.on(false), .dates(nil), .dates(.weekly), .fancy(.monthly), .firstTurn(.participant),
                                     .startsWeek(w("2027-01-11"))]
        let operations = [DatePlanOperation(id: "a", .settings(settings)), DatePlanOperation(id: "b", .joined(Fixtures.t0)),
                          DatePlanOperation(id: "c", .close(event))]
            + edits.enumerated().map { DatePlanOperation(id: "e\($0.offset)", .edit($0.element)) }
        let decoded = try JSONDecoder.shared.decode([DatePlanOperation].self, from: JSONEncoder.shared.encode(operations))
        XCTAssertEqual(decoded, operations)
        let side = DatePlanSide(settings: .notUnderstood(rev: 9), joinedAt: Fixtures.t0, events: [event])
        XCTAssertEqual(try JSONDecoder.shared.decode(DatePlanSide.self, from: JSONEncoder.shared.encode(side)), side)
        XCTAssertEqual(DateTurnSettings.parse(settings.wire(), serverTime: server), .understood(settings))
    }

    // MARK: Ingest

    private func record(_ role: PairRole, settings: DateTurnSettings?, joinedAt: Date?, events: [DateTurnEvent]?) -> CKRecord {
        let record = CKRecord(recordType: CloudSync.RecordType.datePlan,
                              recordID: CKRecord.ID(recordName: role.datePlanRecordName, zoneID: Fixtures.zone))
        record.encryptedValues[CloudSync.Field.settings] = settings?.wire()
        record.encryptedValues[CloudSync.Field.joinedAt] = joinedAt
        record.encryptedValues[CloudSync.Field.events] = events.map(DatePlanSide.wireEvents)
        return record
    }

    func testARecordWithoutEventsIsUnreadableAndJoiningIsCappedByServerTime() {
        let unreadable = record(.participant, settings: nil, joinedAt: Fixtures.t0, events: nil)
        XCTAssertFalse(CloudSync.isReadable(unreadable))
        XCTAssertNil(CloudSync.datePlanSide(from: unreadable, serverTime: server))
        let ahead = record(.participant, settings: nil, joinedAt: server.addingTimeInterval(30 * 86_400), events: [])
        XCTAssertTrue(CloudSync.isReadable(ahead))
        let side = CloudSync.datePlanSide(from: ahead, serverTime: server)
        XCTAssertLessThanOrEqual(side!.joinedAt!, server.addingTimeInterval(AppConfig.clockSkewAllowance))
    }

    func testBothSidesRecordsAndTheirDeletionAreParsed() {
        let mine = record(.owner, settings: nil, joinedAt: Fixtures.t0, events: [])
        let theirs = record(.participant, settings: nil, joinedAt: Fixtures.t0, events: [])
        var parsed = ParsedDelta.parse(records: [mine, theirs], deletedIDs: [], mineRole: .owner, hidden: [])
        XCTAssertNotNil(parsed.myDatePlan)
        XCTAssertNotNil(parsed.theirDatePlan)
        parsed = ParsedDelta.parse(records: [], deletedIDs: [theirs.recordID], mineRole: .owner, hidden: [])
        XCTAssertTrue(parsed.theirDatePlanErased)
        XCTAssertFalse(parsed.partnerErased, "leaving date turns isn't leaving the space")
    }

    func testADeletionOfAPlanNeverHeldChangesNothing() {
        var snapshot = Snapshot.empty
        var fold = RefreshDelta()
        fold.datePlanRole = .owner
        fold.theirDatePlanErased = true
        fold.fold(into: &snapshot)
        XCTAssertEqual(snapshot, .empty)
    }

    func testALateOlderCopyDoesntReplaceANewerOne() {
        var snapshot = Snapshot.empty
        snapshot.datePlanTheirs = DatePlanSide(joinedAt: Fixtures.date(0), savedAt: Fixtures.date(100))
        var fold = RefreshDelta()
        fold.datePlanRole = .owner
        fold.theirDatePlan = DatePlanSide(savedAt: Fixtures.date(50))
        fold.fold(into: &snapshot)
        XCTAssertEqual(snapshot.datePlanTheirs?.joinedAt, Fixtures.date(0))
    }

    func testThePartnerTurningDateTurnsOnOrOffIsNoted() {
        let rules = DateTurnSettings(rev: 1, dates: .weekly, fancy: nil, firstTurn: .owner, startsWeek: w("2027-01-04"))
        var snapshot = Snapshot.empty
        var fold = RefreshDelta()
        fold.datePlanRole = .owner
        fold.theirDatePlan = DatePlanSide(settings: .understood(rules), joinedAt: Fixtures.t0)
        fold.fold(into: &snapshot)
        XCTAssertEqual(snapshot.dateTurnSwitch?.on, true)
        XCTAssertEqual(snapshot.dateTurnSwitch?.rev, 1)
        var off = rules
        off.rev = 2
        off.on = false
        fold.theirDatePlan = DatePlanSide(settings: .understood(off), joinedAt: Fixtures.t0)
        fold.fold(into: &snapshot)
        XCTAssertEqual(snapshot.dateTurnSwitch?.on, false)
        // Our own flip back on is no notice here.
        var on = rules
        on.rev = 3
        snapshot.datePlanMine = DatePlanSide(settings: .understood(on), joinedAt: Fixtures.t0)
        snapshot.noteDatePlanUnderstood(me: .owner)
        XCTAssertEqual(snapshot.dateTurnSwitch?.rev, 2)
    }

    // MARK: Publishing

    private func cloudSync(_ database: FakeCloudDatabase) -> CloudSync {
        let store = SharedStore(defaults: temporaryDefaults())
        store.pairing = PairingInfo(role: .owner, zoneName: AppConfig.coupleZoneName,
                                    zoneOwnerName: CKCurrentUserDefaultName, pairedAt: Fixtures.t0)
        let folder = temporaryFile("folder").deletingLastPathComponent()
        let stores = CloudStores(shared: store, index: MomentIndex(fileURL: temporaryFile("index.json"), onCorrupt: {}),
                                 media: MomentStore(directory: folder.appendingPathComponent("Moments")),
                                 statusLog: StatusHistoryLog(fileURL: temporaryFile("log.json"), onCorrupt: {}),
                                 recaps: RecapStore(directory: folder.appendingPathComponent("Recaps")))
        return CloudSync(stores: stores, database: database, prefetchesMedia: false)
    }

    func testAPublishBuildsOnAnotherDevicesSaveThatRacedIt() async throws {
        let database = FakeCloudDatabase()
        let name = PairRole.owner.datePlanRecordName
        database.byName[name] = .failure(CKError(.unknownItem))
        database.keepsSaves = true
        let sync = cloudSync(database)
        let first = DateTurnEvent(turn: 0, week: w("2027-01-04"), kind: .planned, fancy: false, next: w("2027-01-11"))
        let created = try await sync.publishDatePlan([DatePlanOperation(.joined(Fixtures.t0)), DatePlanOperation(.close(first))],
                                                     theirs: nil, me: .owner)
        XCTAssertEqual(created.events, [first])

        // Our iPad saves turn 2 just before this phone's save of a settings edit lands.
        let racing = DateTurnEvent(turn: 2, week: w("2027-01-18"), kind: .planned, fancy: false, next: w("2027-01-25"))
        database.conflictsLeft = 1
        database.beforeConflict = {
            guard case .success(let record)? = database.byName[name] else { return }
            record.encryptedValues[CloudSync.Field.events] = DatePlanSide.wireEvents([first, racing])
        }
        let edit = DateTurnSettings(dates: .fortnightly, fancy: nil, firstTurn: .owner, startsWeek: w("2027-01-04"))
        let saved = try await sync.publishDatePlan([DatePlanOperation(.settings(edit))], theirs: .notUnderstood(rev: 2), me: .owner)
        XCTAssertEqual(saved.events.map(\.turn), [0, 2], "the iPad's turn kept")
        XCTAssertEqual(saved.settings?.rev, 3)
        XCTAssertEqual(saved.joinedAt, Fixtures.t0)
    }

    func testAPublishEditsThePartnersLatestCopyNotTheOneHeld() async throws {
        let database = FakeCloudDatabase()
        database.byName[PairRole.owner.datePlanRecordName] = .failure(CKError(.unknownItem))
        let off = DateTurnSettings(rev: 5, on: false, dates: .weekly, fancy: nil, firstTurn: .owner, startsWeek: w("2027-01-04"))
        database.byName[PairRole.participant.datePlanRecordName] = .success(record(.participant, settings: off,
                                                                                   joinedAt: Fixtures.t0, events: []))
        database.keepsSaves = true
        // Held from before Sam turned them off.
        let held = DateTurnSettings(rev: 3, dates: .weekly, fancy: nil, firstTurn: .owner, startsWeek: w("2027-01-04"))
        let saved = try await cloudSync(database).publishDatePlan([DatePlanOperation(.edit(.dates(.fortnightly)))],
                                                                  theirs: .understood(held), me: .owner)
        XCTAssertEqual(saved.settings?.settings?.on, false)
        XCTAssertEqual(saved.settings?.settings?.dates, .fortnightly)
        XCTAssertEqual(saved.settings?.rev, 6)
    }

    func testAnUnreadableServerCopyIsNoBasisForAWrite() async {
        let database = FakeCloudDatabase()
        let record = CKRecord(recordType: CloudSync.RecordType.datePlan,
                              recordID: CKRecord.ID(recordName: PairRole.owner.datePlanRecordName, zoneID: Fixtures.zone))
        database.byName[record.recordID.recordName] = .success(record)
        do {
            _ = try await cloudSync(database).publishDatePlan([DatePlanOperation(.joined(Fixtures.t0))], theirs: nil, me: .owner)
            XCTFail("saved over a copy it couldn't read")
        } catch {
            XCTAssertTrue(database.saved.isEmpty)
        }
    }

    // MARK: The 2.0 types

    func testRecordsOnlyANewerBuildReadsAreAcknowledgedFromThePartnerOnly() {
        let theirs = CloudSync.jarNoteRecord(JarNote(id: "n1", body: "hi", openWhen: nil),
                                             id: CKRecord.ID(recordName: PairRole.participant.jarNoteRecordName(id: "n1"),
                                                             zoneID: Fixtures.zone))
        XCTAssertTrue(ParsedDelta.parse(records: [theirs], deletedIDs: [], mineRole: .owner, hidden: []).partnerUsesNewer)
        XCTAssertFalse(ParsedDelta.parse(records: [theirs], deletedIDs: [], mineRole: .participant, hidden: []).partnerUsesNewer)
        let days = CloudSync.datesRecord(entries: Data("[]".utf8),
                                         id: CKRecord.ID(recordName: PairRole.participant.datesRecordName, zoneID: Fixtures.zone))
        XCTAssertFalse(ParsedDelta.parse(records: [days], deletedIDs: [], mineRole: .owner, hidden: []).partnerUsesNewer)
        var snapshot = Snapshot.empty
        var fold = RefreshDelta()
        fold.partnerUsesNewer = true
        fold.fold(into: &snapshot, now: Fixtures.t0)
        XCTAssertEqual(snapshot.partnerUsesNewerSince, Fixtures.t0)
    }

    func testJarRecordsRoundTripWithinTheirLimits() {
        let id = CKRecord.ID(recordName: PairRole.participant.jarNoteRecordName(id: "n1"), zoneID: Fixtures.zone)
        let long = String(repeating: "a", count: JarNote.bodyLimit + 10)
        let note = CloudSync.jarNote(from: CloudSync.jarNoteRecord(JarNote(id: "n1", body: long, openWhen: "you miss me"), id: id),
                                     role: .participant)
        XCTAssertEqual(note?.body.count, JarNote.bodyLimit)
        XCTAssertEqual(note?.openWhen, "you miss me")
        XCTAssertEqual(note?.kind, .text)
        XCTAssertFalse(JarNote.isValid(body: "  ", openWhen: nil))
        XCTAssertFalse(JarNote.isValid(body: "hi", openWhen: " "))
        let opened = JarOpened(opened: ["n1": Fixtures.t0, "../x": Fixtures.t0])
        let jar = CloudSync.jarRecord(opened, id: CKRecord.ID(recordName: PairRole.owner.jarRecordName, zoneID: Fixtures.zone))
        XCTAssertEqual(CloudSync.jarOpened(from: jar, serverTime: Fixtures.date(60))?.opened, ["n1": Fixtures.t0])
    }

    // MARK: Hearts in a run

    private func nudge(count: Int, sentAt: Date, burst: Int?, burstAt: Date?) -> CKRecord {
        let record = CKRecord(recordType: CloudSync.RecordType.nudge,
                              recordID: CKRecord.ID(recordName: PairRole.participant.nudgeRecordName, zoneID: Fixtures.zone))
        record[CloudSync.Field.count] = count as CKRecordValue
        record[CloudSync.Field.sentAt] = sentAt as CKRecordValue
        record[CloudSync.Field.burst] = burst.map { $0 as CKRecordValue }
        record[CloudSync.Field.burstAt] = burstAt.map { $0 as CKRecordValue }
        return record
    }

    func testABurstIsHonouredOnlyWhenWrittenByTheSameSaveAndClamped() {
        XCTAssertEqual(CloudSync.heartBurst(of: nudge(count: 9, sentAt: Fixtures.t0, burst: 4, burstAt: Fixtures.t0)), 4)
        XCTAssertNil(CloudSync.heartBurst(of: nudge(count: 9, sentAt: Fixtures.date(30), burst: 4, burstAt: Fixtures.t0)),
                     "a 1.8 device's save left an earlier place behind")
        XCTAssertEqual(CloudSync.heartBurst(of: nudge(count: 9, sentAt: Fixtures.t0, burst: 900, burstAt: Fixtures.t0)),
                       CloudSync.heartBurstCap)
        XCTAssertEqual(CloudSync.heartBurst(of: nudge(count: 9, sentAt: Fixtures.t0, burst: -3, burstAt: Fixtures.t0)), 0)
        let payload = CloudSync.payload(from: Fixtures.statusRecord(name: "Sam", at: Fixtures.t0),
                                        nudge: nudge(count: 9, sentAt: Fixtures.t0, burst: 3, burstAt: Fixtures.t0),
                                        existing: nil)
        XCTAssertEqual(payload?.nudgeBurst, 3)
    }

    // MARK: Schema coverage

    func testSchemaCoverageOwesWhatEachBuildDroppedOnceAndOnlyWhenPaired() {
        XCTAssertEqual(SchemaCoverage.owed(stored: nil, pairedAs: .owner),
                       ["dateplan-owner", "dateplan-participant", "dates-owner", "dates-participant"])
        XCTAssertEqual(SchemaCoverage.owed(stored: 1, pairedAs: .owner), ["dates-owner", "dates-participant"], "updating from 1.9")
        XCTAssertEqual(SchemaCoverage.owed(stored: nil, pairedAs: nil), [], "unpaired: stored, nothing owed")
        XCTAssertNil(SchemaCoverage.owed(stored: 2, pairedAs: .owner))
    }

    func testQuietlyOwedRecordsAreFetchedButNeverSurface() {
        let store = SharedStore(defaults: temporaryDefaults())
        store.oweQuietly(["dateplan-owner"], now: Fixtures.t0)
        let tally = store.unreadableTally
        XCTAssertEqual(tally.owed.map(\.name), ["dateplan-owner"])
        XCTAssertTrue(tally.heldNames.isEmpty)
        XCTAssertNil(tally.heldSince)
        XCTAssertEqual(tally.summary, "none")
        XCTAssertEqual(store.claimOwedRetry(now: Fixtures.t0)?.map(\.name), ["dateplan-owner"])
    }
}
