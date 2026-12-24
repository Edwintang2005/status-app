import SwiftUI

/// The jar: what the partner wrote for you, and what you're writing for them.
struct JarView: View {
    private enum Side: Hashable { case theirs, mine }

    /// One sheet at a time over the jar.
    enum Page: Identifiable {
        case slip(JarHeld), letter(JarHeld), write, edit(JarOwn)

        var id: String {
            switch self {
            case .slip(let note), .letter(let note): note.id
            case .write: "write"
            case .edit(let note): note.id
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var side = Side.theirs
    @State private var page: Page?
    /// Bumped at midnight: the lid comes off again.
    @State private var dayChecked = Date()

    var body: some View {
        let name = model.partnerNameInSentence
        NavigationStack {
            List {
                Section {
                    Picker("Which jar", selection: $side) {
                        Text("From \(name)").tag(Side.theirs)
                        Text("For \(name)").tag(Side.mine)
                    }
                    .pickerStyle(.segmented)
                    .jarPlainRow()
                }
                switch side {
                case .theirs: JarFromPartner(now: dayChecked, page: $page)
                case .mine: JarForPartner(page: $page)
                }
            }
            .jarListSpacing()
            .scrollContentBackground(.hidden)
            .background(Theme.Background())
            .navigationTitle("The jar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentsModelErrors()
        .sheet(item: $page) { page in
            Group {
                switch page {
                case .slip(let note): JarSlipView(note: note)
                case .letter(let note): JarLetterView(note: note)
                case .write: JarNoteEditor(editing: nil)
                case .edit(let note): JarNoteEditor(editing: note)
                }
            }
            .presentsModelErrors()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            dayChecked = Date()
        }
        // As it closes, so what's new stays marked while it's being looked at.
        .onDisappear { model.markJarLookedIn() }
    }
}

extension View {
    /// Less air than the system leaves, so the jar and its letters fit one screen.
    func jarListSpacing() -> some View {
        contentMargins(.top, 6, for: .scrollContent).listSectionSpacing(16)
    }

    /// Full width on the backdrop, no card behind it.
    func jarPlainRow(top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
    }
}

/// An icon, a line and maybe a second one.
struct JarRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 24
    let isLetter: Bool
    let title: String
    var isPlaceholder = false
    var detail: String?
    var isNew = false
    var opens = true

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isLetter ? "envelope" : "doc.text")
                .foregroundStyle(Theme.accentText)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                    .accessibilityIdentifier("jar.row.title")
                    .foregroundStyle(isPlaceholder ? Theme.mutedText : Color.primary)
                if let detail {
                    Text(verbatim: detail).font(.footnote).foregroundStyle(Theme.mutedText)
                }
            }
            Spacer(minLength: 8)
            if isNew {
                Text("New")
                    .font(Theme.rounded(12, .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Theme.accent, in: Capsule())
            }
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
}

// MARK: - From them

private struct JarFromPartner: View {
    @Environment(AppModel.self) private var model
    let now: Date
    @Binding var page: JarView.Page?

    var body: some View {
        let jar = model.jar
        let (slips, letters, opened) = (jar.slips, jar.letters, jar.openedNotes)
        let waiting = slips.count + letters.count
        let drawn = model.hasDrawnToday(now: now)

        Section {
            JarIllustration(pieces: JarIllustration.pieces(slips: slips.count, letters: letters.count),
                            height: waiting == 0 ? 190 : 170)
                .frame(maxWidth: .infinity)
                .jarPlainRow(top: 8, bottom: 14)
            if waiting == 0 {
                VStack(spacing: 8) {
                    // Opened ones, or today's draw, say it wasn't always empty.
                    Text(opened.isEmpty ? "Nothing in here yet" : "Nothing waiting").font(Theme.rounded(22, .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Notes \(model.partnerNameInSentence) writes for you will turn up here.")
                        .font(Theme.rounded(16))
                        .foregroundStyle(Theme.mutedText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .jarPlainRow(bottom: 12)
            } else {
                VStack(spacing: 14) {
                    Text(verbatim: JarText.waiting(waiting)).font(Theme.rounded(22, .bold))
                        .accessibilityAddTraits(.isHeader)
                    if drawn {
                        Text("The lid's back on until tomorrow")
                            .font(Theme.rounded(17, .semibold))
                            .foregroundStyle(Theme.mutedText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    } else if !slips.isEmpty {
                        Button("Draw a slip") {
                            if let slip = model.drawSlip() { page = .slip(slip) }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("jar.draw")
                    }
                    Text(verbatim: JarText.slips(slips.count, drawnToday: drawn, hasLetters: !letters.isEmpty))
                        .font(Theme.rounded(14))
                        .foregroundStyle(Theme.mutedText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .jarPlainRow(bottom: 4)
            }
        }

        if !letters.isEmpty {
            Section {
                ForEach(letters) { letter in
                    let label = letter.shownLabel(filterEnabled: model.contentFilterEnabled)
                    Button { page = .letter(letter) } label: {
                        JarRow(isLetter: true, title: label?.text ?? "", isPlaceholder: label?.isPlaceholder == true,
                               isNew: letter.news != .seen)
                    }
                    .tint(.primary)
                }
            } header: {
                SettingsHeader("Open when…")
            }
        }

        if jar.needingUpdate > 0 {
            Section {
                Text("Something in here needs a newer \(AppConfig.appName). Update to see it.")
                    .foregroundStyle(Theme.mutedText)
            }
        }

        if !opened.isEmpty {
            Section {
                NavigationLink {
                    JarOpenedList()
                } label: {
                    LabeledContent("Notes you've opened") { Text(verbatim: opened.count.formatted()) }
                }
                .accessibilityIdentifier("jar.opened")
            }
        }
    }
}

/// The opened ones, newest first; each opens to reread.
private struct JarOpenedList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let opened = model.jar.openedNotes
        List {
            Section {
                ForEach(opened, id: \.note.id) { note, date in
                    let shown = note.isLetter ? note.shownLabel(filterEnabled: model.contentFilterEnabled)
                                              : note.shownBody(filterEnabled: model.contentFilterEnabled)
                    NavigationLink {
                        JarReread(note: note)
                    } label: {
                        JarRow(isLetter: note.isLetter, title: Self.title(note, shown),
                               isPlaceholder: shown?.isPlaceholder == true,
                               detail: JarText.opened(note, at: date), opens: false)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("Remove", role: .destructive) { model.removeFromJar(note) }
                    }
                }
            } footer: {
                if !opened.isEmpty {
                    Text("Yours to reread. Swipe one left to remove it from this iPhone. \(model.partnerName) isn't told.")
                        .foregroundStyle(Theme.mutedText)
                }
            }
        }
        .overlay {
            if opened.isEmpty {
                Text("Nothing opened yet").foregroundStyle(Theme.mutedText)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Background())
        .navigationTitle("Opened")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static func title(_ note: JarHeld, _ shown: ModeratedText?) -> String {
        guard let shown else { return "" }
        return note.isLetter && !shown.isPlaceholder ? JarText.openWhen(shown.text) : shown.text
    }
}

// MARK: - For them

private struct JarForPartner: View {
    @Environment(AppModel.self) private var model
    @Binding var page: JarView.Page?

    var body: some View {
        let receipts = model.readReceiptsEnabled
        let sealed = model.jar.ownSealed(receipts: receipts)
        let opened = model.jar.ownOpened(receipts: receipts)
        let name = model.partnerName

        if sealed.isEmpty, opened.isEmpty {
            Section {
                JarIllustration(height: 190)
                    .frame(maxWidth: .infinity)
                    .jarPlainRow(top: 8, bottom: 14)
                VStack(spacing: 8) {
                    Text("Fill a jar for \(model.partnerNameInSentence)").font(Theme.rounded(22, .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Write something small whenever it comes to you.")
                        .font(Theme.rounded(16))
                        .foregroundStyle(Theme.mutedText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .jarPlainRow(bottom: 4)
            }
            Section {
                JarRow(isLetter: false, title: String(localized: "Slips"),
                       detail: String(localized: "\(name) draws one a day, at random."), opens: false)
                JarRow(isLetter: true, title: String(localized: "“Open when…” letters"),
                       detail: String(localized: "\(name) opens one when that moment comes."), opens: false)
            }
            writeButton("Write the first one", caption: "No notifications. \(name) finds them next time they look.")
        } else {
            Section {
                JarIllustration(pieces: JarIllustration.pieces(slips: sealed.count { !$0.isLetter },
                                                               letters: sealed.count(where: \.isLetter)),
                                height: 130)
                    .frame(maxWidth: .infinity)
                    .jarPlainRow(top: 4, bottom: 14)
                Button("Write a note") { page = .write }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("jar.write")
                    .jarPlainRow(bottom: 4)
            }
            if !sealed.isEmpty {
                Section {
                    ForEach(sealed) { note in
                        Button { page = .edit(note) } label: {
                            JarRow(isLetter: note.isLetter, title: Self.title(note), detail: detail(note))
                        }
                        .tint(.primary)
                    }
                } header: {
                    SettingsHeader("In the jar")
                }
            }
            if !opened.isEmpty {
                Section {
                    ForEach(opened, id: \.note.id) { note, date in
                        NavigationLink {
                            JarOwnReread(note: note, openedAt: date)
                        } label: {
                            JarRow(isLetter: note.isLetter, title: Self.title(note), detail: JarText.opened(date), opens: false)
                        }
                    }
                } header: {
                    SettingsHeader("Opened by \(model.partnerNameInSentence)")
                }
            }
        }
    }

    private func writeButton(_ title: LocalizedStringKey, caption: LocalizedStringKey) -> some View {
        Section {
            VStack(spacing: 12) {
                Button(title) { page = .write }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("jar.write")
                Text(caption)
                    .font(Theme.rounded(14))
                    .foregroundStyle(Theme.mutedText)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .jarPlainRow(bottom: 12)
        }
    }

    private func detail(_ note: JarOwn) -> String {
        note.unsent ? String(localized: "Waiting to send") : JarText.added(note.writtenAt)
    }

    private static func title(_ note: JarOwn) -> String {
        note.openWhen.map(JarText.openWhen) ?? note.body
    }
}
