import SwiftUI

/// Settings → Together → Date turns. Off, the rows are a draft that Start
/// confirms; on, each change goes out at once (either partner may edit).
struct DateTurnsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var draft: DateTurnSettings?
    @State private var confirmingStart = false
    @State private var confirmingOff: OffSource?
    @State private var customFor: Rhythm.Role?
    @State private var failure: String?

    private enum Choice: Hashable { case off, rhythm(Rhythm), custom }
    /// Which control asked: each dialog sits on what opened it, as iOS 26 points its popover there.
    private enum OffSource: Hashable { case button, rhythm(Rhythm.Role) }

    private static let datePresets: [Rhythm] = [.weekly, .fortnightly, Rhythm(every: 3, unit: .week), .twiceAMonth, .monthly]
    private static let fancyPresets: [Rhythm] = [.monthly, .twiceAMonth, Rhythm(every: 2, unit: .month), Rhythm(every: 3, unit: .month)]

    var body: some View {
        let state = model.dateTurnState
        let partnerName = model.partnerName
        let settings = draft ?? Self.initial(state)
        let isOn = state.map { $0.phase != .off } ?? false
        let editable = model.canEditDateTurns
        // Once a turn has closed the order is kept; the week can still move for a restart.
        let orderLocked = state?.startLocked == true
        let weekLocked = isOn && orderLocked
        let nextHolder = orderLocked ? state?.nextHolder : nil

        Form {
            if state?.phase == .waiting {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Waiting for \(partnerName)'s iPhone").fontWeight(.semibold)
                            Text("\(partnerName) may need to update \(AppConfig.appName)")
                                .font(.subheadline)
                                .foregroundStyle(Theme.mutedText)
                        }
                    } icon: {
                        Image(systemName: "iphone").foregroundStyle(Theme.warmText)
                    }
                } footer: {
                    footer("Date turns are on, but turns won't start until \(partnerName)'s iPhone has them. Nothing to do on your side: they start by themselves once it does.")
                }
            }

            Section {
                rhythmPicker(.dates, current: settings.dates, presets: Self.datePresets, settings: settings)
            } header: {
                SettingsHeader("Dates")
            } footer: {
                footer(state?.newerSettings == true
                       ? "\(partnerName) changed date turns in a newer version — update \(AppConfig.appName) to see the change."
                       : "Whoever's turn it is hears on Monday at noon. The turn passes once they've planned one.")
            }

            Section {
                rhythmPicker(.fancy, current: settings.fancy, presets: Self.fancyPresets, settings: settings)
            } header: {
                SettingsHeader("Fancy dates")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    footer("Whoever plans a date can say it's the fancy one. Near the end of the month, if there hasn't been one, whoever's turn it is hears about it.")
                    if AppModel.fancyOutpacesTurns(dates: settings.dates, fancy: settings.fancy, startsWeek: settings.startsWeek) {
                        footer("That's more fancy dates than there are turns, so every date would be a fancy one.")
                    }
                }
            }

            Section {
                // Locked, it shows when turns began, however long ago; the floor is only for a new start.
                DatePicker("Week of", selection: weekBinding(settings),
                           in: (weekLocked ? Date.distantPast : Self.earliestStart)...,
                           displayedComponents: .date)
                    .disabled(weekLocked)
                Picker(nextHolder == nil || isOn ? "First turn" : "Next turn",
                       selection: firstTurnBinding(settings, shown: isOn ? nil : nextHolder)) {
                    if let role = model.role {
                        Text("Me").tag(role)
                        Text(verbatim: partnerName).tag(role.other)
                    }
                }
                .pickerStyle(.menu)
                .disabled(orderLocked)
            } header: {
                SettingsHeader("Starting")
            } footer: {
                if weekLocked {
                    footer("Who went first and when are set once a turn has passed.")
                } else if orderLocked {
                    footer("Turns carry on in the same order, from the week you choose.")
                }
            }

            Section {
                if isOn {
                    confirmsOff(Button(role: .destructive) { confirmingOff = .button } label: { rowLabel("Turn off date turns") },
                                from: .button)
                } else {
                    Button { confirmingStart = true } label: { rowLabel("Start date turns") }
                        .tint(.primary)
                        .disabled(settings.drivingRhythm == nil)
                        .confirmationDialog("Start date turns?", isPresented: $confirmingStart, titleVisibility: .visible) {
                            Button("Start date turns") {
                                Task { report(await model.startDateTurns(settings)) }
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text(startSummary(settings, partnerName: partnerName))
                        }
                }
            } footer: {
                footer(isOn ? "Turns it off for both of you. \(partnerName) is told."
                            : "Turns it on for both of you. \(partnerName) is told, and can change these or turn them off too.")
            }
        }
        .disabled(!editable)
        .scrollContentBackground(.hidden)
        .background(Theme.Background())
        .navigationTitle("Date turns")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $customFor) { role in
            RhythmEditor(role: role,
                         initial: (role == .dates ? settings.dates : settings.fancy) ?? .monthly) { rhythm in
                apply(role, rhythm, to: settings)
            }
        }
        .alert("Couldn't change date turns", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        // On, the copy in force is the truth; a draft only lives while it's off.
        .onChange(of: isOn) { _, on in if on { draft = nil } }
    }

    // MARK: - Rows

    private func rhythmPicker(_ role: Rhythm.Role, current: Rhythm?, presets: [Rhythm], settings: DateTurnSettings) -> some View {
        var options = presets.map(Choice.rhythm)
        if let current, !presets.contains(current) { options.append(.rhythm(current)) }
        let selection = Binding<Choice>(
            get: { current.map(Choice.rhythm) ?? .off },
            set: { choice in
                switch choice {
                case .off:
                    // The last rhythm off is date turns off: confirmed as such, both rhythms kept.
                    let other = role == .dates ? settings.fancy : settings.dates
                    if other == nil, model.dateTurnState?.isOn == true { confirmingOff = .rhythm(role) } else { apply(role, nil, to: settings) }
                case .rhythm(let rhythm): apply(role, rhythm, to: settings)
                case .custom: customFor = role
                }
            })
        let picker = Picker("How often", selection: selection) {
            ForEach(options, id: \.self) { option in
                if case .rhythm(let rhythm) = option { Text(DateTurnText.rhythm(rhythm)).tag(option) }
            }
            Text("Custom…").tag(Choice.custom)
            Text("Off").tag(Choice.off)
        }
        .pickerStyle(.menu)
        return confirmsOff(picker, from: .rhythm(role))
    }

    private func confirmsOff(_ content: some View, from source: OffSource) -> some View {
        content.confirmationDialog("Turn off date turns?",
                                   isPresented: Binding(get: { confirmingOff == source },
                                                        set: { if !$0 { confirmingOff = nil } }),
                                   titleVisibility: .visible) {
            Button("Turn off", role: .destructive) {
                Task { report(await model.setDateTurnsOn(false)) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("For both of you. \(model.partnerName) is told, and your settings and history are kept.")
        }
    }

    private func weekBinding(_ settings: DateTurnSettings) -> Binding<Date> {
        Binding(
            get: { settings.startsWeek.date(hour: 12, calendar: DatePlanPolicy.localCalendar) ?? Date() },
            set: { date in
                var changed = settings
                changed.startsWeek = Week.containing(date, calendar: DatePlanPolicy.localCalendar)
                commit(changed)
            })
    }

    private func firstTurnBinding(_ settings: DateTurnSettings, shown: PairRole?) -> Binding<PairRole> {
        Binding(get: { shown ?? settings.firstTurn },
                set: { role in
                    var changed = settings
                    changed.firstTurn = role
                    commit(changed)
                })
    }

    /// The whole row: the dialog's popover points at the label's middle.
    private func rowLabel(_ title: LocalizedStringKey) -> some View {
        Text(title).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
    }

    private func footer(_ text: LocalizedStringKey) -> some View {
        Text(text).foregroundStyle(Theme.mutedText)
    }

    // MARK: - Changes

    private func apply(_ role: Rhythm.Role, _ rhythm: Rhythm?, to settings: DateTurnSettings) {
        var changed = settings
        if role == .dates { changed.dates = rhythm } else { changed.fancy = rhythm }
        commit(changed)
    }

    /// Off: the draft. On: sent now.
    private func commit(_ settings: DateTurnSettings) {
        guard model.dateTurnState.map({ $0.phase != .off }) == true else {
            draft = settings
            return
        }
        Task { report(await model.updateDateTurnSettings(settings)) }
    }

    private func report(_ outcome: AppModel.DateTurnActionOutcome) {
        // Queued is fine: the outbox sends it when it can.
        if outcome == .refused { failure = outcome.failureMessage }
        if outcome != .refused { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

    // MARK: - Starting point

    private nonisolated static var thisWeek: Week { Week.containing(Date(), calendar: DatePlanPolicy.localCalendar) }
    private static var earliestStart: Date {
        thisWeek.date(hour: 0, calendar: DatePlanPolicy.localCalendar) ?? Date()
    }

    /// What was set before, else a date every week and a fancy one each month,
    /// me first, from next Monday. Off, a start that's passed moves to next Monday.
    nonisolated static func initial(_ state: DateTurnState?) -> DateTurnSettings {
        let me = state?.me ?? .owner
        let next = thisWeek.adding(weeks: 1)
        guard var held = state?.settings else {
            return DateTurnSettings(dates: .weekly, fancy: .monthly, firstTurn: me, startsWeek: next)
        }
        // Only a draft moves: while on, the start in force is shown and kept.
        if state?.isOn != true, held.startsWeek < thisWeek { held.startsWeek = next }
        return held
    }

    private func startSummary(_ settings: DateTurnSettings, partnerName: String) -> String {
        let state = model.dateTurnState
        return DateTurnText.plan(settings, me: model.role, partnerName: partnerName,
                                 firstHolder: state?.startLocked == true ? state?.nextHolder : nil) + " "
            + String(localized: "\(partnerName) is told, and can change these or turn them off.")
    }
}

extension Rhythm.Role: Identifiable {
    var id: Self { self }
}

/// "Custom…": times, every and weeks or months, within what the rhythm allows.
private struct RhythmEditor: View {
    let role: Rhythm.Role
    let onSave: (Rhythm) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rhythm: Rhythm

    init(role: Rhythm.Role, initial: Rhythm, onSave: @escaping (Rhythm) -> Void) {
        self.role = role
        self.onSave = onSave
        _rhythm = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Every", selection: $rhythm.unit) {
                        Text("Weeks").tag(Rhythm.Unit.week)
                        Text("Months").tag(Rhythm.Unit.month)
                    }
                    .pickerStyle(.segmented)
                    Stepper(value: $rhythm.every, in: rhythm.unit == .week ? 1...8 : 1...12) {
                        LabeledContent(rhythm.unit == .week ? "Weeks apart" : "Months apart", value: "\(rhythm.every)")
                    }
                    if !(role == .dates && rhythm.unit == .week) {
                        Stepper(value: $rhythm.times, in: 1...4) {
                            LabeledContent(role == .dates ? "Dates each time" : "Fancy dates each time", value: "\(rhythm.times)")
                        }
                    }
                } footer: {
                    Text(DateTurnText.rhythm(rhythm)).foregroundStyle(Theme.mutedText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.Background())
            .navigationTitle(role == .dates ? "Dates" : "Fancy dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(rhythm)
                        dismiss()
                    }
                    .disabled(!rhythm.isValid(as: role))
                }
            }
            // A week rhythm of dates is one a turn.
            .onChange(of: rhythm.unit) { _, unit in
                if role == .dates, unit == .week { rhythm.times = 1 }
                rhythm.every = min(rhythm.every, unit == .week ? 8 : 12)
            }
        }
        .presentationDetents([.medium])
    }
}
