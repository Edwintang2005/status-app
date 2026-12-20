import SwiftUI

/// Home's date-turn card: the holder's opens the turn sheet; the rest only say whose it is.
struct DateTurnRow: View, Equatable {
    let title: String
    let detail: String?
    /// Mine and started: tappable, accent glyph, the fancy line in orange.
    let mine: Bool
    let onOpen: () -> Void

    nonisolated static func == (lhs: DateTurnRow, rhs: DateTurnRow) -> Bool {
        lhs.title == rhs.title && lhs.detail == rhs.detail && lhs.mine == rhs.mine
    }

    var body: some View {
        if mine {
            // No chevron: it opens a sheet, not a pushed screen.
            Button(action: onOpen) { label }
                .buttonStyle(.plain)
                .accessibilityHint("Opens your turn")
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: 14) {
            Image(systemName: "calendar")
                .font(.system(size: mine ? 20 : 18, weight: .semibold))
                .foregroundStyle(mine ? Theme.accentText : Theme.mutedText)
                .frame(width: 44, height: 44)
                .background(Circle().fill(mine ? Theme.accent.opacity(0.14) : Color.clear))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.rounded(mine ? 17 : 16, .semibold))
                    .foregroundStyle(Color.primary)
                if let detail {
                    Text(detail)
                        .font(Theme.rounded(13, mine ? .semibold : .regular))
                        .foregroundStyle(mine ? Theme.warmText : Theme.mutedText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, mine ? 4 : 0)
        .card(padding: mine ? 14 : 12)
        .opacity(mine ? 1 : 0.9)
        .accessibilityElement(children: .combine)
    }
}

/// The turn screen: Planned it (± fancy), push, and from the third week, hand over.
struct DateTurnSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var fancy = false
    @State private var confirmingHandOver = false
    @State private var working = false
    @State private var failure: String?
    /// The turn this sheet opened for: an action on a turn that has since moved is refused.
    @State private var shown: DateTurnState?

    var body: some View {
        let partnerName = model.partnerName
        Group {
            if let state = shown, let turn = state.turn {
                content(state, turn: turn, partnerName: partnerName)
            } else {
                // Opened late, the turn already gone: say so rather than show stale buttons.
                ContentUnavailableView("Nothing to plan right now", systemImage: "calendar",
                                       description: Text("It isn't your turn this week."))
            }
        }
        .background(Theme.Background())
        .presentationDragIndicator(.visible)
        .onAppear {
            guard shown == nil, let state = model.dateTurnState, state.canPlan else { return }
            shown = state
            fancy = state.settings?.everyTurnFancy == true
                || (state.fancy?.lastChance == true && (state.fancy?.needed ?? 0) > 0)
                || state.fancy?.allFancy == true
        }
        .alert("Couldn't save that", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { dismiss() }
        } message: {
            Text(failure ?? "")
        }
    }

    private func content(_ state: DateTurnState, turn: DateTurnState.Turn, partnerName: String) -> some View {
        let lastChance = state.fancy?.lastChance == true && (state.fancy?.needed ?? 0) > 0
        let tint = lastChance ? Theme.warmDeep : Theme.accent

        return ScrollView {
            VStack(spacing: 20) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.mutedText)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.primary.opacity(0.07)))
                    }
                    .accessibilityLabel("Close")
                }

                Image(systemName: lastChance ? "star.fill" : "calendar")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(lastChance ? Theme.warmText : Theme.accentText)
                    .frame(width: 76, height: 76)
                    .background(Circle().fill(tint.opacity(0.16)))
                    .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text(DateTurnText.eyebrow(state).uppercased())
                        .font(Theme.rounded(12, .bold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.mutedText)
                    Text(DateTurnText.title(state))
                        .font(Theme.rounded(30, .heavy))
                        .accessibilityAddTraits(.isHeader)
                    Text(DateTurnText.message(state, partnerName: partnerName))
                        .font(Theme.rounded(16))
                        .foregroundStyle(Theme.mutedText)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                fancyBox(state, lastChance: lastChance, partnerName: partnerName)

                VStack(spacing: 10) {
                    Button {
                        act { await model.planDate(turn: turn.number, fancy: fancy) }
                    } label: {
                        Text(fancy && lastChance ? "Planned a fancy date" : "Planned it")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: tint))

                    Button("Push to next week") {
                        let outcome = model.pushDateTurn(turn: turn.number)
                        if outcome == .refused { failure = outcome.failureMessage } else { dismiss() }
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Text(DateTurnText.pushNote(state))
                        .font(Theme.rounded(13))
                        .foregroundStyle(Theme.mutedText)
                        .multilineTextAlignment(.center)

                    if turn.canHandOver {
                        Button("Hand it to \(partnerName) instead") { confirmingHandOver = true }
                            .font(Theme.rounded(16, .semibold))
                            .underline()
                            .foregroundStyle(Theme.accentText)
                            .frame(minHeight: 44)
                            // On the link, not the sheet: iOS 26 points the popover at what it sits on.
                            .confirmationDialog("Hand the turn to \(partnerName)?", isPresented: $confirmingHandOver,
                                                titleVisibility: .visible) {
                                Button("Hand it to \(partnerName)") {
                                    act { await model.handOverDateTurn(turn: turn.number) }
                                }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text("It becomes \(partnerName)'s turn this week, and \(partnerName) gets the reminder. Yours comes back after \(partnerName)'s planned one.")
                            }
                    }
                }
                .disabled(working)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 32)
            .containerRelativeFrame(.horizontal)
        }
    }

    @ViewBuilder
    private func fancyBox(_ state: DateTurnState, lastChance: Bool, partnerName: String) -> some View {
        let toggle = Toggle("Make this the fancy one", isOn: $fancy)
            .font(Theme.rounded(16, .semibold))
            .tint(Theme.warmDeep)
        if let need = DateTurnText.fancyNeed(state), !lastChance {
            VStack(alignment: .leading, spacing: 12) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(need)
                            .font(Theme.rounded(16, .semibold))
                            .foregroundStyle(Theme.warmText)
                        if let last = DateTurnText.lastFancy(state, partnerName: partnerName) {
                            Text(last)
                                .font(Theme.rounded(14))
                                .foregroundStyle(Theme.mutedText)
                        }
                    }
                } icon: {
                    Image(systemName: "star").foregroundStyle(Theme.warmText)
                }
                toggle
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.6)))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.warm.opacity(0.14)))
        } else if state.settings?.fancy != nil || state.settings?.everyTurnFancy == true {
            toggle
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(lastChance ? Theme.warm.opacity(0.14) : Color.white.opacity(0.6)))
        }
    }

    private func act(_ action: @escaping () async -> AppModel.DateTurnActionOutcome) {
        working = true
        Task {
            let outcome = await action()
            working = false
            if outcome == .refused {
                failure = outcome.failureMessage
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            }
        }
    }
}
