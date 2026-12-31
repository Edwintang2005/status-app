import Foundation
import os

// The year in review: Home's seasonal card, Settings' row, and what goes in.
extension AppModel {
    /// Home's card: from Christmas midday through January, once that year has pictures
    /// here, until opened or waved away.
    var recapYearOnHome: Int? {
        // Not "your year together" once they've left; Settings still has it.
        guard !snapshot.partnerHasLeft,
              let year = RecapPlan.yearOnOffer(), recapNoticeDismissed != year,
              hasRecap(for: year) else { return nil }
        return year
    }

    func dismissRecapNotice() {
        if let year = RecapPlan.yearOnOffer() { persist(year, \.recapNoticeDismissed, \.recapNoticeDismissed) }
        syncRecapReminder()
    }

    /// Reschedules only when the plan moved, since `reload` runs after nearly everything.
    func syncRecapReminder() {
        let plan = RecapPlan.reminder(paired: isPaired && !snapshot.partnerHasLeft,
                                      hasPictures: { self.hasRecap(for: $0) },
                                      dismissed: recapNoticeDismissed)
        if case .some(let scheduled) = scheduledRecapReminder, scheduled == plan { return }
        scheduledRecapReminder = .some(plan)
        // Chained: a remove-then-add overlapping another could leave a stale one behind.
        let previous = recapReminderSync
        recapReminderSync = Task {
            await previous?.value
            await environment.scheduleRecapReminder(plan)
        }
    }

    /// From this phone's index: a recap needs a picture to build around.
    func hasRecap(for year: Int) -> Bool {
        let interval = RecapPlan.interval(of: year)
        return history.contains { $0.isPicture && interval.contains($0.sentAt) }
    }

    /// This phone's copy, merged with the whole zone like the archive only when
    /// the year reaches past the index's cap (`RecapPlan.needsZone`).
    /// An unreachable zone recaps this phone's copy, `complete` false: shown
    /// with a note and never kept as the year's video. Partner words go through
    /// moderation: only what may be shown goes in.
    func recapPlan(for year: Int) async -> (plan: RecapPlan, complete: Bool)? {
        var zone: ArchiveContents.Zone?
        var complete = true
        if isPaired, RecapPlan.needsZone(index: history, interval: RecapPlan.interval(of: year),
                                         complete: HistoryCoverage.isComplete(store.historyCoverage)) {
            do {
                zone = try await bounded(AppConfig.refreshDeadline) { try await $0.archiveZone() }
            } catch {
                complete = false
                log.error("Recap couldn't read the zone: \(error.localizedDescription); using this iPhone's copy.")
            }
        }
        let contents = ArchiveContents.merged(zone: zone,
                                              localMoments: history,
                                              localStatuses: stores.statusLog.load(),
                                              anniversary: snapshot.anniversary,
                                              hidden: store.hiddenMomentIDs)
        let reportedAt = hiddenPartnerStatusAt
        let sealedAt = snapshot.sealedPartnerWordsAt
        let filterOn = contentFilterEnabled
        let statuses = contents.statuses.filter {
            !$0.moderation(reportedAt: reportedAt, sealedAt: sealedAt, filterEnabled: filterOn).message.isPlaceholder
        }
        return RecapPlan.make(year, moments: contents.moments, statuses: statuses).map { ($0, complete) }
    }

    func recapWords(for plan: RecapPlan) -> RecapVideo.Words {
        let me = myDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return RecapVideo.Words(myName: me.isEmpty ? String(localized: "You") : me,
                                partnerName: partnerName,
                                title: String(plan.year),
                                closing: String(localized: "Here's to \(String(plan.year + 1))"),
                                filterEnabled: contentFilterEnabled)
    }
}
