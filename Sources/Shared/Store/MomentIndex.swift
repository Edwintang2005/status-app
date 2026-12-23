import Foundation
import os

/// The full moment history, as a JSON file in the App Group. Kept out of
/// `Snapshot` so widget renders stay small. Entries are metadata only; media
/// files live in `MomentStore` and may not be on this device.
/// `@unchecked`: the file, `readFailed` and the cache are only touched under
/// `lock` (the getter is for tests).
final class MomentIndex: @unchecked Sendable {
    static let shared = MomentIndex()

    private let log = Logger(subsystem: AppConfig.appGroupID, category: "MomentIndex")
    /// App and notification extension both write. `lock` guards in-process;
    /// `crossLock` stops a concurrent cross-process load→modify→save from
    /// dropping the other side's insert for good.
    private let lock = NSLock()
    private let crossLock: CrossProcessLock
    private let fileURL: URL?
    /// Runs when the file is found corrupt; the default clears the CloudKit
    /// change tokens so the next refresh rebuilds the index from the zone.
    private let onCorrupt: () -> Void
    /// The file exists but couldn't be read (data protection before first
    /// unlock, an I/O error). Writing then would replace the whole history with
    /// one delta, and pruning against it would delete media, so both wait.
    private(set) var readFailed = false
    /// The last list read or written, keyed by the file's identity: a refresh
    /// loads the index several times, and only another process's write (an
    /// atomic replace, so a new inode and mtime) makes decoding it again worth it.
    private var cache: (key: FileIdentity, moments: [Moment])?
    /// Tests only: runs between a plain read that failed to decode and its
    /// re-read under the cross-process lock — where another writer can land.
    var beforeLockedReread: (() -> Void)?

