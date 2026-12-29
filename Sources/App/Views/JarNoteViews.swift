import SwiftUI

/// The words on their paper, signed and dated.
private struct JarNotePaper: View {
    let text: ModeratedText
    let signature: String
    var isLetter = false

    var body: some View {
        JarPaper {
            VStack(alignment: .leading, spacing: 18) {
                Text(verbatim: text.text)
                    .font(Theme.rounded(isLetter ? 18 : 21, .semibold))
                    .lineSpacing(isLetter ? 6 : 5)
                    .foregroundStyle(text.isPlaceholder ? JarInk.mutedInk : JarInk.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Text(verbatim: signature)
                    .font(Theme.rounded(14))
                    .foregroundStyle(JarInk.mutedInk)
            }
        }
    }
}

/// Their note as an open page shows it: filtered, with "Show hidden text" when the filter caught it.
private struct JarTheirPaper: View {
    @Environment(AppModel.self) private var model
    let note: JarHeld
    @State private var revealed = false

    var body: some View {
        let text = note.shownBody(filterEnabled: model.contentFilterEnabled, revealed: revealed)
        VStack(spacing: 14) {
            JarNotePaper(text: text,
                         signature: String(localized: "\(model.partnerName), \(JarText.day(note.writtenAt))"),
                         isLetter: note.isLetter)
            if text.isPlaceholder {
                Button("Show hidden text") { revealed = true }
                    .font(Theme.rounded(15, .semibold))
                    .foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
            }
        }
    }
}

/// "…" on one of theirs: report it, or take it off this phone.
private struct JarNoteMenu: View {
    @Environment(AppModel.self) private var model
    let note: JarHeld
    let onGone: () -> Void
    @State private var reporting = false

    var body: some View {
        Menu {
            Button("Remove from this iPhone", systemImage: "trash", role: .destructive) {
                model.removeFromJar(note)
                onGone()
            }
            Button("Report…", systemImage: "exclamationmark.bubble") { reporting = true }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("More")
        .confirmationDialog("Report this note?", isPresented: $reporting, titleVisibility: .visible) {
            Button("Report", role: .destructive) {
                model.report(note)
                onGone()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It's removed from this iPhone straight away, and an email to us opens with the details — send it and we'll respond within 24 hours.")
        }
    }
}

/// A page's scrolling words with a button held under them.
private struct JarPage<Content: View, Footer: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .padding(.horizontal, 22)
                    .padding(.vertical, 20)
                    .containerRelativeFrame(.horizontal)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 14) { footer }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 16)
        }
        .background(Theme.Background())
        .navigationBarTitleDisplayMode(.inline)
    }
}

private func jarCaption(_ text: LocalizedStringKey) -> some View {
    Text(text)
        .font(Theme.rounded(14))
        .foregroundStyle(Theme.mutedText)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
}

/// Today's slip: the jar tips, one falls out and unfolds.
struct JarSlipView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let note: JarHeld
    @State private var tipped = false
    @State private var fallen = false
    @State private var unfolded = false

    var body: some View {
        let jar = model.jar
        NavigationStack {
            JarPage {
                VStack(spacing: 0) {
                    JarIllustration(pieces: Array(JarIllustration.pieces(slips: jar.slips.count, letters: jar.letters.count).prefix(6)),
                                    tipped: tipped, height: 170)
                        .offset(x: tipped ? 62 : 0)
                    // Gone as the paper opens: they're the same slip.
                    JarSlip()
                        .opacity(fallen && !unfolded ? 1 : 0)
                        .animation(.linear(duration: 0.18), value: fallen)
                        .rotationEffect(.degrees(fallen ? -24 : 80))
                        .offset(x: fallen ? -52 : -8, y: fallen ? 4 : -76)
                        .frame(height: 40)
                        .accessibilityHidden(true)
                    JarTheirPaper(note: note)
                        .rotationEffect(.degrees(-1.2))
                        .scaleEffect(x: 1, y: unfolded || reduceMotion ? 1 : 0.1, anchor: .top)
                        .opacity(unfolded ? 1 : 0)
                        .padding(.top, 16)
                }
            } footer: {
                jarCaption("That's today's slip. The lid's back on until tomorrow.")
                Button("Put it with the others") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { JarNoteMenu(note: note, onGone: { dismiss() }) }
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: unfolded)
        .task {
            guard !unfolded else { return }
            // VoiceOver has already settled on a button by the time the words appear.
            defer {
                AccessibilityNotification.Announcement(note.shownBody(filterEnabled: model.contentFilterEnabled).text).post()
            }
            if reduceMotion {
                (tipped, fallen) = (true, true)
                withAnimation(.easeOut(duration: 0.25)) { unfolded = true }
                return
            }
            // Not before the page has finished sliding up.
            try? await Task.sleep(for: .seconds(0.75))
            withAnimation(.spring(response: 1, dampingFraction: 0.7)) { tipped = true }
            try? await Task.sleep(for: .seconds(0.9))
            withAnimation(.easeIn(duration: 0.7)) { fallen = true }
            try? await Task.sleep(for: .seconds(0.8))
            // Closed part-way: no tap from a page that's gone.
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.75, dampingFraction: 0.78)) { unfolded = true }
        }
    }
}

