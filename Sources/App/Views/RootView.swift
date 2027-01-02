import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    /// Where a celebration's hero lands as it leaves: the partner card's emoji.
    @State private var celebrationTarget = CelebrationTarget()

    private var celebrationShowing: Bool {
        model.celebrationToPlay != nil && !model.homeSheetShowing && !model.rootSheetShowing
    }

    var body: some View {
        @Bindable var model = model

        ZStack {
            Theme.Background()
            // Terms first, even over a tapped invite: nothing user-generated
            // is shown or sent before they're agreed to (guideline 1.2).
            Group {
                if !model.termsAccepted {
                    TermsView()
                } else if model.pendingInvite != nil {
                    // An invite outranks first-run: the link is a stronger statement
                    // of intent than an empty name field.
                    WelcomeView(mode: .joining(ownerName: model.pendingInviteOwnerName))
                } else if !model.hasName {
                    WelcomeView(mode: .firstRun)
                } else if model.isPaired {
                    HomeView()
                } else {
                    PairingView()
                }
            }
            // Under a celebration, nothing else is there to find by touch or VoiceOver.
            .accessibilityHidden(celebrationShowing)

            // Layered over the app, but held while a sheet is up: sheets sit
            // above this layer, so it would play out unseen beneath one.
            if let celebration = model.celebrationToPlay, celebrationShowing {
                CelebrationOverlay(payload: celebration,
                                   partnerName: model.partnerName,
                                   age: model.cakeAge(for: celebration),
                                   isReplay: model.pendingCelebration == nil) {
                    model.celebrationPlayed(celebration)
                }
                // A new one landing mid-replay starts from its own beginning.
                .id(celebration.wordsAt)
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .environment(celebrationTarget)
        .animation(.smooth(duration: 0.4), value: model.isPaired)
        .animation(.smooth(duration: 0.4), value: model.termsAccepted)
        .animation(.smooth(duration: 0.4), value: model.hasName)
        .animation(.smooth(duration: 0.35), value: model.celebrationToPlay)
        // Presented from the root: creating the invite replaces PairingView,
        // which would tear down anything it presented itself.
        .sheet(item: $model.presentedInvite) { invite in
            InviteLinkSheet(url: invite.url, partnerName: model.partnerNameInSentence)
        }
        // The one question asked of the owner: after creating the link (once the
        // link sheet is out of the way), and again whenever the partner asks for
        // the date. The sheet can't be swiped away; "Not now" is the way out.
        .sheet(isPresented: Binding(
            // Waits out HomeView's sheets: one presentation per view, so a second
            // sheet requested over Settings (say) would be dropped, ask and all.
            get: { (model.anniversaryPromptPending || model.anniversaryRequestPending)
                    && model.canEditAnniversary && model.presentedInvite == nil
                    && !model.homeSheetShowing },
            set: { if !$0 { model.dismissAnniversaryPrompt(); model.dismissAnniversaryRequest() } })) {
            AnniversaryEditorView(mode: .prompt)
        }
        .presentsModelErrors()
    }
}

/// Errors raised while a sheet is up can't present from `RootView` (SwiftUI
/// allows one presentation per view), so every sheet hosts the same alerts —
/// the no-Mail notice too: most reports are made from inside a sheet. Only the
/// front one shows them: a covered host trying to as well closes the sheet, alert and all.
private struct ModelErrorAlert: ViewModifier {
    @Environment(AppModel.self) private var model: AppModel?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content.alert(model?.errorAlertTitle ?? "", isPresented: showing(\.errorMessage)) {
            Button("OK", role: .cancel) { model?.errorMessage = nil }
        } message: {
            Text(model?.errorMessage ?? "")
        }
        .alert("Mail isn't set up on this iPhone", isPresented: showing(\.noticeMessage)) {
            Button("OK", role: .cancel) { model?.noticeMessage = nil }
        } message: {
            Text(model?.noticeMessage ?? "")
        }
        .onAppear {
            guard let model, !model.alertHosts.contains(id) else { return }
            model.alertHosts.append(id)
        }
        .onDisappear { model?.alertHosts.removeAll { $0 == id } }
    }

    private func showing(_ message: ReferenceWritableKeyPath<AppModel, String?>) -> Binding<Bool> {
        Binding(get: { model?.alertHosts.last == id && model?[keyPath: message] != nil },
                set: { if !$0, model?.alertHosts.last == id { model?[keyPath: message] = nil } })
    }
}

extension View {
    /// Hosts the model's error alert on a sheet's root view — see `ModelErrorAlert`.
    func presentsModelErrors() -> some View {
        modifier(ModelErrorAlert())
    }
}
