import StoreKit
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.requestReview) private var requestReview
    @State private var picker: StatusPickerRequest?
    @State private var showingSettings = false
    @State private var composer: ComposerRequest?
    @State private var showingVoiceComposer = false
    @State private var showingLibrary = false
    @State private var showingStatusHistory = false
    @State private var showingPendingSends = false
    /// The easter egg — see `EasterEggView`.
    @State private var showingAnniversary = false
    /// The partner's fresh start request, or a clear that keeps failing.
    @State private var showingFreshStart = false
    @State private var showingDateTurn = false
    @State private var showingJar = false
    /// The year in review, from its Home card.
    @State private var recap: RecapRequest?
    /// Owned here so leaving the screen or starting a second memo stops playback.
    @State private var voicePlayer = VoicePlayer()
    /// The memo last tapped while its recording was still being fetched.
    @State private var fetchingMemoID: String?
    /// Local, not `model.invite.confirmingReseat`: Settings hosts that one, and
    /// two views presenting from one flag collide.
    @State private var confirmingCloseLink = false
    /// Snapshot taken when the carousel opens — paging marks moments seen, so
    /// reading `model.carouselMoments` live would shrink the list under the user.
    @State private var carouselQueue: [Moment] = []
    /// Where the carousel opens, when a route named one; otherwise its first.
    @State private var carouselStart: Moment?
    /// The title is being held: a thread draws under it until the egg opens.
    @State private var titlePressing = false
    /// Bumped when their heart, status or a picture lands while Home is in
    /// front: a soft haptic and an in-place flourish, under the system banner.
    @State private var heartArrivals = 0
    @State private var strongHeartArrivals = 0
    @State private var statusArrivals = 0
    @State private var momentArrivals = 0
    @State private var milestoneBursts = 0
    /// Bumped when a milestone or special day can begin or end, so Home looks again while open.
    @State private var milestoneCheck = 0
    /// The gallery opened from the moment card zooms out of it.
    @Namespace private var momentZoom
    @State private var galleryFromCard = false
    /// "Sent to …" in the footer for a moment after a send is confirmed.
    @State private var showsSent = false

    /// How long the footer says "Sent to …" after a confirmed send.
    private static let sentPillSeconds: TimeInterval = 3

    var body: some View {
        // A filter over the whole history: read once per pass.
        let pictures = model.homePictures
        let unseen = pictures.unseen

        NavigationStack {
            ZStack {
                // Inside the stack: NavigationStack paints an opaque background
                // over anything layered underneath.
                Theme.Background()
                ScrollView {
                    content(unseen: unseen, card: pictures.card)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: model.isOffline)
                        // Pin the scrollable content to the viewport: a child with a
                        // wide *ideal* size (a long single-line Text) can otherwise
                        // inflate the content's horizontal extent on some OS builds,
                        // letting the whole screen pan sideways.
                        .containerRelativeFrame(.horizontal)
                }
                .scrollIndicators(.hidden)
                .topBarBacking()
                .refreshable { await model.refresh() }
            }
            .navigationTitle(AppConfig.appName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .modifier(sheets)
        .modifier(lifecycle(unseenCount: unseen.count))
        // The first open of each turn-week you hold brings the turn sheet up, once.
        .task(id: "\(homeInFront)-\(model.dateTurnState?.turn?.number ?? -1)") {
            guard homeInFront, model.pendingRoute == nil, model.claimDateTurnSheet() else { return }
            showingDateTurn = true
        }
        // The day's card comes at the owner's midnight, or a round number's moment,
        // with Home already open. The continuous clock runs on through a suspension.
        .task(id: milestoneCheck) {
            guard let change = model.homeDayChanges(after: Date()) else { return }
            try? await Task.sleep(until: .now + .seconds(max(1, change.timeIntervalSinceNow)), clock: .continuous)
            if !Task.isCancelled { milestoneCheck += 1 }
        }
        .closeInviteLinkDialog(isPresented: $confirmingCloseLink)
        // Waits out any sheet (Settings shows its own copy): one presentation
        // per view, so over a sheet it would be dropped.
        .alert("Invite link", isPresented: Binding(get: { model.invite.notice != nil && !anySheetShowing
                                                           && !model.rootSheetShowing },
                                                   set: { if !$0 { model.invite.notice = nil } })) {
            Button("OK", role: .cancel) { model.invite.notice = nil }
        } message: {
            Text(model.invite.notice ?? "")
        }
    }

    /// Them first: what you open the app to see, then your reply to it. Each
    /// derived value is read once here and handed down as a plain value.
    private func content(unseen: [Moment], card: Moment?) -> some View {
        let partnerName = model.partnerName
        let pendingCount = model.pendingSendCount
        let notice = activeNotice
        let filterOn = model.contentFilterEnabled
        let theirs = model.snapshot.theirs

        return VStack(spacing: 12) {
            // In the scroll content, not pinned above it: a sibling that resizes
            // the scroll view looped layout against the bar (invariant 21).
            if model.isOffline {
                OfflineBanner(pendingCount: pendingCount,
                              mobileDataDenied: model.mobileDataDenied,
                              storageFull: model.storageFullAt != nil,
                              onShowPending: { showingPendingSends = true })
                    .transition(.opacity)
            }
            if let notice, notice.urgent {
                noticeView(notice, partnerName: partnerName)
            }
            PartnerCard(partnerName: partnerName,
                        status: theirs?.moderation(reportedAt: model.hiddenPartnerStatusAt,
                                                   revealed: model.partnerStatusRevealed,
                                                   sealed: model.snapshot.partnerStatusSealed,
                                                   filterEnabled: filterOn),
                        wordsAt: theirs?.wordsAt ?? .distantPast,
                        lastHeartAt: theirs?.lastNudgeAt,
                        partnerHasLeft: model.partnerHasLeft,
                        isNew: model.partnerStatusIsNew,
                        statusArrivals: statusArrivals,
                        heartArrivals: heartArrivals,
                        canReplay: model.canReplayCelebration,
                        onOpen: { showingStatusHistory = true },
                        onReplay: { model.replayCelebration() },
                        onReport: { model.reportPartnerStatus() },
                        onReveal: { model.revealPartnerStatus() })
                .equatable()
                .overlay { HeartBurst(trigger: strongHeartArrivals, strong: true) }
            MyStatusRow(mine: model.snapshot.mine,
                        unsent: model.myStatusWaitingToSend,
                        seenAt: model.myStatusSeenAt,
                        celebrationSent: freshCelebration,
                        onOpen: { picker = StatusPickerRequest() })
                .equatable()
                // Its burst plays over the rows below; only then, or its
                // shadow would fall over the heart's label.
                .zIndex(freshCelebration == nil ? 0 : 1)
                .task(id: freshCelebration?.at) {
                    guard freshCelebration != nil else { return }
                    try? await Task.sleep(for: .seconds(2.2))
                    if !Task.isCancelled { model.celebrationSentShown() }
                }
            NudgeButton(lastSentAt: model.snapshot.lastNudgeSentAt,
                        lastFailedAt: model.snapshot.lastNudgeFailedAt,
                        sending: model.isSendingNudge) {
                await model.sendNudge()
            }
            .overlay(alignment: .top) { HeartBurst(trigger: model.strongHeartsSent, strong: true) }
            sendRow
            dateTurnRow
            if let notice, !notice.urgent {
                noticeView(notice, partnerName: partnerName)
            }
            if let moment = card {
                MomentCard(moment: moment,
                           unseenCount: unseen.count,
                           label: MomentCard.label(for: moment, filterEnabled: filterOn),
                           isOffline: model.isOffline,
                           onOpen: {
                               galleryFromCard = true
                               carouselQueue = model.carouselMoments
                           },
                           fetchThumbnail: { await model.ensureThumbnail(for: moment) },
                           zoom: momentZoom)
                    .equatable()
                    .id(moment.id)
                    .transition(.opacity)
                    .momentArrival(momentArrivals)
            }
            if let memo = model.latestReceivedVoiceMemo {
                voiceMemoRow(memo)
            }
            SyncFooter(inputs: SyncFooterLine.Inputs(
                           partnerName: partnerName,
                           showsSent: showsSent,
                           isOffline: model.isOffline,
                           lastSyncedAt: model.snapshot.lastSyncedAt,
                           isRefreshing: model.isRefreshing,
                           needsICloudAttention: model.readinessMessage != nil,
                           isSending: model.isRetryingUploads || model.isSendingNow || model.isUploading,
                           pendingCount: pendingCount,
                           onlyStatusPending: model.myStatusWaitingToSend,
                           storageFull: model.storageFullAt != nil,
                           isParticipant: model.role == .participant,
                           isRestoring: model.isRestoringHistory,
                           syncFailing: model.syncKeepsFailing),
                       // The list has "Send now", and "Don't send" for a moment sent by mistake.
                       onRetry: { showingPendingSends = true },
                       onSync: { Task { await model.refresh() } })
                .equatable()
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: unseen.first?.id)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // The title is drawn by hand so a long press on it can open the
        // easter egg; `navigationTitle` stays for the back button.
        ToolbarItem(placement: .principal) {
            Text(AppConfig.appName)
                .font(.headline)
                .overlay(alignment: .bottomLeading) { titleThread }
                .onLongPressGesture(minimumDuration: 0.8, pressing: { down in
                    withAnimation(down && !reduceMotion ? .linear(duration: 0.8) : .easeOut(duration: 0.25)) {
                        titlePressing = down
                    }
                }) {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    titlePressing = false
                    showingAnniversary = true
                }
                .accessibilityAddTraits(.isHeader)
                .accessibilityAction(named: Text("Our time together")) {
                    showingAnniversary = true
                }
        }
        ToolbarItem(placement: .topBarLeading) {
            Button {
                showingLibrary = true
            } label: {
                Image(systemName: "photo.stack")
            }
            .disabled(model.history.isEmpty)
            .accessibilityLabel("Moments")
        }
        ToolbarItem(placement: .topBarLeading) {
            let new = model.jar.newCount
            Button {
                showingJar = true
            } label: {
                JarGlyph()
                    .frame(width: 24, height: 24)
                    .overlay(alignment: .topTrailing) {
                        if new > 0 {
                            Circle().fill(Theme.accent).frame(width: 9, height: 9).offset(x: 4, y: -3)
                        }
                    }
            }
            .accessibilityLabel(JarText.button(new: new))
            .accessibilityIdentifier("home.jar")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("Settings")
        }
    }

    // MARK: - Sheets

    /// Every sheet hosts the model's error alert (`presentsModelErrors`): an
    /// error raised while one is up can't present from the root. Sheets inherit
    /// the model from this view's environment.
    private var sheets: HomeSheets {
        HomeSheets(picker: $picker,
                   showingSettings: $showingSettings,
                   composer: $composer,
                   showingVoiceComposer: $showingVoiceComposer,
                   showingLibrary: $showingLibrary,
                   showingStatusHistory: $showingStatusHistory,
                   showingPendingSends: $showingPendingSends,
                   showingAnniversary: $showingAnniversary,
                   showingFreshStart: $showingFreshStart,
                   showingDateTurn: $showingDateTurn,
                   showingJar: $showingJar,
                   recap: $recap,
                   carouselQueue: $carouselQueue,
                   carouselStart: $carouselStart,
                   galleryFromCard: $galleryFromCard,
                   momentZoom: momentZoom)
    }

    // MARK: - Lifecycle

    private func lifecycle(unseenCount: Int) -> HomeLifecycle {
        HomeLifecycle(anySheetShowing: anySheetShowing,
                      homeInFront: homeInFront,
                      unseenCount: unseenCount,
                      voicePlayer: voicePlayer,
                      heartArrivals: $heartArrivals,
                      strongHeartArrivals: $strongHeartArrivals,
                      statusArrivals: $statusArrivals,
                      momentArrivals: $momentArrivals,
                      showsSent: $showsSent,
                      sentPillSeconds: Self.sentPillSeconds,
                      consumePendingRoute: consumePendingRoute)
    }

    // MARK: - Notices

    /// At most one at a time, most urgent first.
    private var activeNotice: HomeNotice? {
        _ = milestoneCheck  // Read, so the day changing redraws this.
        return HomeNotice.pick(from: HomeNotice.Inputs(
            partnerLeft: model.showsPartnerLeftNotice,
            extraMembers: model.invite.extraMembers,
            iCloudProblem: model.readinessMessage,
            offline: model.isOffline,
            clearingHistory: model.isClearingHistory,
            freshStartStuck: model.freshStartNeedsAttention,
            freshStartRequest: model.showsFreshStartRequest,
            milestone: model.milestoneOnHome(),
            specialDay: model.specialDayOnHome(),
            notificationsProblem: model.notificationsNotice,
            closeLink: model.invite.showsClosePrompt,
            widgetTip: model.showsWidgetTip,
            recap: model.recapYearOnHome,
            dateTurns: model.dateTurnSwitchNotice?.on,
            jarNotes: model.jar.noticeCount,
            partnerNewer: model.showsPartnerNewerNotice))
    }

    private func noticeView(_ notice: HomeNotice, partnerName: String) -> some View {
        HomeNoticeView(notice: notice,
                       partnerName: partnerName,
                       isOwner: model.role == .owner,
                       busy: model.invite.isChanging,
                       dateTurnsPlan: model.dateTurnState?.settings.map { DateTurnText.plan($0, me: model.role, partnerName: partnerName,
                                                                                          firstHolder: model.dateTurnState?.nextHolder) },
                       onAction: { act(on: notice) },
                       onDismiss: { dismiss(notice) })
            .equatable()
            // The day's hearts rise once on each phone, the first time its card shows.
            .overlay(alignment: .top) { HeartBurst(trigger: milestoneBursts) }
            .sensoryFeedback(.success, trigger: milestoneBursts)
            .onAppear {
                if case .milestone(let day) = notice, model.claimMilestoneCelebration(day) { milestoneBursts += 1 }
            }
            // Once the hearts have risen, never over them.
            .task(id: milestoneBursts) {
                guard milestoneBursts > 0 else { return }
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled, model.claimReviewPrompt(.milestoneDay) { requestReview() }
            }
    }

    private func act(on notice: HomeNotice) {
        switch notice {
        case .partnerLeft:
            model.unlinkRequested = true
            showingSettings = true
        case .extraMembers:
            showingSettings = true
        case .iCloud:
            Task { await model.refresh() }
        case .freshStartClearing, .freshStartStuck, .freshStartRequest:
            showingFreshStart = true
        case .notificationsOff:
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .closeLink:
            confirmingCloseLink = true
        case .widgetTip:
            model.dismissWidgetTip()
        case .milestone:
            showingAnniversary = true
        case .specialDay:
            picker = StatusPickerRequest(preset: .birthday)
        case .recap(let year):
            recap = RecapRequest(year: year)
            model.dismissRecapNotice()
        case .dateTurns:
            model.dismissDateTurnSwitchNotice()
            showingSettings = true
        case .jar:
            showingJar = true
        case .partnerNewer:
            model.dismissPartnerNewerNotice()
        }
    }

    private func dismiss(_ notice: HomeNotice) {
        switch notice {
        case .partnerLeft: model.dismissPartnerLeftNotice()
        case .freshStartRequest: model.dismissFreshStartRequest()
        case .notificationsOff: model.dismissNotificationsNotice()
        case .closeLink: model.invite.dismissClosePrompt()
        case .recap: model.dismissRecapNotice()
        case .milestone(let day): model.dismissMilestoneNotice(day)
        case .specialDay(let day): model.dismissSpecialDayNotice(day)
        case .dateTurns: model.dismissDateTurnSwitchNotice()
        case .jar: model.dismissJarNotice()
        case .partnerNewer: model.dismissPartnerNewerNotice()
        case .extraMembers, .iCloud, .freshStartClearing, .freshStartStuck, .widgetTip: break
        }
    }

    /// Grows under the title while it's held; fades in instead under Reduce Motion.
    private var titleThread: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(Theme.accent)
                .frame(width: reduceMotion || titlePressing ? geometry.size.width : 0, height: 2)
                .opacity(reduceMotion && !titlePressing ? 0 : 1)
        }
        .frame(height: 2)
        .offset(y: 6)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Nobody is looking at Home otherwise, so nothing "arrives" on it.
    /// A celebration we just sent, once Home is back in front to show it.
    private var freshCelebration: SentCelebration? {
        guard let sent = model.celebrationSent, homeInFront,
              Date().timeIntervalSince(sent.at) < 8 else { return nil }
        return sent
    }

    private var homeInFront: Bool {
        scenePhase == .active && !anySheetShowing && !model.rootSheetShowing
    }

    /// SwiftUI drops a second concurrent presentation, so the composer deep link
    /// is only consumed when it can actually be shown.
    private var anySheetShowing: Bool {
        picker != nil || showingSettings || composer != nil || showingVoiceComposer
            || showingLibrary || showingStatusHistory || showingPendingSends || showingAnniversary
            || showingFreshStart || showingDateTurn || showingJar || !carouselQueue.isEmpty || recap != nil
    }

    /// - Returns: whether a sheet is now on its way up over Home.
    @discardableResult
    private func consumePendingRoute() -> Bool {
        guard let route = model.pendingRoute, !anySheetShowing, !model.rootSheetShowing else { return false }
        model.pendingRoute = nil
        switch route {
        case .compose:
            composer = ComposerRequest()
        case .replyWithPhoto:
            composer = ComposerRequest(opensCamera: true)
        case .anniversary:
            showingAnniversary = true
        case .dateTurn:
            // Only the holder has a turn to act on; the partner's banner just opens Home.
            guard model.dateTurnState?.canPlan == true else { return false }
            showingDateTurn = true
        case .recap(let year):
            recap = RecapRequest(year: year)
        case .newMoments:
            galleryFromCard = false
            carouselQueue = model.carouselMoments
            return !carouselQueue.isEmpty
        case .moment(let id):
            // This model's copy can predate it: the widget and the notification
            // service file pictures while the app sits suspended (a long lock),
            // and the widget draws from the store. Re-read before looking.
            if !model.history.contains(where: { $0.id == id }) { model.reload() }
            // A queued index write holds `history` back: the file itself has it.
            // Neither (an unreadable index): the new arrivals.
            let found = model.history.first(where: { $0.id == id && !$0.isVoice })
                ?? MomentIndex.shared.load().first(where: { $0.id == id && !$0.isVoice })
            let plan = CarouselPlan.opening(found, unseen: model.unseenVisualMoments, arrivals: model.carouselMoments)
            // Set on every way in, never as it closes: a change mid-presentation rebuilds it.
            galleryFromCard = false
            if let start = plan.start { carouselStart = start }
            carouselQueue = plan.queue
            return !carouselQueue.isEmpty
        }
        return true
    }

    // MARK: - Actions

    private var sendRow: some View {
        HStack(spacing: 10) {
            Button {
                composer = ComposerRequest()
            } label: {
                Label("Moment", systemImage: "camera.viewfinder")
            }
            .buttonStyle(SecondaryButtonStyle())

            Button {
                showingVoiceComposer = true
            } label: {
                Label("Voice memo", systemImage: "mic.fill")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    // MARK: - Date turns

    /// Whose turn it is, after the send row; nothing while off or waiting.
    @ViewBuilder
    private var dateTurnRow: some View {
        if let state = model.dateTurnState, let row = DateTurnText.homeRow(
            state,
            pushedThisWeek: state.turn.map { model.snapshot.dateTurnPushedWeek == TurnWeek(turn: $0.number, week: state.thisWeek) } ?? false,
            partnerName: model.partnerName) {
            DateTurnRow(title: row.title, detail: row.detail, mine: row.mine) { showingDateTurn = true }
                .equatable()
                .transition(.opacity)
        }
    }

    // MARK: - Latest voice memo

    /// Plays in place; playing marks it heard, which clears the widget's badge.
    private func voiceMemoRow(_ memo: Moment) -> some View {
        VoiceMemoRow(moment: memo,
                     audioURL: MomentStore.shared.mediaURL(for: memo),
                     player: voicePlayer,
                     filterEnabled: model.contentFilterEnabled) {
            if let url = MomentStore.shared.mediaURL(for: memo),
               voicePlayer.isPlaying(url) {
                voicePlayer.pause()
                return
            }
            fetchingMemoID = memo.id
            Task {
                // Fetches from CloudKit first when the memo isn't cached.
                let fetched = await model.ensureMedia(for: memo)
                // Played only if it's still the one wanted and Home is still in
                // front: under a sheet it would play with no control in sight,
                // and take the audio session from a recording in progress.
                guard fetchingMemoID == memo.id else { return }
                fetchingMemoID = nil
                guard UIApplication.shared.applicationState == .active,
                      !model.homeSheetShowing, !model.rootSheetShowing else { return }
                guard fetched, let url = MomentStore.shared.mediaURL(for: memo) else {
                    model.errorTitle = String(localized: "Can't play that yet")
                    model.errorMessage = model.isOffline
                        ? String(localized: "That voice memo isn't saved on this iPhone, so it can't play while you're offline. It will once you're back online.")
                        : String(localized: "Couldn't fetch that voice memo from iCloud. Try again in a moment.")
                    return
                }
                voicePlayer.play(url, memo: memo)
                model.markSeen(memo)
            }
        } onScrub: {
            model.markSeen(memo)
        }
    }
}

private struct RecapRequest: Identifiable {
    let id = UUID()
    let year: Int
}

/// The composer's sheet, and whether it opens on the camera.
private struct ComposerRequest: Identifiable {
    let id = UUID()
    var opensCamera = false
}

/// The status picker, opened on a preset already picked when a card asked for one.
struct StatusPickerRequest: Identifiable {
    let id = UUID()
    var preset: Mood?
}

/// Home's sheets, apart from its body so neither is one long expression.
private struct HomeSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var picker: StatusPickerRequest?
    @Binding var showingSettings: Bool
    @Binding var composer: ComposerRequest?
    @Binding var showingVoiceComposer: Bool
    @Binding var showingLibrary: Bool
    @Binding var showingStatusHistory: Bool
    @Binding var showingPendingSends: Bool
    @Binding var showingAnniversary: Bool
    @Binding var showingFreshStart: Bool
    @Binding var showingDateTurn: Bool
    @Binding var showingJar: Bool
    @Binding var recap: RecapRequest?
    @Binding var carouselQueue: [Moment]
    @Binding var carouselStart: Moment?
    @Binding var galleryFromCard: Bool
    let momentZoom: Namespace.ID

    private struct Carousel: Identifiable {
        let moments: [Moment]
        let start: Moment
        var id: String { start.id }
    }

    private var carousel: Carousel? {
        guard let start = carouselStart ?? carouselQueue.first else { return nil }
        return Carousel(moments: carouselQueue, start: start)
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: $picker) { request in
                MoodPickerView(initialEmoji: model.snapshot.mine?.emoji ?? "",
                               currentMessage: model.snapshot.mine?.message ?? "",
                               recent: model.recentStatuses,
                               preset: request.preset) { emoji, message, celebration in
                    Task {
                        await model.setStatus(emoji: emoji,
                                              message: message,
                                              celebration: celebration)
                    }
                    if celebration == .birthday { model.noteBirthdayCakeSent() }
                }
                .presentsModelErrors()
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .presentsModelErrors()
            }
            // In the item: state read only in a sheet's closure can arrive stale.
            .sheet(item: $composer) { request in
                MomentComposerView(opensCamera: request.opensCamera) { image, kind, caption, location in
                    Task { await model.sendMoment(image: image, kind: kind, caption: caption, location: location) }
                }
                .presentsModelErrors()
            }
            .sheet(isPresented: $showingVoiceComposer) {
                VoiceMemoComposerView { url, duration, waveform, caption in
                    Task {
                        await model.sendVoiceMemo(fileURL: url,
                                                  duration: duration,
                                                  waveform: waveform,
                                                  caption: caption)
                    }
                }
                .presentsModelErrors()
            }
            // By item: closing keeps the pages drawn as it shrinks back into the card.
            .sheet(item: Binding(get: { carousel },
                                 set: { if $0 == nil { carouselQueue = []; carouselStart = nil } })) {
                MomentGalleryView(moments: $0.moments, startAt: $0.start, continuesIntoHistory: true)
                    .presentsModelErrors()
                    // From the card only: a banner or the widget opens it with no card to grow from.
                    .zoomsFrom(MomentMotion.homeCardZoomID, in: momentZoom,
                               enabled: galleryFromCard && !reduceMotion)
            }
            .sheet(isPresented: $showingLibrary) {
                MomentLibraryView()
                    .presentsModelErrors()
            }
            .sheet(isPresented: $showingStatusHistory) {
                StatusHistoryView()
                    .presentsModelErrors()
            }
            .sheet(isPresented: $showingPendingSends) {
                PendingSendsView()
                    .presentsModelErrors()
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingAnniversary) {
                EasterEggView()
                    .presentsModelErrors()
            }
            .sheet(isPresented: $showingFreshStart) {
                NavigationStack {
                    FreshStartView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showingFreshStart = false }
                            }
                        }
                }
                .presentsModelErrors()
            }
            .sheet(isPresented: $showingDateTurn) {
                DateTurnSheet()
                    .presentsModelErrors()
            }
            // Hosts its own error alert, under its own sheets.
            .sheet(isPresented: $showingJar) {
                JarView()
            }
            .sheet(item: $recap) { request in
                NavigationStack {
                    RecapView(year: request.year)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { recap = nil }
                            }
                        }
                }
                .presentsModelErrors()
            }
    }
}

