import Foundation

/// A week, named by its Monday as a calendar date ("2027-01-04") — never an
/// instant, so two phones in different time zones agree on it.
struct Week: Hashable, Comparable, Sendable, CustomStringConvertible {
    /// The Monday, in days since 1970-01-01 (a Thursday).
    let day: Int

    private init(day: Int) { self.day = day }

    /// Date arithmetic only: UTC, so no day is 23 or 25 hours long.
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    /// 1900 is `Anniversary.earliest`'s floor; four-digit years keep the string fixed-width.
    static let years = 1900...9999

    static func isMonday(_ day: Int) -> Bool { ((day + 3) % 7 + 7) % 7 == 0 }

    /// A real Monday's date, or `nil`.
    init?(year: Int, month: Int, day: Int) {
        guard Self.years.contains(year), let date = Self.utc.date(from: DateComponents(year: year, month: month, day: day)),
              Self.utc.dateComponents([.year, .month, .day], from: date) == DateComponents(year: year, month: month, day: day)
        else { return nil }
        let days = Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
        guard Self.isMonday(days) else { return nil }
        self.day = days
    }

    /// `yyyy-MM-dd`, ASCII digits only, and a Monday — anything else is refused.
    init?(string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard string.utf8.count == 10, parts.count == 3, parts.map(\.count) == [4, 2, 2],
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// The week `date` falls in on `calendar` (the phone's: its time zone decides the day).
    static func containing(_ date: Date, calendar: Calendar) -> Week {
        let parts = gregorian(in: calendar.timeZone).dateComponents([.year, .month, .day], from: date)
        let local = Self.utc.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day)) ?? date
        let days = Int((local.timeIntervalSince1970 / 86_400).rounded(.down))
        return Week(day: days - (((days + 3) % 7 + 7) % 7))
    }

    var components: (year: Int, month: Int, day: Int) {
        let parts = Self.utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(day) * 86_400))
        return (parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    var string: String {
        let (year, month, day) = components
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    var description: String { string }

    /// The Monday's month, counted from year 0 — what month rhythms are aligned on.
    var monthIndex: Int {
        let (year, month, _) = components
        return year * 12 + month - 1
    }

    func adding(weeks: Int) -> Week { Week(day: day + 7 * weeks) }

    /// Whole weeks from `other` to this one.
    func weeks(since other: Week) -> Int { (day - other.day) / 7 }

    /// The first Monday whose month is `monthIndex`.
    static func firstMonday(ofMonth monthIndex: Int) -> Week {
        let year = monthIndex >= 0 ? monthIndex / 12 : (monthIndex - 11) / 12
        let month = monthIndex - year * 12 + 1
        let first = utc.date(from: DateComponents(year: year, month: month, day: 1)) ?? .distantPast
        let days = Int((first.timeIntervalSince1970 / 86_400).rounded(.down))
        let offset = (7 - (((days + 3) % 7 + 7) % 7)) % 7
        return Week(day: days + offset)
    }

    /// This week's Monday plus `days`, at `hour` in the phone's time zone.
    func date(plusDays days: Int = 0, hour: Int, calendar: Calendar) -> Date? {
        let parts = Self.utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(day + days) * 86_400))
        return Self.gregorian(in: calendar.timeZone)
            .date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: hour))
    }

    /// Always Gregorian, whatever calendar the phone is set to; only its time zone counts.
    static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        return calendar
    }

    static func < (lhs: Week, rhs: Week) -> Bool { lhs.day < rhs.day }
}

extension Week: Codable {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let week = Week(string: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a Monday"))
        }
        self = week
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

/// How often: `times` per `every` weeks or months.
struct Rhythm: Hashable, Sendable, Codable {
    enum Unit: String, Hashable, Sendable, Codable { case week, month }

    var times: Int
    var every: Int
    var unit: Unit

    init(times: Int = 1, every: Int, unit: Unit) {
        self.times = times
        self.every = every
        self.unit = unit
    }

    private enum CodingKeys: String, CodingKey { case times, every, unit }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        times = try container.decodeIfPresent(Int.self, forKey: .times) ?? 1
        every = try container.decode(Int.self, forKey: .every)
        unit = try container.decode(Unit.self, forKey: .unit)
    }

    /// The dates rhythm's turn is a week, so weekly ones plan once; fancy ones may want more.
    enum Role { case dates, fancy }

