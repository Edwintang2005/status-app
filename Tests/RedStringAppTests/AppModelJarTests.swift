import CloudKit
import XCTest

/// The jar through `AppModel` over the fake backend: written offline and sent
/// once, opened and told only with receipts on, reported and gone.
@MainActor
final class AppModelJarTests: XCTestCase {
    private func fill(_ stores: CloudStores, _ model: AppModel) {
        stores.jar.mutate {
            $0.held = [JarHeld(JarNote(id: "s", body: "a slip", openWhen: nil), writtenAt: Fixtures.t0, news: .fresh),
                       JarHeld(JarNote(id: "l", body: "a letter", openWhen: "you miss me"), writtenAt: Fixtures.t0)]
        }
        model.reload()
    }

    func testANoteWrittenOfflineIsKeptAndSentOnce() async {
        let (model, backend, stores) = makeModel()
        backend.fail("jarNotes", with: CKError(.networkUnavailable))
        XCTAssertTrue(model.writeJarNote(body: "  hello  ", openWhen: nil))
        XCTAssertEqual(model.jar.own.map(\.body), ["hello"])
        XCTAssertEqual(model.pendingSendCount, 1)
        await waitUntil { await model.outbox.republishJar() }
        XCTAssertEqual(backend.jarServer.values.map(\.body), ["hello"])
        XCTAssertEqual(stores.jar.load().unsentCount, 0)
        let again = await model.outbox.republishJar()
        XCTAssertFalse(again, "nothing left to send")
    }

    func testANoteTakenBackMidSendIsDeletedNext() async {
        let (model, backend, stores) = makeModel()
        let jar = stores.jar
        jar.mutate { _ = $0.write(JarNote(id: "a", body: "oops", openWhen: nil), now: Fixtures.t0) }
        backend.duringJar = { [weak backend] in
            backend?.duringJar = nil
            jar.mutate { $0.takeBack("a") }
        }
        _ = await model.outbox.republishJar()
        XCTAssertTrue(backend.jarServer.isEmpty)
        XCTAssertEqual(backend.jarRemovals, [["a"]])
        XCTAssertEqual(jar.load().unsentCount, 0)
    }

    func testDrawingIsOncePublishedAndTheListIsRetractedWithReceiptsOff() async {
        let (model, backend, stores) = makeModel()
        fill(stores, model)
        XCTAssertEqual(model.jar.newCount, 1)
        XCTAssertEqual(model.drawSlip()?.id, "s")
        XCTAssertNil(model.drawSlip())
        XCTAssertEqual(model.jar.newCount, 0, "opened isn't new")
        await waitUntil { backend.jarOpenedServer?.opened.keys.contains("s") == true }
        model.readReceiptsEnabled = false
        await waitUntil { backend.jarOpenedServer == JarOpened() }
        await waitUntil { !stores.jar.load().owesOpened }
        let publishes = backend.jarOpenedPublishes.count
        XCTAssertNotNil(model.openLetter(model.jar.letters[0]))
        await model.outbox.flushJarOpened()
        XCTAssertEqual(backend.jarOpenedPublishes.count, publishes, "receipts off: this phone's alone")
        model.readReceiptsEnabled = true
        await waitUntil { backend.jarOpenedServer?.opened.count == 2 }
    }

    /// A publish that times out may still land: turning receipts off must retract it.
    func testAFailedPublishIsStillRetracted() async {
        let (model, backend, stores) = makeModel()
        fill(stores, model)
        backend.fail("jarOpened", with: CKError(.internalError))
        _ = model.drawSlip()
        await waitUntil { stores.jar.load().openedOnServer }
        model.readReceiptsEnabled = false
        await waitUntil { backend.jarOpenedServer == JarOpened() }
    }

    func testAnOpenedNoteCantBeChangedAndSaysSo() {
        let (model, _, stores) = makeModel()
        stores.jar.mutate {
            _ = $0.write(JarNote(id: "a", body: "one", openWhen: nil), now: Fixtures.t0)
            $0.openedByPartner = ["a": Fixtures.t0]
        }
        XCTAssertFalse(model.editJarNote("a", body: "two", openWhen: nil))
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(stores.jar.load().own.first?.body, "one")
    }

    func testAReportedNoteIsGoneForGood() {
        let (model, _, stores) = makeModel()
        fill(stores, model)
        model.report(model.jar.letters[0])
        XCTAssertTrue(model.jar.letters.isEmpty)
        XCTAssertTrue(stores.jar.load().removed.contains("l"))
    }

    func testTheHomeCardWavesAwayAndTheDotWaitsForALook() {
        let (model, _, stores) = makeModel()
        fill(stores, model)
        XCTAssertEqual(model.jar.noticeCount, 1)
        model.dismissJarNotice()
        XCTAssertEqual([model.jar.noticeCount, model.jar.newCount], [0, 1])
        model.markJarLookedIn()
        XCTAssertEqual(model.jar.newCount, 0)
    }

    func testTheArchiveHoldsOpenedAndWrittenNotesAndOnlyCountsTheSealed() {
        let (model, _, stores) = makeModel()
        fill(stores, model)
        stores.jar.mutate { _ = $0.write(JarNote(id: "m", body: "<mine>\nand more", openWhen: "you're sad"), now: Fixtures.t0) }
        XCTAssertNotNil(model.openLetter(model.jar.letters[0]))
        let archive = model.jarArchive
        XCTAssertEqual(archive.opened.map(\.words), ["a letter"])
        XCTAssertEqual(archive.written.map(\.label), ["you're sad"])
        XCTAssertEqual(archive.sealed, 1)
        let html = MemoryArchive.jarSection(archive, me: "Alex", partner: "Sam")
        XCTAssertTrue(html.contains("&lt;mine&gt;<br>and more"))
        XCTAssertTrue(html.contains("1 note still sealed in your jar."))
        XCTAssertFalse(html.contains("a slip"), "still sealed: never opened for them")
        XCTAssertEqual(MemoryArchive.jarSection(ArchiveContents.Jar(), me: "", partner: ""), "")
        var contents = ArchiveContents(moments: [], statuses: [], unreadable: 0, includesZone: true)
        XCTAssertTrue(contents.isEmpty)
        contents.jar = archive
        XCTAssertFalse(contents.isEmpty)
    }

    func testDatesAreWordedByTheDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 9))!
        XCTAssertEqual(JarText.near(now.addingTimeInterval(-3_600), now: now, calendar: calendar), .today)
        XCTAssertEqual(JarText.near(now.addingTimeInterval(-10 * 3_600), now: now, calendar: calendar), .yesterday)
        XCTAssertEqual(JarText.near(now.addingTimeInterval(-3 * 86_400), now: now, calendar: calendar),
                       .on(JarText.day(now.addingTimeInterval(-3 * 86_400), now: now, calendar: calendar)))
        XCTAssertFalse(JarText.day(now, now: now, calendar: calendar).contains("2026"))
        XCTAssertTrue(JarText.day(now.addingTimeInterval(-400 * 86_400), now: now, calendar: calendar).contains(2025.formatted(.number.grouping(.never))))
    }
}
