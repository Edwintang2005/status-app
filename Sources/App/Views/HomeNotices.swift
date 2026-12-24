import SwiftUI

/// A notice's words; what its buttons do is Home's.
struct HomeNoticeView: View, Equatable {
    let notice: HomeNotice
    let partnerName: String
    let isOwner: Bool
    /// The close handshake is running: the card's action waits.
    let busy: Bool
    /// The partner's date-turn plan, for "started date turns".
    var dateTurnsPlan: String?
    let onAction: () -> Void
    let onDismiss: () -> Void

    nonisolated static func == (lhs: HomeNoticeView, rhs: HomeNoticeView) -> Bool {
        lhs.notice == rhs.notice && lhs.partnerName == rhs.partnerName
            && lhs.isOwner == rhs.isOwner && lhs.busy == rhs.busy && lhs.dateTurnsPlan == rhs.dateTurnsPlan
    }

    var body: some View {
        switch notice {
        case .partnerLeft:
            // Settings' unlink dialog already offers "Save memories, then unlink".
            // The space is the owner's: only they have something left to delete.
            HomeNoticeCard(systemImage: "person.crop.circle.badge.xmark",
                           title: "\(partnerName) left your shared space",
                           message: isOwner
                               ? "They unlinked on their iPhone, so what they sent has gone from here too. What you sent is still in your iCloud. Save your memories and unlink, then send a new invite link — to them or someone new."
                               : "They unlinked, so what they sent has gone from here too. Save your memories, then unlink to leave the shared space.",
                           actionTitle: "Save and unlink…",
                           dismissTitle: "Dismiss",
                           urgent: true,
                           onDismiss: onDismiss,
                           action: onAction)
        case .extraMembers(let count):
            HomeNoticeCard(systemImage: "person.2.badge.gearshape",
                           title: "Someone else has joined",
                           message: "\(count) people besides you are on your shared space, not just \(partnerName). Closing the invite link can't remove them. If that isn't right, unlink in Settings — it deletes the shared space for both of you — and send \(partnerName) a new link.",
                           actionTitle: "Open Settings",
                           urgent: true,
                           action: onAction)
        case .iCloud(let problem):
            HomeNoticeCard(systemImage: "exclamationmark.icloud",
                           title: "iCloud needs attention",
                           message: "\(problem)",
                           actionTitle: "Check again",
                           urgent: true,
                           action: onAction)
        case .freshStartClearing:
            // The deletions run under a background task that buys only seconds.
            HomeNoticeCard(systemImage: "arrow.triangle.2.circlepath.icloud",
                           title: "Clearing your shared history",
                           message: "Keep \(AppConfig.appName) open until this finishes. If you leave, it carries on the next time the app opens.",
                           urgent: true,
                           inProgress: true)
        case .freshStartStuck:
            HomeNoticeCard(systemImage: "exclamationmark.arrow.circlepath",
                           title: "Your fresh start hasn't finished",
                           message: "This iPhone couldn't clear its side yet. It tries again whenever the app opens.",
                           actionTitle: "Review…",
                           urgent: true,
                           action: onAction)
        case .freshStartRequest:
            // The request's only delivery: no push, no banner (it rides any refresh).
            HomeNoticeCard(systemImage: "sparkles",
                           title: "\(partnerName) asked for a fresh start",
                           message: "Clearing the history you share — moments, status history and read receipts — from both iPhones. Your link, your statuses and the heart stay. Nothing changes unless you agree.",
                           actionTitle: "Review…",
                           dismissTitle: "Not now",
                           onDismiss: onDismiss,
                           action: onAction)
        case .notificationsOff(let problem):
            HomeNoticeCard(systemImage: problem == .focusBlocked ? "moon" : "bell.slash",
                           title: notificationsTitle(problem),
                           message: notificationsMessage(problem),
                           actionTitle: "Open Settings",
                           dismissTitle: "Not now",
                           onDismiss: onDismiss,
                           action: onAction)
        case .closeLink:
            HomeNoticeCard(systemImage: "lock.open",
                           title: "\(partnerName)'s in",
                           message: "Your invite link still lets anyone who has it join. Close it while you're together: \(partnerName) taps the link once more to get back in.",
                           actionTitle: "Close the link…",
                           dismissTitle: "Don't show again",
                           busy: busy,
                           onDismiss: onDismiss,
                           action: onAction)
        case .milestone(let day):
            HomeNoticeCard(systemImage: "heart.circle.fill",
                           title: "\(day.title) today 💛",
                           message: "A day to mark, you and \(partnerName). Your count is waiting.",
                           actionTitle: "See it",
                           dismissTitle: "Not now",
                           onDismiss: onDismiss,
                           action: onAction)
        case .specialDay(let day) where day.isBirthday:
            HomeNoticeCard(systemImage: "gift",
                           title: "It's \(partnerName)'s birthday 🎂",
                           message: "Send a cake: they blow out the candles, then your words appear.",
                           actionTitle: "Send a birthday cake",
                           dismissTitle: "Not now",
                           onDismiss: onDismiss,
                           action: onAction)
        case .specialDay(let day):
            HomeNoticeCard(systemImage: "heart.circle",
                           title: "\(day.title)",
                           message: "\(day.date). A day to mark, you and \(partnerName).",
                           dismissTitle: "OK",
                           onDismiss: onDismiss)
        case .widgetTip:
            HomeNoticeCard(systemImage: "lock.iphone",
                           title: "Put \(partnerName) on your Lock Screen",
                           message: "Touch and hold your Lock Screen, tap Customize, then the Lock Screen, and add \(AppConfig.appName) to the widget row: their status, and a heart to send them, without unlocking.",
                           actionTitle: "Got it",
                           action: onAction)
        case .recap(let period):
            HomeNoticeCard(systemImage: "film.stack",
                           title: recapTitle(period),
                           message: "A short video of the photos, drawings and statuses you and \(partnerName) shared, made on this iPhone. Watch it, save it or share it.",
                           actionTitle: "Watch…",
                           dismissTitle: "Not now",
                           onDismiss: onDismiss,
                           action: onAction)
        case .dateTurns(let on):
            if on {
                HomeNoticeCard(systemImage: "calendar",
                               title: "\(partnerName) started date turns",
                               message: LocalizedStringKey(dateTurnsPlan ?? String(localized: "You take turns planning a date. Either of you can change how often, or turn them off, in Settings.")),
                               actionTitle: "See settings",
                               dismissTitle: "OK",
                               onDismiss: onDismiss,
                               action: onAction)
            } else {
                HomeNoticeCard(systemImage: "calendar",
                               title: "\(partnerName) turned off date turns",
                               message: "Your turns and history are kept. Either of you can turn them back on in Settings.",
                               actionTitle: "See settings",
                               dismissTitle: "OK",
                               onDismiss: onDismiss,
                               action: onAction)
            }
        case .jar(let count):
            HomeNoticeCard(systemImage: "envelope",
                           icon: AnyView(JarGlyph().frame(width: 21, height: 21)),
                           title: count == 1 ? "A new note in your jar" : "\(count) new notes in your jar",
                           message: count == 1 ? "From \(partnerName). It'll keep until you want it."
                                               : "From \(partnerName). They'll keep until you want one.",
                           actionTitle: "Open the jar",
                           dismissTitle: "Later",
                           onDismiss: onDismiss,
                           action: onAction)
        case .partnerNewer:
            HomeNoticeCard(systemImage: "arrow.down.app",
                           title: "\(partnerName) is using something newer",
                           message: "Update \(AppConfig.appName) to see it.",
                           dismissTitle: "OK",
                           onDismiss: onDismiss)
        }
    }

