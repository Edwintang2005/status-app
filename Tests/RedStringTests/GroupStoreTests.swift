import XCTest

/// The production channel under invariants 1, 3 and 15: the file-backed key/value
/// store (and its one-time `UserDefaults` migration) and the `flock` lock, run
/// against a temporary directory — never the real group container.
final class GroupStoreTests: XCTestCase {
    private func temporaryDirectory() -> URL {
        temporaryFile("unused").deletingLastPathComponent()
    }

    // MARK: CrossProcessLock

    /// Two lock objects on one file stand in for two processes: `flock` contends
    /// per open file description, so an unlocked read-modify-write would lose updates.
    func testLockSerialisesReadModifyWrites() throws {
        let directory = temporaryDirectory()
        let counter = directory.appendingPathComponent("counter")
        try Data("0".utf8).write(to: counter)
        let locks = [CrossProcessLock(name: "counter.lock", directory: directory),
                     CrossProcessLock(name: "counter.lock", directory: directory)]
        XCTAssertTrue(locks.allSatisfy(\.isFileBacked))

        DispatchQueue.concurrentPerform(iterations: 200) { i in
            locks[i % 2].withLock {
                let value = Int(String(decoding: (try? Data(contentsOf: counter)) ?? Data(), as: UTF8.self)) ?? 0
                try? Data(String(value + 1).utf8).write(to: counter)
            }
        }
        XCTAssertEqual(String(decoding: try Data(contentsOf: counter), as: UTF8.self), "200")
    }

    func testNoDirectoryRunsTheBodyBare() {
        let lock = CrossProcessLock(name: "x.lock", directory: nil)
        XCTAssertFalse(lock.isFileBacked)
        XCTAssertEqual(lock.withLock { 42 }, 42)
    }

    // MARK: GroupFileStore

    /// Invariant 15: a file that exists but can't be read is neither absent
    /// nor written over — the snapshot's every watermark lives in it.
    func testAnUnreadableFileIsNeverReadAsAbsentOrOverwritten() throws {
        let (store, directory) = makeStore()
        XCTAssertEqual(store.storedValue(forKey: "snapshot"), .absent)
        let shared = SharedStore(store: store)
        shared.mutate { $0.lastSeenPartnerNudgeCount = 7 }
        let file = directory.appendingPathComponent("snapshot")
        let saved = try Data(contentsOf: file)

        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        XCTAssertEqual(store.storedValue(forKey: "snapshot"), .unreadable)
        XCTAssertNil(store.data(forKey: "snapshot"))

        var ran = false
        shared.mutate { snapshot in
            ran = true
            snapshot.lastSeenPartnerNudgeCount = 0
        }
        XCTAssertFalse(ran, "nothing decided on an empty stand-in")

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        XCTAssertEqual(try Data(contentsOf: file), saved)
        XCTAssertEqual(shared.snapshot.lastSeenPartnerNudgeCount, 7)
    }

    /// A `mutate` that changes nothing writes nothing: every other process would
    /// otherwise re-read the file. One that changes nothing drawn writes, but
    /// spends no widget reload (`WidgetRedrawTests` walks every field).
    func testAnUnchangedMutateLeavesTheFileAndTheWidgetsAlone() throws {
        let (store, directory) = makeStore()
        let shared = SharedStore(store: store)
        shared.mutate { $0.lastSeenPartnerNudgeCount = 3 }
        shared.widgetReloadRequestedAt = nil
        let file = directory.appendingPathComponent("snapshot")
        let before = try XCTUnwrap(FileIdentity(file))

        shared.mutate { $0.lastSeenPartnerNudgeCount = 3 }
        XCTAssertEqual(FileIdentity(file), before, "same value: not rewritten")
        XCTAssertNil(shared.widgetReloadRequestedAt, "nor a reload asked for")

        shared.mutate { $0.lastSeenPartnerNudgeCount = 4 }
        XCTAssertNotEqual(FileIdentity(file), before)
        XCTAssertNil(shared.widgetReloadRequestedAt, "a watermark isn't drawn")

        shared.mutate { $0.mine = Fixtures.status() }
        XCTAssertNotNil(shared.widgetReloadRequestedAt)
    }

