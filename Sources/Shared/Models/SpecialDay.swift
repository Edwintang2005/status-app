import Foundation

/// A day of the year, with its year when it's known — never an instant, so it's
/// the same day on both phones wherever they are.
struct CalendarDay: Hashable, Sendable {
    /// 1900 is `Anniversary.earliest`'s floor; past 2200 is a tampered record.
    static let years = 1900...2200

    let year: Int?
    let month: Int
    let day: Int

    /// `nil` unless it exists: without a year, 29 February does.
    init?(year: Int?, month: Int, day: Int) {
        if let year, !Self.years.contains(year) { return nil }
        guard (1...12).contains(month), day >= 1, day <= Self.length(ofMonth: month, year: year ?? 2000) else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on by `calendar`.
    init?(_ date: Date, calendar: Calendar, keepingYear: Bool = true) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: keepingYear ? parts.year : nil, month: parts.month ?? 0, day: parts.day ?? 0)
    }

    static func length(ofMonth month: Int, year: Int) -> Int {
        switch month {
        case 2: year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// Midnight on this day in `year`: 29 February is the 28th in a common year,
    /// as the count's yearly marks have it.
    func date(inYear year: Int, calendar: Calendar) -> Date? {
        let day = min(day, Self.length(ofMonth: month, year: year))
        return calendar.date(from: DateComponents(year: year, month: month, day: day)).map(calendar.startOfDay)
    }
}

/// A day the two of them mark every year: a birthday, or one they named.
struct SpecialDay: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case birthday(PairRole)
        case named
        /// From a newer build: kept and sent on, never shown.
        case unknown(String)
    }

    static let titleLimit = 40

    var kind: Kind
    /// The words typed for a named day; empty for a birthday.
    var title: String
    var date: CalendarDay

    init(kind: Kind, title: String = "", date: CalendarDay) {
        self.kind = kind
        self.title = Self.cleaned(title)
        self.date = date
    }

    /// One line, trimmed and capped: what's typed here and what the zone holds alike.
    static func cleaned(_ title: String) -> String {
        let line = title.split(whereSeparator: \.isNewline).joined(separator: " ")
        return String(line.trimmingCharacters(in: .whitespaces).prefix(titleLimit)).trimmingCharacters(in: .whitespaces)
    }

    /// One birthday each: both adding the same one makes one day, not two.
    static func birthdayID(_ role: PairRole) -> String { "birthday-\(role.rawValue)" }
}

/// One day as a side's `Dates` record holds it. The highest `rev` of the two
/// records wins (`SpecialDaysPolicy.winner`); `day` `nil` is a removal, kept so
/// an older copy can't bring the day back.
struct SpecialDayEntry: Hashable, Sendable, Identifiable {
    static let idLimit = 64
    static let revLimit = 1_000_000

    var id: String
    var rev: Int
    var day: SpecialDay?
}

extension SpecialDayEntry: Codable {
    private enum CodingKeys: String, CodingKey { case id, rev, kind, who, title, year, month, day, removed }

    /// By hand (invariant 5), and the wire's bounds (invariant 23): an entry out
    /// of them throws, which costs that entry only (`LossyArray`).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        guard !id.isEmpty, id.count <= Self.idLimit else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "length")
        }
        rev = min(max(try container.decode(Int.self, forKey: .rev), 0), Self.revLimit)
        if (try? container.decodeIfPresent(Bool.self, forKey: .removed)) == true { return }
        let raw = try container.decode(String.self, forKey: .kind)
        let kind: SpecialDay.Kind
        switch raw {
        case "birthday":
            let role = try container.decode(PairRole.self, forKey: .who)
            guard id == SpecialDay.birthdayID(role) else {
                throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "not its birthday's")
            }
            kind = .birthday(role)
        case "named": kind = .named
        default: kind = .unknown(String(raw.prefix(Self.idLimit)))
        }
        guard let date = CalendarDay(year: try container.decodeIfPresent(Int.self, forKey: .year),
                                     month: try container.decode(Int.self, forKey: .month),
                                     day: try container.decode(Int.self, forKey: .day)) else {
            throw DecodingError.dataCorruptedError(forKey: .day, in: container, debugDescription: "no such day")
        }
        day = SpecialDay(kind: kind, title: (try? container.decodeIfPresent(String.self, forKey: .title)) ?? "", date: date)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(rev, forKey: .rev)
        guard let day else { return try container.encode(true, forKey: .removed) }
        switch day.kind {
        case .birthday(let role):
            try container.encode("birthday", forKey: .kind)
            try container.encode(role, forKey: .who)
        case .named: try container.encode("named", forKey: .kind)
        case .unknown(let raw): try container.encode(raw, forKey: .kind)
        }
        if !day.title.isEmpty { try container.encode(day.title, forKey: .title) }
        try container.encodeIfPresent(day.date.year, forKey: .year)
        try container.encode(day.date.month, forKey: .month)
        try container.encode(day.date.day, forKey: .day)
    }
}