/// Routes, the status read receipt, arrivals and announcements: everything
/// Home does on a change rather than draws.
private struct HomeLifecycle: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.requestReview) private var requestReview
    let anySheetShowing: Bool
    let homeInFront: Bool
    let unseenCount: Int
    let voicePlayer: VoicePlayer
    @Binding var heartArrivals: Int
    @Binding var strongHeartArrivals: Int
    @Binding var statusArrivals: Int
    @Binding var momentArrivals: Int
    @Binding var showsSent: Bool
    let sentPillSeconds: TimeInterval
    /// Whether a sheet is now on its way up over Home.
    let consumePendingRoute: () -> Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: model.pendingRoute) { _, route in
                if route != nil { _ = consumePendingRoute() }
            }
            // `onChange` misses a route latched while this view wasn't mounted, so
            // consume any pending one on mount too. Their status counts as seen on
            // arrival — unless that route (a banner tap at launch) covers it at once.
            .onAppear {
                if !consumePendingRoute() { model.markPartnerStatusSeen() }
            }
            // A deep link that arrived while another sheet was up stays latched;
            // present it once that sheet closes instead of silently dropping it.
            .onChange(of: anySheetShowing) { _, showing in
                // Root-level presentations (the anniversary prompt) wait on this.
                model.homeSheetShowing = showing
                guard !showing else {
                    // Otherwise the memo plays on under the sheet with no control in sight;
                    // paused, not stopped, so it keeps its place.
                    voicePlayer.pause()
                    return
                }
                // A status that landed under a sheet is seen once it's uncovered —
                // unless a queued route just covered it again.
                let covered = consumePendingRoute()
                model.homeSheetShowing = covered
                guard !covered else { return }
                model.markPartnerStatusSeen()
            }
            .onChange(of: model.rootSheetShowing) { _, showing in
                if showing {
                    voicePlayer.pause()
                } else if !consumePendingRoute() {
                    model.markPartnerStatusSeen()
                }
            }
            // Arrivals while Home is in front: the card updates in place under the
            // system banner, with a soft haptic.
            .onChange(of: model.snapshot.theirs?.lastNudgeAt) { old, new in
                guard let new, new > old ?? .distantPast, homeInFront else { return }
                heartArrivals += 1
                if AnnouncementPolicy.isStrongHeart(model.snapshot.theirs?.nudgeBurst) {
                    strongHeartArrivals += 1
                    HeartBurst.beat()
                }
            }
            // Their status, new since it was last on this screen — landing now or
            // waiting since you were away: the glow once, then it counts as shown.
            // Keyed on "new" too: revealing hidden words makes them new, and seen.
            .task(id: "\(model.snapshot.theirs?.wordsAt.timeIntervalSince1970 ?? 0)-\(homeInFront)-\(model.partnerStatusIsNew)") {
                guard homeInFront else { return }
                if model.partnerStatusIsNew { statusArrivals += 1 }
                try? await Task.sleep(for: .seconds(1.2))
                if !Task.isCancelled { model.markPartnerStatusShown() }
            }
            .onChange(of: unseenCount) { old, new in
                if new > old, homeInFront { momentArrivals += 1 }
            }
            // A strong heart has its own beat.
            .sensoryFeedback(trigger: heartArrivals) { _, _ in
                AnnouncementPolicy.isStrongHeart(model.snapshot.theirs?.nudgeBurst) ? nil : .impact(flexibility: .soft)
            }
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: statusArrivals)
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: momentArrivals)
            .task(id: model.sendConfirmedAt) {
                guard let at = model.sendConfirmedAt, Date().timeIntervalSince(at) < sentPillSeconds else { return }
                withAnimation(reduceMotion ? .smooth : Theme.Motion.pop) { showsSent = true }
                AccessibilityNotification.Announcement(String(localized: "Sent to \(model.partnerName)")).post()
                try? await Task.sleep(for: .seconds(sentPillSeconds))
                withAnimation(.smooth) { showsSent = false }
                // After the "Sent" has gone, not over it.
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled, model.claimReviewPrompt(.sent) { requestReview() }
            }
            // Torn down with a sheet up (an unlink, a block) never fires the change
            // above; a flag left true would hold the anniversary prompt back for good.
            .onAppear { model.homeSheetShowing = anySheetShowing }
            .onDisappear {
                model.homeSheetShowing = false
                // Its Lock Screen controls would outlive it.
                voicePlayer.stop()
            }
            // The status read receipt: their status counts as seen whenever it is
            // on this screen in the foreground — on arrival (above), and on every return.
            .onChange(of: model.snapshot.theirs?.updatedAt) { _, _ in model.markPartnerStatusSeen() }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                model.markPartnerStatusSeen()
                Task { await model.checkNotificationSettings() }
            }
            .task { await model.checkNotificationSettings() }
            // The card and the footer change silently; VoiceOver hears both.
            .onChange(of: model.isOffline) { _, offline in
                guard offline else { return }
                AccessibilityNotification.Announcement(String(localized: "You're offline. What you send waits on this iPhone.")).post()
            }
            // The clear only runs while the app is in front; a sleeping screen ends it.
            .onChange(of: model.isClearingHistory, initial: true) { _, clearing in
                model.keepAwake(.freshStartClear, clearing)
                guard clearing else { return }
                AccessibilityNotification.Announcement(String(localized: "Clearing your shared history. Keep \(AppConfig.appName) open until it finishes.")).post()
            }
            .onDisappear { model.keepAwake(.freshStartClear, false) }
            .onChange(of: model.freshStartPhase) { old, new in
                guard case .clearing = old else { return }
                if case .clearing = new { return }
                AccessibilityNotification.Announcement(String(localized: "Your shared history is cleared on this iPhone.")).post()
            }
    }
}

#if DEBUG
#Preview("Home") {
    HomeView()
        .environment(AppModel.previewModel())
        .tint(Theme.accent)
}
#endif
