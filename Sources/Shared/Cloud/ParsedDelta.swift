import CloudKit

/// The server's own facts about a record — injectable, since a `CKRecord` built
/// in a test has no server dates or author.
struct RecordMetadata: Sendable {
    /// When the record first reached the server.
    var createdAt: @Sendable (CKRecord) -> Date?
    /// Its last save.
    var savedAt: @Sendable (CKRecord) -> Date?
    /// Positively written by another iCloud account than this one.
    var isForeign: @Sendable (CKRecord) -> Bool
    /// Creation only, no fallback: a counter's identity (`Snapshot.partnerNudgeCreatedAt`).
    var firstSavedAt: @Sendable (CKRecord) -> Date? = { $0.creationDate }

    static let server = RecordMetadata(createdAt: { $0.creationDate ?? $0.modificationDate },
                                       savedAt: { $0.modificationDate },
                                       isForeign: { _ in false })
}

/// One fetched delta sorted into what `CloudSync.apply` files, then judged
/// against the held snapshot. Pure — no stores, no network — so the rules
/// (unreadable holds, reported moments, deletions by role, delete-then-recreate,
/// what counts as new or as our own write) run under `make test`. `apply` only
/// performs the writes this describes.
struct ParsedDelta {
    var myStatus: CKRecord?
    var theirStatus: CKRecord?
    var myNudge: CKRecord?
    var theirNudge: CKRecord?
    var theirReceipts: CKRecord?
    /// The status records' server save times — how the partner's copies are ordered.
    var myStatusSavedAt: Date?
    var theirStatusSavedAt: Date?
    /// When the partner's nudge counter was created: a new one restarts at 1.
    var theirNudgeCreatedAt: Date?
    /// The partner's nudge counter was deleted (an unlink on their side).
    var theirNudgeErased = false
    var anniversaryRecord: CKRecord?
    var requestRecord: CKRecord?
    /// Readable moments; reported ones (`hidden`) are already dropped — the
    /// record lives on in the sender's iCloud and every resync re-delivers it.
    var moments: [Moment] = []
    var logEntries: [StatusHistoryEntry] = []
    /// Records whose encrypted fields came back empty (invariant 2).
    var unreadable: [String] = []
    /// The partner's unreadable moments, parsed from plaintext only — for the
    /// banner's wording, never filed into the index.
    var heldMoments: [Moment] = []
    /// The partner deleting their status record is how a participant unlinks.
    var partnerErased = false
    var anniversaryErased = false
    var requestErased = false
    /// Moment IDs whose records were deleted, under either role's name.
    var removedMomentIDs: [String] = []
    /// `StatusLog` records the cloud cap pruned, by side.
    var removedMyLogs: [Date] = []
    var removedTheirLogs: [Date] = []
    /// Both sides' `FreshStart` records, readable ones only.
    var freshStart = FreshStart.Incoming()
    /// Our own `FreshStart` record arrived written by another account: ignored.
    var foreignFreshStart = false
    /// Moments and log records created before the committed epoch: doomed, so never filed.
    var beforeEpoch = 0
    /// Each moment's server creation time, readable or held: what a full resync judges news by.
    var momentCreatedAt: [String: Date] = [:]
    /// The newest server save among the records this delta could read (`Snapshot.newsAfter`).
    var newestReadSavedAt: Date?
    /// Both sides' `DatePlan` records, readable and bounded; a deleted one is "erased".
    var myDatePlan: DatePlanSide?
    var theirDatePlan: DatePlanSide?
    var myDatePlanErased = false
    var theirDatePlanErased = false
    /// Both sides' `Dates` records, likewise.
    var myDates: SpecialDaysSide?
    var theirDates: SpecialDaysSide?
    var myDatesErased = false
    var theirDatesErased = false
    /// Both sides' jar notes and opened lists, and the notes deleted.
    var jar = JarDelta()
    /// The partner put in a kind of note only a newer build reads.
    var partnerUsesNewer = false