    /// Waveforms as bytes: the index is rewritten whole on every change.
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.userInfo[Moment.compactWaveformsKey] = true
        return encoder
    }()

    /// `fileURL` defaults to the App Group file; tests pass a temporary one.
    init(fileURL: URL? = nil, onCorrupt: (() -> Void)? = nil) {
        self.fileURL = fileURL ?? FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupID)?
            .appendingPathComponent("moments-index.json")
        // Beside the file: the container root in production, a test's own directory in tests.
        self.crossLock = CrossProcessLock(name: "moments-index.lock",
                                          directory: self.fileURL?.deletingLastPathComponent())
        self.onCorrupt = onCorrupt ?? {
            SharedStore.shared.clearChangeTokens()
        }
    }

    /// Newest first.
    func load() -> [Moment] {
        lock.lock()
        defer { lock.unlock() }
        return loadUnlocked()
    }

    /// `nil` when the file exists but couldn't be read, judged under the lock.
    func loadReadable() -> [Moment]? {
        lock.lock()
        defer { lock.unlock() }
        let all = loadUnlocked()
        return readFailed ? nil : all
    }

    /// `writing` only under `crossLock`: entries that failed to decode are then
    /// dealt with for good — bytes kept, the zone asked to refill them, the
    /// rest saved — where a plain read just leaves the file be.
    private func loadUnlocked(writing: Bool = false) -> [Moment] {
        guard let fileURL else { return [] }
        let key = FileIdentity(fileURL)
        if let key, let cache, cache.key == key {
            readFailed = false
            return cache.moments
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
            readFailed = false
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            readFailed = false
            cache = nil
            return []
        } catch {
            readFailed = true
            cache = nil
            log.error("Moment index unreadable, leaving it untouched: \(error.localizedDescription, privacy: .public)")
            return []
        }
        let decoded: LossyArray<Moment>
        do {
            decoded = try JSONDecoder.shared.decode(LossyArray<Moment>.self, from: data)
        } catch {
            // A plain read holds no cross-process lock: sidelined only under it, re-read
            // there, or it could bin a fresh file another process's writer just saved.
            guard writing else {
                cache = nil
                beforeLockedReread?()
                return crossLock.withLock { loadUnlocked(writing: true) }
            }
            log.error("Corrupt moment index: \(error.localizedDescription)")
            // Preserve the bytes rather than letting the next save overwrite them,
            // then clear the sync cursors so the next refresh pulls the whole zone
            // and rebuilds the index from CloudKit.
            let sidecar = fileURL.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: sidecar)
            try? FileManager.default.moveItem(at: fileURL, to: sidecar)
            cache = nil
            onCorrupt()
            return []
        }
        guard decoded.dropped == 0 else {
            // One bad entry costs itself, not the history — and never the
            // unsent sends beside it, which exist nowhere else.
            log.error("Moment index: \(decoded.dropped) unreadable entries skipped.")
            if writing {
                try? data.write(to: fileURL.appendingPathExtension("corrupt"), options: .atomic)
                onCorrupt()
                saveUnlocked(decoded.elements)
            }
            return decoded.elements
        }
        if let key { cache = (key, decoded.elements) }
        return decoded.elements
    }

    /// What was written. Only an arrival trims to the cap (`insertReadable`):
    /// every other write keeps what's there, so an entry unstarred past the cap
    /// stays until the next moment arrives and can be starred back.
    @discardableResult
    private func saveUnlocked(_ moments: [Moment], trimming: Bool = false) -> [Moment] {
        guard let fileURL, !readFailed else { return moments }
        do {
            // The cap never drops a send still waiting to upload: it has no
            // cloud copy, and leaving the index takes it out of the retry queue.
            // Nor a favourite: starring one is asking to keep it.
            let pendingBeyondCap = moments.dropFirst(AppConfig.momentHistoryLimit)
                .filter { ($0.fromMe && !$0.uploaded) || $0.isFavourite }
            let trimmed = trimming ? Array(moments.prefix(AppConfig.momentHistoryLimit)) + pendingBeyondCap : moments
            try Self.encoder.encode(trimmed).write(to: fileURL, options: .atomic)
            cache = FileIdentity(fileURL).map { ($0, trimmed) }
            return trimmed
        } catch {
            cache = nil
            log.error("Failed to write moment index: \(error.localizedDescription)")
            return moments
        }
    }

    /// Newest first; ties by id, so the order never depends on how a merge went.
    private static func newestFirst(_ a: Moment, _ b: Moment) -> Bool {
        a.sentAt != b.sentAt ? a.sentAt > b.sentAt : a.id > b.id
    }

    /// Inserts or replaces by id, keeping the list ordered newest first.
    @discardableResult
    func insert(_ moments: [Moment]) -> [Moment] {
        insertReadable(moments) ?? moments
    }

    /// The same, but `nil` when the file couldn't be read — judged under the
    /// lock, so a caller never prunes media against a delta-only list.
    /// `cleared` is built *inside* the lock: a fresh start another process
    /// committed and purged after this delta was parsed still keeps its
    /// history out (`FreshStartPolicy.clearedFilter`).
    func insertReadable(_ moments: [Moment], cleared: (() -> (Moment) -> Bool)? = nil) -> [Moment]? {
        lock.lock()
        defer { lock.unlock() }

        return crossLock.withLock {
            var byID: [String: Moment] = [:]
            for moment in loadUnlocked(writing: true) where byID[moment.id] == nil { byID[moment.id] = moment }
            let isCleared = cleared?() ?? { _ in false }
            for moment in moments where !isCleared(moment) {
                var moment = moment
                // Local-only fields are sticky: a copy rebuilt from a CloudKit record carries none.
                if let existing = byID[moment.id] {
                    moment.seen = moment.seen || existing.seen
                    moment.seenAt = moment.seenAt ?? existing.seenAt
                    moment.seenByPartnerAt = moment.seenByPartnerAt ?? existing.seenByPartnerAt
                    moment.uploaded = moment.uploaded || existing.uploaded
                    moment.captionEditedAt = existing.captionEditedAt
                    moment.favouritedAt = moment.favouritedAt ?? existing.favouritedAt
                    if !existing.captionPublished {
                        // An edit still on its way out beats the copy it's replacing.
                        moment.caption = existing.caption
                        moment.captionPublished = false
                    } else if moment.caption.isEmpty && moment.senderName.isEmpty {
                        // Every encrypted field empty: a copy that couldn't be read,
                        // not a cleared caption — the words already held stay.
                        moment.caption = existing.caption
                    } else if moment.caption != existing.caption {
                        moment.captionEditedAt = Date().wholeSeconds
                    }
                    if moment.senderName.isEmpty { moment.senderName = existing.senderName }
                    if moment.waveform.isEmpty { moment.waveform = existing.waveform }
                }
                byID[moment.id] = moment
            }
            var all = Array(byID.values)
            // A date a skewed clock stamped in the future would pin that entry
            // as newest for good; healed to now, which keeps it in place today.
            let now = Date().wholeSeconds
            for index in all.indices where TrustedTime.isFuture(all[index].sentAt, now: now) {
                all[index].sentAt = now
            }
            all.sort(by: Self.newestFirst)
            let kept = saveUnlocked(all, trimming: true)
            return readFailed ? nil : kept
        }
    }

    /// An own moment's new caption, owed to CloudKit until
    /// `markCaptionPublished`. `nil` when it isn't here (or isn't ours).
    @discardableResult
    func editCaption(id: String, to caption: String, at date: Date = Date()) -> Moment? {
        lock.lock()
        defer { lock.unlock() }
        return crossLock.withLock {
            var all = loadUnlocked(writing: true)
            guard !readFailed, let index = all.firstIndex(where: { $0.id == id && $0.fromMe }) else { return nil }
            all[index].caption = caption
            all[index].captionPublished = false
            all[index].captionEditedAt = date.wholeSeconds
            saveUnlocked(all)
            return all[index]
        }
    }

    /// Stars or unstars on this phone; the history either way.
    @discardableResult
    func setFavourite(id: String, _ favourite: Bool, at date: Date = Date()) -> [Moment] {
        lock.lock()
        defer { lock.unlock() }
        return crossLock.withLock {
            var all = loadUnlocked(writing: true)
            guard !readFailed, let index = all.firstIndex(where: { $0.id == id }),
                  all[index].isFavourite != favourite else { return all }
            all[index].favouritedAt = favourite ? date.wholeSeconds : nil
            return saveUnlocked(all)
        }
    }

    /// Only for the words that were sent: an edit made meanwhile stays owed.
    func markCaptionPublished(id: String, caption: String) {
        lock.lock()
        defer { lock.unlock() }
        crossLock.withLock {
            var all = loadUnlocked(writing: true)
            guard let index = all.firstIndex(where: { $0.id == id }),
                  all[index].caption == caption, !all[index].captionPublished else { return }
            all[index].captionPublished = true
            saveUnlocked(all)
        }
    }

    /// Marks entries as looked-at. Returns the updated list.
    @discardableResult
    func markSeen(ids: some Collection<String>) -> [Moment] {
        lock.lock()
        defer { lock.unlock() }

        return crossLock.withLock {
            let targets = Set(ids)
            var all = loadUnlocked(writing: true)
            var changed = false
            // Whole seconds, like every persisted date: the value is compared
            // against its own ISO-8601 copy once it comes back in a receipt.
            let now = Date().wholeSeconds
            for index in all.indices where targets.contains(all[index].id) && !all[index].seen {
                all[index].seen = true
                all[index].seenAt = now
                changed = true
            }
            if changed { saveUnlocked(all) }
            return all
        }
    }

    /// Folds the partner's read receipts into own moments. Sticky: a receipt
    /// map shrinking (capped, or receipts turned off) never un-sees anything.
    @discardableResult
    func applyPartnerReceipts(_ map: [String: Date]) -> [Moment] {
        lock.lock()
        defer { lock.unlock() }

        return crossLock.withLock {
            var all = loadUnlocked(writing: true)
            var changed = false
            for index in all.indices where all[index].fromMe {
                guard let seenAt = map[all[index].id],
                      all[index].seenByPartnerAt != seenAt else { continue }
                all[index].seenByPartnerAt = seenAt
                changed = true
            }
            if changed { saveUnlocked(all) }
            return all
        }
    }

    /// Marks entries as safely on the server. Returns the updated list.
    @discardableResult
    func markUploaded(ids: some Collection<String>) -> [Moment] {
        lock.lock()
        defer { lock.unlock() }

        return crossLock.withLock {
            let targets = Set(ids)
            var all = loadUnlocked(writing: true)
            var changed = false
            for index in all.indices where targets.contains(all[index].id) && !all[index].uploaded {
                all[index].uploaded = true
                changed = true
            }
            if changed { saveUnlocked(all) }
            return all
        }
    }

    /// After a full-zone fetch: own moments marked uploaded that the zone did
    /// not return were never stored (a save whose failure went unnoticed) and
    /// go back in the retry queue. Only those whose media is still here — a
    /// pending entry without media is dropped by the retry as a ghost, and the
    /// local copy is all that's left of these. Sends from before a fresh
    /// start's epoch (`clearedBefore`) were cleared, not lost, and stay out.
    /// Returns what was re-queued. `sentBefore`: own sends already confirmed when
    /// the fetch began; one confirmed since landed after the batch that would have
    /// returned it. `nil`: all.
    @discardableResult
    func requeueMissingUploads(delivered: Set<String>,
                               sentBefore: Set<String>? = nil,
                               hasMedia: (Moment) -> Bool,
                               clearedBefore: Date? = nil) -> [Moment] {
        lock.lock()
        defer { lock.unlock() }

        return crossLock.withLock {
            var all = loadUnlocked(writing: true)
            var requeued: [Moment] = []
            for index in all.indices
            where all[index].fromMe && all[index].uploaded
                && !delivered.contains(all[index].id)
                && sentBefore?.contains(all[index].id) != false
                && all[index].sentAt >= (clearedBefore ?? .distantPast)
                && hasMedia(all[index]) {
                all[index].uploaded = false
                requeued.append(all[index])
            }
            if !requeued.isEmpty { saveUnlocked(all) }
            return requeued
        }
    }

    func remove(id: String) {
        lock.lock()
        defer { lock.unlock() }
        crossLock.withLock {
            var all = loadUnlocked(writing: true)
            let before = all.count
            all.removeAll { $0.id == id }
            if all.count != before { saveUnlocked(all) }
        }
    }

    /// One lock for many — a fresh start's local clear.
    func remove(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        crossLock.withLock {
            var all = loadUnlocked(writing: true)
            let before = all.count
            all.removeAll { ids.contains($0.id) }
            if all.count != before { saveUnlocked(all) }
        }
    }

    /// Drops everything except own sends that never reached CloudKit — the
    /// one thing a wipe can't get back from the zone. Returns what was kept.
    @discardableResult
    func retainPendingUploads() -> [Moment] {
        lock.lock()
        defer { lock.unlock() }
        return crossLock.withLock {
            let kept = loadUnlocked(writing: true).filter { $0.fromMe && !$0.uploaded }
            saveUnlocked(kept)
            return kept
        }
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        guard let fileURL else { return }
        // Locked: an extension's in-flight `insert` could otherwise rewrite the
        // file right after the delete, undoing the wipe.
        crossLock.withLock {
            // The sidecars too: salvage must never bring an ex's unsent sends back.
            let sidecar = fileURL.appendingPathExtension("corrupt")
            for url in [fileURL, sidecar, sidecar.appendingPathExtension("salvaged")] {
                try? FileManager.default.removeItem(at: url)
            }
            cache = nil
        }
    }

    /// Own sends an older build's strict decode took with it into the `.corrupt`
    /// sidecar: those whose media is still here go back in the retry queue.
    /// Looked at once — the sidecar is then kept as `.corrupt.salvaged`.
    @discardableResult
    func salvagePendingUploads(hasMedia: (Moment) -> Bool) -> [Moment] {
        guard let fileURL else { return [] }
        let sidecar = fileURL.appendingPathExtension("corrupt")
        guard FileManager.default.fileExists(atPath: sidecar.path) else { return [] }
        lock.lock()
        defer { lock.unlock() }
        return crossLock.withLock {
            guard let data = try? Data(contentsOf: sidecar) else { return [] }
            var all = loadUnlocked(writing: true)
            guard !readFailed else { return [] }
            let known = Set(all.map(\.id))
            let salvaged = ((try? JSONDecoder.shared.decode(LossyArray<Moment>.self, from: data))?.elements ?? [])
                .filter { $0.fromMe && !$0.uploaded && !known.contains($0.id) && hasMedia($0) }
            let done = sidecar.appendingPathExtension("salvaged")
            try? FileManager.default.removeItem(at: done)
            try? FileManager.default.moveItem(at: sidecar, to: done)
            guard !salvaged.isEmpty else { return [] }
            all += salvaged
            all.sort(by: Self.newestFirst)
            saveUnlocked(all)
            log.notice("Recovered \(salvaged.count) unsent moment(s) from a corrupt index.")
            return salvaged
        }
    }
}

