import Foundation

// Date turns (`DatePlanPolicy`): what Settings, the turn sheet, Home's row and
// the banner actions call. Every action derives, checks and queues inside one
// `mutate` (invariant 1), then goes out through the outbox (invariant 11).
extension AppModel {
    /// How a turn action went, for the banner path's quiet failure note.
    enum DateTurnActionOutcome: Equatable {
        case done
        /// Saved here; it reaches iCloud when it can (the outbox retries).
        case queued
        /// The turn shown is closed, upcoming or not this phone's any more.
        case refused

        var failureMessage: String? {
            switch self {
            case .done: nil
            case .queued: String(localized: "Saved. It reaches \(AppConfig.appName) on both phones once you're online.")
            case .refused: String(localized: "That turn has already moved on. Open \(AppConfig.appName) to see whose week it is.")
            }
        }
    }

    /// `nil` unpaired.
    var dateTurnState: DateTurnState? {
        role.map { snapshot.dateTurnState(me: $0) }
    }

    /// Settings can be changed here (a newer build's copy waits until this one understands it).
    var canEditDateTurns: Bool { isPaired && dateTurnState?.canEditSettings == true }

    /// On, and the partner's app hasn't said it has date turns: "Waiting for Sam's iPhone".
    var dateTurnsWaitingForPartner: Bool { dateTurnState.map { $0.isOn && !$0.partnerJoined } ?? false }

    /// The partner started or turned off date turns, not yet dismissed on Home.
    var dateTurnSwitchNotice: DateTurnSwitch? {
        guard isPaired, let flip = snapshot.dateTurnSwitch, flip.rev != snapshot.dateTurnSwitchDismissed else { return nil }
        return flip
    }

    /// The partner sent something only a newer build shows (`HomeNotice.partnerNewer`).
    var showsPartnerNewerNotice: Bool {
        isPaired && snapshot.partnerUsesNewerSince != nil && !snapshot.partnerNewerNoticeDismissed
    }

    func dismissPartnerNewerNotice() {
        store.mutate { $0.partnerNewerNoticeDismissed = true }
        reload()
    }

    func dismissDateTurnSwitchNotice() {
        store.mutate { $0.dateTurnSwitchDismissed = $0.dateTurnSwitch?.rev }
        reload()
    }

    /// The turn sheet opens by itself on the first app open of each turn-week
    /// this phone holds; claimed here, so it shows once.
    func claimDateTurnSheet(now: Date = Date()) -> Bool {
        guard let role else { return false }
        var claimed = false
        store.mutate {
            let state = $0.dateTurnState(me: role, now: now)
            guard state.canPlan, let turn = state.turn else { return }
            let turnWeek = TurnWeek(turn: turn.number, week: state.thisWeek)
            guard $0.dateTurnScreenShown != turnWeek, $0.dateTurnPushedWeek != turnWeek else { return }
            $0.dateTurnScreenShown = turnWeek
            claimed = true
        }
        if claimed { reload() }
        return claimed
    }

    // MARK: - Settings

    /// "Start date turns", confirmed: on for both, this side's app with them too.
    /// A restart keeps the old turn order; only the week turns carry on from is new.
    func startDateTurns(_ settings: DateTurnSettings) async -> DateTurnActionOutcome {
        await queueDateTurnChanges { state in
            var started = settings
            started.on = true
            if state.startLocked, let held = state.settings { started.firstTurn = held.firstTurn }
            return started.isValid && started.isOn ? [.settings(started)] : []
        }
    }

    /// An edit, sent field by field; who goes first and the start week stay as they are once a turn closed.
    func updateDateTurnSettings(_ settings: DateTurnSettings) async -> DateTurnActionOutcome {
        await queueDateTurnChanges { state in
            guard let held = state.settings, settings.isValid else { return [] }
            var edited = settings
            edited.on = held.on
            if state.startLocked {
                edited.firstTurn = held.firstTurn
                edited.startsWeek = held.startsWeek
            }
            return DateTurnEdit.changes(from: held, to: edited).map { .edit($0) }
        }
    }

    /// Off or on for both, settings and history kept.
    func setDateTurnsOn(_ on: Bool) async -> DateTurnActionOutcome {
        await queueDateTurnChanges { state in
            guard let held = state.settings, held.isOn != on else { return [] }
            if on, held.drivingRhythm == nil { return [] }
            return [.edit(.on(on))]
        }
    }

    private func queueDateTurnChanges(_ make: (DateTurnState) -> [DatePlanOperation.Change]) async -> DateTurnActionOutcome {
        guard let role else { return .refused }
        let now = Date().wholeSeconds
        var queued = false, unchanged = false
        store.mutate {
            let state = $0.dateTurnState(me: role)
            guard state.canEditSettings else { return }
            let changes = make(state)
            guard !changes.isEmpty else { unchanged = true; return }
            $0.datePlanPending += changes.map { DatePlanOperation($0) }
            if state.meJoined == false, $0.dateTurnState(me: role).isOn {
                $0.datePlanPending.append(DatePlanOperation(.joined(now)))
            }
            // Our own copy is the one in force now: a flip of ours is no notice here.
            $0.noteDatePlanUnderstood(me: role)
            queued = true
        }
        return unchanged ? .done : await sendDatePlan(queued: queued)
    }

