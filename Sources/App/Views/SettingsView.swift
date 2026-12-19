import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    /// `nil` until asked: read as allowed meanwhile, so opening Settings doesn't
    /// flash the "off" rows at someone who allowed them.
    @State private var notificationStatus: UNAuthorizationStatus?
    /// Edited locally, committed once on submit or dismiss: bound to the model,
    /// clearing the field mid-edit swapped the screen under this sheet for onboarding.
    @State private var draftName = ""
    @State private var confirmingUnlink = false
    @State private var confirmingWipe = false
    @State private var confirmingBlock = false
    @State private var confirmingReopen = false
    /// Set when the iCloud side of an unlink failed, so a local-only reset can
    /// be offered explicitly rather than silently taken.
    @State private var offeringLocalOnly: Ending?
    /// Why the cloud unlink failed, shown inside the local-only dialog — an
    /// alert and a dialog presented in the same turn lose one of them.
    @State private var localOnlyReason: String?
    /// Outcome of a successful archive, for the alert saying where it went.
    @State private var archiveSummary: ArchiveSummary?
    /// An incomplete archive's summary, held behind its share sheet.
    @State private var summaryAfterShare: ArchiveSummary?
    /// An unlink/wipe waiting behind a device-only archive's share sheet;
    /// re-offered once that sheet closes instead of being silently dropped.
    @State private var pendingEndingAfterShare: Ending?
    /// The last word before an ending the archive couldn't make plain: it was
    /// only shared from this iPhone, or some moments have no file left to save.
    @State private var confirmingEndingAfterShare: Ending?
    @State private var endingCheck = ""
    /// Taps on the Version row: enough of them reveal diagnostics in Release
    /// builds — support needs the report from real installs, not just Debug ones.
    @State private var versionTapCount = 0
    private static let diagnosticsTaps = 7
    /// A dialog raised mid-presentation is dropped: wait out the sheet's own.
    private static let sheetSettleDelay: Duration = .milliseconds(400)
    @State private var editingOurDate = false
    /// What "Clear downloaded media" would free; `nil` before it's measured or
    /// when the history can't be read (`mediaMeasured` tells which).
    @State private var downloadedBytes: Int?
    @State private var mediaMeasured = false
    @State private var confirmingClearMedia = false
    @State private var clearingMedia = false

    var body: some View {
        @Bindable var model = model
        @Bindable var archive = model.archive
        let partnerName = model.partnerName

        NavigationStack {
            // Everyday first, danger last: Block, Unlink and Delete are the only red
            // rows, and each confirmation carries the full consequences. One page,
            // so every dialog below keeps its host.
            Form {
                Section {
                    LabeledContent("Your name") {
                        TextField("Your name", text: $draftName)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)
                            .onSubmit { commitName() }
                    }
                } header: {
                    SettingsHeader("You")
                } footer: {
                    SettingsFooter("Your name is what \(partnerName) sees on everything you send.")
                }

                Section {
                    if model.isPaired {
                        Toggle("Read receipts", isOn: $model.readReceiptsEnabled)
                    }
                    if model.canEditAnniversary {
                        ourDateRow
                    } else if model.isPaired {
                        partnersDateRow
                    }
                    if model.isPaired {
                        Toggle("Milestone reminders", isOn: $model.milestoneRemindersEnabled)
                        NavigationLink {
                            DateTurnsSettingsView()
                        } label: {
                            LabeledContent("Date turns",
                                           value: DateTurnText.settingsValue(model.dateTurnState, partnerName: partnerName))
                        }
                    }
                    NavigationLink("Lock Screen widget") {
                        LockScreenWidgetHelp(partnerName: partnerName)
                    }
                } header: {
                    SettingsHeader("Together")
                } footer: {
                    SettingsFooter {
                        if model.isPaired {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Read receipts show \(partnerName) when you've looked, and you theirs, while you both have them on. Milestone reminders send a note on the morning of each one — a month, a year — that only says there's something to celebrate.")
                                if !model.canEditAnniversary {
                                    Text("Only \(partnerName), who sent the invite, can set your date.")
                                }
                                if model.anniversary != nil {
                                    Text("Hold \(AppConfig.appName) at the top of Home to see your count.")
                                }
                            }
                        }
                    }
                }

                if model.isPaired {
                    notificationsSection
                }

                if model.role == .owner {
                    inviteSection
                }

                if model.archive.hasMemories || model.isPaired {
                    Section {
                        if model.archive.hasMemories {
                            Button {
                                Task { await saveMemories(then: nil) }
                            } label: {
                                HStack {
                                    Label("Save memories to iCloud…", systemImage: "square.and.arrow.down")
                                    Spacer(minLength: 12)
                                    if let progress = model.archive.progress {
                                        ProgressView(value: progress)
                                            .progressViewStyle(.circular)
                                            .controlSize(.small)
                                        Text("\(Int(progress * 100))%")
                                            .font(Theme.rounded(13))
                                            .foregroundStyle(Theme.mutedText)
                                            .monospacedDigit()
                                    }
                                }
                            }
                            // Primary, not accent: a Form tints buttons, and crimson read as destructive.
                            .tint(.primary)
                            .disabled(!model.archive.canArchive || clearingMedia)
                            if model.archive.progress != nil {
                                Button("Cancel saving memories") { model.archive.cancel() }
                                    .tint(.primary)
                            }
                        }
                        if model.hasRecap(for: .year(RecapPlan.reviewYear())) {
                            let year = RecapPlan.reviewYear()
                            NavigationLink {
                                RecapView(period: .year(year))
                            } label: {
                                Label("Your \(String(year)) in review", systemImage: "film.stack")
                            }
                        }
                        if model.isPaired {
                            NavigationLink {
                                FreshStartView()
                            } label: {
                                LabeledContent("Fresh start", value: freshStartSummary)
                            }
                        }
                    } header: {
                        SettingsHeader("Memories")
                    } footer: {
                        SettingsFooter(memoriesFooter)
                    }
                }

                if model.archive.hasMemories {
                    storageSection
                }

                // Apple's rating box shows only now and then (`ReviewPromptPolicy`); this always works.
                Section {
                    Link(destination: AppConfig.writeReviewURL) {
                        Label("Rate \(AppConfig.appName)", systemImage: "star")
                    }
                    .tint(.primary)
                }

                Section {
                    Toggle("Hide strong language", isOn: $model.contentFilterEnabled)
                    if let url = Report.mailURL(subject: "\(AppConfig.appName) report", body: "") {
                        Link(destination: url) {
                            Label("Report a problem", systemImage: "flag")
                        }
                        .tint(.primary)
                    }
                    NavigationLink("Terms of Use") {
                        TermsView(readOnly: true)
                    }
                    if model.isPaired {
                        Button("Block \(partnerName)…", role: .destructive) {
                            confirmingBlock = true
                        }
                    }
                } header: {
                    SettingsHeader("Safety")
                } footer: {
                    SettingsFooter(safetyFooter)
                }

                Section {
                    Button(unlinkLabel, role: .destructive) {
                        confirmingUnlink = true
                    }
                    Button("Delete everything and start over", role: .destructive) {
                        confirmingWipe = true
                    }
                } header: {
                    SettingsHeader("Ending the link")
                } footer: {
                    SettingsFooter("Each asks first, and says exactly what goes.")
                }

                Section {
                    LabeledContent("Version", value: versionString)
                        .contentShape(Rectangle())
                        .onTapGesture { versionTapCount += 1 }
                        // Repeated taps are no way in under VoiceOver or Voice Control.
                        .accessibilityAction(named: Text("Show diagnostics")) { versionTapCount = Self.diagnosticsTaps }
                    if showsDiagnostics {
                        NavigationLink("Diagnostics") {
                            DiagnosticsView()
                        }
                    }
                } footer: {
                    SettingsFooter("Your shared space lives in the iCloud of whoever sent the invite. Statuses, captions and names are end-to-end encrypted; photos, drawings and voice memos are encrypted by iCloud, and end-to-end too with Advanced Data Protection.")
                }
            }
            .scrollContentBackground(.hidden)
            .topBarBacking()
            .background(Theme.Background())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $editingOurDate) {
                AnniversaryEditorView(mode: .edit)
            }
            .task { notificationStatus = await NotificationManager.authorizationStatus() }
            // Re-check when the user returns from the Settings app.
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { notificationStatus = await NotificationManager.authorizationStatus() }
            }
            .onAppear { draftName = model.myDisplayName }
            // Home's partner-left notice: straight to the dialog that saves and unlinks.
            .task {
                guard model.unlinkRequested else { return }
                model.unlinkRequested = false
                try? await Task.sleep(for: Self.sheetSettleDelay)
                confirmingUnlink = true
            }
            // Leaving the sheet commits whatever edit was in progress.
            .onDisappear { commitName() }
            // At the Form: RootView's copy sits under this sheet, and Home presents it without one.
            .presentsModelErrors()
            // The cached link can be closed from another device — confirm it
            // against CloudKit rather than trusting the cached copy.
            .task { await model.invite.refreshURL() }
            // Here, not on the invite section: presentations inside a Form's rows don't reliably show.
            .modifier(InviteDialogs(confirmingReopen: $confirmingReopen))
            .confirmationDialog(unlinkTitle,
                                isPresented: $confirmingUnlink,
                                titleVisibility: .visible) {
                if model.archive.hasMemories {
                    Button("Save memories, then unlink") {
                        Task { await saveMemories(then: .unlink) }
                    }
                }
                Button("Unlink", role: .destructive) {
                    Task { await end(.unlink) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(unlinkFooter)
            }
            .confirmationDialog("Block \(partnerName)?",
                                isPresented: $confirmingBlock,
                                titleVisibility: .visible) {
                Button("Block and report", role: .destructive) {
                    Task {
                        await model.block()
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Everything \(partnerName) sent is removed from this iPhone immediately, the link ends, their invites are refused from now on, and an email to us opens so you can tell us why. There is no undo.")
            }
            .confirmationDialog("Delete everything and start over?",
                                isPresented: $confirmingWipe,
                                titleVisibility: .visible) {
                if model.archive.hasMemories {
                    Button("Save memories, then delete") {
                        Task { await saveMemories(then: .wipe) }
                    }
                }
                Button("Delete everything", role: .destructive) {
                    Task { await end(.wipe) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(wipeFooter)
            }
            .confirmationDialog("Couldn't reach iCloud",
                                isPresented: $offeringLocalOnly.isPresent(),
                                titleVisibility: .visible) {
                Button("Remove from this iPhone only", role: .destructive) {
                    let ending = offeringLocalOnly ?? .unlink
                    offeringLocalOnly = nil
                    model.forceLocalReset(startingOver: ending == .wipe)
                    dismiss()
                }
                Button("Cancel", role: .cancel) { offeringLocalOnly = nil }
            } message: {
                Text((localOnlyReason.map { $0 + "\n\n" } ?? "")
                     + String(localized: "Nothing was deleted from iCloud, so what you've shared is still in \(partnerName)'s copy. You can clear this iPhone now and try again from a better connection, or cancel and wait."))
            }
            // Only reachable when iCloud Drive wasn't available; nothing has
            // been deleted yet, so dismissing this can't lose the archive.
            .sheet(isPresented: $archive.toShare.isPresent(),
                   onDismiss: {
                       model.archive.toShare = nil
                       if let summary = summaryAfterShare {
                           summaryAfterShare = nil
                           archiveSummary = summary
                       }
                       if let pending = pendingEndingAfterShare {
                           pendingEndingAfterShare = nil
                           confirmingEndingAfterShare = pending
                       }
                   }) {
                if let url = model.archive.toShare {
                    ShareSheet(url: url)
                }
            }
            .confirmationDialog(
                confirmingEndingAfterShare == .wipe
                    ? "Delete everything and start over?"
                    : unlinkTitle,
                isPresented: $confirmingEndingAfterShare.isPresent(),
                titleVisibility: .visible
            ) {
                Button(confirmingEndingAfterShare == .wipe ? "Delete everything" : "Unlink",
                       role: .destructive) {
                    let ending = confirmingEndingAfterShare ?? .unlink
                    confirmingEndingAfterShare = nil
                    Task { await end(ending) }
                }
                Button("Not now", role: .cancel) { confirmingEndingAfterShare = nil }
            } message: {
                Text(endingCheck)
            }
            .confirmationDialog("Clear downloaded media?",
                                isPresented: $confirmingClearMedia,
                                titleVisibility: .visible) {
                Button("Clear \(downloadedBytes.map(Self.byteCount) ?? "")") {
                    Task { await clearMedia() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Photos, drawings and voice memos stay in iCloud and download again when you open them, which needs a connection. The newest few, and anything not sent yet, stay on this iPhone.")
            }
            // An archive fetches media back, so the figure moves when one ends.
            .task(id: model.archive.progress == nil) { await measureMedia() }
            .alert("Memories saved", isPresented: $archiveSummary.isPresent()) {
                Button("OK", role: .cancel) { archiveSummary = nil }
            } message: {
                Text(archiveSummary?.text ?? "")
            }
        }
    }

    private var storageSection: some View {
        Section {
            LabeledContent("Downloaded photos and memos") {
                if let downloadedBytes {
                    Text(Self.byteCount(downloadedBytes))
                } else if mediaMeasured {
                    Text("Unavailable")
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            Button {
                confirmingClearMedia = true
            } label: {
                HStack {
                    Text("Clear downloaded media…")
                    if clearingMedia {
                        Spacer(minLength: 12)
                        ProgressView().controlSize(.small)
                    }
                }
            }
            // Primary, not accent: nothing here is lost, and crimson reads as destructive.
            .tint(.primary)
            .disabled(clearingMedia || (downloadedBytes ?? 0) == 0 || !model.canClearDownloadedMedia)
        } header: {
            SettingsHeader("Storage")
        } footer: {
            SettingsFooter("Older photos, drawings and voice memos download again from iCloud when you open them. Nothing is removed from iCloud.")
        }
    }

    private func measureMedia() async {
        downloadedBytes = await model.downloadedMediaSize()
        mediaMeasured = true
    }

    private func clearMedia() async {
        clearingMedia = true
        if let freed = await model.clearDownloadedMedia() {
            AccessibilityNotification.Announcement(String(localized: "Cleared \(Self.byteCount(freed))")).post()
        }
        await measureMedia()
        clearingMedia = false
    }

    private static func byteCount(_ bytes: Int) -> String {
        Int64(bytes).formatted(.byteCount(style: .file))
    }

    /// Per kind, this phone only: a push can be made quieter, never dropped, so
    /// the quietest choice still files it in Notification Centre.
    @ViewBuilder
    private var notificationsSection: some View {
        @Bindable var model = model
        Section {
            // Permission first, the per-kind levels under it: they mean nothing while it's off.
            LabeledContent("Allowed") {
                Text(notificationLabel)
                    .foregroundStyle(Theme.mutedText)
            }
            if notificationStatus == .denied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            } else if notificationStatus == .notDetermined {
                // The system prompt was never shown (or was dismissed
                // by a relaunch); "Not set" alone was a dead end.
                Button("Turn on") {
                    Task {
                        await NotificationManager.requestAuthorizationIfNeeded()
                        notificationStatus = await NotificationManager.authorizationStatus()
                    }
                }
            }
            Group {
                levelPicker("Statuses", level: $model.notificationPreferences.statuses)
                levelPicker("Hearts", level: $model.notificationPreferences.hearts)
                levelPicker("Photos and doodles", level: $model.notificationPreferences.pictures)
                levelPicker("Voice memos", level: $model.notificationPreferences.voiceMemos)
                levelPicker("Date turns", level: $model.notificationPreferences.dateTurns)
            }
            .disabled(!notificationsAllowed)
        } header: {
            SettingsHeader("Notifications")
        } footer: {
            if notificationsAllowed {
                SettingsFooter("Silent shows the banner without a sound. List only goes straight to Notification Centre without lighting up the screen. Only this iPhone changes — \(model.partnerName) isn't told.")
            } else {
                SettingsFooter("Turn notifications on to choose how each kind arrives.")
            }
        }
    }

    private func levelPicker(_ title: LocalizedStringKey,
                             level: Binding<NotificationPreferences.Level>) -> some View {
        Picker(title, selection: level) {
            Text("Sound").tag(NotificationPreferences.Level.sound)
            Text("Silent").tag(NotificationPreferences.Level.silent)
            Text("List only").tag(NotificationPreferences.Level.list)
        }
    }

    /// Owner's invite link, kept reachable here because RootView replaces the
    /// screen that created it.
    private var inviteSection: some View {
        Section {
            if model.invite.isClosed {
                LabeledContent("Status", value: String(localized: "Closed"))
                // Still worth sharing: the closed link re-admits the existing
                // partner on a new phone, and admits nobody else.
                if let url = model.invite.url {
                    InviteShareLink(url: url) {
                        Label("Share link", systemImage: "square.and.arrow.up")
                    }
                    CopyLinkButton(url: url, prominent: false)
                }
                // The way back if a close strands the partner (`inviteLeftClosed`).
                Button("Reopen the invite link") { confirmingReopen = true }
                    .disabled(model.invite.isChanging)
            } else {
                // Absent only until `InviteLinkModel.refreshURL()` returns — a loading
                // state, not an empty one.
                if let url = model.invite.url {
                    InviteLinkText(url: url)
                    InviteShareLink(url: url) {
                        Label("Share link", systemImage: "square.and.arrow.up")
                    }
                    CopyLinkButton(url: url, prominent: false)
                } else if model.invite.isUnavailable {
                    // No share on the server — say so rather than spin, without
                    // claiming it was closed (nothing here means the partner joined).
                    LabeledContent("Status", value: String(localized: "Unavailable"))
                } else {
                    LabeledContent("Status") {
                        ProgressView().controlSize(.small)
                    }
                }
                // Not red: it asks first (re-seating the partner), and it reopens.
                Button("Close the invite link") {
                    Task { await model.invite.close() }
                }
                .foregroundStyle(Theme.accentText)
                .disabled(model.invite.isChanging)
            }
        } header: {
            SettingsHeader("Invite link")
        } footer: {
            SettingsFooter(inviteFooter)
        }
    }

    /// The link does *not* close itself once the partner joins (invariant 9),
    /// so the copy says what actually happens in each state.
    private var inviteFooter: String {
        if model.invite.isClosed {
            return String(localized: "Closed. Nobody new can use the link you sent, even if it was forwarded or screenshotted. If \(model.partnerNameInSentence) is already in, it still re-admits them on a new phone.")
        }
        // `theirs` is only a hint that they're in (they may have joined and not
        // posted yet), so neither branch claims to know for certain.
        if model.snapshot.theirs != nil {
            return String(localized: "\(model.partnerName) is in, and the link still admits anyone holding it. Closing it re-seats them privately — have them ready to tap the link once more.")
        }
        return String(localized: "Anyone holding the link can join. If \(model.partnerNameInSentence) hasn't joined yet, closing it simply shuts it; once they're in, closing asks them to tap the link once more.")
    }

    private var safetyFooter: String {
        String(localized: "Long-press a status, or open the menu on anything sent to you, to report it. Reporting and blocking open an email to \(AppConfig.supportEmail) for you to send; we respond within 24 hours.")
    }

    private var memoriesFooter: String {
        String(localized: "Saving copies everything into iCloud Drive as ordinary files. A fresh start clears your shared history from both iPhones once you both agree.")
    }

    private var versionString: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private var showsDiagnostics: Bool {
        #if DEBUG
        true
        #else
        versionTapCount >= Self.diagnosticsTaps
        #endif
    }

    /// The owner's date, in plain sight: the secret is the count, not the date.
    private var ourDateRow: some View {
        Button {
            editingOurDate = true
        } label: {
            LabeledContent("Our date") {
                if let anniversary = model.anniversary {
                    Self.dateText(anniversary)
                } else {
                    Text("Not set")
                }
            }
        }
        .tint(.primary)
    }

    /// The partner who joined sees the date, or asks for it: only the owner sets it.
    @ViewBuilder
    private var partnersDateRow: some View {
        if let anniversary = model.anniversary {
            LabeledContent("Our date") { Self.dateText(anniversary) }
        } else if model.anniversaryRequestedAt != nil {
            LabeledContent("Our date") { Text("Asked \(model.partnerName)") }
        } else {
            Button("Ask \(model.partnerName) to set our date") {
                Task { await model.requestAnniversary() }
            }
            .tint(.primary)
        }
    }

    private static func dateText(_ anniversary: Anniversary) -> Text {
        Text(anniversary.startsAt,
             format: Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: anniversary.timeZone))
    }

    private var freshStartSummary: String {
        switch model.freshStartPhase {
        case .idle: return ""
        case .asked: return String(localized: "Asked")
        case .theyAsked: return String(localized: "\(model.partnerName) asked")
        case .agreed: return String(localized: "Agreed")
        case .starting, .clearing: return String(localized: "Clearing")
        case .waitingForPartner: return String(localized: "Your side is done")
        }
    }

    private struct ArchiveSummary: Identifiable {
        let id = UUID()
        let text: String
    }


    /// A blank name never commits ("" means "no name" and would swap the screen
    /// under this sheet for onboarding). `model.hasName` gates it because a wipe
    /// dismisses this sheet — `onDisappear` would write the stale draft back
    /// onto a model that just deliberately forgot it.
    private func commitName() {
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard model.hasName, !trimmed.isEmpty, trimmed != model.myDisplayName else { return }
        model.myDisplayName = trimmed
    }

    /// Archives first, and deletes only if the archive is complete and reached
    /// iCloud Drive. A device-only archive shows the share sheet, holding the
    /// ending until that sheet closes — see `pendingEndingAfterShare`.
    private func saveMemories(then ending: Ending?) async {
        guard let outcome = await model.archive.archive() else { return }
        let plan = EndingPlan(outcome, ending: ending != nil)
        endingCheck = plan.check
        switch plan.step {
        case .report:
            archiveSummary = ArchiveSummary(text: outcome.summary)
        case .refuse:
            let summary = ArchiveSummary(text: outcome.summary + " "
                + String(localized: "Nothing was unlinked, because the archive isn't complete."))
            // A device-only archive's share sheet is already up; one presentation at a time.
            if plan.sharesFirst { summaryAfterShare = summary } else { archiveSummary = summary }
        case .confirm:
            // `model.archive.toShare` brings up a device-only archive's share sheet first.
            if plan.sharesFirst { pendingEndingAfterShare = ending } else { confirmingEndingAfterShare = ending }
        case .end:
            if let ending { await end(ending) }
        case .none:
            break
        }
    }

    /// Which of the two endings a dialog is confirming.
    private enum Ending {
        case unlink
        case wipe
    }

    private var unlinkLabel: String {
        String(localized: "Unlink from \(model.partnerName)")
    }

    private var unlinkTitle: String {
        String(localized: "Unlink from \(model.partnerName)?")
    }

    /// The two roles genuinely differ — the owner holds the shared space, the
    /// other person is a guest in it — so each hears exactly what leaves and stays.
    private var unlinkFooter: String {
        if model.role == .owner, model.partnerHasLeft {
            return String(localized: "\(model.partnerName) has already left. Deletes the shared space from your iCloud, with everything you sent. Your name stays on this iPhone, so you can send a new invite link.")
        }
        if model.role == .owner {
            return String(localized: "Deletes the shared space from your iCloud: both your statuses, and every photo, drawing and voice memo either of you sent. \(model.partnerName)'s app unlinks itself within a few minutes of next opening. Your name stays on this iPhone, so you can pair again.")
        }
        return String(localized: "Deletes everything you sent — your status, your photos, drawings and voice memos — out of the shared space, then leaves it. Anything \(model.partnerName) sent stays in their own iCloud, which is theirs to delete. Your name stays on this iPhone, so you can pair again.")
    }

    private var wipeFooter: String {
        String(localized: "Does everything unlinking does, and also forgets your name and clears every photo, drawing and voice memo held on this iPhone. \(AppConfig.appName) starts as it did the day you installed it. There is no undo.")
    }

    /// Try the cloud; only claim it's done when it is.
    private func end(_ ending: Ending) async {
        // A dialog dropped last time would leave this set, and an equal value never presents.
        offeringLocalOnly = nil
        if await model.unlink(startingOver: ending == .wipe) {
            dismiss()
        } else {
            // Move the reason into the dialog rather than racing it with the alert.
            localOnlyReason = model.errorMessage
            model.errorMessage = nil
            // An offline failure lands while the Unlink dialog is still closing.
            try? await Task.sleep(for: Self.sheetSettleDelay)
            offeringLocalOnly = ending
        }
    }

    private var notificationsAllowed: Bool {
        guard let notificationStatus else { return true }
        return [.authorized, .provisional, .ephemeral].contains(notificationStatus)
    }

    private var notificationLabel: String {
        switch notificationStatus {
        case nil: return ""
        case .authorized, .provisional, .ephemeral: return String(localized: "On")
        case .denied: return String(localized: "Off")
        default: return String(localized: "Not set")
        }
    }
}

#if DEBUG
#Preview("Settings") {
    SettingsView()
        .environment(AppModel.previewModel())
        .tint(Theme.accent)
}
#endif

/// The invite section's confirmations and result, hosted at the Form level.
/// Separate modifiers and properties throughout this file: inline in `body`
/// they timed out the type-checker.
private struct InviteDialogs: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var confirmingReopen: Bool

    func body(content: Content) -> some View {
        @Bindable var invite = model.invite

        content
            .closeInviteLinkDialog(isPresented: $invite.confirmingReseat)
            .confirmationDialog("Reopen the invite link?",
                                isPresented: $confirmingReopen,
                                titleVisibility: .visible) {
                Button("Reopen") { Task { await model.invite.reopen() } }
                Button("Not now", role: .cancel) {}
            } message: {
                Text("Anyone who has the link will be able to join again. Reopen it if \(model.partnerNameInSentence) can't get back in.")
            }
            .alert("Invite link", isPresented: $invite.notice.isPresent()) {
                Button("OK", role: .cancel) { model.invite.notice = nil }
            } message: {
                Text(model.invite.notice ?? "")
            }
    }
}

/// The close-and-re-seat confirmation (invariant 9), from Settings' row and
/// from Home's prompt alike.
private struct CloseInviteLinkDialog: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Close the invite link?",
                                isPresented: $isPresented,
                                titleVisibility: .visible) {
                Button("Close and re-seat \(model.partnerName)", role: .destructive) {
                    Task { await model.invite.closeReseatingPartner() }
                }
                Button("Not now", role: .cancel) {}
            } message: {
                Text("\(model.partnerName) joined through this link, so closing it briefly takes them off your shared space and re-adds them privately. Have them ready: they tap the invite link once more to get back in. If anything fails, the app tries to reopen the link and tells you how it went.")
            }
    }
}