/// Decodes an array element by element, skipping any that fail: one bad entry
/// (or one a newer build wrote) costs itself, not the whole file.
struct LossyArray<Element: Decodable>: Decodable {
    var elements: [Element] = []
    var dropped = 0

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        while !container.isAtEnd {
            if let element = try container.decode(Lossy.self).value {
                elements.append(element)
            } else {
                dropped += 1
            }
        }
    }

    /// Always decodes, so the container moves past a bad element.
    private struct Lossy: Decodable {
        let value: Element?
        init(from decoder: Decoder) throws {
            value = try? Element(from: decoder)
        }
    }
}

/// Whether the index holds everything its cap allows (`SharedStore.historyCoverage`):
/// an index filled under a smaller cap (an update raised it) or by a sweep that
/// never finished stops short, and only a sweep of the whole zone fills it.
enum HistoryCoverage {
    /// Tokens cleared, a sweep under way: complete once a fetch ends with nothing more coming.
    static let owed = 0

    /// At launch: sweep again, once, when the index was filled under a smaller
    /// cap or before this was kept.
    static func needsSweep(_ coverage: Int?, limit: Int = AppConfig.momentHistoryLimit) -> Bool {
        guard let coverage else { return true }
        return coverage != owed && coverage < limit
    }

    static func isComplete(_ coverage: Int?, limit: Int = AppConfig.momentHistoryLimit) -> Bool {
        (coverage ?? owed) >= limit
    }