    /// Warns in Settings when fancy dates need more than a period's turns.
    static func fancyOutpacesTurns(dates: Rhythm?, fancy: Rhythm?, startsWeek: Week) -> Bool {
        DatePlanPolicy.fancyOutpacesTurns(dates: dates, fancy: fancy, startsWeek: startsWeek)
    }

    // MARK: - Turns

    /// "Planned it ✓" on `turn` (the one the sheet or banner showed); `fancy`
    /// `nil` for the default (fancy when dates are off).
    func planDate(turn: Int, fancy: Bool?) async -> DateTurnActionOutcome {
        await closeDateTurn(turn: turn, .planned(fancy: fancy))
    }

    /// "Hand it to Sam instead", from the third week held.
    func handOverDateTurn(turn: Int) async -> DateTurnActionOutcome {
        await closeDateTurn(turn: turn, .handedOver)
    }

    /// "Push to next week": this phone only, nothing is written to the zone.
    func pushDateTurn(turn: Int, now: Date = Date()) -> DateTurnActionOutcome {
        guard let role else { return .refused }
        var pushed = false
        store.mutate {
            let state = $0.dateTurnState(me: role, now: now)
            guard state.canPlan, let current = state.turn, current.number == turn else { return }
            $0.dateTurnPushedWeek = TurnWeek(turn: turn, week: state.thisWeek)
            pushed = true
        }
        guard pushed else { return .refused }
        reload()
        return .done
    }

    private func closeDateTurn(turn: Int, _ close: DatePlanPolicy.Close) async -> DateTurnActionOutcome {
        guard let role else { return .refused }
        var queued = false
        store.mutate {
            let state = $0.dateTurnState(me: role)
            guard let event = DatePlanPolicy.close(close, shownTurn: turn, state: state) else { return }
            $0.datePlanPending.append(DatePlanOperation(.close(event)))
            queued = true
        }
        return await sendDatePlan(queued: queued)
    }

    private func sendDatePlan(queued: Bool) async -> DateTurnActionOutcome {
        guard queued else { return .refused }
        reload()
        let sent = await outbox.republishDatePlan()
        reload()
        return sent || store.snapshot.datePlanPending.isEmpty ? .done : .queued
    }

    // MARK: - Upkeep after every re-read

    /// This side's app says it has date turns the first time it sees them on
    /// (no tap); the open app takes in what's on screen; reminders follow the
    /// plan; a "your week" no reminder rang for is said now, once.
    func syncDateTurns(now: Date = Date()) {
        guard let role = store.pairing?.role else {
            let previous = dateTurnSync
            dateTurnSync = Task {
                await previous?.value
                await environment.syncDateTurnReminders()
            }
            return
        }
        let inFront = environment.isInFront()
        let held = store.snapshot
        let state = held.dateTurnState(me: role, now: now)
        let catchUp = DateTurnReminderPlan.catchUp(state, snapshot: held, now: now)
        let acknowledge = state.needsAcknowledging && !held.datePlanPending.contains {
            if case .joined = $0.change { true } else { false }
        }
        var claimed: TurnWeek?
        if acknowledge || catchUp != nil || (inFront && Self.hasUnseenDateTurnNews(held, me: role)) {
            store.mutate {
                let current = $0.dateTurnState(me: role, now: now)
                if current.needsAcknowledging, !$0.datePlanPending.contains(where: { if case .joined = $0.change { true } else { false } }) {
                    $0.datePlanPending.append(DatePlanOperation(.joined(now.wholeSeconds)))
                }
                if let turnWeek = DateTurnReminderPlan.catchUp(current, snapshot: $0, now: now) {
                    $0.dateTurnAnnounced = turnWeek
                    claimed = turnWeek
                }
                if inFront { DateTurnBanner.absorbSeen(in: &$0, me: role) }
            }
        }
        let level = notificationPreferences.dateTurns
        let previous = dateTurnSync
        dateTurnSync = Task {
            await previous?.value
            // In front, Home's row and the sheet already say it: claimed, not posted.
            if let claimed, !inFront { await environment.postDateTurnNow(claimed, state, level) }
            await environment.syncDateTurnReminders()
            if acknowledge, await outbox.republishDatePlan() { reload() }
        }
    }

    private static func hasUnseenDateTurnNews(_ snapshot: Snapshot, me: PairRole) -> Bool {
        var copy = snapshot
        DateTurnBanner.absorbSeen(in: &copy, me: me)
        return copy.lastSeenPartnerDateTurn != snapshot.lastSeenPartnerDateTurn
            || copy.dateTurnSwitchAnnounced != snapshot.dateTurnSwitchAnnounced
            || copy.partnerDateTurnsJoinSeen != snapshot.partnerDateTurnsJoinSeen
            || copy.lastSeenPartnerDatePlanRev != snapshot.lastSeenPartnerDatePlanRev
    }

    // MARK: - Schema coverage

    /// At launch: fetch everything again, once, for what an older build dropped (`SchemaCoverage`).
    func sweepForSchemaIfNeeded() {
        // Locked away until first unlock isn't unpaired (invariant 15): decide next launch.
        if case .unreadable = store.pairingState { return }
        guard SchemaCoverage.isBehind(store.schemaCoverage) else { return }
        if store.pairing != nil {
            store.clearChangeTokens()
            // What an older build called newer, this one may read: said again if not.
            store.mutate {
                $0.partnerUsesNewerSince = nil
                $0.partnerNewerNoticeDismissed = false
            }
        }
        store.schemaCoverage = SchemaCoverage.required
    }
}