    func isValid(as role: Role) -> Bool {
        switch unit {
        case .week: return (1...8).contains(every) && (role == .dates ? times == 1 : (1...4).contains(times))
        case .month: return (1...4).contains(times) && (1...12).contains(every)
        }
    }

    static let weekly = Rhythm(every: 1, unit: .week)
    static let fortnightly = Rhythm(every: 2, unit: .week)
    static let monthly = Rhythm(every: 1, unit: .month)
    static let twiceAMonth = Rhythm(times: 2, every: 1, unit: .month)
}

/// One side's copy of the settings. Unknown JSON keys are ignored; a value this
/// build can't take makes the whole copy not understood, never half-applied.
struct DateTurnSettings: Hashable, Sendable, Codable {
    /// Lamport order: an edit writes one past the higher of the two copies'.
    var rev: Int
    /// For both of you: either side turns it on or off, settings and history kept.
    var on = true
    var dates: Rhythm?
    var fancy: Rhythm?
    var firstTurn: PairRole
    var startsWeek: Week

    /// An over-limit rev reads as the limit, so a planted maximum can't lock editing.
    static let revLimit = 1_000_000

    /// What turns follow: the dates, or the fancy ones when dates are off.
    var drivingRhythm: Rhythm? { dates ?? fancy }
    /// On needs a rhythm: both off is date turns off, settings and history kept.
    var isOn: Bool { on && drivingRhythm != nil }
    /// Dates off: every turn is a fancy one by default.
    var everyTurnFancy: Bool { dates == nil && fancy != nil }

    var isValid: Bool {
        (dates?.isValid(as: .dates) ?? true) && (fancy?.isValid(as: .fancy) ?? true)
    }

    /// A copy as read: understood, or only its `rev`.
    enum Copy: Hashable, Sendable {
        case understood(DateTurnSettings)
        case notUnderstood(rev: Int)

        var rev: Int {
            switch self {
            case .understood(let settings): settings.rev
            case .notUnderstood(let rev): rev
            }
        }

        var settings: DateTurnSettings? {
            if case .understood(let settings) = self { settings } else { nil }
        }
    }

    init(rev: Int = 0, on: Bool = true, dates: Rhythm?, fancy: Rhythm?, firstTurn: PairRole, startsWeek: Week) {
        self.rev = rev
        self.on = on
        self.dates = dates
        self.fancy = fancy
        self.firstTurn = firstTurn
        self.startsWeek = startsWeek
    }

    private enum CodingKeys: String, CodingKey { case rev, on, dates, fancy, firstTurn, startsWeek }

    /// By hand (invariant 5): `on` absent reads as on.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rev = try container.decodeIfPresent(Int.self, forKey: .rev) ?? 0
        on = try container.decodeIfPresent(Bool.self, forKey: .on) ?? true
        dates = try container.decodeIfPresent(Rhythm.self, forKey: .dates)
        fancy = try container.decodeIfPresent(Rhythm.self, forKey: .fancy)
        firstTurn = try container.decode(PairRole.self, forKey: .firstTurn)
        startsWeek = try container.decode(Week.self, forKey: .startsWeek)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rev, forKey: .rev)
        try container.encode(on, forKey: .on)
        try container.encodeIfPresent(dates, forKey: .dates)
        try container.encodeIfPresent(fancy, forKey: .fancy)
        try container.encode(firstTurn, forKey: .firstTurn)
        try container.encode(startsWeek, forKey: .startsWeek)
    }

    private struct Wire: Decodable {
        var on: Bool?
        var dates: Rhythm?
        var fancy: Rhythm?
        var firstTurn: PairRole
        var startsWeek: Week
    }

    /// The wire JSON, bounded (invariant 23): the start a real Monday no more than a
    /// year past `serverTime`, both rhythms valid. `nil` only for bytes that aren't a JSON object.
    static func parse(_ data: Data, serverTime: Date?, now: Date = Date()) -> Copy? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let rev = clampedRev((object["rev"] as? NSNumber)?.doubleValue ?? 0)
        guard let wire = try? JSONDecoder().decode(Wire.self, from: data) else { return .notUnderstood(rev: rev) }
        let settings = DateTurnSettings(rev: rev, on: wire.on ?? true, dates: wire.dates, fancy: wire.fancy,
                                        firstTurn: wire.firstTurn, startsWeek: wire.startsWeek)
        guard settings.isValid, DatePlanBounds.isPlausible(settings.startsWeek, serverTime: serverTime, now: now)
        else { return .notUnderstood(rev: rev) }
        return .understood(settings)
    }

    static func clampedRev(_ value: Double) -> Int {
        guard value.isFinite else { return value > 0 ? revLimit : 0 }
        return Int(min(max(value.rounded(.down), 0), Double(revLimit)))
    }

    /// What's written: the same keys, rhythms omitted when off.
    func wire() -> Data {
        (try? JSONEncoder.shared.encode(self)) ?? Data()
    }
}

