import Foundation
import os

/// Both jars (`JarContents`) as one JSON file in the App Group, written by every
/// process that takes a delta, hence the cross-process lock.
/// `@unchecked`: the file, `readFailed` and the cache are only touched under `lock`.
final class JarStore: @unchecked Sendable {
    static let shared = JarStore(onNews: { SharedStore.reloadWidgets() })

    private let log = Logger(subsystem: AppConfig.appGroupID, category: "JarStore")
    private let lock = NSLock()
    private let crossLock: CrossProcessLock
    private let fileURL: URL?
    /// Runs when notes are lost to corruption: the default has the next refresh re-fetch the zone.
    private let onCorrupt: () -> Void
    /// Runs when "something new" comes or goes: the photo widget's mark (invariant 6).
    private let onNews: () -> Void
    /// The file is there but couldn't be read: nothing is saved over it (invariant 15).
    private var readFailed = false
    private var cache: (key: FileIdentity, contents: JarContents)?

    /// `fileURL` defaults to the App Group file; tests pass a temporary one.
    init(fileURL: URL? = nil, onCorrupt: (() -> Void)? = nil, onNews: @escaping () -> Void = {}) {
        self.fileURL = fileURL ?? FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupID)?
            .appendingPathComponent("jar.json")
        crossLock = CrossProcessLock(name: "jar.lock", directory: self.fileURL?.deletingLastPathComponent())
        self.onCorrupt = onCorrupt ?? { SharedStore.shared.clearChangeTokens() }
        self.onNews = onNews
    }

    func load() -> JarContents {
        lock.withLock { loadUnlocked() }
    }

    /// One read-modify-write; written only if it changed. `nil` when the file
    /// couldn't be read or written, so the change isn't kept.
    @discardableResult
    func mutate(_ change: (inout JarContents) -> Void) -> JarContents? {
        var newsMoved = false
        let kept: JarContents? = lock.withLock {
            crossLock.withLock {
                let before = loadUnlocked(writing: true)
                guard !readFailed else { return nil }
                var after = before
                change(&after)
                guard after != before else { return after }
                guard saveUnlocked(after) else { return nil }
                newsMoved = after.hasNews != before.hasNews
                return after
            }
        }
        if newsMoved { onNews() }
        return kept
    }

    /// `keepingUnsent`: cut loose, but maybe back to the same zone (`keptForRejoin`).
    func clear(keepingUnsent: Bool = false) {
        lock.withLock {
            guard let fileURL else { return }
            crossLock.withLock {
                let kept = keepingUnsent ? loadUnlocked(writing: true).keptForRejoin() : JarContents()
                // The sidecar too: an unlink leaves none of the ex's words behind.
                for url in [fileURL, fileURL.appendingPathExtension("corrupt")] {
                    try? FileManager.default.removeItem(at: url)
                }
                cache = nil
                readFailed = false
                if kept != JarContents() { _ = saveUnlocked(kept) }
            }
        }
    }

    /// `writing` only under `crossLock`: what failed to decode is then set aside
    /// and the zone asked to refill it, where a plain read leaves the file be.
    private func loadUnlocked(writing: Bool = false) -> JarContents {
        guard let fileURL else { return JarContents() }
        let key = FileIdentity(fileURL)
        if let key, let cache, cache.key == key {
            readFailed = false
            return cache.contents
        }
        cache = nil
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
            readFailed = false
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            readFailed = false
            return JarContents()
        } catch {
            readFailed = true
            log.error("Jar unreadable, leaving it untouched: \(error.localizedDescription, privacy: .public)")
            return JarContents()
        }
        let sidecar = fileURL.appendingPathExtension("corrupt")
        guard let contents = try? JSONDecoder.shared.decode(JarContents.self, from: data) else {
            // Set aside only under the lock, re-read there: another process may have just healed it.
            guard writing else { return crossLock.withLock { loadUnlocked(writing: true) } }
            log.error("Corrupt jar file.")
            try? FileManager.default.removeItem(at: sidecar)
            try? FileManager.default.moveItem(at: fileURL, to: sidecar)
            onCorrupt()
            return JarContents()
        }
        guard contents.dropped == 0 else {
            log.error("Jar: \(contents.dropped) unreadable notes skipped.")
            var cleaned = contents
            cleaned.forgetDropped()
            if writing {
                try? data.write(to: sidecar, options: .atomic)
                onCorrupt()
                _ = saveUnlocked(cleaned)
            }
            return cleaned
        }
        if let key { cache = (key, contents) }
        return contents
    }

    private func saveUnlocked(_ contents: JarContents) -> Bool {
        guard let fileURL else { return false }
        do {
            try JSONEncoder.shared.encode(contents).write(to: fileURL, options: .atomic)
            cache = FileIdentity(fileURL).map { ($0, contents) }
            return true
        } catch {
            cache = nil
            log.error("Failed to write the jar: \(error.localizedDescription)")
            return false
        }
    }
}
