import Foundation

/// The special days the two records add up to, and when each next comes round.
/// The together date isn't one of them: it stays the owner's `Anniversary`.
enum SpecialDaysPolicy {
    /// Days the two of them can have at once.
    static let limit = 20

    /// A day in force, and whose record says so (`fromMe`: whose words its title is).
    struct Shared: Hashable, Sendable, Identifiable {
        var id: String
        var day: SpecialDay
        var fromMe: Bool
        var rev: Int
    }

    /// One coming (or today's) occurrence.
    struct Occurrence: Hashable, Sendable, Identifiable {
        var shared: Shared
        /// Midnight, this phone's.
        var date: Date
        var daysAway: Int
        /// Whole years since its own year; `nil` without one, or on the first day itself.
        var years: Int?

        var id: String { shared.id }
        var isToday: Bool { daysAway == 0 }
        /// This occurrence, for "Not now": next year's is another.
        func key(calendar: Calendar) -> String { "\(id):\(calendar.component(.year, from: date))" }
    }

    /// The entry in force: the higher `rev`, the owner's on a tie, so both phones agree.
    static func winner(_ id: String, mine: SpecialDaysSide?, theirs: SpecialDaysSide?,
                       me: PairRole) -> (entry: SpecialDayEntry, fromMe: Bool)? {
        switch (mine?[id], theirs?[id]) {
        case (nil, nil): nil
        case (let entry?, nil): (entry, true)
        case (nil, let entry?): (entry, false)
        case (let ours?, let other?):
            ours.rev > other.rev || (ours.rev == other.rev && me == .owner) ? (ours, true) : (other, false)
        }
    }

    /// Every day in force, kinds this build doesn't know left out.
    static func merged(mine: SpecialDaysSide?, theirs: SpecialDaysSide?, me: PairRole) -> [Shared] {
        var seen: Set<String> = []
        return ((mine?.entries ?? []) + (theirs?.entries ?? [])).compactMap { entry in
            guard seen.insert(entry.id).inserted,
                  let (entry, fromMe) = winner(entry.id, mine: mine, theirs: theirs, me: me),
                  let day = entry.day else { return nil }
            if case .unknown = day.kind { return nil }
            return Shared(id: entry.id, day: day, fromMe: fromMe, rev: entry.rev)
        }
    }

    /// Your own birthday is yours to know: no card, reminder or countdown (`DECISIONS.md`).
    static func isOwnBirthday(_ day: SpecialDay, me: PairRole) -> Bool { day.kind == .birthday(me) }

    /// Its next occurrence, today's included. One whose own year is still to come starts there.
    static func next(_ shared: Shared, from now: Date, calendar: Calendar = DatePlanPolicy.localCalendar) -> Occurrence? {
        let today = calendar.startOfDay(for: now)
        let thisYear = calendar.component(.year, from: now)
        let first = max(thisYear, shared.day.date.year ?? thisYear)
        for year in first...(first + 1) {
            guard let date = shared.day.date.date(inYear: year, calendar: calendar), date >= today else { continue }
            let years = shared.day.date.year.map { year - $0 }.flatMap { $0 > 0 ? $0 : nil }
            return Occurrence(shared: shared, date: date,
                              daysAway: calendar.dateComponents([.day], from: today, to: date).day ?? 0, years: years)
        }
        return nil
    }

    /// The age a birthday cake is for: opened on the day, or sent on it and opened
    /// later. `nil` without the birth year, or for a cake on any other day.
    static func cakeAge(_ birthday: Shared?, sentAt: Date, openedAt: Date,
                        calendar: Calendar = DatePlanPolicy.localCalendar) -> Int? {
        guard let birthday else { return nil }
        return [openedAt, sentAt].lazy.compactMap { next(birthday, from: $0, calendar: calendar) }
            .first(where: \.isToday)?.years
    }

    /// Soonest first; on one day, birthdays before the rest, then by id so the order holds.
    static func coming(_ days: [Shared], from now: Date, calendar: Calendar = DatePlanPolicy.localCalendar) -> [Occurrence] {
        days.compactMap { next($0, from: now, calendar: calendar) }.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            let first = $0.shared.day.kind != .named, second = $1.shared.day.kind != .named
            return first != second ? first : $0.id < $1.id
        }
    }
}

extension Snapshot {
    /// Our side as this phone sees it: the server's copy with what's still pending on top.
    func specialDaysMineView(me: PairRole) -> SpecialDaysSide? {
        guard !specialDaysPending.isEmpty else { return specialDaysMine }
        return (specialDaysMine ?? SpecialDaysSide()).applying(specialDaysPending, theirs: specialDaysTheirs, me: me)
    }

    func specialDays(me: PairRole) -> [SpecialDaysPolicy.Shared] {
        SpecialDaysPolicy.merged(mine: specialDaysMineView(me: me), theirs: specialDaysTheirs, me: me)
    }

    /// Queues a change against what's in force now, removals included.
    mutating func queueSpecialDay(_ id: String, _ day: SpecialDay?, me: PairRole) {
        let seen = SpecialDaysPolicy.winner(id, mine: specialDaysMineView(me: me), theirs: specialDaysTheirs, me: me)
        specialDaysPending.append(SpecialDayOperation(dayID: id, day: day, seenRev: seen?.entry.rev ?? 0))
    }

    /// A save carried these operations: only they settle (invariant 16).
    mutating func settleSpecialDaysPublish(carried: Set<String>, saved: SpecialDaysSide) {
        specialDaysPending.removeAll { carried.contains($0.id) }
        specialDaysMine = saved
    }
}