/// One closed turn, as its writer filed it.
struct DateTurnEvent: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case planned
        case handedOver
        /// A newer build's kind: still closes its turn with its `next`, never fancy.
        case other(String)

        init(raw: String) {
            switch raw {
            case "planned": self = .planned
            case "handedOver": self = .handedOver
            default: self = .other(String(raw.prefix(32)))
            }
        }

        var raw: String {
            switch self {
            case .planned: "planned"
            case .handedOver: "handedOver"
            case .other(let raw): raw
            }
        }
    }

    var turn: Int
    /// The week it was written in.
    var week: Week
    var kind: Kind
    var fancy: Bool
    /// When the next turn starts, worked out by its writer.
    var next: Week

    var isFancy: Bool { kind == .planned && fancy }
}

extension DateTurnEvent: Codable {
    private enum CodingKeys: String, CodingKey { case turn, week, kind, fancy, next }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        turn = try container.decode(Int.self, forKey: .turn)
        week = try container.decode(Week.self, forKey: .week)
        kind = Kind(raw: try container.decode(String.self, forKey: .kind))
        fancy = (try? container.decodeIfPresent(Bool.self, forKey: .fancy)) ?? false
        next = try container.decode(Week.self, forKey: .next)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(turn, forKey: .turn)
        try container.encode(week, forKey: .week)
        try container.encode(kind.raw, forKey: .kind)
        try container.encode(fancy, forKey: .fancy)
        try container.encode(next, forKey: .next)
    }
}

/// What a `DatePlan` record may hold (invariant 23), per event, never the whole side.
enum DatePlanBounds {
    static let eventLimit = 60
    static let turnLimit = 100_000
    /// A week may be at most this far past server time.
    static let aheadDays = 366
    /// `next` at most 13 months after its week.
    static let nextWithinDays = 31 * 13

    static func isPlausible(_ week: Week, serverTime: Date?, now: Date = Date()) -> Bool {
        let ceiling = (serverTime ?? now).addingTimeInterval(TimeInterval(aheadDays) * 86_400)
        return week <= Week.containing(ceiling, calendar: utc)
    }

    static func isPlausible(_ event: DateTurnEvent, serverTime: Date?, now: Date = Date()) -> Bool {
        (0...turnLimit).contains(event.turn)
            && isPlausible(event.week, serverTime: serverTime, now: now)
            && event.next >= event.week
            && event.next.day - event.week.day <= nextWithinDays
    }

    /// Events by turn: one per turn (the earlier week on a duplicate — this
    /// side's own two devices), at most `eventLimit`, the highest turns kept.
    static func pruned(_ events: [DateTurnEvent]) -> [DateTurnEvent] {
        var byTurn: [Int: DateTurnEvent] = [:]
        for event in events {
            if let held = byTurn[event.turn], held.week <= event.week { continue }
            byTurn[event.turn] = event
        }
        return Array(byTurn.values.sorted { $0.turn > $1.turn }.prefix(eventLimit)).sorted { $0.turn < $1.turn }
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()
}

/// One side's `DatePlan` record, as read (bounded) or as this phone wrote it.
struct DatePlanSide: Hashable, Sendable {
    var settings: DateTurnSettings.Copy?
    /// This side's app has date turns: written once, without a tap; gone only with an unlink.
    var joinedAt: Date?
    var events: [DateTurnEvent] = []
    /// Local only: the record's server save time, so a late copy from another
    /// process can't replace a newer one.
    var savedAt: Date?

    init(settings: DateTurnSettings.Copy? = nil, joinedAt: Date? = nil, events: [DateTurnEvent] = [],
         savedAt: Date? = nil) {
        self.settings = settings
        self.joinedAt = joinedAt
        self.events = events
        self.savedAt = savedAt
    }

    /// Whether `self` may replace `held`: not when both carry a save time and it's older.
    func supersedes(_ held: DatePlanSide?) -> Bool {
        guard let held, let mine = savedAt, let theirs = held.savedAt else { return true }
        return mine >= theirs
    }