    /// After a fetch whose token was kept: an owed sweep is done once nothing more is coming.
    static func after(_ coverage: Int?, finished: Bool, limit: Int = AppConfig.momentHistoryLimit) -> Int? {
        coverage == owed && finished ? limit : coverage
    }
}

/// Which record types this phone has made sure it holds (`SharedStore.schemaCoverage`).
/// A build that drops a type moves its change token past it for good, so a
/// build that reads one fetches it once by ID (a missing one settles as gone):
/// 1.9, level 1, the two `DatePlan` records; 2.0, level 2, the two `Dates`.
enum SchemaCoverage {
    static let required = 2

    /// The records to owe at launch, or `nil` when coverage is current. Unpaired: none, but stored.
    static func owed(stored: Int?, pairedAs role: PairRole?, required: Int = required) -> [String]? {
        let stored = stored ?? 0
        guard stored < required else { return nil }
        guard role != nil else { return [] }
        let sides = [PairRole.owner, .participant]
        return (stored < 1 ? sides.map(\.datePlanRecordName) : []) + (stored < 2 ? sides.map(\.datesRecordName) : [])
    }
}

#if DEBUG
/// Diagnostics' test padding: placeholder partner moments that fill this
/// phone's index toward its cap, so a long history's load, save and the
/// notification service's memory can be measured. Local only — never sent;
/// already seen, and dated before 2020, so no recap, banner or widget reaches them.
extension MomentIndex {
    static let paddingPrefix = "test-pad-"

