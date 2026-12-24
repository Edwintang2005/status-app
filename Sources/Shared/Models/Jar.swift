import Foundation

/// A note in the jar as its record carries it: a slip, or a letter with an "open when" label.
struct JarNote: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case text
        /// A newer build's kind: shown as "update to see this".
        case other(String)

        init(raw: String) {
            self = raw == "text" ? .text : .other(String(raw.prefix(32)))
        }

        var raw: String {
            switch self {
            case .text: "text"
            case .other(let raw): raw
            }
        }
    }

    var id: String
    var body: String
    /// The letter's label; `nil` on a slip.
    var openWhen: String?
    var kind: Kind = .text

    static let bodyLimit = 1_000
    static let labelLimit = 60
    /// Live notes per side.
    static let liveLimit = 500

    /// What an author may save: words within the limits, a label not blank if given.
    static func isValid(body: String, openWhen: String?) -> Bool {
        let words = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, body.count <= bodyLimit else { return false }
        guard let openWhen else { return true }
        return !openWhen.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && openWhen.count <= labelLimit
    }
}

/// One side's `Jar` record: which of the partner's notes it opened, and when.
struct JarOpened: Hashable, Sendable {
    var opened: [String: Date] = [:]

    /// One entry per live note the partner may hold, and some to spare.
    static let entryLimit = JarNote.liveLimit * 2

    /// The newest `entryLimit`, which is all a reader takes.
    func wire() -> Data {
        let newest = opened.count <= Self.entryLimit ? opened
            : Dictionary(uniqueKeysWithValues: opened.sorted { $0.value > $1.value }.prefix(Self.entryLimit).map { ($0.key, $0.value) })
        let stamps = newest.mapValues { $0.wholeSeconds }
        return (try? JSONEncoder.shared.encode(stamps)) ?? Data("{}".utf8)
    }

    /// Bounded (invariant 23): safe ids only, dates capped by server time, at most `entryLimit`.
    static func parse(_ data: Data, serverTime: Date?, now: Date = Date()) -> JarOpened {
        guard let raw = try? JSONDecoder.shared.decode([String: Date].self, from: data) else { return JarOpened() }
        var opened: [String: Date] = [:]
        for (id, date) in raw where CloudSync.isSafeMomentID(id) && date.timeIntervalSince1970.isFinite {
            opened[id] = TrustedTime.plausible(date, serverTime: serverTime, now: now)
        }
        if opened.count > entryLimit {
            let kept = opened.sorted { $0.value > $1.value }.prefix(entryLimit)
            opened = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        return JarOpened(opened: opened)
    }
}