/// A sealed letter; its envelope opens, then the letter.
struct JarLetterView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let note: JarHeld
    @State private var stage = JarLetterEnvelope.Stage.sealed
    @State private var opened: JarHeld?

    var body: some View {
        let label = note.shownLabel(filterEnabled: model.contentFilterEnabled)
        let title = label.map { $0.isPlaceholder ? $0.text : JarText.openWhen($0.text) } ?? ""
        NavigationStack {
            Group {
                if let opened {
                    JarPage {
                        JarTheirPaper(note: opened)
                            .transition(reduceMotion ? .identity : .scale(scale: 0.82, anchor: .top))
                    } footer: {
                        jarCaption("It's with your opened notes now, to read whenever you like.")
                        Button("Done") { dismiss() }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    .navigationTitle(title)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { JarNoteMenu(note: opened, onGone: { dismiss() }) }
                    }
                    .transition(.opacity)
                } else {
                    sealed(title: title)
                        .transition(.opacity)
                }
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: stage != .sealed || opened != nil)
    }

    private func sealed(title: String) -> some View {
        JarPage {
            VStack(spacing: 14) {
                GeometryReader { geometry in
                    let width = min(geometry.size.width - 20, 320)
                    JarLetterEnvelope(width: width, label: String(localized: "For \(model.myDisplayName)"), stage: stage)
                        .rotationEffect(.degrees(stage == .sealed ? -1.5 : 0))
                        .compositingGroup()
                        .shadow(color: .black.opacity(0.16), radius: 14, y: 8)
                        // Down, for the flap and the letter to come up into.
                        .offset(y: stage == .sealed ? 0 : 110)
                        .frame(maxWidth: .infinity)
                }
                .frame(height: 225)
                .padding(.top, 44)
                .padding(.bottom, 16)
                .accessibilityHidden(true)
                .zIndex(1)
                Group {
                    Text(verbatim: title)
                        .font(Theme.rounded(26, .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("\(model.partnerName) sealed this on \(JarText.day(note.writtenAt)). You only get to open it for the first time once.")
                        .font(Theme.rounded(16))
                        .foregroundStyle(Theme.mutedText)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(stage == .sealed ? 1 : 0)
            }
        } footer: {
            Group {
                if model.readReceiptsEnabled {
                    jarCaption("\(model.partnerName) will see that you've opened it.")
                }
                Button("Open it") { open() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("jar.openletter")
            }
            .opacity(stage == .sealed ? 1 : 0)
            .disabled(stage != .sealed)
        }
        .toolbar {
            if stage == .sealed {
                ToolbarItem(placement: .cancellationAction) { Button("Not yet") { dismiss() } }
            }
        }
    }

    /// Opened for good before anything moves: closing the page part-way loses nothing.
    private func open() {
        // Taken back while it sat here sealed: gone from the jar too.
        guard let letter = model.openLetter(note) else { return dismiss() }
        guard !reduceMotion else {
            return withAnimation(.easeOut(duration: 0.2)) { opened = letter }
        }
        withAnimation(.smooth(duration: 0.7)) { stage = .flapUp }
        Task {
            try? await Task.sleep(for: .seconds(0.75))
            withAnimation(.smooth(duration: 0.8)) { stage = .letterOut }
            try? await Task.sleep(for: .seconds(0.95))
            withAnimation(.smooth(duration: 0.5)) { opened = letter }
        }
    }
}

/// One of theirs again, from the opened list.
struct JarReread: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let note: JarHeld

    var body: some View {
        let label = note.shownLabel(filterEnabled: model.contentFilterEnabled)
        JarPage {
            JarTheirPaper(note: note)
        } footer: {
            EmptyView()
        }
        .navigationTitle(label.map { $0.isPlaceholder ? $0.text : JarText.openWhen($0.text) } ?? String(localized: "Slip"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { JarNoteMenu(note: note, onGone: { dismiss() }) }
        }
    }
}

/// One of ours they've opened: theirs now, so only to read.
struct JarOwnReread: View {
    @Environment(AppModel.self) private var model
    let note: JarOwn
    let openedAt: Date

    var body: some View {
        JarPage {
            JarNotePaper(text: ModeratedText(text: note.body, isPlaceholder: false),
                         signature: String(localized: "You, \(JarText.day(note.writtenAt))"),
                         isLetter: note.isLetter)
        } footer: {
            jarCaption("\(JarText.opened(openedAt)). It's theirs to keep now.")
        }
        .navigationTitle(note.openWhen.map(JarText.openWhen) ?? String(localized: "Slip"))
    }
}

/// A new note, or one that's still sealed.
struct JarNoteEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let editing: JarOwn?
    @State private var text: String
    @State private var label: String
    @State private var isLetter: Bool
    @State private var confirmingDiscard = false
    @State private var confirmingTakeBack = false
    @FocusState private var writing: Bool

    /// The count shows once it's near.
    private static let countShownWithin = 100

    init(editing: JarOwn?) {
        self.editing = editing
        _text = State(initialValue: editing?.body ?? "")
        _label = State(initialValue: editing?.openWhen ?? "")
        _isLetter = State(initialValue: editing?.isLetter ?? false)
    }

    private var openWhen: String? { isLetter ? label : nil }
    private var canSave: Bool { JarNote.isValid(body: text, openWhen: openWhen) }
    private var hasChanges: Bool { text != (editing?.body ?? "") || (isLetter && label != (editing?.openWhen ?? "")) }

    var body: some View {
        let name = model.partnerName
        NavigationStack {
            Form {
                if editing == nil {
                    Section {
                        Picker("Kind of note", selection: $isLetter.animation()) {
                            Text("Slip").tag(false)
                            Text("Open when…").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .jarPlainRow()
                    }
                }
                if isLetter { labelSection }
                Section {
                    TextEditor(text: $text)
                        .font(Theme.rounded(18))
                        .foregroundStyle(JarInk.ink)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 210)
                        .focused($writing)
                        .accessibilityLabel("Your note")
                        .accessibilityIdentifier("jar.note.text")
                        .onChange(of: text) { _, typed in
                            if typed.count > JarNote.bodyLimit { text = String(typed.prefix(JarNote.bodyLimit)) }
                        }
                        .listRowBackground(JarInk.cream)
                } header: {
                    SettingsHeader("Your note")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if text.count > JarNote.bodyLimit - Self.countShownWithin {
                            Text("\(JarNote.bodyLimit - text.count) characters left")
                        }
                        footer(name: name)
                    }
                    .foregroundStyle(Theme.mutedText)
                }
                if editing != nil {
                    Section {
                        Button(role: .destructive) { confirmingTakeBack = true } label: {
                            Text("Take it back").frame(maxWidth: .infinity)
                        }
                        .confirmationDialog("Take this note back?", isPresented: $confirmingTakeBack, titleVisibility: .visible) {
                            Button("Take it back", role: .destructive) {
                                if let editing { model.takeBackJarNote(editing.id) }
                                dismiss()
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("It leaves the jar, and you won't have a copy.")
                        }
                    }
                }
            }
            .jarListSpacing()
            .scrollContentBackground(.hidden)
            .background(Theme.Background())
            // The keyboard would cover the note under the label's suggestions.
            .onChange(of: isLetter) { _, letter in writing = !letter }
            .navigationTitle(editing == nil ? "A note for \(name)" : "Note for \(name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges { confirmingDiscard = true } else { dismiss() }
                    }
                    .confirmationDialog("Throw away what you've written?", isPresented: $confirmingDiscard,
                                        titleVisibility: .visible) {
                        Button("Throw away", role: .destructive) { dismiss() }
                        Button("Keep writing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Put in" : "Save") { save() }
                        .disabled(!canSave)
                }
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .onAppear { if editing == nil { writing = true } }
    }

    private var labelSection: some View {
        Section {
            TextField("it's raining", text: $label)
                .textInputAutocapitalization(.never)
                .submitLabel(.next)
                .onSubmit { writing = true }
                .accessibilityLabel("Open when")
                .accessibilityIdentifier("jar.note.label")
                .onChange(of: label) { _, typed in
                    if typed.count > JarNote.labelLimit { label = String(typed.prefix(JarNote.labelLimit)) }
                }
        } header: {
            SettingsHeader("Open when…")
        } footer: {
            WrappingRow(spacing: 8) {
                ForEach(JarText.suggestions, id: \.self) { word in
                    SuggestionChip(word: word, chosen: label == word) { label = word }
                }
            }
            .padding(.top, 6)
        }
    }

    @ViewBuilder
    private func footer(name: String) -> some View {
        let shown = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if editing != nil {
            // Never "they haven't opened it": their receipts may be off.
            Text("You can change it until \(name) opens it. After that it's theirs to keep.")
        } else if !isLetter {
            Text("Goes in with the other slips. \(name) draws one a day, at random, and isn't notified.")
        } else if shown.isEmpty {
            Text("\(name) sees when to open it on the outside, and the rest when they do.")
        } else {
            Text("\(name) sees “\(shown)” on the outside, and the rest when they open it.")
        }
    }

    private func save() {
        let kept = if let editing {
            model.editJarNote(editing.id, body: text, openWhen: openWhen)
        } else {
            model.writeJarNote(body: text, openWhen: openWhen)
        }
        if kept { dismiss() }
    }
}