    private func recapTitle(_ period: RecapPlan.Period) -> LocalizedStringKey {
        switch period {
        case .year(let year): "Your \(String(year)) together"
        case .lastTwelveMonths: "Your year together"
        }
    }

    private func notificationsTitle(_ problem: NotificationsNotice) -> LocalizedStringKey {
        switch problem {
        case .off: "Notifications are off"
        case .bannersOff: "Banners are off"
        case .focusBlocked: "Runs of hearts wait out your Focus"
        }
    }

    private func notificationsMessage(_ problem: NotificationsNotice) -> LocalizedStringKey {
        switch problem {
        case .off: "You won't know when \(partnerName) sends a heart, a status or a moment until you open the app. Turn notifications on for \(AppConfig.appName) in Settings."
        case .bannersOff: "\(partnerName)'s hearts and moments arrive silently in Notification Center. Turn on banners for \(AppConfig.appName) in Settings."
        case .focusBlocked: "Time Sensitive notifications are off for \(AppConfig.appName), so even three hearts in a row from \(partnerName) wait until a Focus ends."
        }
    }
}

/// One notice's card: a title, the words, an action and maybe a dismissal.
private struct HomeNoticeCard: View {
    let systemImage: String
    /// Drawn instead of the symbol: the jar has none.
    var icon: AnyView?
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var actionTitle: LocalizedStringKey?
    var dismissTitle: LocalizedStringKey?
    /// Orange for a warning, crimson otherwise — each in its AA-safe shade.
    var urgent = false
    /// The action is running (the close handshake takes seconds): not tappable again.
    var busy = false
    /// Work is under way that the card only reports: a spinner, no buttons.
    var inProgress = false
    var onDismiss: () -> Void = {}
    var action: () -> Void = {}

    private var tint: Color { urgent ? Theme.warmText : Theme.accentText }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label { Text(title) } icon: { icon ?? AnyView(Image(systemName: systemImage)) }
                    .font(Theme.rounded(16, .semibold))
                    .foregroundStyle(tint)
                    .accessibilityAddTraits(.isHeader)
                if inProgress {
                    Spacer(minLength: 0)
                    ProgressView()
                }
            }
            // A plain colour, not the hierarchical `.primary`, which turns vibrant
            // (and under 4.5:1) on the card's material.
            Text(message)
                .font(Theme.rounded(14))
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home.notice.message")
            HStack(spacing: 20) {
                if let actionTitle {
                    Button(action: action) {
                        HStack(spacing: 6) {
                            Text(actionTitle)
                            if busy { ProgressView().controlSize(.small) }
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .font(Theme.rounded(15, .semibold))
                    .foregroundStyle(tint)
                    .disabled(busy)
                    .accessibilityIdentifier("home.notice.action")
                }
                if let dismissTitle {
                    Button(action: onDismiss) {
                        Text(dismissTitle)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .font(Theme.rounded(15))
                    .foregroundStyle(Theme.mutedText)
                    .disabled(busy)
                    .accessibilityIdentifier("home.notice.dismiss")
                }
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
        .accessibilityElement(children: .contain)
    }
}
