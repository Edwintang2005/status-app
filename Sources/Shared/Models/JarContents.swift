import Foundation

/// A note the partner put in this phone's jar. Its words are copied here as it
/// arrives, so one taken back the moment it's opened stays read.
struct JarHeld: Codable, Hashable, Identifiable, Sendable {
    enum News: Int, Codable, Sendable {
        case seen
        /// Home's card was waved away: the dot stays until the jar is looked in.
        case waved
        case fresh
    }

    var id: String
    var body: String
    /// The letter's label; `nil` on a slip.
    var openWhen: String?
    var kind: JarNote.Kind = .text
    /// The server's date for the record, never the partner's clock.
    var writtenAt: Date
    var news: News = .seen

    var isLetter: Bool { openWhen != nil }
    /// A newer build's kind can't be shown here.
    var isSupported: Bool { kind == .text }

    init(_ note: JarNote, writtenAt: Date, news: News = .seen) {
        (id, body, openWhen, kind) = (note.id, note.body, note.openWhen, note.kind)
        self.writtenAt = writtenAt.wholeSeconds
        self.news = news
    }

    private enum CodingKeys: String, CodingKey { case id, body, openWhen, kind, writtenAt, news }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        openWhen = try container.decodeIfPresent(String.self, forKey: .openWhen)
        kind = JarNote.Kind(raw: try container.decodeIfPresent(String.self, forKey: .kind) ?? "text")
        writtenAt = try container.decodeIfPresent(Date.self, forKey: .writtenAt) ?? .distantPast
        news = (try? container.decodeIfPresent(News.self, forKey: .news)) ?? .seen
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(body, forKey: .body)
        try container.encodeIfPresent(openWhen, forKey: .openWhen)
        try container.encode(kind.raw, forKey: .kind)
        try container.encode(writtenAt, forKey: .writtenAt)
        try container.encode(news, forKey: .news)
    }
}

/// A note we wrote for the partner's jar.
struct JarOwn: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var body: String
    var openWhen: String?
    var kind: JarNote.Kind = .text
    var writtenAt: Date
    /// These words aren't confirmed in iCloud yet.
    var unsent = false

    var isLetter: Bool { openWhen != nil }
    var note: JarNote { JarNote(id: id, body: body, openWhen: openWhen, kind: kind) }

    init(_ note: JarNote, writtenAt: Date, unsent: Bool = false) {
        (id, body, openWhen, kind) = (note.id, note.body, note.openWhen, note.kind)
        self.writtenAt = writtenAt.wholeSeconds
        self.unsent = unsent
    }

    private enum CodingKeys: String, CodingKey { case id, body, openWhen, kind, writtenAt, unsent }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        openWhen = try container.decodeIfPresent(String.self, forKey: .openWhen)
        kind = JarNote.Kind(raw: try container.decodeIfPresent(String.self, forKey: .kind) ?? "text")
        writtenAt = try container.decodeIfPresent(Date.self, forKey: .writtenAt) ?? .distantPast
        unsent = try container.decodeIfPresent(Bool.self, forKey: .unsent) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(body, forKey: .body)
        try container.encodeIfPresent(openWhen, forKey: .openWhen)
        try container.encode(kind.raw, forKey: .kind)
        try container.encode(writtenAt, forKey: .writtenAt)
        if unsent { try container.encode(unsent, forKey: .unsent) }
    }
}

/// What one delta says about both jars, already capped and by side (`ParsedDelta`).
struct JarDelta: Sendable {
    var theirs: [JarHeld] = []
    var own: [JarOwn] = []
    var removedTheirs: [String] = []
    var removedOwn: [String] = []
    /// The partner's `Jar`: which of ours they opened.
    var openedByPartner: [String: Date]?
    /// Our own, from another device or before a reinstall.
    var openedByMe: [String: Date]?

    var isEmpty: Bool {
        theirs.isEmpty && own.isEmpty && removedTheirs.isEmpty && removedOwn.isEmpty
            && openedByPartner == nil && openedByMe == nil
    }
}

