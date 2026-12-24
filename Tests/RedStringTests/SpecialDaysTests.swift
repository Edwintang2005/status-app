import CloudKit
import XCTest

/// The special days' rules: calendar days, whose copy wins, what comes next,
/// the wire's bounds, and which mornings a reminder rings on.
final class SpecialDaysTests: XCTestCase {
    private let sydney: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        return calendar
    }()

    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        sydney.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func day(_ year: Int?, _ month: Int, _ day: Int) -> CalendarDay { CalendarDay(year: year, month: month, day: day)! }

    private func named(_ title: String, _ date: CalendarDay) -> SpecialDay { SpecialDay(kind: .named, title: title, date: date) }

    private func entry(_ id: String, _ rev: Int, _ title: String?) -> SpecialDayEntry {
        SpecialDayEntry(id: id, rev: rev, day: title.map { named($0, day(2023, 2, 3)) })
    }

    private func shared(_ id: String, _ day: SpecialDay, fromMe: Bool = true) -> SpecialDaysPolicy.Shared {
        SpecialDaysPolicy.Shared(id: id, day: day, fromMe: fromMe, rev: 1)
    }

    private func birthday(_ role: PairRole, _ date: CalendarDay) -> SpecialDaysPolicy.Shared {
        shared(SpecialDay.birthdayID(role), SpecialDay(kind: .birthday(role), date: date))
    }

    // MARK: Calendar days

    func testOnlyRealDaysExist() {
        XCTAssertNotNil(CalendarDay(year: nil, month: 2, day: 29), "a birthday without its year")
        XCTAssertNotNil(CalendarDay(year: 2024, month: 2, day: 29))
        XCTAssertNil(CalendarDay(year: 2023, month: 2, day: 29))
        XCTAssertNil(CalendarDay(year: 1900, month: 2, day: 29))
        XCTAssertNil(CalendarDay(year: nil, month: 13, day: 1))
        XCTAssertNil(CalendarDay(year: nil, month: 4, day: 31))
        XCTAssertNil(CalendarDay(year: 1899, month: 1, day: 1))
    }

    func testTheNextOccurrenceIsTodayThenNextYear() throws {
        let firstDate = shared("a", named("First date", day(2023, 2, 3)))
        let today = try XCTUnwrap(SpecialDaysPolicy.next(firstDate, from: at(2027, 2, 3, 23), calendar: sydney))
        XCTAssertEqual(today.daysAway, 0)
        XCTAssertEqual(today.years, 4)
        let after = try XCTUnwrap(SpecialDaysPolicy.next(firstDate, from: at(2027, 2, 4, 0), calendar: sydney))
        XCTAssertEqual(after.daysAway, 364)
        XCTAssertEqual(after.years, 5)
    }

    func testALeapDayIsThe28thInACommonYear() {
        let leap = birthday(.participant, day(nil, 2, 29))
        XCTAssertEqual(SpecialDaysPolicy.next(leap, from: at(2027, 2, 1), calendar: sydney)?.date, sydney.startOfDay(for: at(2027, 2, 28)))
        XCTAssertEqual(SpecialDaysPolicy.next(leap, from: at(2028, 2, 1), calendar: sydney)?.date, sydney.startOfDay(for: at(2028, 2, 29)))
    }

    func testACakeOpenedOnTheBirthdayOrSentOnItKnowsTheAge() {
        let turning30 = birthday(.owner, day(1997, 7, 21))
        func age(_ shared: SpecialDaysPolicy.Shared?, sent: Date, opened: Date) -> Int? {
            SpecialDaysPolicy.cakeAge(shared, sentAt: sent, openedAt: opened, calendar: sydney)
        }
        XCTAssertEqual(age(turning30, sent: at(2027, 7, 21, 8), opened: at(2027, 7, 21, 9)), 30)
        XCTAssertEqual(age(turning30, sent: at(2027, 7, 20, 23), opened: at(2027, 7, 21, 7)), 30, "sent the night before")
        XCTAssertEqual(age(turning30, sent: at(2027, 7, 21, 22), opened: at(2027, 7, 23)), 30, "opened late")
        XCTAssertNil(age(turning30, sent: at(2027, 7, 19), opened: at(2027, 7, 20)))
        XCTAssertNil(age(birthday(.owner, day(nil, 7, 21)), sent: at(2027, 7, 21), opened: at(2027, 7, 21)), "no year")
        XCTAssertNil(age(nil, sent: at(2027, 7, 21), opened: at(2027, 7, 21)))
    }

    func testADayStillToComeStartsInItsOwnYear() throws {
        let wedding = shared("w", named("Married", day(2029, 6, 1)))
        let next = try XCTUnwrap(SpecialDaysPolicy.next(wedding, from: at(2027, 1, 1), calendar: sydney))
        XCTAssertEqual(next.date, sydney.startOfDay(for: at(2029, 6, 1)))
        XCTAssertNil(next.years, "no anniversary of it yet")
    }

    /// Daylight saving ends in between (a 25-hour day): still whole days.
    func testDaysAwayCountCalendarDays() {
        let day = shared("a", named("x", day(2020, 4, 10)))
        XCTAssertEqual(SpecialDaysPolicy.next(day, from: at(2027, 4, 1, 23), calendar: sydney)?.daysAway, 9)
    }

    // MARK: Whose copy wins

    func testTheHigherRevWinsAndTheOwnersOnATieOnBothPhones() {
        let owner = SpecialDaysSide(entries: [entry("a", 2, "Owner"), entry("b", 1, "Old")])
        let participant = SpecialDaysSide(entries: [entry("a", 2, "Participant"), entry("b", 3, nil)])
        let there = SpecialDaysPolicy.merged(mine: participant, theirs: owner, me: .participant)
        let here = SpecialDaysPolicy.merged(mine: owner, theirs: participant, me: .owner)
        XCTAssertEqual(here.map(\.day.title), ["Owner"], "b was removed")
        XCTAssertEqual(there.map(\.day), here.map(\.day))
        XCTAssertEqual(here.map(\.fromMe), [true])
        XCTAssertEqual(there.map(\.fromMe), [false])
    }

    func testAChangeGoesOnePastBothCopies() {
        let mine = SpecialDaysSide(entries: [entry("a", 1, "Mine")])
        let theirs = SpecialDaysSide(entries: [entry("a", 4, "Theirs")])
        let side = mine.applying([SpecialDayOperation(dayID: "a", day: named("Edited", day(2023, 2, 3)), seenRev: 4)],
                                 theirs: theirs, me: .participant)
        XCTAssertEqual(side["a"]?.rev, 5)
        XCTAssertEqual(side["a"]?.day?.title, "Edited")
    }

    func testALateSaveCantBringBackADayRemovedSince() {
        let theirs = SpecialDaysSide(entries: [entry("a", 3, nil)])
        let edit = SpecialDayOperation(dayID: "a", day: named("Edited", day(2023, 2, 3)), seenRev: 2)
        XCTAssertNil(SpecialDaysSide(entries: [entry("a", 2, "Mine")]).applying([edit], theirs: theirs, me: .owner)["a"])
        // Added again by someone who saw it gone.
        let again = SpecialDayOperation(dayID: "a", day: named("Again", day(2023, 2, 3)), seenRev: 3)
        XCTAssertEqual(SpecialDaysSide().applying([again], theirs: theirs, me: .owner)["a"]?.rev, 4)
    }

    func testRemovalsAreKeptButBounded() {
        let many = (0..<SpecialDaysSide.removalLimit + 5).map { entry("d\($0)", 1, "x") }
        let side = SpecialDaysSide(entries: many)
            .applying(many.map { SpecialDayOperation(dayID: $0.id, day: nil, seenRev: 1) }, theirs: nil, me: .owner)
        XCTAssertEqual(side.entries.count, SpecialDaysSide.removalLimit)
        XCTAssertNil(side["d0"], "the oldest goes first")
        XCTAssertNotNil(side.entries.last)
    }

    func testBothAddingOneBirthdayMakesOneDay() {
        var owner = Snapshot(), participant = Snapshot()
        let first = SpecialDay(kind: .birthday(.owner), date: day(nil, 8, 2))
        let second = SpecialDay(kind: .birthday(.owner), date: day(1997, 8, 2))
        owner.queueSpecialDay(SpecialDay.birthdayID(.owner), first, me: .owner)
        participant.queueSpecialDay(SpecialDay.birthdayID(.owner), second, me: .participant)
        owner.specialDaysTheirs = participant.specialDaysMineView(me: .participant)
        XCTAssertEqual(owner.specialDays(me: .owner).map(\.day), [first])
    }

    // MARK: The wire

    func testEntriesRoundTripIncludingRemovalsAndNewerKinds() throws {
        let entries = [
            SpecialDayEntry(id: "birthday-owner", rev: 3, day: SpecialDay(kind: .birthday(.owner), date: day(nil, 2, 29))),
            entry("a", 1, "First date"), entry("b", 2, nil),
            SpecialDayEntry(id: "z", rev: 1, day: SpecialDay(kind: .unknown("lunar"), title: "New Year", date: day(2024, 2, 10))),
        ]
        let side = SpecialDaysSide(entries: entries)
        let parsed = try XCTUnwrap(SpecialDaysSide.parse(side.wire()))
        XCTAssertEqual(parsed.entries, entries)
        XCTAssertEqual(parsed.dropped, 0)
        XCTAssertFalse(SpecialDaysPolicy.merged(mine: side, theirs: nil, me: .owner).contains { $0.id == "z" }, "kept, not shown")
    }

    func testABadEntryCostsOnlyItselfAndEveryValueIsBounded() throws {
        let long = String(repeating: "a", count: 500)
        let json = """
        [{"id":"ok","rev":99999999999,"kind":"named","title":" \(long)\\nb","year":2023,"month":2,"day":3},
         {"id":"feb30","rev":1,"kind":"named","title":"x","month":2,"day":30},
         {"id":"ancient","rev":1,"kind":"named","title":"x","year":12,"month":2,"day":3},
         {"id":"not-a-birthday-id","rev":1,"kind":"birthday","who":"owner","month":2,"day":3},
         {"id":"\(long)","rev":1,"removed":true},
         {"id":"ok","rev":1,"removed":true}, 7]
        """
        let parsed = try XCTUnwrap(SpecialDaysSide.parse(Data(json.utf8)))
        XCTAssertEqual(parsed.entries.map(\.id), ["ok"], "the higher rev of a repeated id")
        XCTAssertEqual(parsed.entries.first?.rev, SpecialDayEntry.revLimit)
        XCTAssertEqual(parsed.entries.first?.day?.title.count, SpecialDay.titleLimit)
        XCTAssertNil(SpecialDaysSide.parse(Data("{}".utf8)))
        let flood = SpecialDaysSide(entries: (0..<500).map { entry("d\($0)", 1, "x") })
        XCTAssertEqual(SpecialDaysSide.parse(flood.wire())?.entries.count, SpecialDaysSide.entryLimit)
    }

    func testThePartnersWordsAreFilteredAndOursArent() {
        let words = named("fuck", day(2023, 2, 3))
        XCTAssertEqual(shared("a", words).displayTitle(filterEnabled: true), "fuck")
        XCTAssertNotEqual(shared("a", words, fromMe: false).displayTitle(filterEnabled: true), "fuck")
        XCTAssertEqual(shared("a", words, fromMe: false).displayTitle(filterEnabled: false), "fuck")
        XCTAssertFalse(shared("a", named("", day(2023, 2, 3))).displayTitle(filterEnabled: false).isEmpty)
    }

    // MARK: Reminders

    private func plan(_ days: [SpecialDaysPolicy.Shared], taken: [DateComponents] = [], now: Date) -> [String: Date] {
        let reminders = SpecialDayReminderPlan.reminders(for: days, me: .owner, partnerName: "Sam", taken: taken, now: now, calendar: sydney)
        return Dictionary(uniqueKeysWithValues: reminders.map { ($0.identifier, sydney.date(from: $0.fireAt)!) })
    }

    func testThePartnersBirthdayRingsAWeekBeforeAndThatMorningAndOursNever() {
        let days = [birthday(.participant, day(1997, 1, 14)), birthday(.owner, day(nil, 1, 20))]
        XCTAssertEqual(plan(days, now: at(2027, 1, 1)), [
            "specialday-birthday-participant-week": at(2027, 1, 7, 9),
            "specialday-birthday-participant": at(2027, 1, 14, 9),
        ])
        XCTAssertEqual(plan(days, now: at(2027, 1, 10)), ["specialday-birthday-participant": at(2027, 1, 14, 9)])
    }

    /// Missed or not, nothing follows it up: the next is next year's.
    func testNothingFollowsOnTheDayItself() {
        XCTAssertEqual(plan([birthday(.participant, day(nil, 1, 14))], now: at(2027, 1, 14, 10)), [
            "specialday-birthday-participant-week": at(2028, 1, 7, 9),
            "specialday-birthday-participant": at(2028, 1, 14, 9),
        ])
    }

    func testOneNamedDayAMorningAndNoneOnAMilestones() {
        let days = [shared("a", named("First date", day(2023, 2, 3))), shared("b", named("Engaged", day(2025, 2, 3))),
                    shared("c", named("Moved in", day(2025, 6, 20)))]
        let taken = [DateComponents(year: 2027, month: 6, day: 20, hour: 9, minute: 0)]
        XCTAssertEqual(plan(days, taken: taken, now: at(2027, 1, 1)), ["specialday-a": at(2027, 2, 3, 9)])
    }

    func testTheLockScreenNamesABirthdayButNotANamedDay() throws {
        let days = [birthday(.participant, day(1997, 1, 14)), shared("a", named("First date", day(2023, 2, 3)))]
        let bodies = SpecialDayReminderPlan.reminders(for: days, me: .owner, partnerName: "Sam", now: at(2027, 1, 1), calendar: sydney)
            .map(\.body)
        XCTAssertEqual(bodies.count, 3)
        XCTAssertTrue(bodies[0].contains("Sam") && bodies[1].contains("Sam"))
        XCTAssertFalse(bodies.joined().contains("30"), "no age")
        XCTAssertFalse(bodies[2].contains("First date"))
    }

    func testTheMostDaysStayInsideTheReminderBudget() {
        let days = (0..<100).map { shared("d\($0)", named("x", day(2023, 1 + $0 % 12, 1 + $0 % 28))) }
        XCTAssertLessThanOrEqual(plan(days, now: at(2027, 1, 1)).count, SpecialDayReminderPlan.limit)
        XCTAssertLessThan(SpecialDayReminderPlan.limit + MilestoneReminderPlan.limit + 3 + 1, 64)
    }

    // MARK: Words

    func testAnAgeShowsOnlyWithAYear() throws {
        let now = at(2027, 1, 4)
        let withYear = try XCTUnwrap(SpecialDaysPolicy.next(birthday(.participant, day(1997, 1, 14)), from: now, calendar: sydney))
        let without = try XCTUnwrap(SpecialDaysPolicy.next(birthday(.participant, day(nil, 1, 14)), from: now, calendar: sydney))
        XCTAssertEqual(SpecialDayText.when(withYear), "Turns 30 in 10 days")
        XCTAssertEqual(SpecialDayText.when(without), "In 10 days")
        XCTAssertFalse(SpecialDayText.countDetail(withYear, calendar: sydney).contains("30"))
    }

    // MARK: The record

    private func record(_ role: PairRole, _ side: SpecialDaysSide?) -> CKRecord {
        let id = CKRecord.ID(recordName: role.datesRecordName, zoneID: Fixtures.zone)
        return side.map { CloudSync.datesRecord(entries: $0.wire(), id: id) } ?? CKRecord(recordType: CloudSync.RecordType.dates, recordID: id)
    }

    func testBothSidesFoldAndADeletionClearsOne() {
        let mine = SpecialDaysSide(entries: [entry("a", 1, "Mine")]), theirs = SpecialDaysSide(entries: [entry("b", 1, "Theirs")])
        var snapshot = Snapshot.empty
        fold([record(.owner, mine), record(.participant, theirs)], [], into: &snapshot)
        XCTAssertEqual(snapshot.specialDays(me: .owner).map(\.id), ["a", "b"])
        fold([], [record(.participant, nil).recordID], into: &snapshot)
        XCTAssertEqual(snapshot.specialDays(me: .owner).map(\.id), ["a"])
    }

    func testAnUnreadableRecordIsOwedNotReadAsNoDays() {
        var snapshot = Snapshot.empty
        snapshot.specialDaysTheirs = SpecialDaysSide(entries: [entry("b", 1, "Theirs")])
        let parsed = fold([record(.participant, nil)], [], into: &snapshot)
        XCTAssertEqual(parsed.unreadable, ["dates-participant"])
        XCTAssertEqual(snapshot.specialDays(me: .owner).map(\.id), ["b"])
    }

    @discardableResult
    private func fold(_ records: [CKRecord], _ deleted: [CKRecord.ID], into snapshot: inout Snapshot) -> ParsedDelta {
        let parsed = ParsedDelta.parse(records: records, deletedIDs: deleted, mineRole: .owner, hidden: [])
        let outcome = parsed.outcome(mineRole: .owner, previousMine: nil, previousTheirs: nil, minePublished: true,
                                     alreadyKnown: [], hidden: [], oldestRetained: nil, fullResync: false)
        outcome.fold.fold(into: &snapshot, now: Fixtures.t0)
        return parsed
    }

    private func cloudSync(_ database: FakeCloudDatabase) -> CloudSync {
        let store = SharedStore(defaults: temporaryDefaults())
        store.pairing = PairingInfo(role: .owner, zoneName: AppConfig.coupleZoneName,
                                    zoneOwnerName: CKCurrentUserDefaultName, pairedAt: Fixtures.t0)
        let folder = temporaryFile("folder").deletingLastPathComponent()
        let stores = CloudStores(shared: store, index: MomentIndex(fileURL: temporaryFile("index.json"), onCorrupt: {}),
                                 media: MomentStore(directory: folder.appendingPathComponent("Moments")),
                                 statusLog: StatusHistoryLog(fileURL: temporaryFile("log.json"), onCorrupt: {}),
                                 recaps: RecapStore(directory: folder.appendingPathComponent("Recaps")),
                                 jar: JarStore(fileURL: temporaryFile("jar.json"), onCorrupt: {}))
        return CloudSync(stores: stores, database: database, prefetchesMedia: false)
    }

    func testAPublishBuildsOnARacingSaveAndThePartnersLatest() async throws {
        let database = FakeCloudDatabase()
        database.keepsSaves = true
        database.byName["dates-owner"] = .success(record(.owner, SpecialDaysSide(entries: [entry("a", 1, "First date")])))
        database.byName["dates-participant"] = .success(record(.participant, SpecialDaysSide(entries: [entry("a", 6, "Theirs")])))
        // Our iPad adds a day just before this phone's save lands.
        let racing = SpecialDaysSide(entries: [entry("a", 1, "First date"), entry("ipad", 1, "Moved in")])
        database.conflictsLeft = 1
        database.beforeConflict = { [record] in database.byName["dates-owner"] = .success(record(.owner, racing)) }
        let edit = SpecialDayOperation(dayID: "a", day: named("Edited", day(2023, 2, 3)), seenRev: 1)
        let saved = try await cloudSync(database).publishSpecialDays([edit], theirs: nil, me: .owner)
        XCTAssertEqual(saved["a"]?.rev, 7, "past the partner's, not only the one held")
        XCTAssertNotNil(saved["ipad"], "the iPad's kept")
    }

    func testAnUnreadableServerCopyIsNoBasisForAWrite() async {
        let database = FakeCloudDatabase()
        database.byName["dates-owner"] = .success(record(.owner, nil))
        do {
            _ = try await cloudSync(database).publishSpecialDays([SpecialDayOperation(dayID: "a", day: nil, seenRev: 1)],
                                                                 theirs: nil, me: .owner)
            XCTFail("saved over a copy it couldn't read")
        } catch {
            XCTAssertTrue(database.saved.isEmpty)
        }
    }
}
