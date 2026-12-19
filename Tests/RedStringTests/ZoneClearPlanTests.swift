import CloudKit
import XCTest

/// Which of one side's records a deletion pass removes: unlink exactly as it
/// always was, and a fresh start that the partner's phone can't mistake for one.
final class ZoneClearPlanTests: XCTestCase {
    private func everyName() -> [String] {
        PairRole.allRoles.flatMap { role in
            [role.statusRecordName, role.nudgeRecordName, role.receiptRecordName, role.freshStartRecordName,
             role.momentRecordName(id: "m1"), role.statusLogRecordName(at: Fixtures.t0),
             role.datePlanRecordName, role.datesRecordName, role.jarRecordName, role.jarNoteRecordName(id: "n1")]
        } + [CloudSync.anniversaryRecordName, CloudSync.anniversaryRequestRecordName,
             CKRecordNameZoneWideShare, "something-else"]
    }

    private func deleted(_ role: PairRole, _ scope: ZoneClearPlan.Scope) -> Set<String> {
        Set(everyName().filter { ZoneClearPlan.deletes($0, role: role, scope: scope) })
    }

    func testUnlinkDeletesEverythingThisSideWrote() {
        XCTAssertEqual(deleted(.owner, .unlink), [
            "status-owner", "nudge-owner", "receipt-owner", "freshstart-owner",
            PairRole.owner.momentRecordName(id: "m1"), PairRole.owner.statusLogRecordName(at: Fixtures.t0),
            "dateplan-owner", "dates-owner", "jar-owner", "jarnote-owner-n1",
        ], "the owner's date goes with the zone, not record by record")
        XCTAssertEqual(deleted(.participant, .unlink), [
            "status-participant", "nudge-participant", "receipt-participant", "freshstart-participant",
            PairRole.participant.momentRecordName(id: "m1"), PairRole.participant.statusLogRecordName(at: Fixtures.t0),
            CloudSync.anniversaryRequestRecordName,
            "dateplan-participant", "dates-participant", "jar-participant", "jarnote-participant-n1",
        ])
    }

    func testFreshStartDeletesHistoryOnly() {
        for role in PairRole.allRoles {
            XCTAssertEqual(deleted(role, .freshStart), [
                role.receiptRecordName, role.momentRecordName(id: "m1"), role.statusLogRecordName(at: Fixtures.t0),
            ])
            XCTAssertTrue(deleted(role, .freshStart).isSubset(of: deleted(role, .unlink)))
        }
    }

    /// The new names can't be read as a moment or a log by an older phone's prefix rules.
    func testNewNamesAreNotHistory() {
        for role in PairRole.allRoles {
            for name in [role.datePlanRecordName, role.datesRecordName, role.jarRecordName, role.jarNoteRecordName(id: "n1")] {
                XCTAssertFalse(name.hasPrefix("moment-") || name.hasPrefix("statuslog-"), name)
                XCTAssertNil(role.momentID(fromRecordName: name))
            }
            XCTAssertEqual(role.jarNoteID(fromRecordName: role.jarNoteRecordName(id: "n1")), "n1")
            XCTAssertNil(role.other.jarNoteID(fromRecordName: role.jarNoteRecordName(id: "n1")))
            XCTAssertNil(role.jarNoteID(fromRecordName: role.jarNotePrefixForTest + "../x"))
        }
    }

    /// The partner's phone reads a deleted status record as an unlink.
    func testFreshStartIsNotReadAsAnUnlink() {
        let zone = Fixtures.zone
        let deletions = everyName()
            .filter { ZoneClearPlan.deletes($0, role: .participant, scope: .freshStart) }
            .map { CKRecord.ID(recordName: $0, zoneID: zone) }
        let parsed = ParsedDelta.parse(records: [], deletedIDs: deletions, mineRole: .owner, hidden: [])

        XCTAssertFalse(parsed.partnerErased)
        XCTAssertFalse(parsed.anniversaryErased)
        XCTAssertFalse(parsed.requestErased)
        XCTAssertFalse(parsed.theirDatePlanErased, "date turns are kept through a fresh start")
        XCTAssertEqual(parsed.removedMomentIDs, ["m1"])
        XCTAssertEqual(parsed.removedTheirLogs, [Fixtures.t0])
    }
}

private extension PairRole {
    static let allRoles: [PairRole] = [.owner, .participant]
    var jarNotePrefixForTest: String { jarNoteRecordPrefix }
}
