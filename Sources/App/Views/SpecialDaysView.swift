import SwiftUI

/// Settings → Together → Special days: the together date (the owner's), both
/// birthdays, the days they named (either may change those) and this phone's reminders.
struct SpecialDaysView: View {
    @Environment(AppModel.self) private var model
    @State private var editingOurDate = false
    @State private var editing: SpecialDayDraft?
    /// A day was just added: the sheet's gone before the offer comes up.
    @State private var added = false
    @State private var offeringReminders = false

    var body: some View {
        @Bindable var model = model
        let partnerName = model.partnerName
        let now = Date()

        Form {
            Section {
                ourDateRow(now: now, partnerName: partnerName)
            } header: {
                SettingsHeader("Your date")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    footer(model.canEditAnniversary
                           ? "The day your count starts from. Only you can change it, because you sent the invite."
                           : "The day your count starts from. Only \(partnerName), who sent the invite, can set it.")
                    if model.anniversary != nil {
                        footer("Hold \(AppConfig.appName) at the top of Home to see your count.")
                    }
                }
            }

            if let me = model.role {
                Section {
                    birthdayRow(me.other, add: "Add \(partnerName)'s birthday", now: now)
                    birthdayRow(me, add: "Add yours", now: now)
                } header: {
                    SettingsHeader("Birthdays")
                }
            }

            let days = model.namedDays(now: now)
            Section {
                ForEach(days) { next in
                    row(title: model.title(of: next.shared), detail: SpecialDayText.when(next),
                        value: SpecialDayText.date(next.shared.day.date)) {
                        editing = SpecialDayDraft(id: next.id, day: next.shared.day, isNew: false)
                    }
                }
                if model.canAddNamedDay {
                    Button("Add a day") { editing = .newDay() }
                        .foregroundStyle(Theme.accentText)
                }
            } header: {
                SettingsHeader("Your days")
            } footer: {
                footer(days.isEmpty
                       ? "A first date, moving in, anything worth marking each year. You both see these, and either of you can change them."
                       : "You both see these, and either of you can change them.")
            }

            Section {
                Toggle("Reminders", isOn: $model.milestoneRemindersEnabled)
            } header: {
                SettingsHeader("On the day")
            } footer: {
                footer("A note on this iPhone on the morning of each one, your date's months and years included, and a week before \(partnerName)'s birthday.")
                    .accessibilityIdentifier("specialdays.reminders.footer")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Background())
        .navigationTitle("Special days")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editingOurDate) { AnniversaryEditorView(mode: .edit) }
        .sheet(item: $editing, onDismiss: {
            if added, model.claimRemindersOffer() { offeringReminders = true }
            added = false
        }) { draft in
            SpecialDayEditor(draft: draft, onAdd: { added = true })
        }
        .alert("Remind you on this iPhone?", isPresented: $offeringReminders) {
            Button("Not now", role: .cancel) {}
            Button("Remind me") { model.milestoneRemindersEnabled = true }
        } message: {
            Text("A note on the morning of each special day, and a week before \(partnerName)'s birthday.")
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func ourDateRow(now: Date, partnerName: String) -> some View {
        let detail = model.anniversary.flatMap { SpecialDayText.nextYear(of: $0, from: now) }?.when
        let value = model.anniversary.map {
            $0.startsAt.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: $0.timeZone))
        }
        if model.canEditAnniversary {
            row(title: String(localized: "Together since"), detail: detail, value: value ?? String(localized: "Not set")) {
                editingOurDate = true
            }
        } else if let value {
            rowContent(title: String(localized: "Together since"), detail: detail, value: value, opens: false)
        } else if model.anniversaryRequestedAt != nil {
            LabeledContent("Together since") { Text("Asked \(partnerName)") }
        } else {
            Button("Ask \(partnerName) to set our date") {
                Task { await model.requestAnniversary() }
            }
            .foregroundStyle(Theme.accentText)
        }
    }

    @ViewBuilder
    private func birthdayRow(_ role: PairRole, add: LocalizedStringKey, now: Date) -> some View {
        if let shared = model.birthday(of: role) {
            row(title: model.title(of: shared), detail: SpecialDaysPolicy.next(shared, from: now).map(SpecialDayText.when),
                value: SpecialDayText.date(shared.day.date)) {
                editing = SpecialDayDraft(id: shared.id, day: shared.day, isNew: false)
            }
        } else {
            Button(add) { editing = .newBirthday(role) }
                .foregroundStyle(Theme.accentText)
        }
    }

    private func row(title: String, detail: String?, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { rowContent(title: title, detail: detail, value: value, opens: true) }
            .tint(.primary)
    }

    private func rowContent(title: String, detail: String?, value: String, opens: Bool) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                if let detail {
                    Text(verbatim: detail).font(.footnote).foregroundStyle(Theme.mutedText)
                }
            }
            Spacer(minLength: 8)
            Text(verbatim: value)
                .foregroundStyle(Theme.mutedText)
                .multilineTextAlignment(.trailing)
            if opens {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func footer(_ text: LocalizedStringKey) -> some View {
        Text(text).foregroundStyle(Theme.mutedText)
    }
}