    /// `freshStart` is what's held before this delta: its committed epoch, moved
    /// by any `FreshStart` record in the delta itself, keeps older history out —
    /// a full resync carries the commit and the records it clears together.
    static func parse(records: [CKRecord],
                      deletedIDs: [CKRecord.ID],
                      mineRole: PairRole,
                      hidden: Set<String>,
                      freshStart held: FreshStart? = nil,
                      metadata: RecordMetadata = .server) -> ParsedDelta {
        let theirsRole = mineRole.other
        var delta = ParsedDelta()

        for record in records where record.recordType == CloudSync.RecordType.freshStart && CloudSync.isReadable(record) {
            let name = record.recordID.recordName
            guard let parsed = CloudSync.freshStart(from: record, savedAt: metadata.savedAt(record)) else { continue }
            if name == mineRole.freshStartRecordName {
                // The share is read-write for both: a copy of ours the partner
                // wrote must not stand in for our own consent.
                if metadata.isForeign(record) {
                    delta.foreignFreshStart = true
                } else {
                    delta.freshStart.mine = parsed
                }
            } else if name == theirsRole.freshStartRecordName {
                delta.freshStart.theirs = parsed
            }
        }
        for recordID in deletedIDs {
            if recordID.recordName == mineRole.freshStartRecordName, delta.freshStart.mine == nil {
                delta.freshStart.mineErased = true
            }
            if recordID.recordName == theirsRole.freshStartRecordName, delta.freshStart.theirs == nil {
                delta.freshStart.theirsErased = true
            }
        }
        var projected = held
        projected?.fold(delta.freshStart)
        let epoch = projected?.clearedBefore

        for record in records {
            let name = record.recordID.recordName
            // Checked before readability: a doomed record must not hold the token either.
            if let epoch,
               record.recordType == CloudSync.RecordType.moment || record.recordType == CloudSync.RecordType.statusLog,
               let created = metadata.createdAt(record), created < epoch {
                delta.beforeEpoch += 1
                continue
            }
            // Every type below always carries its probe field; an empty one means
            // the process couldn't decrypt, and the record is left for a later fetch.
            guard CloudSync.isReadable(record) else {
                delta.unreadable.append(name)
                if record.recordType == CloudSync.RecordType.moment,
                   let moment = CloudSync.moment(from: record, mineRole: mineRole, theirsRole: theirsRole),
                   !moment.fromMe {
                    delta.heldMoments.append(moment)
                    delta.momentCreatedAt[moment.id] = metadata.createdAt(record)
                }
                continue
            }
            if let saved = metadata.savedAt(record) {
                delta.newestReadSavedAt = max(delta.newestReadSavedAt ?? saved, saved)
            }
            switch record.recordType {
            case CloudSync.RecordType.status:
                if name == mineRole.statusRecordName {
                    delta.myStatus = record
                    delta.myStatusSavedAt = metadata.savedAt(record)
                }
                if name == theirsRole.statusRecordName {
                    delta.theirStatus = record
                    delta.theirStatusSavedAt = metadata.savedAt(record)
                }
            case CloudSync.RecordType.nudge:
                if name == mineRole.nudgeRecordName { delta.myNudge = record }
                if name == theirsRole.nudgeRecordName {
                    delta.theirNudge = record
                    delta.theirNudgeCreatedAt = metadata.firstSavedAt(record)
                        .flatMap { $0.timeIntervalSince1970.isFinite ? $0 : nil }
                        .map { $0.wholeSeconds }
                }
            case CloudSync.RecordType.receipt:
                if name == theirsRole.receiptRecordName { delta.theirReceipts = record }
            case CloudSync.RecordType.anniversary:
                if name == CloudSync.anniversaryRecordName { delta.anniversaryRecord = record }
            case CloudSync.RecordType.anniversaryRequest:
                if name == CloudSync.anniversaryRequestRecordName { delta.requestRecord = record }
            case CloudSync.RecordType.moment:
                if let moment = CloudSync.moment(from: record, mineRole: mineRole, theirsRole: theirsRole),
                   !hidden.contains(moment.id) {
                    delta.moments.append(moment)
                    delta.momentCreatedAt[moment.id] = metadata.createdAt(record)
                }
            case CloudSync.RecordType.statusLog:
                if let entry = CloudSync.logEntry(from: record, mineRole: mineRole, theirsRole: theirsRole) {
                    delta.logEntries.append(entry)
                }
            case CloudSync.RecordType.datePlan:
                // Ours written by another account is no basis for what we said.
                if name == mineRole.datePlanRecordName, !metadata.isForeign(record) {
                    delta.myDatePlan = CloudSync.datePlanSide(from: record, serverTime: metadata.savedAt(record))
                }
                if name == theirsRole.datePlanRecordName {
                    delta.theirDatePlan = CloudSync.datePlanSide(from: record, serverTime: metadata.savedAt(record))
                }
            case CloudSync.RecordType.dates:
                if name == mineRole.datesRecordName, !metadata.isForeign(record) {
                    delta.myDates = CloudSync.specialDaysSide(from: record, serverTime: metadata.savedAt(record))
                }
                if name == theirsRole.datesRecordName {
                    delta.theirDates = CloudSync.specialDaysSide(from: record, serverTime: metadata.savedAt(record))
                }
            case CloudSync.RecordType.jarNote:
                let writtenAt = metadata.createdAt(record) ?? Date()
                if let note = CloudSync.jarNote(from: record, role: theirsRole), !hidden.contains(note.id) {
                    delta.jar.theirs.append(JarHeld(note, writtenAt: writtenAt))
                    if note.kind != .text { delta.partnerUsesNewer = true }
                } else if let note = CloudSync.jarNote(from: record, role: mineRole), !metadata.isForeign(record) {
                    delta.jar.own.append(JarOwn(note, writtenAt: writtenAt))
                }
            case CloudSync.RecordType.jar:
                if name == theirsRole.jarRecordName {
                    delta.jar.openedByPartner = CloudSync.jarOpened(from: record, serverTime: metadata.savedAt(record))?.opened
                }
                if name == mineRole.jarRecordName, !metadata.isForeign(record) {
                    delta.jar.openedByMe = CloudSync.jarOpened(from: record, serverTime: metadata.savedAt(record))?.opened
                }
            default:
                break
            }
        }

        for recordID in deletedIDs {
            let name = recordID.recordName
            if name == theirsRole.statusRecordName { delta.partnerErased = true }
            if name == theirsRole.nudgeRecordName { delta.theirNudgeErased = true }
            if name == CloudSync.anniversaryRecordName { delta.anniversaryErased = true }
            if name == CloudSync.anniversaryRequestRecordName { delta.requestErased = true }
            if name == mineRole.datePlanRecordName { delta.myDatePlanErased = true }
            if name == theirsRole.datePlanRecordName { delta.theirDatePlanErased = true }
            if name == mineRole.datesRecordName { delta.myDatesErased = true }
            if name == theirsRole.datesRecordName { delta.theirDatesErased = true }
            if let id = mineRole.momentID(fromRecordName: name) ?? theirsRole.momentID(fromRecordName: name),
               CloudSync.isSafeMomentID(id) {
                delta.removedMomentIDs.append(id)
            }
            if let id = theirsRole.jarNoteID(fromRecordName: name) { delta.jar.removedTheirs.append(id) }
            if let id = mineRole.jarNoteID(fromRecordName: name) { delta.jar.removedOwn.append(id) }
            if let date = mineRole.statusLogDate(fromRecordName: name) {
                delta.removedMyLogs.append(date)
            } else if let date = theirsRole.statusLogDate(fromRecordName: name) {
                delta.removedTheirLogs.append(date)
            }
        }
        // A delete and a recreation can share one delta; the record that exists now wins.
        if delta.theirStatus != nil { delta.partnerErased = false }
        if delta.theirNudge != nil { delta.theirNudgeErased = false }
        if delta.anniversaryRecord != nil { delta.anniversaryErased = false }
        if delta.requestRecord != nil { delta.requestErased = false }
        if delta.myDatePlan != nil { delta.myDatePlanErased = false }
        if delta.theirDatePlan != nil { delta.theirDatePlanErased = false }
        if delta.myDates != nil { delta.myDatesErased = false }
        if delta.theirDates != nil { delta.theirDatesErased = false }
        let (theirNotes, ownNotes) = (Set(delta.jar.theirs.map(\.id)), Set(delta.jar.own.map(\.id)))
        delta.jar.removedTheirs.removeAll(where: theirNotes.contains)
        delta.jar.removedOwn.removeAll(where: ownNotes.contains)
        return delta
    }