    /// The same bytes again aren't rewritten.
    func testAnIdenticalValueIsNotRewritten() throws {
        let (store, directory) = makeStore()
        let shared = SharedStore(store: store)
        shared.widgetReloadRequestedAt = Fixtures.t0
        let file = directory.appendingPathComponent("widgetReloadRequestedAt")
        let before = try XCTUnwrap(FileIdentity(file))
        shared.widgetReloadRequestedAt = Fixtures.t0
        XCTAssertEqual(FileIdentity(file), before)
        shared.widgetReloadRequestedAt = Fixtures.t0.addingTimeInterval(1)
        XCTAssertNotEqual(FileIdentity(file), before)
    }

    /// Before first unlock the pairing file can't be read: that's never "unpaired",
    /// or a partner's push is worded as from a space this phone left.
    func testAnUnreadablePairingIsNotUnpaired() throws {
        let (store, directory) = makeStore()
        let shared = SharedStore(store: store)
        guard case .unpaired = shared.pairingState else { return XCTFail("nothing stored yet") }
        shared.pairing = PairingInfo(role: .owner, zoneName: AppConfig.coupleZoneName, zoneOwnerName: "_owner",
                                     pairedAt: Fixtures.t0)
        guard case .paired(let info) = shared.pairingState else { return XCTFail("stored") }
        XCTAssertEqual(info.role, .owner)

        let file = directory.appendingPathComponent("pairing")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        // A fresh process, as a push wakes one before first unlock: nothing cached.
        let (cold, _) = makeStore(in: directory)
        guard case .unreadable = SharedStore(store: cold).pairingState else { return XCTFail("unreadable isn't unpaired") }
    }

    /// Before first unlock the widget draws neither the space nor the unlinked
    /// look: it says to unlock, until its next reload can read the store.
    func testALockedStoreDrawsTheLockedLookNotTheUnlinkedOne() throws {
        let (store, directory) = makeStore()
        let shared = SharedStore(store: store)
        shared.pairing = PairingInfo(role: .owner, zoneName: AppConfig.coupleZoneName, zoneOwnerName: "_owner",
                                     pairedAt: Fixtures.t0)
        shared.mutate { $0.isPaired = true }
        var jar = JarContents()
        jar.held = [JarHeld(JarNote(id: "a", body: "hi"), writtenAt: Fixtures.t0, news: .fresh)]
        let open = WidgetContent(store: shared, jar: jar)
        XCTAssertFalse(open.isLocked)
        XCTAssertTrue(open.isPaired && open.jarHasNews)

        let file = directory.appendingPathComponent("snapshot")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        let (cold, _) = makeStore(in: directory)
        let content = WidgetContent(store: SharedStore(store: cold), jar: jar)
        XCTAssertTrue(content.isLocked)
        XCTAssertFalse(content.isPaired || content.jarHasNews)
    }

    private func makeStore(legacy: UserDefaults? = nil, isAppExtension: Bool = false,
                           in directory: URL? = nil) -> (GroupFileStore, URL) {
        let directory = directory ?? temporaryDirectory().appendingPathComponent("State", isDirectory: true)
        return (GroupFileStore(directory: directory, legacy: legacy, isAppExtension: isAppExtension), directory)
    }

    func testValuesRoundTripAndNilRemovesTheFile() {
        let (store, directory) = makeStore()
        store.setData(Data([1, 2, 3]), forKey: "snapshot")
        XCTAssertEqual(store.data(forKey: "snapshot"), Data([1, 2, 3]))
        store.setBool(true, forKey: "inviteClosed")
        XCTAssertTrue(store.bool(forKey: "inviteClosed"))
        XCTAssertFalse(store.bool(forKey: "never-set"))

        store.setData(nil, forKey: "snapshot")
        XCTAssertNil(store.data(forKey: "snapshot"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("snapshot").path))
    }

    /// Two stores on one directory stand in for two processes: a cached read
    /// must follow the other's replace and delete, however close together.
    func testCachedReadsFollowAnotherProcesssWrites() {
        let (here, directory) = makeStore()
        let (there, _) = makeStore(isAppExtension: true, in: directory)
        here.setData(Data([1]), forKey: "snapshot")
        XCTAssertEqual(there.data(forKey: "snapshot"), Data([1]))
        for value in UInt8(2)...20 {
            here.setData(Data([value]), forKey: "snapshot")
            XCTAssertEqual(there.data(forKey: "snapshot"), Data([value]))
        }
        here.setData(nil, forKey: "snapshot")
        XCTAssertNil(there.data(forKey: "snapshot"))
        there.setData(Data([7, 7]), forKey: "snapshot")
        XCTAssertEqual(here.data(forKey: "snapshot"), Data([7, 7]))
    }