/// What the editor opens on. By item, so it never reads a stale one.
struct SpecialDayDraft: Identifiable {
    var id: String
    var day: SpecialDay
    var isNew: Bool

    /// Opens on today, no year.
    static func newBirthday(_ role: PairRole) -> SpecialDayDraft {
        let today = CalendarDay(Date(), calendar: DatePlanPolicy.localCalendar, keepingYear: false)
        return SpecialDayDraft(id: SpecialDay.birthdayID(role),
                               day: SpecialDay(kind: .birthday(role), date: today ?? CalendarDay(year: nil, month: 1, day: 1)!),
                               isNew: true)
    }

    static func newDay() -> SpecialDayDraft {
        let today = CalendarDay(Date(), calendar: DatePlanPolicy.localCalendar)
        return SpecialDayDraft(id: UUID().uuidString,
                               day: SpecialDay(kind: .named, date: today ?? CalendarDay(year: 2000, month: 1, day: 1)!),
                               isNew: true)
    }
}

/// A birthday (its year optional) or a named day, added or changed.
private struct SpecialDayEditor: View {
    let draft: SpecialDayDraft
    let onAdd: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var month: Int
    @State private var day: Int
    @State private var year: Int
    @State private var includesYear: Bool
    @State private var confirmingRemoval = false

    private static let calendar = DatePlanPolicy.localCalendar
    /// Where the year wheel starts when it's first switched on.
    private static let typicalAge = 30
    private static let oldestAge = 110
    private static let yearsAhead = 10

    init(draft: SpecialDayDraft, onAdd: @escaping () -> Void) {
        self.draft = draft
        self.onAdd = onAdd
        let date = draft.day.date
        _title = State(initialValue: draft.day.title)
        _month = State(initialValue: date.month)
        _day = State(initialValue: date.day)
        _year = State(initialValue: date.year ?? Self.thisYear - Self.typicalAge)
        _includesYear = State(initialValue: date.year != nil)
    }

    private static var thisYear: Int { calendar.component(.year, from: Date()) }

    private var birthdayRole: PairRole? {
        if case .birthday(let role) = draft.day.kind { role } else { nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let role = birthdayRole {
                    birthdaySections(theirs: role != model.role)
                } else {
                    namedSections
                }
                if !draft.isNew {
                    Section {
                        Button(role: .destructive) { confirmingRemoval = true } label: {
                            Text(birthdayRole == nil ? "Remove this day" : "Remove birthday")
                                .frame(maxWidth: .infinity)
                        }
                        .confirmationDialog("Remove it for both of you?", isPresented: $confirmingRemoval,
                                            titleVisibility: .visible) {
                            Button("Remove", role: .destructive) {
                                Task { await model.removeSpecialDay(draft.id) }
                                dismiss()
                            }
                            Button("Cancel", role: .cancel) {}
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.Background())
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(edited == nil)
                }
            }
        }
    }

    private var navigationTitle: Text {
        switch birthdayRole {
        case nil: Text(draft.isNew ? "Add a day" : "Change this day")
        case model.role?: Text("Your birthday")
        default: Text("\(model.partnerName)'s birthday")
        }
    }

    // MARK: - A birthday