/// Both jars as this phone holds them (`JarStore`), and every rule about them.
/// Pure: the clock, the calendar and the draw's luck are passed in.
struct JarContents: Codable, Equatable, Sendable {
    /// One of ours taken back. Kept once confirmed: a save given up on can land
    /// after it, and its record coming back is deleted again.
    struct TakenBack: Codable, Hashable, Sendable {
        var id: String
        var owed = true
    }

    /// The partner's notes, sealed and opened.
    var held: [JarHeld] = []
    var own: [JarOwn] = []
    var takenBack: [TakenBack] = []
    /// When we opened each of theirs — outlives a note removed here. Never un-opened.
    var opened: [String: Date] = [:]
    /// When they opened each of ours; shown only with read receipts on (invariant 13).
    var openedByPartner: [String: Date] = [:]
    /// Theirs removed from this phone, or reported: a resync re-delivers the record.
    var removed: Set<String> = []
    var lastDrawAt: Date?
    /// `opened` as published is behind while these differ; the toggle moves it too.
    var openedRevision = 0
    var openedPublished = 0
    /// Our `Jar` record may name notes: receipts off has something to retract.
    var openedOnServer = false

    init() {}

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case held, own, takenBack, opened, openedByPartner, removed, lastDrawAt
        case openedRevision, openedPublished, openedOnServer
    }

    /// Entries that failed to decode, for the store to keep the bytes of.
    private(set) var dropped = 0
    mutating func forgetDropped() { dropped = 0 }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ type: T.Type, _ key: CodingKeys) -> T? {
            (try? container.decodeIfPresent(type, forKey: key)) ?? nil
        }
        let heldNotes = value(LossyArray<JarHeld>.self, .held), ownNotes = value(LossyArray<JarOwn>.self, .own)
        held = heldNotes?.elements ?? []
        own = ownNotes?.elements ?? []
        dropped = (heldNotes?.dropped ?? 0) + (ownNotes?.dropped ?? 0)
        takenBack = value(LossyArray<TakenBack>.self, .takenBack)?.elements ?? []
        opened = value([String: Date].self, .opened) ?? [:]
        openedByPartner = value([String: Date].self, .openedByPartner) ?? [:]
        removed = value(Set<String>.self, .removed) ?? []
        lastDrawAt = value(Date.self, .lastDrawAt)
        openedRevision = value(Int.self, .openedRevision) ?? 0
        openedPublished = value(Int.self, .openedPublished) ?? 0
        openedOnServer = value(Bool.self, .openedOnServer) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(held, forKey: .held)
        try container.encode(own, forKey: .own)
        try container.encode(takenBack, forKey: .takenBack)
        try container.encode(opened, forKey: .opened)
        try container.encode(openedByPartner, forKey: .openedByPartner)
        try container.encode(removed.sorted(), forKey: .removed)
        try container.encodeIfPresent(lastDrawAt, forKey: .lastDrawAt)
        try container.encode(openedRevision, forKey: .openedRevision)
        try container.encode(openedPublished, forKey: .openedPublished)
        try container.encode(openedOnServer, forKey: .openedOnServer)
    }
}

// MARK: - Reading

extension JarContents {
    private var sealed: [JarHeld] { held.filter { opened[$0.id] == nil } }
    var slips: [JarHeld] { sealed.filter { !$0.isLetter && $0.isSupported } }
    /// Oldest first, so a new one doesn't move the rest.
    var letters: [JarHeld] {
        sealed.filter { $0.isLetter && $0.isSupported }.sorted { ($0.writtenAt, $0.id) < ($1.writtenAt, $1.id) }
    }
    /// A newer build's notes: counted apart, never drawn.
    var needingUpdate: Int { sealed.count { !$0.isSupported } }
    var waitingCount: Int { sealed.count(where: \.isSupported) }
    /// The button's dot.
    var newCount: Int { sealed.count { $0.isSupported && $0.news != .seen } }
    /// Home's card.
    var noticeCount: Int { sealed.count { $0.isSupported && $0.news == .fresh } }
    /// The photo widget's mark: notes they don't know of yet, so "Later" on the card clears it too.
    var hasNews: Bool { noticeCount > 0 }

    /// Newest opened first.
    var openedNotes: [(note: JarHeld, at: Date)] {
        held.compactMap { note in opened[note.id].map { (note, $0) } }
            .filter(\.note.isSupported)
            .sorted { ($0.at, $0.note.id) > ($1.at, $1.note.id) }
    }