    /// Only the snapshot, pairing and change tokens move; an existing file wins.
    func testMigrationCopiesOnlyTheListedKeysOnce() throws {
        let legacy = temporaryDefaults()
        legacy.set(Data("old-snapshot".utf8), forKey: "snapshot")
        legacy.set(Data("old-pairing".utf8), forKey: "pairing")
        legacy.set(Data("token".utf8), forKey: "changeToken-private")
        legacy.set(Data("ignored".utf8), forKey: "somethingElse")

        let directory = temporaryDirectory().appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("newer-pairing".utf8).write(to: directory.appendingPathComponent("pairing"))

        let (store, _) = makeStore(legacy: legacy, in: directory)
        XCTAssertEqual(store.data(forKey: "snapshot"), Data("old-snapshot".utf8))
        XCTAssertEqual(store.data(forKey: "pairing"), Data("newer-pairing".utf8), "never overwrites a migrated file")
        XCTAssertEqual(store.data(forKey: "changeToken-private"), Data("token".utf8))
        XCTAssertNil(store.data(forKey: "somethingElse"))

        // Marked done: a second store doesn't re-copy a value deleted since.
        store.setData(nil, forKey: "snapshot")
        let (again, _) = makeStore(legacy: legacy, in: directory)
        XCTAssertNil(again.data(forKey: "snapshot"))
    }

    /// An extension's view of the suite can be empty; only the app may declare
    /// a no-op migration done, or a pairing still in the suite would be lost.
    func testOnlyTheAppMarksAnEmptyMigrationDone() {
        let directory = temporaryDirectory().appendingPathComponent("State", isDirectory: true)
        _ = makeStore(legacy: temporaryDefaults(), isAppExtension: true, in: directory)

        let legacy = temporaryDefaults()
        legacy.set(Data("pairing".utf8), forKey: "pairing")
        let (afterExtension, _) = makeStore(legacy: legacy, isAppExtension: false, in: directory)
        XCTAssertEqual(afterExtension.data(forKey: "pairing"), Data("pairing".utf8),
                       "the extension's empty pass didn't block the real migration")

        let appDirectory = temporaryDirectory().appendingPathComponent("State", isDirectory: true)
        _ = makeStore(legacy: temporaryDefaults(), isAppExtension: false, in: appDirectory)
        let (afterApp, _) = makeStore(legacy: legacy, isAppExtension: false, in: appDirectory)
        XCTAssertNil(afterApp.data(forKey: "pairing"), "the app's empty pass marks it done")
    }

    /// Invariant 15 through the real store: an unreadable snapshot is set aside, not overwritten.
    func testCorruptSnapshotIsPreservedThroughTheFileStore() {
        let (files, directory) = makeStore()
        files.setData(Data("not json".utf8), forKey: "snapshot")
        let store = SharedStore(store: files)
        XCTAssertEqual(store.snapshot, .empty)
        let sidecars = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        XCTAssertTrue(sidecars.contains { $0.hasPrefix("snapshot") && $0.contains("corrupt") }, "\(sidecars)")
    }

    /// The statuses a corrupt snapshot lost come back only from a full fetch:
    /// the tokens go, once — not on every read until it's rewritten.
    func testACorruptSnapshotClearsTheTokensOnce() {
        let (files, _) = makeStore()
        let store = SharedStore(store: files)
        store.setChangeToken(Data("t1".utf8), for: "private")
        files.setData(Data("not json".utf8), forKey: "snapshot")
        _ = store.snapshot
        XCTAssertNil(store.changeToken(for: "private"))
        XCTAssertEqual(store.historyCoverage, HistoryCoverage.owed)

        store.setChangeToken(Data("t2".utf8), for: "private")
        _ = store.snapshot
        XCTAssertEqual(store.changeToken(for: "private"), Data("t2".utf8), "the same bytes again: already set aside")
    }
}