    @ViewBuilder
    private func birthdaySections(theirs: Bool) -> some View {
        Section {
            HStack(spacing: 0) {
                if Self.monthFirst { monthWheel; dayWheel } else { dayWheel; monthWheel }
                if includesYear { yearWheel }
            }
            .frame(maxWidth: .infinity)
        } header: {
            Image(systemName: "birthday.cake")
                .font(.system(size: 44))
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .accessibilityHidden(true)
        }
        // 31 → 30, and 29 February in a common year: the wheel keeps to days that exist.
        .onChange(of: longestDay) { _, longest in day = min(day, longest) }

        Section {
            Toggle("Include the year", isOn: $includesYear.animation())
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(includesYear ? "The list says the age coming up, and a birthday cake wears it as candles. The Lock Screen never says it."
                                  : "Leave the year off and nobody's age is mentioned.")
                Text("\(model.partnerName) will see this too, and either of you can change it.")
            }
            .foregroundStyle(Theme.mutedText)
        }
    }

    private var longestDay: Int { CalendarDay.length(ofMonth: month, year: includesYear ? year : 2000) }

    private var dayWheel: some View {
        wheel("Day", $day) {
            ForEach(1...longestDay, id: \.self) { Text(verbatim: $0.formatted()).tag($0) }
        }
        .id(longestDay)
    }

    private var monthWheel: some View {
        wheel("Month", $month) {
            ForEach(1...12, id: \.self) { Text(verbatim: Self.pickerCalendar.shortStandaloneMonthSymbols[$0 - 1]).tag($0) }
        }
    }

    private var yearWheel: some View {
        wheel("Year", $year) {
            ForEach(birthYears, id: \.self) { Text(verbatim: String($0)).tag($0) }
        }
    }

    /// The one held is always among them, however it got there.
    private var birthYears: [Int] {
        let usual = Array((Self.thisYear - Self.oldestAge)...Self.thisYear)
        guard let held = draft.day.date.year, !usual.contains(held) else { return usual }
        return (usual + [held]).sorted()
    }

    private func wheel(_ label: LocalizedStringKey, _ selection: Binding<Int>,
                       @ViewBuilder content: () -> some View) -> some View {
        Picker(label, selection: selection, content: content)
            .pickerStyle(.wheel)
            .labelsHidden()
            .frame(minWidth: 0, maxWidth: .infinity)
            .clipped()
            .accessibilityLabel(Text(label))
    }

    private static var monthFirst: Bool {
        let order = DateFormatter.dateFormat(fromTemplate: "dMMMM", options: 0, locale: .current) ?? "dMMMM"
        guard let month = order.firstIndex(of: "M"), let day = order.firstIndex(of: "d") else { return false }
        return month < day
    }

    // MARK: - A named day

    @ViewBuilder
    private var namedSections: some View {
        Section {
            TextField("First date, moved in…", text: $title)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .onChange(of: title) { _, typed in
                    if typed.count > SpecialDay.titleLimit { title = String(typed.prefix(SpecialDay.titleLimit)) }
                }
        } header: {
            SettingsHeader("What was it?")
        } footer: {
            WrappingRow(spacing: 8) { suggestions }
                .padding(.top, 6)
        }

        Section {
            DatePicker("When?", selection: dateBinding, in: Self.earliest...Self.latest, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.calendar, Self.pickerCalendar)
        } header: {
            SettingsHeader("When?")
        } footer: {
            Text("Marked every year on this day. \(model.partnerName) will see it too, and either of you can change it.")
                .foregroundStyle(Theme.mutedText)
        }
    }

    @ViewBuilder
    private var suggestions: some View {
        let words = [String(localized: "First date"), String(localized: "Moved in"),
                     String(localized: "Engaged"), String(localized: "Married")]
        ForEach(words, id: \.self) { word in
            let chosen = title == word
            Button { title = word } label: {
                Text(verbatim: word)
                    .font(Theme.rounded(14, .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(chosen ? Color.white : Theme.accentText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(chosen ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.background.opacity(0.7)), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }

    /// Gregorian, as the day is kept; month names and the first weekday are this phone's.
    private static var pickerCalendar: Calendar {
        var calendar = calendar
        calendar.firstWeekday = Calendar.current.firstWeekday
        calendar.locale = .current
        return calendar
    }

    private static var earliest: Date {
        calendar.date(from: DateComponents(year: CalendarDay.years.lowerBound, month: 1, day: 1)) ?? .distantPast
    }

    private static var latest: Date { calendar.date(byAdding: .year, value: yearsAhead, to: Date()) ?? Date() }

    private var dateBinding: Binding<Date> {
        Binding(get: { Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date() },
                set: { picked in
                    let parts = Self.calendar.dateComponents([.year, .month, .day], from: picked)
                    year = parts.year ?? year
                    month = parts.month ?? month
                    day = parts.day ?? day
                })
    }

    // MARK: - Saving

    /// `nil` while there's nothing to save.
    private var edited: SpecialDay? {
        guard let date = CalendarDay(year: birthdayRole == nil || includesYear ? year : nil, month: month, day: day) else { return nil }
        let day = SpecialDay(kind: draft.day.kind, title: title, date: date)
        if birthdayRole == nil, day.title.isEmpty { return nil }
        return draft.isNew || day != draft.day ? day : nil
    }

    private func save() {
        guard let edited else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if draft.isNew { onAdd() }
        // Saved here before the network call; the sheet needn't wait for it.
        Task { await model.saveSpecialDay(edited, id: draft.isNew ? nil : draft.id) }
        dismiss()
    }
}

/// Left to right, onto another line when one is full.
private struct WrappingRow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (_, size) = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, origin) in zip(subviews, arrange(subviews, width: bounds.width).origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (origins, CGSize(width: widest, height: y + rowHeight))
    }
}

#if DEBUG
#Preview("Special days") {
    NavigationStack { SpecialDaysView() }
        .environment(AppModel.previewModel())
        .tint(Theme.accent)
}
#endif
