import CloudKit
import XCTest

/// Special days through `AppModel` over the fake backend: queued, sent once,
/// kept offline; your own birthday counted down to nowhere; the one offer of reminders.
@MainActor
final class AppModelSpecialDayTests: XCTestCase {
    private func today(yearsAgo: Int? = nil) -> CalendarDay {
        let calendar = DatePlanPolicy.localCalendar
        let day = CalendarDay(Date(), calendar: calendar)!
        // 2000 or 2024 on a 29 February: the day must exist in its year.
        return yearsAgo.flatMap { CalendarDay(year: day.year! - $0, month: day.month, day: day.day) }
            ?? CalendarDay(year: nil, month: day.month, day: day.day)!
    }

    func testADayAddedOfflineIsShownAtOnceAndSentOnce() async {
        let (model, backend, stores) = makeModel()
        backend.fail("specialDays", with: CKError(.networkUnavailable))
        await model.saveSpecialDay(SpecialDay(kind: .named, title: "First date", date: today(yearsAgo: 4)))
        XCTAssertEqual(model.specialDays.map(\.day.title), ["First date"])
        XCTAssertEqual(stores.shared.snapshot.unpublishedCount(role: .owner), 1)
        let sent = await model.outbox.republishSpecialDays()
        XCTAssertTrue(sent)
        XCTAssertTrue(stores.shared.snapshot.specialDaysPending.isEmpty)
        XCTAssertEqual(backend.specialDaysServer?.entries.map(\.rev), [1])
        let again = await model.outbox.republishSpecialDays()
        XCTAssertFalse(again, "nothing left to send")
    }

    func testAChangeMadeMidSendGoesNext() async {
        let (model, backend, stores) = makeModel()
        let edited = SpecialDay(kind: .birthday(.participant), date: CalendarDay(year: 1997, month: 1, day: 14)!)
        let store = stores.shared
        backend.duringSpecialDays = { [weak backend] in
            backend?.duringSpecialDays = nil
            store.mutate { $0.queueSpecialDay(SpecialDay.birthdayID(.participant), edited, me: .owner) }
        }
        await model.saveSpecialDay(SpecialDay(kind: .birthday(.participant), date: CalendarDay(year: nil, month: 1, day: 13)!))
        XCTAssertEqual(backend.specialDaysPublishes.map(\.count), [1, 1])
        XCTAssertEqual(model.birthday(of: .participant)?.day, edited)
        XCTAssertTrue(store.snapshot.specialDaysPending.isEmpty)
    }

    func testYourOwnBirthdayIsListedAndNothingElse() async {
        let (model, _, _) = makeModel()
        await model.saveSpecialDay(SpecialDay(kind: .birthday(.owner), date: today()))
        XCTAssertNotNil(model.birthday(of: .owner))
        XCTAssertTrue(model.comingSpecialDays().isEmpty)
        XCTAssertNil(model.specialDayOnHome())
        XCTAssertFalse(model.claimRemindersOffer(), "nothing to be reminded of")
        model.milestoneRemindersEnabled = true
        XCTAssertTrue(model.specialDayReminders(besides: []).isEmpty)
    }

    func testTheirBirthdayShowsUntilACakeIsSentThenTheNamedDay() async {
        let (model, _, _) = makeModel()
        await model.saveSpecialDay(SpecialDay(kind: .named, title: "First date", date: today()))
        await model.saveSpecialDay(SpecialDay(kind: .birthday(.participant), date: today()))
        XCTAssertEqual(model.specialDayOnHome()?.isBirthday, true)
        model.noteBirthdayCakeSent()
        let named = model.specialDayOnHome()
        XCTAssertEqual(named?.isBirthday, false)
        model.noteBirthdayCakeSent()
        XCTAssertNotNil(model.specialDayOnHome(), "a cake answers only a birthday")
        if let named { model.dismissSpecialDayNotice(named) }
        XCTAssertNil(model.specialDayOnHome())
    }

    func testACakeKnowsYourAgeOnlyOnYourBirthdayAndWithItsYear() async throws {
        let (model, _, _) = makeModel()
        func cake(_ style: CelebrationStyle = .birthday) -> StatusPayload {
            StatusPayload(emoji: "🎂", message: "", displayName: "Sam", updatedAt: Date(), nudgeCount: 0,
                          lastNudgeAt: nil, isCelebration: true, celebrationStyle: style)
        }
        XCTAssertNil(model.cakeAge(for: cake()), "no birthday")
        await model.saveSpecialDay(SpecialDay(kind: .birthday(.participant), date: today(yearsAgo: 28)))
        XCTAssertNil(model.cakeAge(for: cake()), "their birthday, not yours")
        await model.saveSpecialDay(SpecialDay(kind: .birthday(.owner), date: today()))
        XCTAssertNil(model.cakeAge(for: cake()), "no year")
        let day = today(yearsAgo: 28)
        try XCTSkipIf(day.year == nil)
        await model.saveSpecialDay(SpecialDay(kind: .birthday(.owner), date: day))
        XCTAssertEqual(model.cakeAge(for: cake()), 28)
        XCTAssertNil(model.cakeAge(for: cake(.confetti)))
    }

    func testRemindersAreOfferedOnceAndOnlyWhileOff() async {
        let (model, _, _) = makeModel()
        XCTAssertFalse(model.claimRemindersOffer())
        await model.saveSpecialDay(SpecialDay(kind: .birthday(.participant), date: today()))
        XCTAssertTrue(model.claimRemindersOffer())
        XCTAssertFalse(model.claimRemindersOffer())
    }

    func testNamedDaysStopAtTheLimitAndStillChange() async {
        let (model, _, stores) = makeModel()
        stores.shared.mutate {
            $0.specialDaysTheirs = SpecialDaysSide(entries: (0..<SpecialDaysPolicy.limit).map {
                SpecialDayEntry(id: "d\($0)", rev: 1, day: SpecialDay(kind: .named, title: "x", date: self.today()))
            })
        }
        model.reload()
        XCTAssertFalse(model.canAddNamedDay)
        await model.saveSpecialDay(SpecialDay(kind: .named, title: "One more", date: today()))
        XCTAssertEqual(model.specialDays.count, SpecialDaysPolicy.limit)
        await model.saveSpecialDay(SpecialDay(kind: .named, title: "Changed", date: today()), id: "d0")
        XCTAssertTrue(model.specialDays.contains { $0.day.title == "Changed" })
        await model.removeSpecialDay("d1")
        XCTAssertTrue(model.canAddNamedDay)
    }

    func testAPartnerWhoLeftIsCountedDownToNowhere() async {
        let (model, _, stores) = makeModel()
        await model.saveSpecialDay(SpecialDay(kind: .birthday(.participant), date: today()))
        stores.shared.mutate { $0.partnerLeftAt = Fixtures.t0 }
        model.reload()
        XCTAssertNil(model.specialDayOnHome())
    }
}