    /// One slip a day, by this phone's calendar.
    func canDraw(now: Date, calendar: Calendar) -> Bool {
        !slips.isEmpty && !hasDrawn(now: now, calendar: calendar)
    }

    func hasDrawn(now: Date, calendar: Calendar) -> Bool {
        lastDrawAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
    }

    /// Never a letter: those are picked, not drawn.
    mutating func draw(now: Date, calendar: Calendar, using luck: inout some RandomNumberGenerator) -> JarHeld? {
        guard canDraw(now: now, calendar: calendar), let slip = slips.randomElement(using: &luck) else { return nil }
        lastDrawAt = now.wholeSeconds
        markOpened(slip.id, at: now)
        return slip
    }

    mutating func openLetter(_ id: String, now: Date) -> JarHeld? {
        guard let letter = letters.first(where: { $0.id == id }) else { return nil }
        markOpened(id, at: now)
        return letter
    }

    private mutating func markOpened(_ id: String, at now: Date) {
        opened[id] = now.wholeSeconds
        openedRevision += 1
    }

    /// Off this phone for good, whichever state it's in.
    mutating func remove(_ id: String) {
        held.removeAll { $0.id == id }
        removed.insert(id)
    }

    mutating func lookedIn() {
        for index in held.indices { held[index].news = .seen }
    }

    mutating func waveNotice() {
        for index in held.indices where held[index].news == .fresh { held[index].news = .waved }
    }
}

// MARK: - Writing

extension JarContents {
    /// Newest first. With receipts off, none is ever shown as opened.
    func ownSealed(receipts: Bool) -> [JarOwn] {
        own.filter { !receipts || openedByPartner[$0.id] == nil }.sorted { ($0.writtenAt, $0.id) > ($1.writtenAt, $1.id) }
    }

    func ownOpened(receipts: Bool) -> [(note: JarOwn, at: Date)] {
        guard receipts else { return [] }
        return own.compactMap { note in openedByPartner[note.id].map { (note, $0) } }
            .sorted { ($0.at, $0.note.id) > ($1.at, $1.note.id) }
    }

    /// Room for another: the oldest one they've opened makes way at the limit.
    var hasRoom: Bool { own.count < JarNote.liveLimit || own.contains { openedByPartner[$0.id] != nil } }

    /// `false` when it can't be kept: no words, or no room.
    mutating func write(_ note: JarNote, now: Date) -> Bool {
        guard JarNote.isValid(body: note.body, openWhen: note.openWhen), hasRoom else { return false }
        if own.count >= JarNote.liveLimit,
           let oldest = own.compactMap({ note in openedByPartner[note.id].map { (note.id, $0) } }).min(by: { $0.1 < $1.1 }) {
            takeBack(oldest.0)
        }
        own.append(JarOwn(note, writtenAt: now, unsent: true))
        return true
    }

    /// Until it's opened, as far as this phone shows. Its label may change, but a
    /// slip stays a slip: the reader's jar has already counted it.
    mutating func edit(_ id: String, body: String, openWhen: String?, receipts: Bool) -> Bool {
        guard JarNote.isValid(body: body, openWhen: openWhen),
              let index = own.firstIndex(where: { $0.id == id }), own[index].isLetter == (openWhen != nil),
              !(receipts && openedByPartner[id] != nil) else { return false }
        if own[index].body == body, own[index].openWhen == openWhen { return true }
        (own[index].body, own[index].openWhen, own[index].unsent) = (body, openWhen, true)
        return true
    }

    mutating func takeBack(_ id: String) {
        guard own.contains(where: { $0.id == id }) else { return }
        own.removeAll { $0.id == id }
        takenBack.append(TakenBack(id: id))
        // Confirmed ones only guard against a late save: the newest are plenty.
        let spare = takenBack.count - JarNote.liveLimit
        guard spare > 0 else { return }
        let old = Set(takenBack.filter { !$0.owed }.prefix(spare).map(\.id))
        takenBack.removeAll { old.contains($0.id) }
    }

