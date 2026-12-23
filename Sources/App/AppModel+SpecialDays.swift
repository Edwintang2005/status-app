import Foundation

// Special days (`SpecialDaysPolicy`): Settings' page, Home's card on the day, the
// list under the count and the reminders. A change is queued in one `mutate`
// (invariant 1), then goes out through the outbox (invariant 11).
extension AppModel {
    var specialDays: [SpecialDaysPolicy.Shared] {
        role.map { snapshot.specialDays(me: $0) } ?? []
    }

    func birthday(of role: PairRole) -> SpecialDaysPolicy.Shared? {
        specialDays.first { $0.day.kind == .birthday(role) }
    }

    /// The days they named, by when each comes round.
    func namedDays(now: Date = Date()) -> [SpecialDaysPolicy.Occurrence] {
        SpecialDaysPolicy.coming(specialDays.filter { $0.day.kind == .named }, from: now)
    }

    var canAddNamedDay: Bool { isPaired && specialDays.count { $0.day.kind == .named } < SpecialDaysPolicy.limit }

    /// Everything counted down to: never your own birthday, nor a partner's who has left.
    func comingSpecialDays(now: Date = Date()) -> [SpecialDaysPolicy.Occurrence] {
        guard let role, !snapshot.partnerHasLeft else { return [] }
        return SpecialDaysPolicy.coming(specialDays.filter { !SpecialDaysPolicy.isOwnBirthday($0.day, me: role) }, from: now)
    }

    func title(of shared: SpecialDaysPolicy.Shared) -> String {
        SpecialDayText.title(shared, me: role, partnerName: partnerName, filterEnabled: contentFilterEnabled)
    }

    /// For the memories archive: every one, your own birthday too.
    var specialDayLines: [String] {
        specialDays.map { "\(title(of: $0)): \(SpecialDayText.longDate($0.day.date))" }
    }

    /// Settings' row: whatever comes first, the together date's year included.
    func specialDaysSettingsValue(now: Date = Date()) -> String {
        let next = comingSpecialDays(now: now).first
        let year = anniversary.flatMap { SpecialDayText.nextYear(of: $0, from: now) }
        if let year, next.map({ year.away < $0.daysAway }) ?? true {
            return String(localized: "Our date, \(year.date)")
        }
        guard let next else { return String(localized: "None yet") }
        return String(localized: "\(title(of: next.shared)), \(SpecialDayText.shortDate(next.date))")
    }

    // MARK: - Changes

    /// Adds a day (`id` `nil` for a new named one) or changes it, for both phones.
    func saveSpecialDay(_ day: SpecialDay, id: String? = nil) async {
        let dayID: String
        switch day.kind {
        case .birthday(let role): dayID = SpecialDay.birthdayID(role)
        case .named:
            guard id != nil || canAddNamedDay, !day.title.isEmpty else { return }
            dayID = id ?? UUID().uuidString
        case .unknown: return
        }
        await queueSpecialDay(dayID, day)
    }

    func removeSpecialDay(_ id: String) async { await queueSpecialDay(id, nil) }

    private func queueSpecialDay(_ id: String, _ day: SpecialDay?) async {
        guard isPaired, let role else { return }
        store.mutate { $0.queueSpecialDay(id, day, me: role) }
        reload()
        if await outbox.republishSpecialDays() { reload() }
    }

    // MARK: - Reminders

    /// Asked once on this iPhone, when there's first a day to be reminded of.
    func claimRemindersOffer() -> Bool {
        guard !milestoneRemindersEnabled, !store.specialDayRemindersOffered, !comingSpecialDays().isEmpty else { return false }
        store.specialDayRemindersOffered = true
        return true
    }

    func specialDayReminders(besides milestones: [MilestoneReminderPlan.Reminder],
                             now: Date = Date()) -> [SpecialDayReminderPlan.Reminder] {
        guard milestoneRemindersEnabled, let role, !snapshot.partnerHasLeft else { return [] }
        return SpecialDayReminderPlan.reminders(for: specialDays, me: role, partnerName: partnerNameInSentence,
                                                taken: milestones.map(\.fireAt), now: now)
    }

    // MARK: - Home, on the day

    /// Today's card, until waved away; the partner's birthday ahead of a named day.
    func specialDayOnHome(now: Date = Date()) -> HomeNotice.SpecialDayToday? {
        let calendar = DatePlanPolicy.localCalendar
        guard let today = comingSpecialDays(now: now).first(where: {
            $0.isToday && !specialDayNoticesDismissed.contains($0.key(calendar: calendar))
        }) else { return nil }
        let isBirthday = today.shared.day.kind != .named
        return HomeNotice.SpecialDayToday(
            key: today.key(calendar: calendar), isBirthday: isBirthday,
            title: isBirthday ? "" : SpecialDayText.homeTitle(title(of: today.shared), years: today.years),
            date: SpecialDayText.longDate(today.shared.day.date, calendar: calendar))
    }

    func dismissSpecialDayNotice(_ day: HomeNotice.SpecialDayToday) {
        persist((specialDayNoticesDismissed + [day.key]).suffix(SpecialDaysPolicy.limit),
                \.specialDayNoticesDismissed, \.specialDayNoticesDismissed)
    }

    /// A birthday cake went to them: the card asking for one is answered.
    func noteBirthdayCakeSent() {
        if let today = specialDayOnHome(), today.isBirthday { dismissSpecialDayNotice(today) }
    }

    /// The number candles on a cake they sent you; `nil` for the usual three.
    func cakeAge(for cake: StatusPayload, now: Date = Date()) -> Int? {
        guard cake.celebration == .birthday, let role else { return nil }
        return SpecialDaysPolicy.cakeAge(birthday(of: role), sentAt: cake.wordsAt, openedAt: now)
    }

    /// When Home's day cards can next change while it's open.
    func homeDayChanges(after now: Date) -> Date? {
        let calendar = DatePlanPolicy.localCalendar
        let midnight = specialDays.isEmpty ? nil
            : calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        return [snapshot.anniversary?.milestoneTodayChanges(after: now), midnight].compactMap { $0 }.min()
    }
}