    /// How a moment this phone already owes a fetch (`SharedStore.UnreadableTally.owed`)
    /// is judged when a resync reads it: one missed incrementally was news then and
    /// still is; one missed in a resync against the mark it kept.
    enum OwedNews: Equatable, Sendable {
        case waited
        case resync(newsAfter: Date?)
    }

    /// What the delta means against what this device held before it.
    struct Outcome {
        /// Folded into `Snapshot` inside the locked mutate.
        var fold: RefreshDelta
        /// Status changes for the history log (which dedups by `(fromMe, wordsAt)`).
        var partnerStatusToLog: StatusPayload?
        var myStatusToLog: StatusPayload?
        /// Moments to file, oldest first.
        var arrived: [Moment]
        var result: RefreshResult
    }

    /// Own moments whose caption this phone edited — still owed, or within
    /// `nudgeEchoWindow` — and sent longer ago than that: a copy coming back is
    /// the edit's echo. A moment edited while still uploading echoes as a send.
    static func ownEditEchoes(in indexed: [Moment], now: Date = Date()) -> Set<String> {
        let recent = { (date: Date) in now.timeIntervalSince(date) <= AppConfig.nudgeEchoWindow }
        return Set(indexed.filter { moment in
            moment.fromMe && !recent(moment.sentAt)
                && (!moment.captionPublished || moment.captionEditedAt.map(recent) == true)
        }.map(\.id))
    }