    var unsentNotes: [JarNote] { own.filter(\.unsent).map(\.note) }
    var owedRemovals: [String] { takenBack.filter(\.owed).map(\.id) }
    /// Beside the footer's other waiting sends.
    var unsentCount: Int { own.count(where: \.unsent) + owedRemovals.count }

    /// Confirmed saves settle only the words that were sent (invariant 16).
    mutating func settle(saved: [JarNote], removed ids: Set<String>) {
        for note in saved {
            if let index = own.firstIndex(where: { $0.id == note.id && $0.note == note }) { own[index].unsent = false }
        }
        for index in takenBack.indices where ids.contains(takenBack[index].id) { takenBack[index].owed = false }
    }
}

// MARK: - The opened list

extension JarContents {
    var owesOpened: Bool { openedRevision != openedPublished }

    /// What to publish, or `nil` when there's nothing: receipts off retracts, but
    /// writes no record only to say nothing.
    func openedToPublish(receipts: Bool) -> JarOpened? {
        guard owesOpened else { return nil }
        if receipts { return opened.isEmpty ? nil : JarOpened(opened: opened) }
        return openedOnServer ? JarOpened() : nil
    }

    mutating func receiptsToggled() { openedRevision += 1 }

    /// `landed` is the list as saved, another device's opens included.
    mutating func settleOpened(_ landed: JarOpened, revision: Int) {
        merge(landed.opened, into: \.opened)
        openedPublished = revision
        openedOnServer = !landed.opened.isEmpty
    }
}

// MARK: - A delta

extension JarContents {
    /// `mayBeNews: false` for a sweep that starts from nothing (a reinstall, a new
    /// pairing): a jar coming back isn't a jar filling up.
    mutating func fold(_ delta: JarDelta, mayBeNews: Bool) {
        merge(delta.openedByMe, into: \.opened)
        merge(delta.openedByPartner, into: \.openedByPartner)
        if delta.openedByMe?.isEmpty == false { openedOnServer = true }

        // An opened one is ours to keep, whatever its writer does next.
        let gone = Set(delta.removedTheirs)
        held.removeAll { gone.contains($0.id) && opened[$0.id] == nil }
        for note in delta.theirs where !removed.contains(note.id) {
            if let index = held.firstIndex(where: { $0.id == note.id }) {
                guard opened[note.id] == nil else { continue }
                (held[index].body, held[index].openWhen, held[index].kind) = (note.body, note.openWhen, note.kind)
            } else {
                guard opened[note.id] != nil || held.count(where: { opened[$0.id] == nil }) < JarNote.liveLimit else { continue }
                var arrived = note
                arrived.news = mayBeNews && opened[note.id] == nil ? .fresh : .seen
                held.append(arrived)
            }
        }

        let goneOwn = Set(delta.removedOwn)
        own.removeAll { goneOwn.contains($0.id) }
        for note in delta.own {
            if let index = takenBack.firstIndex(where: { $0.id == note.id }) {
                takenBack[index].owed = true
            } else if let index = own.firstIndex(where: { $0.id == note.id }) {
                guard !own[index].unsent else { continue }
                (own[index].body, own[index].openWhen, own[index].kind) = (note.body, note.openWhen, note.kind)
            } else {
                own.append(note)
            }
        }
        if openedByPartner.count > JarOpened.entryLimit {
            let ids = Set(own.map(\.id))
            openedByPartner = openedByPartner.filter { ids.contains($0.key) }
        }
    }

    /// The first opening stands.
    private mutating func merge(_ dates: [String: Date]?, into map: WritableKeyPath<JarContents, [String: Date]>) {
        guard let dates else { return }
        self[keyPath: map].merge(dates) { min($0, $1) }
    }

    /// Cut loose from a zone this phone may rejoin: what never reached it, and
    /// which of theirs were opened (ids and dates, no words).
    func keptForRejoin() -> JarContents {
        var kept = JarContents()
        kept.own = own.filter(\.unsent)
        (kept.opened, kept.removed, kept.lastDrawAt) = (opened, removed, lastDrawAt)
        (kept.openedRevision, kept.openedPublished) = (openedRevision, openedPublished)
        kept.openedOnServer = openedOnServer
        return kept
    }
}
