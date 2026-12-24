import Foundation

/// Everything the memories archive writes out. Neither source is whole alone:
/// the index stops at `momentHistoryLimit`, while the zone lacks unsent moments
/// and statuses from before the cloud log existed — so an archive meant to be
/// kept before a clear reads both.
struct ArchiveContents: Sendable {
    /// A read-only look at the whole zone (`SyncBackend.archiveZone`).
    struct Zone: Sendable {
        var moments: [Moment]
        var statuses: [StatusHistoryEntry]
        /// Records this phone couldn't decrypt, so the archive can't hold them.
        var unreadable: Int
    }

    /// One jar note as the archive words it.
    struct JarLine: Equatable, Sendable {
        var at: Date
        var fromMe: Bool
        /// The letter's label; `nil` on a slip.
        var label: String?
        var words: String
    }

    /// The notes opened here and the ones written; `sealed` are only counted.
    struct Jar: Equatable, Sendable {
        var opened: [JarLine] = []
        var written: [JarLine] = []
        var sealed = 0
        var lines: [JarLine] { opened + written }
        var isEmpty: Bool { lines.isEmpty && sealed == 0 }
    }

    /// Oldest first.
    var moments: [Moment]
    /// Oldest first.
    var statuses: [StatusHistoryEntry]
    var anniversary: Anniversary?
    /// The special days as lines of text, own birthday included: "First date: 3 February 2023".
    var specialDays: [String] = []
    var jar = Jar()
    var unreadable: Int
    /// `false` when the zone couldn't be read: this phone's copy only.
    var includesZone: Bool
    /// Moments the zone's listing returned: a by-ID "not found" for one of these
    /// is a fetch that failed, not a record that's gone.
    var zoneMomentIDs: Set<String> = []

    /// Nothing the zone held was left out; whether every file was saved too is
    /// the archive's `ArchiveGate`.
    var isComplete: Bool { includesZone && unreadable == 0 }

    var isEmpty: Bool { moments.isEmpty && statuses.isEmpty && jar.lines.isEmpty }

    /// No file in iCloud to save. "Not found" counts only for a record the zone's
    /// own listing didn't return: one it did is still there and its fetch failed —
    /// calling it gone would let a delete take it.
    func isGone(_ result: ArchiveMedia?, momentID: String) -> Bool {
        switch result {
        case .gone?: true
        case .notFound?: !zoneMomentIDs.contains(momentID)
        default: false
        }
    }

    /// Local copies win: they keep what an unreadable re-delivery would blank
    /// (`MomentIndex.insert`'s rule). Reported moments stay out, like everywhere else.
    static func merged(zone: Zone?,
                       localMoments: [Moment],
                       localStatuses: [StatusHistoryEntry],
                       anniversary: Anniversary?,
                       hidden: Set<String>) -> ArchiveContents {
        var moments: [String: Moment] = [:]
        for moment in (zone?.moments ?? []) + localMoments where !hidden.contains(moment.id) {
            moments[moment.id] = moment
        }
        var statuses: [String: StatusHistoryEntry] = [:]
        for entry in (zone?.statuses ?? []) + localStatuses {
            statuses[entry.id] = entry
        }
        return ArchiveContents(
            moments: moments.values.sorted { ($0.sentAt, $0.id) < ($1.sentAt, $1.id) },
            statuses: statuses.values.sorted { ($0.at, $0.id) < ($1.at, $1.id) },
            anniversary: anniversary,
            unreadable: zone?.unreadable ?? 0,
            includesZone: zone != nil,
            zoneMomentIDs: Set((zone?.moments ?? []).map(\.id))
        )
    }
}