    static func padding(count: Int, before oldest: Date?) -> [Moment] {
        let floor = Date(timeIntervalSince1970: 1_577_836_800)  // 1 January 2020
        let start = min(oldest ?? floor, floor)
        return (0..<max(count, 0)).map { n in
            let voice = n % 7 == 0
            return Moment(id: "\(paddingPrefix)\(n)", kind: voice ? .voice : .photo,
                          caption: "Test padding \(n)", senderName: "Padding",
                          sentAt: start.addingTimeInterval(-Double(n + 1) * 6 * 3_600),
                          fromMe: false, seen: true, duration: voice ? 12 : 0,
                          waveform: voice ? (0..<32).map { Double(($0 * 37 + n) % 100) / 100 } : [])
        }
    }

    static func isPadding(_ id: String) -> Bool { id.hasPrefix(paddingPrefix) }

    /// The index file's size, and how long decoding and re-encoding it take here.
    func measure() -> (count: Int, bytes: Int, decode: TimeInterval, encode: TimeInterval)? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        var start = Date()
        guard let decoded = try? JSONDecoder.shared.decode(LossyArray<Moment>.self, from: data) else { return nil }
        let decode = Date().timeIntervalSince(start)
        start = Date()
        _ = try? Self.encoder.encode(decoded.elements)
        return (decoded.elements.count, data.count, decode, Date().timeIntervalSince(start))
    }
}
#endif
