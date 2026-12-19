import CloudKit
import Foundation
import os

// The four database subscriptions and the legacy silent one they replace.
extension CloudSync {
    /// Four database subscriptions filtered by record type. `alertBody` makes a
    /// push visible and survive force-quit. The text stays generic because CloudKit
    /// composes it server-side and cannot read `encryptedValues`; the service
    /// extension replaces it with the decrypted content on-device.
    func registerSubscription() async throws {
        let pairing = try await requirePairing()
        let database = self.database(for: pairing)

        // A failed look isn't "none": it would skip deleting the legacy one and save over the rest.
        let existing = try await database.allSubscriptions()
        let existingIDs = Set(existing.map(\.subscriptionID))

        // Status: registered without a sound, which can't change in place; the
        // notification service adds it for a partner's status (`PushBannerPolicy.Plan.sound`).
        let toSave = [
            Self.subscription(SubscriptionID.status, for: RecordType.status, body: GenericAlert.status, sound: nil),
            Self.subscription(SubscriptionID.nudge, for: RecordType.nudge, body: GenericAlert.nudge, sound: "default"),
            Self.subscription(SubscriptionID.moment, for: RecordType.moment, body: GenericAlert.moment, sound: "default"),
            // Silent until the service words it, and only when there's something to say.
            Self.subscription(SubscriptionID.dateTurns, for: RecordType.datePlan, body: GenericAlert.dateTurns, sound: nil),
        ].filter { !existingIDs.contains($0.subscriptionID) }
        // The legacy silent status subscription would double-fire alongside the visible one.
        let toDelete = existingIDs.contains(SubscriptionID.legacySilentStatus)
            ? [SubscriptionID.legacySilentStatus]
            : []

        guard !toSave.isEmpty || !toDelete.isEmpty else { return }

        // Only missing ones are saved, so a refusal is a real one (a schema without the type),
        // never "already there"; each must have landed, or no push comes for that kind.
        let result = try await database.modifySubscriptions(saving: toSave, deleting: toDelete)
        guard Self.subscriptionsSaved(result.saveResults, toSave.map(\.subscriptionID)),
              Self.subscriptionsGone(result.deleteResults, asked: toDelete) else { throw SyncError.saveUnconfirmed }
    }

    /// Every subscription asked for came back saved.
    static func subscriptionsSaved(_ results: [CKSubscription.ID: Result<CKSubscription, Error>],
                                   _ ids: [CKSubscription.ID]) -> Bool {
        ids.allSatisfy { id in
            if case .success? = results[id] { true } else { false }
        }
    }

    /// A visible, mutable-content push for one record type, worded generically
    /// until the notification service rewrites it.
    static func subscription(_ id: CKSubscription.ID,
                             for recordType: CKRecord.RecordType,
                             body: String,
                             sound: String?) -> CKDatabaseSubscription {
        let subscription = CKDatabaseSubscription(subscriptionID: id)
        subscription.recordType = recordType
        let info = CKSubscription.NotificationInfo()
        info.title = AppConfig.appName
        info.alertBody = body
        info.soundName = sound
        info.shouldSendMutableContent = true
        subscription.notificationInfo = info
        return subscription
    }

    /// Unpaired cleanup: removes every subscription of ours from both databases
    /// (the role decided which one held them, and that's gone with the pairing).
    /// Subscriptions belong to the account, so under positive proof of another
    /// one this refuses — deleting that account's would silence *its* pairing.
    func deleteAllSubscriptions(ownedBy userRecordName: String?) async throws {
        if let expected = userRecordName, let current = await currentUserRecordName(), current != expected {
            throw SyncError.differentAccount
        }
        for database in [container.privateCloudDatabase, container.sharedCloudDatabase] {
            let deleted: [CKSubscription.ID: Result<Void, Error>]
            // A whole answer has a result per subscription; a partial failure lists only the failures.
            let asked: [CKSubscription.ID]
            do {
                deleted = try await database.modifySubscriptions(saving: [], deleting: SubscriptionID.all).deleteResults
                asked = SubscriptionID.all
            } catch let error as CKError where error.code == .partialFailure {
                deleted = (error.partialErrorsByItemID ?? [:]).reduce(into: [:]) { results, entry in
                    if let id = entry.key as? CKSubscription.ID { results[id] = .failure(entry.value) }
                }
                asked = []
            }
            guard Self.subscriptionsGone(deleted, asked: asked) else { throw SyncError.saveUnconfirmed }
        }
    }

    /// Every deletion landed or found nothing to delete — and, given `asked`, each
    /// of those has a result: an empty answer to a delete isn't one that landed.
    static func subscriptionsGone(_ results: [CKSubscription.ID: Result<Void, Error>],
                                  asked: [CKSubscription.ID] = []) -> Bool {
        guard asked.allSatisfy({ results[$0] != nil }) else { return false }
        return results.values.allSatisfy { result in
            switch result {
            case .success: return true
            case .failure(let error): return (error as? CKError)?.code == .unknownItem
            }
        }
    }
}
