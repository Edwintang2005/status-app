import Foundation

/// Home's one-at-a-time notices: `pick` chooses the most urgent, the view draws it.
enum HomeNotice: Equatable, Sendable {
    case partnerLeft, extraMembers(Int), iCloud(String), freshStartClearing, freshStartStuck, freshStartRequest
    case milestone(MilestoneDay), notificationsOff(NotificationsNotice), closeLink, widgetTip, recap(RecapPlan.Period)
    case specialDay(SpecialDayToday)
    /// The partner started (`true`) or turned off date turns: told, nothing to accept.
    case dateTurns(on: Bool)
    /// How many notes arrived in the jar.
    case jar(Int)
    /// The partner wrote something only a newer build shows.
    case partnerNewer

    /// Urgent ones sit above the partner card; the rest below the send row.
    var urgent: Bool {
        switch self {
        case .partnerLeft, .extraMembers, .iCloud, .freshStartClearing, .freshStartStuck: true
        case .freshStartRequest, .milestone, .specialDay, .notificationsOff, .closeLink, .widgetTip, .recap, .dateTurns,
             .jar, .partnerNewer: false
        }
    }

    /// Today's milestone: its title, and its `dayKey` — what "Not now" and the
    /// hearts act on, whatever the clock says by the time they're tapped.
    struct MilestoneDay: Equatable, Sendable {
        var title: String
        var key: String
    }

    /// The partner's birthday, or a day they named: never your own birthday.
    struct SpecialDayToday: Equatable, Sendable {
        /// The day and the year it came round: what "Not now" acts on.
        var key: String
        var isBirthday: Bool
        /// Worded for a named day; a birthday's card has its own.
        var title: String
        var date: String
    }

    /// Everything that could put a notice on Home.
    struct Inputs: Equatable, Sendable {
        var partnerLeft = false
        var extraMembers: Int?
        var iCloudProblem: String?
        var offline = false
        var clearingHistory = false
        var freshStartStuck = false
        var freshStartRequest = false
        var milestone: MilestoneDay?
        var specialDay: SpecialDayToday?
        var notificationsProblem: NotificationsNotice?
        var closeLink = false
        var widgetTip = false
        var recap: RecapPlan.Period?
        /// The partner's on/off flip, not yet dismissed.
        var dateTurns: Bool?
        var jarNotes = 0
        var partnerNewer = false
    }

    /// The most urgent first: what's broken, then what's asked of you, then tips.
    static func pick(from inputs: Inputs) -> HomeNotice? {
        if inputs.partnerLeft { return .partnerLeft }
        if let count = inputs.extraMembers { return .extraMembers(count) }
        // Offline the account check fails as a network error; the offline card covers it.
        if let problem = inputs.iCloudProblem, !inputs.offline { return .iCloud(problem) }
        if inputs.clearingHistory { return .freshStartClearing }
        if inputs.freshStartStuck { return .freshStartStuck }
        if inputs.freshStartRequest { return .freshStartRequest }
        // The day itself, ahead of tips: it only lasts the day.
        // A birthday first: it has something to send.
        if let day = inputs.specialDay, day.isBirthday { return .specialDay(day) }
        if let day = inputs.milestone { return .milestone(day) }
        if let day = inputs.specialDay { return .specialDay(day) }
        if let on = inputs.dateTurns { return .dateTurns(on: on) }
        if inputs.jarNotes > 0 { return .jar(inputs.jarNotes) }
        if let problem = inputs.notificationsProblem { return .notificationsOff(problem) }
        if inputs.closeLink { return .closeLink }
        if inputs.widgetTip { return .widgetTip }
        if let period = inputs.recap { return .recap(period) }
        if inputs.partnerNewer { return .partnerNewer }
        return nil
    }
}