    /// Events as the wire JSON: always written (`[]` included), the type's probe.
    static func wireEvents(_ events: [DateTurnEvent]) -> Data {
        (try? JSONEncoder.shared.encode(events)) ?? Data("[]".utf8)
    }

    /// The wire's events, each bounded on its own; `dropped` counts the refused.
    static func parseEvents(_ data: Data, serverTime: Date?, now: Date = Date()) -> (events: [DateTurnEvent], dropped: Int) {
        guard let decoded = try? JSONDecoder().decode(LossyArray<DateTurnEvent>.self, from: data) else { return ([], 0) }
        let kept = decoded.elements.filter { DatePlanBounds.isPlausible($0, serverTime: serverTime, now: now) }
        let pruned = DatePlanBounds.pruned(kept)
        return (pruned, decoded.dropped + decoded.elements.count - pruned.count)
    }

    /// The operations applied, in order: events by turn, settings one past the
    /// higher rev of the two copies (`theirs`), `joinedAt` only where one sets it.
    func applying(_ operations: [DatePlanOperation], theirs: DateTurnSettings.Copy?, me: PairRole) -> DatePlanSide {
        var side = self
        for operation in operations {
            let rev = min(max(side.settings?.rev ?? 0, theirs?.rev ?? 0) + 1, DateTurnSettings.revLimit)
            switch operation.change {
            case .settings(var settings):
                settings.rev = rev
                side.settings = .understood(settings)
            case .edit(let edit):
                // On the copy in force now, not the one the tap saw: a stale device changes only its own field.
                guard let inForce = DatePlanPolicy.effective(mine: side, theirs: DatePlanSide(settings: theirs), me: me)?
                        .copy.settings else { continue }
                var edited = edit.applied(to: inForce)
                guard edited != inForce, edited.isValid else { continue }
                edited.rev = rev
                side.settings = .understood(edited)
            case .joined(let date):
                // Written once: a second device's acknowledgement keeps the first.
                side.joinedAt = side.joinedAt ?? date
            case .close(let event):
                side.events = DatePlanBounds.pruned(side.events + [event])
            }
        }
        return side
    }
}

extension DatePlanSide: Codable {
    private enum CodingKeys: String, CodingKey { case settings, settingsRev, joinedAt, events, savedAt }

    /// By hand (invariant 5): a bad value costs that field only.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rev = (try? container.decodeIfPresent(Int.self, forKey: .settingsRev)) ?? nil
        if let settings = (try? container.decodeIfPresent(DateTurnSettings.self, forKey: .settings)) ?? nil {
            self.settings = .understood(settings)
        } else if let rev {
            self.settings = .notUnderstood(rev: rev)
        }
        joinedAt = (try? container.decodeIfPresent(Date.self, forKey: .joinedAt)) ?? nil
        events = (try? container.decodeIfPresent(LossyArray<DateTurnEvent>.self, forKey: .events))?.elements ?? []
        savedAt = (try? container.decodeIfPresent(Date.self, forKey: .savedAt)) ?? nil
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(settings?.settings, forKey: .settings)
        try container.encodeIfPresent(settings?.rev, forKey: .settingsRev)
        try container.encodeIfPresent(joinedAt, forKey: .joinedAt)
        try container.encode(events, forKey: .events)
        try container.encodeIfPresent(savedAt, forKey: .savedAt)
    }
}

/// A local change to this side's record, kept until a save carries it
/// (`Snapshot.datePlanPending`): operations, not a whole record, so a stale
/// second device can't undo what it didn't do.
struct DatePlanOperation: Hashable, Sendable, Identifiable {
    enum Change: Hashable, Sendable {
        /// A whole plan, confirmed by Start. Its `rev` is assigned when applied.
        case settings(DateTurnSettings)
        /// Any later change: one field.
        case edit(DateTurnEdit)
        /// The setter on starting, or the other app on first sight of settings that are on.
        case joined(Date)
        case close(DateTurnEvent)
    }

    var id: String
    var change: Change

    init(id: String = UUID().uuidString, _ change: Change) {
        self.id = id
        self.change = change
    }
}

