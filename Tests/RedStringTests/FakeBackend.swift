import CloudKit
import XCTest

/// A `SyncBackend` that records what was asked of it and fails on demand.
/// Not final: `RedStringAppTests` adds the pairing half (`FakeAppBackend`).
class FakeBackend: SyncBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var _published: [(payload: StatusPayload, logged: Bool)] = []
    private var _sent: [String] = []
    private var _captions: [(id: String, caption: String)] = []
    private var _deleted: [[String]] = []
    private var _receipts: [[String: Date]] = []
    private var _statusSeen: [StatusSeen?] = []
    private var _anniversaries: [Anniversary?] = []
    private var _statusLogs: [[StatusHistoryEntry]] = []
    private var _anniversaryStamps: [Date?] = []
    private var _requests: [Date] = []
    private var _freshStartIntents: [FreshStartIntent] = []
    private var _clears: [(epoch: Date, keep: Date?)] = []
    private var _freshStartServer: FreshStartRecord?
    /// The server's clock for an ask's save.
    var freshStartSavedAt = Fixtures.date(1_000)
    /// What a clear reports of the zone.
    var clearZone = FreshStartPolicy.Zone()
    /// Runs inside `clearHistory` — a send landing mid-clear.
    var duringClear: (@Sendable () -> Void)?
    private var failures: [String: [Error]] = [:]
    /// Runs inside the call, before it returns — a write landing mid-flight.
    var duringPublish: (@Sendable () -> Void)?
    var duringReceipts: (@Sendable () -> Void)?
    var duringAnniversary: (@Sendable () -> Void)?
    /// Runs inside `send`, before it lands — a refresh's retry pass mid-upload.
    var duringSend: (@Sendable (String) async -> Void)?

    var published: [(payload: StatusPayload, logged: Bool)] { lock.withLock { _published } }
    var sent: [String] { lock.withLock { _sent } }
    var captions: [(id: String, caption: String)] { lock.withLock { _captions } }
    /// Each `deleteMoments` call's IDs, in order.
    var deleted: [[String]] { lock.withLock { _deleted } }
    /// Runs inside `updateCaption`, before it lands — an edit made mid-flight.
    var duringCaption: (@Sendable () -> Void)?
    var receipts: [[String: Date]] { lock.withLock { _receipts } }
    var statusSeen: [StatusSeen?] { lock.withLock { _statusSeen } }
    var anniversaries: [Anniversary?] { lock.withLock { _anniversaries } }
    var requests: [Date] { lock.withLock { _requests } }
    var freshStartIntents: [FreshStartIntent] { lock.withLock { _freshStartIntents } }
    var clears: [(epoch: Date, keep: Date?)] { lock.withLock { _clears } }
    /// Our `FreshStart` record as the fake server holds it.
    var freshStartServer: FreshStartRecord? {
        get { lock.withLock { _freshStartServer } }
        set { lock.withLock { _freshStartServer = newValue } }
    }

    /// The next `count` calls to `method` throw `error`.
    func fail(_ method: String, with error: Error, times count: Int = 1) {
        lock.withLock { failures[method, default: []] += Array(repeating: error, count: count) }
    }

    private func check(_ method: String) throws {
        let error: Error? = lock.withLock {
            guard var queue = failures[method], !queue.isEmpty else { return nil }
            let first = queue.removeFirst()
            failures[method] = queue
            return first
        }
        if let error { throw error }
    }

    func readiness() async -> BackendReadiness { .ready }
    func publish(_ payload: StatusPayload, logged: Bool) async throws {
        duringPublish?()
        try check("publish")
        lock.withLock { _published.append((payload, logged)) }
    }
    /// What a refresh reports (`SyncRunner`'s announcements read it).
    var refreshResult = RefreshResult.empty
    /// Answered one per refresh, in order, before `refreshResult`.
    var refreshQueue: [RefreshResult] = []
    private(set) var refreshes = 0
    @discardableResult func refresh() async throws -> RefreshResult {
        try check("refresh")
        return lock.withLock {
            refreshes += 1
            return refreshQueue.isEmpty ? refreshResult : refreshQueue.removeFirst()
        }
    }
    /// What the store holds once a heart is sent (`mine.nudgeBurst`, say).
    var duringNudge: (@Sendable () async -> Void)?
    @discardableResult func sendNudge() async throws -> Bool {
        await duringNudge?()
        try check("sendNudge")
        return true
    }
    func send(_ moment: Moment, progress: @escaping @Sendable (Double) -> Void) async throws {
        await duringSend?(moment.id)
        try check("send")
        lock.withLock { _sent.append(moment.id) }
    }
    /// What `resumeUploads` hands back: uploads iCloud kept running, `nil` for a failed look.
    var backgroundUploads: [ResumedUpload]? = []
    private(set) var resumeCalls = 0
    func resumeUploads() async -> [ResumedUpload]? {
        lock.withLock {
            resumeCalls += 1
            return backgroundUploads
        }
    }
    func fetchMedia(for moment: Moment) async throws {}
    func fetchMedia(for moments: [Moment]) async throws {}
    /// Each archive chunk asked for, in order; `archiveAnswer` answers each (all saved by default).
    var archiveChunks: [[String]] { lock.withLock { _archiveChunks } }
    private var _archiveChunks: [[String]] = []
    var archiveAnswer: @Sendable ([Moment]) async throws -> [String: ArchiveMedia] = { moments in
        Dictionary(uniqueKeysWithValues: moments.map { ($0.id, .saved) })
    }
    func fetchArchiveMedia(_ moments: [Moment], to destinations: [String: URL]) async throws -> [String: ArchiveMedia] {
        lock.withLock { _archiveChunks.append(moments.map(\.id)) }
        return try await archiveAnswer(moments)
    }
    func fetchThumbnails(for moments: [Moment]) async throws {}
    func prefetchRecentMedia() async {}
    func archiveZone() async throws -> ArchiveContents.Zone {
        ArchiveContents.Zone(moments: [], statuses: [], unreadable: 0)
    }
    func publishReceipts(_ seen: [String: Date], statusSeen: StatusSeen?) async throws {
        duringReceipts?()
        try check("receipts")
        lock.withLock {
            _receipts.append(seen)
            _statusSeen.append(statusSeen)
        }
    }
    func deleteMoments(ids: [String]) async throws -> Set<String> {
        try check("delete")
        lock.withLock { _deleted.append(ids) }
        return Set(ids)
    }
    func updateCaption(of moment: Moment) async throws {
        try check("caption")
        duringCaption?()
        lock.withLock { _captions.append((moment.id, moment.caption)) }
    }
    /// Every `publishStatusLogs` batch, in order.
    var statusLogs: [[StatusHistoryEntry]] { lock.withLock { _statusLogs } }
    func publishStatusLogs(_ entries: [StatusHistoryEntry]) async throws -> [Date] {
        try check("publishStatusLogs")
        lock.withLock { _statusLogs.append(entries) }
        return entries.map(\.at)
    }

    /// What each anniversary publish reports.
    var anniversaryOutcome = AnniversaryPublishOutcome.done(foundRecord: true)
    func publishAnniversary(_ anniversary: Anniversary?, editedAt: Date?) async throws -> AnniversaryPublishOutcome {
        try check("anniversary")
        duringAnniversary?()
        lock.withLock { _anniversaries.append(anniversary); _anniversaryStamps.append(editedAt) }
        return anniversaryOutcome
    }
    /// Each anniversary publish's `editedAt`, in order.
    var anniversaryStamps: [Date?] { lock.withLock { _anniversaryStamps } }
    func publishAnniversaryRequest(at date: Date) async throws {
        try check("request")
        duringAnniversary?()
        lock.withLock { _requests.append(date) }
    }
    private var _datePlanServer: DatePlanSide?
    private var _datePlanPublishes: [[DatePlanOperation]] = []
    /// Runs inside `publishDatePlan`, before it lands — an edit made mid-flight.
    var duringDatePlan: (@Sendable () -> Void)?
    /// Our `DatePlan` record as the fake server holds it.
    var datePlanServer: DatePlanSide? {
        get { lock.withLock { _datePlanServer } }
        set { lock.withLock { _datePlanServer = newValue } }
    }
    var datePlanPublishes: [[DatePlanOperation]] { lock.withLock { _datePlanPublishes } }
    /// The real apply against the fake server copy.
    func publishDatePlan(_ operations: [DatePlanOperation], theirs: DateTurnSettings.Copy?,
                         me: PairRole) async throws -> DatePlanSide {
        try check("datePlan")
        duringDatePlan?()
        return lock.withLock {
            _datePlanPublishes.append(operations)
            let side = (_datePlanServer ?? DatePlanSide()).applying(operations, theirs: theirs, me: me)
            _datePlanServer = side
            return side
        }
    }
    private var _specialDaysServer: SpecialDaysSide?
    private var _specialDaysPublishes: [[SpecialDayOperation]] = []
    /// Our `Dates` record as the fake server holds it.
    var specialDaysServer: SpecialDaysSide? { lock.withLock { _specialDaysServer } }
    var specialDaysPublishes: [[SpecialDayOperation]] { lock.withLock { _specialDaysPublishes } }
    /// Runs inside `publishSpecialDays`, before it lands.
    var duringSpecialDays: (@Sendable () -> Void)?

    func publishSpecialDays(_ operations: [SpecialDayOperation], theirs: SpecialDaysSide?,
                            me: PairRole) async throws -> SpecialDaysSide {
        try check("specialDays")
        duringSpecialDays?()
        return lock.withLock {
            _specialDaysPublishes.append(operations)
            let side = (_specialDaysServer ?? SpecialDaysSide()).applying(operations, theirs: theirs, me: me)
            _specialDaysServer = side
            return side
        }
    }
    private var _jarServer: [String: JarNote] = [:]
    private var _jarRemovals: [[String]] = []
    private var _jarOpenedServer: JarOpened?
    private var _jarOpenedPublishes: [JarOpened] = []
    /// Our jar notes and opened list as the fake server holds them.
    var jarServer: [String: JarNote] { lock.withLock { _jarServer } }
    var jarRemovals: [[String]] { lock.withLock { _jarRemovals } }
    var jarOpenedServer: JarOpened? {
        get { lock.withLock { _jarOpenedServer } }
        set { lock.withLock { _jarOpenedServer = newValue } }
    }
    var jarOpenedPublishes: [JarOpened] { lock.withLock { _jarOpenedPublishes } }
    /// Runs inside the call, before it lands.
    var duringJar: (@Sendable () -> Void)?

    func publishJarNotes(_ notes: [JarNote], removing ids: [String]) async throws -> CloudSync.JarPublished {
        try check("jarNotes")
        duringJar?()
        return lock.withLock {
            for note in notes { _jarServer[note.id] = note }
            for id in ids { _jarServer[id] = nil }
            if !ids.isEmpty { _jarRemovals.append(ids) }
            return CloudSync.JarPublished(saved: notes, removed: Set(ids))
        }
    }

    func publishJarOpened(_ opened: JarOpened) async throws -> JarOpened {
        try check("jarOpened")
        duringJar?()
        return lock.withLock {
            var merged = opened
            if !opened.opened.isEmpty, let held = _jarOpenedServer { merged.opened.merge(held.opened) { min($0, $1) } }
            _jarOpenedServer = merged
            _jarOpenedPublishes.append(opened)
            return merged
        }
    }

    /// The real transition rule against the fake server copy.
    func publishFreshStart(_ intent: FreshStartIntent) async throws -> FreshStartPublishResult {
        try check("freshStart")
        return lock.withLock {
            _freshStartIntents.append(intent)
            switch FreshStartPolicy.transition(intent, from: _freshStartServer) {
            case .write(var record):
                if record.stage == .asking { record.epoch = freshStartSavedAt }
                _freshStartServer = record
                return .saved(record)
            case .unchanged(let record):
                return .saved(record)
            case .refused(let record):
                return .refused(record)
            }
        }
    }
    func clearHistory(before epoch: Date, keepingStatusLogAt keep: Date?) async throws -> FreshStartPolicy.Zone {
        duringClear?()
        try check("clear")
        return lock.withLock {
            _clears.append((epoch, keep))
            return clearZone
        }
    }
    func registerSubscription() async throws {}
    func noteAccountChanged() async {}
    func unpair() async throws {}

}

extension Outbox {
    /// An outbox over test doubles: the test passes only the hooks it observes.
    static func testing(store: SharedStore,
                        index: MomentIndex,
                        statusLog: StatusHistoryLog,
                        jar: JarStore? = nil,
                        backend: FakeBackend,
                        hasMedia: @escaping (Moment) -> Bool = { _ in true },
                        uploadSize: @escaping (Moment) -> Int = { _ in 0 },
                        deleteMedia: @escaping (String) -> Void = { _ in },
                        clearRecaps: @escaping () -> Void = {},
                        indexChanged: @escaping () -> Void = {},
                        uploaded: @escaping (Moment) -> Void = { _ in }) -> Outbox {
        let jar = jar ?? JarStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("RedStringTests-\(UUID().uuidString).json"), onCorrupt: {})
        return Outbox(store: store, index: index, statusLog: statusLog, jar: jar, backend: { backend },
               hasMedia: hasMedia, uploadSize: uploadSize, deleteMedia: deleteMedia,
               clearRecaps: clearRecaps, protect: { _, body in try await body() },
               indexChanged: indexChanged, uploaded: uploaded)
    }
}
