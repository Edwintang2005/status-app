import Foundation

/// When to ask for an App Store rating. Apple shows its box at most three times
/// a year whatever we do; this picks happy moments and asks once per version.
enum ReviewPromptPolicy {
    enum Occasion: Equatable {
        /// A milestone day's hearts have just risen.
        case milestoneDay
        /// A send was just confirmed.
        case sent
    }

    /// A milestone in the first week of pairing is the date's, not the app's.
    static let milestoneMinimumDays = 7
    static let settledDays = 30
    static let settledMomentsSent = 20

    static func shouldAsk(_ occasion: Occasion, pairedAt: Date?, momentsSent: Int,
                          askedVersion: String?, version: String, now: Date) -> Bool {
        guard askedVersion != version, let pairedAt else { return false }
        let days = now.timeIntervalSince(pairedAt) / 86_400
        switch occasion {
        case .milestoneDay:
            return days >= Double(milestoneMinimumDays)
        case .sent:
            return days >= Double(settledDays) && momentsSent >= settledMomentsSent
        }
    }
}