extension View {
    func closeInviteLinkDialog(isPresented: Binding<Bool>) -> some View {
        modifier(CloseInviteLinkDialog(isPresented: isPresented))
    }
}

/// A section head: muted for AA on the backdrop, and named for the UI audit.
struct SettingsHeader: View {
    private let title: Text

    init(_ title: LocalizedStringKey) { self.title = Text(title) }
    init(verbatim title: String) { self.title = Text(verbatim: title) }

    var body: some View {
        title
            .foregroundStyle(Theme.mutedText)
            .accessibilityIdentifier("settings.section.header")
    }
}

/// A section footer: the system footer grey is ~3.6:1 on the cream backdrop.
private struct SettingsFooter<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content.foregroundStyle(Theme.mutedText)
    }
}

extension SettingsFooter where Content == Text {
    init(_ key: LocalizedStringKey) { self.init { Text(key) } }
    init<S: StringProtocol>(_ text: S) { self.init { Text(text) } }
}

/// The Lock Screen widget's how-to, a page of its own.
private struct LockScreenWidgetHelp: View {
    let partnerName: String

    var body: some View {
        ZStack {
            Theme.Background()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    step(1, "Touch and hold your Lock Screen.")
                    step(2, "Tap Customize, then the Lock Screen.")
                    step(3, "Tap the widget row and add \(AppConfig.appName).")
                    Text("\(partnerName)'s status, and a heart to send them, without unlocking.")
                        .font(Theme.rounded(15))
                        .foregroundStyle(Theme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }
                .padding(20)
                .containerRelativeFrame(.horizontal)
            }
        }
        .navigationTitle("Lock Screen widget")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Text("\(number)")
                .font(Theme.rounded(16, .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Theme.accent, in: Circle())
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.rounded(17))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .card(padding: 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Step \(number): ") + Text(text))
    }
}
