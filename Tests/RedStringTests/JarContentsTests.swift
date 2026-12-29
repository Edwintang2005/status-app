import XCTest

/// The jar's rules (`JarContents`) and its file (`JarStore`): one slip a day and
/// never a letter, what arrives, what stays opened, and what's still to send.
final class JarContentsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        return calendar
    }
    private var luck = SystemRandomNumberGenerator()

    private func held(_ id: String, _ openWhen: String? = nil, kind: JarNote.Kind = .text, body: String = "hi",
                      news: JarHeld.News = .seen) -> JarHeld {
        JarHeld(JarNote(id: id, body: body, openWhen: openWhen, kind: kind), writtenAt: Fixtures.t0, news: news)
    }

    private func note(_ id: String, _ body: String = "hi", _ openWhen: String? = nil) -> JarNote {
        JarNote(id: id, body: body, openWhen: openWhen)
    }

    // MARK: Drawing

    func testOneSlipADayAndNeverALetterOrAnUnknownKind() {
        var jar = JarContents()
        jar.held = [held("letter", "you miss me"), held("photo", kind: .other("photo")), held("a"), held("b")]
        let first = jar.draw(now: Fixtures.t0, calendar: calendar, using: &luck)
        XCTAssertTrue(["a", "b"].contains(first?.id))
        XCTAssertNil(jar.draw(now: Fixtures.date(60), calendar: calendar, using: &luck), "the lid's back on")
        XCTAssertEqual(jar.openLetter("letter", now: Fixtures.date(60))?.id, "letter", "letters open any time")
        let second = jar.draw(now: Fixtures.date(86_400), calendar: calendar, using: &luck)
        XCTAssertEqual(Set([first?.id, second?.id]), ["a", "b"])
        XCTAssertNil(jar.draw(now: Fixtures.date(3 * 86_400), calendar: calendar, using: &luck), "no slips left")
        XCTAssertEqual(jar.needingUpdate, 1)
        XCTAssertEqual(jar.waitingCount, 0)
        XCTAssertEqual(jar.openedNotes.count, 3)
        XCTAssertEqual(jar.openedNotes.first?.note.id, second?.id, "newest opened first")
    }

    func testTheLidComesOffAtLocalMidnightNotADayLater() {
        var jar = JarContents()
        jar.held = [held("a"), held("b")]
        let late = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 23, minute: 59))!
        XCTAssertNotNil(jar.draw(now: late, calendar: calendar, using: &luck))
        XCTAssertFalse(jar.canDraw(now: late.addingTimeInterval(30), calendar: calendar))
        XCTAssertTrue(jar.canDraw(now: late.addingTimeInterval(90), calendar: calendar))
    }

    // MARK: Arrivals

    func testWhatArrivesIsNewUntilLookedAtAndASweepFromNothingIsnt() {
        var jar = JarContents()
        jar.fold(JarDelta(theirs: [held("a"), held("b", "you miss me")]), mayBeNews: true)
        XCTAssertEqual([jar.newCount, jar.noticeCount], [2, 2])
        jar.waveNotice()
        XCTAssertEqual([jar.newCount, jar.noticeCount], [2, 0], "the card goes, the dot stays")
        jar.fold(JarDelta(theirs: [held("a", body: "edited")]), mayBeNews: true)
        XCTAssertEqual(jar.noticeCount, 0, "an edit isn't an arrival")
        XCTAssertEqual(jar.slips.first?.body, "edited")
        jar.lookedIn()
        XCTAssertEqual(jar.newCount, 0)
        var restored = JarContents()
        restored.fold(JarDelta(theirs: [held("a")]), mayBeNews: false)
        XCTAssertEqual(restored.newCount, 0)
    }

    func testAnOpenedNoteOutlivesItsWriterTakingItBackOrChangingIt() {
        var jar = JarContents()
        jar.held = [held("read", "you miss me", body: "first words"), held("sealed")]
        _ = jar.openLetter("read", now: Fixtures.t0)
        jar.fold(JarDelta(theirs: [held("read", "you miss me", body: "other words")]), mayBeNews: true)
        jar.fold(JarDelta(removedTheirs: ["read", "sealed"]), mayBeNews: true)
        XCTAssertEqual(jar.held.map(\.id), ["read"])
        XCTAssertEqual(jar.openedNotes.first?.note.body, "first words")
    }

    func testARemovedNoteStaysGoneThroughAResync() {
        var jar = JarContents()
        jar.held = [held("a")]
        _ = jar.draw(now: Fixtures.t0, calendar: calendar, using: &luck)
        jar.remove("a")
        jar.fold(JarDelta(theirs: [held("a")]), mayBeNews: true)
        XCTAssertTrue(jar.held.isEmpty)
        XCTAssertNotNil(jar.opened["a"], "still opened, as far as its writer's told")
    }

    /// A reinstall reads its own list back: opened notes return as opened.
    func testOurOwnOpenedListRestoresOpenedNotesInAnyOrder() {
        var jar = JarContents()
        jar.fold(JarDelta(theirs: [held("a"), held("b")]), mayBeNews: false)
        jar.fold(JarDelta(openedByMe: ["a": Fixtures.t0]), mayBeNews: false)
        XCTAssertEqual(jar.slips.map(\.id), ["b"])
        XCTAssertEqual(jar.openedNotes.map(\.note.id), ["a"])
    }

    func testAFloodStopsAtTheLimit() {
        var jar = JarContents()
        jar.fold(JarDelta(theirs: (0..<(JarNote.liveLimit + 20)).map { held("n\($0)") }), mayBeNews: true)
        XCTAssertEqual(jar.held.count, JarNote.liveLimit)
    }

    // MARK: Writing

    func testWritingEditingAndTakingBackAreOwedUntilConfirmed() {
        var jar = JarContents()
        XCTAssertFalse(jar.write(note("x", "  "), now: Fixtures.t0))
        XCTAssertTrue(jar.write(note("a", "one"), now: Fixtures.t0))
        let sent = jar.unsentNotes
        XCTAssertTrue(jar.edit("a", body: "two", openWhen: nil, receipts: true))
        jar.settle(saved: sent, removed: [])
        XCTAssertEqual(jar.unsentNotes.map(\.body), ["two"], "changed mid-flight: still owed")
        jar.settle(saved: jar.unsentNotes, removed: [])
        XCTAssertEqual(jar.unsentCount, 0)
        XCTAssertFalse(jar.edit("a", body: "two", openWhen: "you miss me", receipts: true), "a slip stays a slip")
        jar.takeBack("a")
        XCTAssertEqual(jar.owedRemovals, ["a"])
        jar.settle(saved: [], removed: ["a"])
        XCTAssertEqual(jar.unsentCount, 0)
    }

    /// A save given up on lands after its note was taken back and deleted.
    func testANoteThatLandsAfterItWasTakenBackIsDeletedAgain() {
        var jar = JarContents()
        _ = jar.write(note("a"), now: Fixtures.t0)
        jar.takeBack("a")
        jar.settle(saved: [], removed: ["a"])
        jar.fold(JarDelta(own: [JarOwn(note("a"), writtenAt: Fixtures.t0)]), mayBeNews: true)
        XCTAssertTrue(jar.own.isEmpty)
        XCTAssertEqual(jar.owedRemovals, ["a"])
    }

    func testAnUnsentEditIsntRevertedByTheServersCopy() {
        var jar = JarContents()
        jar.own = [JarOwn(note("a", "mine"), writtenAt: Fixtures.t0, unsent: true)]
        jar.fold(JarDelta(own: [JarOwn(note("a", "older"), writtenAt: Fixtures.t0),
                                JarOwn(note("b", "other phone"), writtenAt: Fixtures.t0)]), mayBeNews: true)
        XCTAssertEqual(jar.own.map(\.body), ["mine", "other phone"])
    }

    func testOpenedByThemShowsOnlyWithReceiptsOnAndIsNeverUndone() {
        var jar = JarContents()
        jar.own = [JarOwn(note("a"), writtenAt: Fixtures.t0), JarOwn(note("b"), writtenAt: Fixtures.t0)]
        jar.fold(JarDelta(openedByPartner: ["a": Fixtures.date(60)]), mayBeNews: true)
        jar.fold(JarDelta(openedByPartner: [:]), mayBeNews: true)
        XCTAssertEqual(jar.ownOpened(receipts: true).map(\.note.id), ["a"])
        XCTAssertEqual(jar.ownSealed(receipts: true).map(\.id), ["b"])
        XCTAssertEqual(jar.ownSealed(receipts: false).count, 2)
        XCTAssertTrue(jar.ownOpened(receipts: false).isEmpty)
        XCTAssertFalse(jar.edit("a", body: "new", openWhen: nil, receipts: true), "theirs to keep")
    }

    func testAFullJarMakesRoomOnlyFromWhatTheyveOpened() {
        var jar = JarContents()
        jar.own = (0..<JarNote.liveLimit).map { JarOwn(note("n\($0)"), writtenAt: Fixtures.t0) }
        XCTAssertFalse(jar.write(note("new"), now: Fixtures.t0))
        jar.openedByPartner = ["n3": Fixtures.date(5), "n7": Fixtures.t0]
        XCTAssertTrue(jar.write(note("new"), now: Fixtures.t0))
        XCTAssertEqual(jar.owedRemovals, ["n7"], "the longest opened")
        XCTAssertEqual(jar.own.count, JarNote.liveLimit)
    }

    // MARK: The opened list

    func testReceiptsOffRetractsWhatWasPublishedAndOtherwiseSaysNothing() {
        var jar = JarContents()
        jar.held = [held("a")]
        _ = jar.draw(now: Fixtures.t0, calendar: calendar, using: &luck)
        XCTAssertNil(jar.openedToPublish(receipts: false), "never said: nothing to take back")
        XCTAssertEqual(jar.openedToPublish(receipts: true)?.opened.count, 1)
        jar.openedOnServer = true
        jar.settleOpened(JarOpened(opened: jar.opened), revision: jar.openedRevision)
        XCTAssertNil(jar.openedToPublish(receipts: true))
        jar.receiptsToggled()
        XCTAssertEqual(jar.openedToPublish(receipts: false), JarOpened())
        jar.settleOpened(JarOpened(), revision: jar.openedRevision)
        XCTAssertFalse(jar.openedOnServer)
        XCTAssertEqual(jar.opened.count, 1, "never un-opened here")
    }

    // MARK: On disk

    func testRoundTripsAndDecodesWhatAnotherBuildWrote() throws {
        var jar = JarContents()
        jar.held = [held("a", "you miss me", news: .fresh), held("p", kind: .other("photo"))]
        jar.own = [JarOwn(note("b"), writtenAt: Fixtures.t0, unsent: true)]
        jar.takenBack = [.init(id: "c")]
        jar.opened = ["a": Fixtures.t0]
        jar.openedByPartner = ["b": Fixtures.t0]
        jar.removed = ["d"]
        jar.lastDrawAt = Fixtures.t0
        (jar.openedRevision, jar.openedPublished, jar.openedOnServer) = (3, 2, true)
        XCTAssertEqual(try JSONDecoder.shared.decode(JarContents.self, from: JSONEncoder.shared.encode(jar)), jar)

        XCTAssertEqual(try JSONDecoder.shared.decode(JarContents.self, from: Data("{}".utf8)), JarContents())
        let odd = #"{"held":[{"id":"a","news":9},{"body":"no id"}],"opened":"?","lastDrawAt":5}"#
        let decoded = try JSONDecoder.shared.decode(JarContents.self, from: Data(odd.utf8))
        XCTAssertEqual(decoded.held.map(\.id), ["a"])
        XCTAssertEqual(decoded.dropped, 1)
    }

    func testACorruptJarIsSetAsideAndRefetched() throws {
        let url = temporaryFile("jar.json")
        try Data("not json".utf8).write(to: url)
        let refetches = Box(0)
        let store = JarStore(fileURL: url, onCorrupt: { refetches.value += 1 })
        XCTAssertEqual(store.load(), JarContents())
        XCTAssertEqual(refetches.value, 1)
        XCTAssertEqual(try Data(contentsOf: url.appendingPathExtension("corrupt")), Data("not json".utf8))
        store.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.appendingPathExtension("corrupt").path))
    }

    func testAnUnreadableJarIsNeitherEmptyNorWrittenOver() throws {
        // A folder where the file should be: there, and not readable as one.
        let url = temporaryFile("jar.json")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let store = JarStore(fileURL: url, onCorrupt: { XCTFail("unreadable isn't corrupt") })
        XCTAssertNil(store.mutate { $0.remove("a") })
        var isFolder: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue)
    }

    func testTwoProcessesSeeEachOthersChangesAndACutLooseJarKeepsWhatsUnsent() {
        let url = temporaryFile("jar.json")
        let redraws = Box(0)
        let app = JarStore(fileURL: url, onCorrupt: {}, onNews: { redraws.value += 1 })
        let service = JarStore(fileURL: url, onCorrupt: {}, onNews: { redraws.value += 1 })
        app.mutate { _ = $0.write(self.note("mine"), now: Fixtures.t0) }
        service.mutate { $0.fold(JarDelta(theirs: [self.held("theirs")]), mayBeNews: true) }
        XCTAssertEqual(app.load().waitingCount, 1)
        XCTAssertEqual(service.load().unsentCount, 1)
        service.mutate { $0.fold(JarDelta(theirs: [self.held("another")]), mayBeNews: true) }
        XCTAssertEqual(redraws.value, 1, "the widget's mark is already up")
        app.mutate { $0.waveNotice() }
        XCTAssertEqual(redraws.value, 2, "known of, so it comes down")
        app.mutate { $0.lookedIn() }
        XCTAssertEqual(redraws.value, 2, "it was down already")
        app.clear(keepingUnsent: true)
        XCTAssertEqual(service.load().unsentNotes.map(\.id), ["mine"])
        XCTAssertTrue(service.load().held.isEmpty)
        app.clear()
        XCTAssertEqual(service.load(), JarContents())
    }

    // MARK: What's shown

    func testTheirWordsGoThroughTheFilter() {
        let rude = held("a", "you feel like shit", body: "fuck")
        XCTAssertEqual(rude.shownBody(filterEnabled: true), ModeratedText(text: ContentFilter.hiddenPlaceholder, isPlaceholder: true))
        XCTAssertEqual(rude.shownBody(filterEnabled: true, revealed: true).text, "fuck")
        XCTAssertEqual(rude.shownLabel(filterEnabled: true)?.isPlaceholder, true)
        XCTAssertEqual(rude.shownLabel(filterEnabled: false)?.text, "you feel like shit")
        XCTAssertNil(held("b").shownLabel(filterEnabled: true))
    }
}