    /// - `alreadyKnown`: the index's IDs before this delta is filed. "New" means
    ///   not already stored, since a full resync re-delivers everything.
    /// - `oldestRetained`: the index's oldest kept `sentAt`, once it's full. An
    ///   unknown moment older than that is history past the cap: not news, and
    ///   the cap would trim it straight back out.
    /// - `fullResync`, `newsAfter`: on a fetch without a token, only moments
    ///   the server created after the last complete fetch count as news
    ///   (`Snapshot.newsAfter`).
    /// - `ownEdits`: own moments whose coming back is this phone's caption edit,
    ///   not a send (`ownEditEchoes`).
    /// - `knownPartnerSentAt`: the index's partner moments; one deleted within
    ///   `removalNoticeWindow` of its sending, and after any fresh start's epoch
    ///   (`heldFreshStart` or this delta's — that clear deletes everything
    ///   before it), is owed a notice. One never filed was never seen.
    func outcome(mineRole: PairRole,
                 previousMine: StatusPayload?,
                 previousTheirs: StatusPayload?,
                 minePublished: Bool,
                 alreadyKnown: Set<String>,
                 knownCaptions: [String: String] = [:],
                 ownEdits: Set<String> = [],
                 knownPartnerSentAt: [String: Date] = [:],
                 heldFreshStart: FreshStart = FreshStart(),
                 hidden: Set<String>,
                 oldestRetained: Date? = nil,
                 fullResync: Bool = false,
                 newsAfter: Date? = nil,
                 owedNews: [String: OwedNews] = [:],
                 heldDatePlanMine: DatePlanSide? = nil,
                 now: Date = Date()) -> Outcome {
        // A status record and its nudge counter arrive independently; fold
        // each into what was already known.
        let mine = CloudSync.payload(from: myStatus, nudge: myNudge, existing: previousMine,
                                     fromPartner: false, savedAt: myStatusSavedAt)
        let theirs = partnerErased ? nil : CloudSync.payload(from: theirStatus, nudge: theirNudge,
                                                             existing: previousTheirs, savedAt: theirStatusSavedAt)
        let pastCap = { (moment: Moment) in
            !alreadyKnown.contains(moment.id) && (oldestRetained.map { moment.sentAt < $0 } ?? false)
        }
        let unknown = moments.filter { !alreadyKnown.contains($0.id) && !pastCap($0) }
        // Our own records moved on the server — another device on this iCloud
        // account did it. Judged against what was held, not "arrived": a full
        // resync re-delivers everything and changes nothing. An unpublished
        // local edit legitimately differs from the server copy, so it doesn't count.
        let ownRecordsChanged = (myStatus != nil && minePublished && mine?.updatedAt != previousMine?.updatedAt)
            || (myNudge != nil && mine?.nudgeCount != previousMine?.nudgeCount)
            || (!fullResync && unknown.contains { $0.fromMe })

        let epochs = [heldFreshStart.clearedBefore, heldFreshStart.mine?.epoch, heldFreshStart.theirs?.epoch,
                      freshStart.mine?.epoch, freshStart.theirs?.epoch].compactMap { $0 }
        let noticeFloor = max(now.addingTimeInterval(-AppConfig.removalNoticeWindow), epochs.max() ?? .distantPast)
        let removedPartner = partnerErased ? [] : removedMomentIDs.filter { id in
            knownPartnerSentAt[id].map { $0 >= noticeFloor } ?? false
        }

        var fold = RefreshDelta(
            mine: mine,
            theirs: theirs,
            partnerErased: partnerErased,
            anniversary: anniversaryRecord.flatMap { CloudSync.anniversary(from: $0, now: now) },
            anniversaryEditedAt: anniversaryRecord.flatMap(CloudSync.heldStamp),
            anniversaryErased: anniversaryErased,
            receiptReadable: theirReceipts != nil,
            statusSeen: theirReceipts.flatMap(CloudSync.statusSeen(from:)),
            anniversaryRequestedAt: requestRecord.flatMap(CloudSync.anniversaryRequestDate(from:)),
            anniversaryRequestErased: requestErased,
            freshStart: freshStart,
            partnerNudgeCreatedAt: partnerErased ? nil : theirNudgeCreatedAt,
            partnerNudgeErased: theirNudgeErased && !partnerErased
        )
        fold.removedPartnerMomentIDs = removedPartner
        fold.datePlanRole = mineRole
        fold.myDatePlan = myDatePlan
        fold.theirDatePlan = theirDatePlan
        fold.myDatePlanErased = myDatePlanErased
        fold.theirDatePlanErased = theirDatePlanErased
        fold.myDates = myDates
        fold.theirDates = theirDates
        fold.myDatesErased = myDatesErased
        fold.theirDatesErased = theirDatesErased
        fold.partnerUsesNewer = partnerUsesNewer

        // Gated on the status *record* changing (not a nudge-only delta). A
        // rename restamps the record without changing the status; the sender
        // writes no `StatusLog` for it, and neither does this side.
        var partnerToLog: StatusPayload?
        if let theirs, theirStatus != nil, !partnerErased,
           !(previousTheirs.map { $0.sameWords(as: theirs) } ?? false) {
            partnerToLog = theirs
        }
        // Own statuses set on this device are logged at set time; this catches
        // ones written by another device on the same account. Not the echo of a
        // rename: same words, new stamp, would log twice.
        var myToLog: StatusPayload?
        if let mine, myStatus != nil, !(previousMine.map { $0.sameWords(as: mine) } ?? false) {
            myToLog = mine
        }

        let createdAt = momentCreatedAt
        let newsByTime = { (moment: Moment) in
            switch owedNews[moment.id] {
            case .waited?: return true
            case .resync(let kept)?:
                return AnnouncementPolicy.isNews(createdAt: createdAt[moment.id], fullResync: true, newsAfter: kept)
            case nil:
                return AnnouncementPolicy.isNews(createdAt: createdAt[moment.id], fullResync: fullResync, newsAfter: newsAfter)
            }
        }
        // A resync re-delivering the partner's history from before the last
        // complete fetch files it seen, or a reinstall (or the cap's sweep)
        // reads it all as new: Home's count, the widget's memo badge, the dots.
        let arrived = moments.filter { !pastCap($0) }.map { moment -> Moment in
            guard fullResync, !moment.fromMe, !moment.seen, !alreadyKnown.contains(moment.id),
                  !newsByTime(moment) else { return moment }
            var seen = moment
            seen.seen = true
            return seen
        }.sorted { $0.sentAt < $1.sentAt }
        let isNews = { (moment: Moment) in
            !alreadyKnown.contains(moment.id) && !pastCap(moment) && newsByTime(moment)
        }
        let newFromPartner = arrived.filter { !$0.fromMe && isNews($0) }
        fold.owedMoments = newFromPartner
        fold.owedCreatedAt = momentCreatedAt.filter { id, _ in newFromPartner.contains { $0.id == id } }
        fold.deliveredPartnerMoments = moments.filter { !$0.fromMe }
        fold.settledMomentIDs = Set(removedMomentIDs)
        // Same "new" test: a resync re-delivering history unreadable is not news.
        let held = heldMoments
            .filter { isNews($0) && !hidden.contains($0.id) }
            .sorted { $0.sentAt < $1.sentAt }

        var result = RefreshResult(partnerStatus: partnerErased ? nil : (theirs ?? previousTheirs),
                                   newPartnerMoments: newFromPartner,
                                   unreadableRecordNames: unreadable,
                                   ownRecordsChanged: ownRecordsChanged,
                                   heldPartnerMomentKinds: held.map(\.kind),
                                   heldPartnerStatus: unreadable.contains(mineRole.other.statusRecordName))
        result.heldPartnerMomentIDs = held.map(\.id)
        // A changed caption on a moment already held, read in full (an
        // unreadable copy has every encrypted field empty).
        let edited = moments.filter { moment in
            knownCaptions[moment.id].map { $0 != moment.caption && !(moment.caption.isEmpty && moment.senderName.isEmpty) }
                ?? false
        }
        result.editedPartnerMoments = edited.filter { !$0.fromMe }
        result.ownMomentEdited = edited.contains(where: \.fromMe)
        let editedIDs = Set(edited.map(\.id))
        let editEchoes = Set(moments.filter { $0.fromMe && alreadyKnown.contains($0.id) && ownEdits.contains($0.id) }
            .map(\.id))
        result.ownCaptionEditSent = !fullResync && !editEchoes.isEmpty
        result.removedMoments = removedMomentIDs.count
        result.fullResync = fullResync
        result.partnerLeft = partnerErased
        result.ownNudgeSentAt = myNudge?[CloudSync.Field.sentAt] as? Date
        result.partnerNudgeArrived = theirNudge != nil
        result.ownMomentSent = !fullResync
            && moments.contains { $0.fromMe && alreadyKnown.contains($0.id)
                && !editedIDs.contains($0.id) && !editEchoes.contains($0.id) }
        result.momentsArrived = !moments.isEmpty
        result.datePlanArrived = myDatePlan != nil || theirDatePlan != nil || myDatePlanErased || theirDatePlanErased
        // This phone's own saves are already held (`settleDatePlanPublish`); a resync re-delivers them unchanged.
        if var read = myDatePlan, !fullResync {
            read.savedAt = heldDatePlanMine?.savedAt
            result.ownDatePlanChanged = read != heldDatePlanMine
        }
        return Outcome(fold: fold,
                       partnerStatusToLog: partnerToLog,
                       myStatusToLog: myToLog,
                       arrived: arrived,
                       result: result)
    }
}