extension DatePlanOperation: Codable {
    private enum CodingKeys: String, CodingKey { case id, kind, settings, edit, joinedAt, event }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        switch try container.decode(String.self, forKey: .kind) {
        case "settings": change = .settings(try container.decode(DateTurnSettings.self, forKey: .settings))
        case "edit": change = .edit(try container.decode(DateTurnEdit.self, forKey: .edit))
        case "joined": change = .joined(try container.decode(Date.self, forKey: .joinedAt))
        case "close": change = .close(try container.decode(DateTurnEvent.self, forKey: .event))
        default: throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "unknown")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        switch change {
        case .settings(let settings):
            try container.encode("settings", forKey: .kind)
            try container.encode(settings, forKey: .settings)
        case .edit(let edit):
            try container.encode("edit", forKey: .kind)
            try container.encode(edit, forKey: .edit)
        case .joined(let date):
            try container.encode("joined", forKey: .kind)
            try container.encode(date, forKey: .joinedAt)
        case .close(let event):
            try container.encode("close", forKey: .kind)
            try container.encode(event, forKey: .event)
        }
    }
}

/// One setting changed, applied to whichever copy is in force when it's saved.
enum DateTurnEdit: Hashable, Sendable {
    case on(Bool)
    case dates(Rhythm?)
    case fancy(Rhythm?)
    case firstTurn(PairRole)
    case startsWeek(Week)

    func applied(to settings: DateTurnSettings) -> DateTurnSettings {
        var edited = settings
        switch self {
        case .on(let on): edited.on = on
        case .dates(let rhythm): edited.dates = rhythm
        case .fancy(let rhythm): edited.fancy = rhythm
        case .firstTurn(let role): edited.firstTurn = role
        case .startsWeek(let week): edited.startsWeek = week
        }
        return edited
    }

    /// One edit per field where `edited` differs from `held`.
    static func changes(from held: DateTurnSettings, to edited: DateTurnSettings) -> [DateTurnEdit] {
        var edits: [DateTurnEdit] = []
        if edited.dates != held.dates { edits.append(.dates(edited.dates)) }
        if edited.fancy != held.fancy { edits.append(.fancy(edited.fancy)) }
        if edited.firstTurn != held.firstTurn { edits.append(.firstTurn(edited.firstTurn)) }
        if edited.startsWeek != held.startsWeek { edits.append(.startsWeek(edited.startsWeek)) }
        if edited.on != held.on { edits.append(.on(edited.on)) }
        return edits
    }
}

extension DateTurnEdit: Codable {
    private enum CodingKeys: String, CodingKey { case field, on, rhythm, role, week }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .field) {
        case "on": self = .on(try container.decode(Bool.self, forKey: .on))
        case "dates": self = .dates(try container.decodeIfPresent(Rhythm.self, forKey: .rhythm))
        case "fancy": self = .fancy(try container.decodeIfPresent(Rhythm.self, forKey: .rhythm))
        case "firstTurn": self = .firstTurn(try container.decode(PairRole.self, forKey: .role))
        case "startsWeek": self = .startsWeek(try container.decode(Week.self, forKey: .week))
        default: throw DecodingError.dataCorruptedError(forKey: .field, in: container, debugDescription: "unknown")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .on(let on):
            try container.encode("on", forKey: .field); try container.encode(on, forKey: .on)
        case .dates(let rhythm):
            try container.encode("dates", forKey: .field); try container.encodeIfPresent(rhythm, forKey: .rhythm)
        case .fancy(let rhythm):
            try container.encode("fancy", forKey: .field); try container.encodeIfPresent(rhythm, forKey: .rhythm)
        case .firstTurn(let role):
            try container.encode("firstTurn", forKey: .field); try container.encode(role, forKey: .role)
        case .startsWeek(let week):
            try container.encode("startsWeek", forKey: .field); try container.encode(week, forKey: .week)
        }
    }
}

/// A turn in a week: what the turn sheet, the catch-up and the push claim once each.
struct TurnWeek: Hashable, Sendable, Codable {
    var turn: Int
    var week: Week
}

/// What this phone has asked iOS to remind it of (`DateTurnReminderPlan`): a
/// turn's Monday, or every Monday from one on — the catch-up's "scheduled in time".
struct DateTurnCoverage: Hashable, Sendable, Codable {
    var turn: Int
    var from: Week
    var repeating: Bool
    /// When it was asked for: a reminder scheduled after its Monday noon didn't ring in time.
    var scheduledAt: Date

    func covers(_ turnWeek: TurnWeek, ringingAt noon: Date) -> Bool {
        turnWeek.turn == turn && scheduledAt <= noon
            && (repeating ? turnWeek.week >= from : turnWeek.week == from)
    }
}

/// The partner turned date turns on or off: their copy in force, at that `rev`.
/// Told once by the push and shown on Home until dismissed.
struct DateTurnSwitch: Hashable, Sendable, Codable {
    var on: Bool
    var rev: Int
    var at: Date
}