/// One side's `Dates` record, as read (bounded) or as this phone wrote it.
struct SpecialDaysSide: Hashable, Sendable {
    /// Entries read from one record, removals included.
    static let entryLimit = 100
    /// Removals kept, newest last.
    static let removalLimit = 40

    var entries: [SpecialDayEntry] = []
    /// Local only: the record's server save time (`supersedes`).
    var savedAt: Date?

    init(entries: [SpecialDayEntry] = [], savedAt: Date? = nil) {
        self.entries = entries
        self.savedAt = savedAt
    }

    subscript(id: String) -> SpecialDayEntry? { entries.first { $0.id == id } }

    /// Whether `self` may replace `held`: not when both carry a save time and it's older.
    func supersedes(_ held: SpecialDaysSide?) -> Bool {
        guard let held, let mine = savedAt, let theirs = held.savedAt else { return true }
        return mine >= theirs
    }

    /// Always written (`[]` included): the type's probe.
    func wire() -> Data { (try? JSONEncoder.shared.encode(entries)) ?? Data("[]".utf8) }

    /// One entry per id (the higher `rev`), at most `entryLimit`; `dropped`
    /// counts the refused. `nil` when it isn't a list at all.
    static func parse(_ data: Data) -> (entries: [SpecialDayEntry], dropped: Int)? {
        guard let decoded = try? JSONDecoder().decode(LossyArray<SpecialDayEntry>.self, from: data) else { return nil }
        var entries: [SpecialDayEntry] = []
        for entry in decoded.elements {
            if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                if entry.rev > entries[index].rev { entries[index] = entry }
            } else if entries.count < entryLimit {
                entries.append(entry)
            }
        }
        return (entries, decoded.dropped + decoded.elements.count - entries.count)
    }

    /// The operations applied in order, each one past the higher `rev` of the two
    /// copies. A save of a day removed since it was made is dropped; so are our
    /// entries the partner's newer ones replaced, which would only pile up.
    func applying(_ operations: [SpecialDayOperation], theirs: SpecialDaysSide?, me: PairRole) -> SpecialDaysSide {
        var side = self
        for operation in operations {
            let id = operation.dayID
            let before = SpecialDaysPolicy.winner(id, mine: self, theirs: theirs, me: me)?.entry
            if operation.day != nil, let before, before.day == nil, before.rev > operation.seenRev { continue }
            let now = SpecialDaysPolicy.winner(id, mine: side, theirs: theirs, me: me)?.entry
            if now?.day == operation.day { continue }
            side.entries.removeAll { $0.id == id }
            side.entries.append(SpecialDayEntry(id: id, rev: min((now?.rev ?? 0) + 1, SpecialDayEntry.revLimit),
                                                day: operation.day))
        }
        let applied = side
        side.entries.removeAll { SpecialDaysPolicy.winner($0.id, mine: applied, theirs: theirs, me: me)?.fromMe == false }
        let surplus = side.entries.count { $0.day == nil } - Self.removalLimit
        if surplus > 0 {
            let oldest = Set(side.entries.filter { $0.day == nil }.prefix(surplus).map(\.id))
            side.entries.removeAll { oldest.contains($0.id) }
        }
        return side
    }
}

extension SpecialDaysSide: Codable {
    private enum CodingKeys: String, CodingKey { case entries, savedAt }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = (try? container.decodeIfPresent(LossyArray<SpecialDayEntry>.self, forKey: .entries))?.elements ?? []
        savedAt = (try? container.decodeIfPresent(Date.self, forKey: .savedAt)) ?? nil
    }
}

/// A day added, changed or removed here, kept until a save carries it
/// (`Snapshot.specialDaysPending`), like `DatePlanOperation`.
struct SpecialDayOperation: Hashable, Sendable, Identifiable {
    var id: String
    var dayID: String
    /// `nil` removes it.
    var day: SpecialDay?
    /// The `rev` on screen when it was made: a removal after that one stands.
    var seenRev: Int

    init(id: String = UUID().uuidString, dayID: String, day: SpecialDay?, seenRev: Int) {
        self.id = id
        self.dayID = dayID
        self.day = day
        self.seenRev = seenRev
    }
}

extension SpecialDayOperation: Codable {
    private enum CodingKeys: String, CodingKey { case id, entry }

    /// The day and `seenRev` travel as an entry: one set of bounds.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let entry = try container.decode(SpecialDayEntry.self, forKey: .entry)
        self.init(id: try container.decode(String.self, forKey: .id), dayID: entry.id, day: entry.day, seenRev: entry.rev)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(SpecialDayEntry(id: dayID, rev: seenRev, day: day), forKey: .entry)
    }
}
