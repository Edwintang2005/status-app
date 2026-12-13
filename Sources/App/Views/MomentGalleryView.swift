import CoreLocation
import SwiftUI

/// Swipe back through the whole history: photos, voice memos, save/share.
/// Full media is kept only for the newest `AppConfig.momentImageCacheLimit`;
/// past that a page shows the kept thumbnail and fetches the rest on arrival.
struct MomentGalleryView: View {
    /// The pages as opened, or the whole history once continued into it;
    /// `moments` drops any that has since left the history.
    @State private var opened: [Moment]
    let startAt: Moment
    /// Home's gallery: its last card pulled on and let go, the rest of their
    /// pictures follow (`GalleryPaging.continuation`).
    private let continuesIntoHistory: Bool
    /// Their pictures go on past the opened ones; worked out as it opens.
    @State private var hasMore = false
    @State private var pull = GalleryPaging.PullPastEnd()
    @State private var continued = false
    /// The cards opened with, once continued: the bars stay full past them.
    @State private var openedIDs: [String] = []
    /// The top card's horizontal drag, as drawn (`CardStack.resisted` where it can't go).
    /// Read only by `CardPose`, so a drag redraws the cards' poses, not the gallery.
    @State private var dragX: CGFloat = 0
    /// Decided once per drag: one that starts up or down is never the card's, however it bends.
    @State private var dragAxis: Axis?
    /// Cleared by the system as well as the finger: a cancelled drag never reaches `onEnded`.
    @GestureState private var touching = false
    @State private var pinching = false
    @State private var stackWidth: CGFloat = 360
    /// The card the continuation flew off, kept drawn as it goes: the history's
    /// order may not put it just before the card it lands on.
    @State private var flown: Moment?

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var selection: String
    @State private var saveState: SaveState = .idle
    /// One player for the whole gallery, so swiping on never layers two voices.
    @State private var player = VoicePlayer()
    /// Ids currently being pulled back from CloudKit.
    @State private var loading: Set<String> = []
    /// Ids whose fetch failed, so we show a message instead of a forever-spinner.
    @State private var unavailable: Set<String> = []
    /// Filter-hidden captions the user chose to see.
    @State private var revealedCaptions: Set<String> = []
    /// The moment whose caption a tap opened in full: the picture shrinks to make room.
    @State private var expandedCaption: String?
    @State private var reporting: Moment?
    /// Reported here: gone at once, even when the history it leaves is empty.
    @State private var reported: Set<String> = []
    /// A reply's composer, over the gallery: sending returns here.
    @State private var replying: ReplyKind?
    @State private var choosingReply = false
    /// An own moment whose caption is being edited, and the words so far.
    @State private var editingCaption: Moment?
    @State private var captionDraft = ""
    @State private var deleting: Moment?
    /// Tapped: every page's time reads as the full date until tapped again.
    @State private var showsFullDate = false
    @State private var starTaps = 0
    /// Where each page's picture was taken, once named (`PlaceNames`).
    @State private var places: [String: String] = [:]
    /// The photo open full screen (`PhotoViewer`), zooming out of its page.
    @State private var viewing: ViewedPhoto?
    @Namespace private var photoZoom
    /// Pictures that have developed on their first look (`MomentMotion.develops`).
    @State private var developed: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var zoomsIntoViewer: Bool {
        guard #available(iOS 18, *) else { return false }
        return !reduceMotion
    }

    private enum ReplyKind: String, Identifiable {
        case moment, voiceMemo
        var id: String { rawValue }
    }

    init(moments: [Moment], startAt: Moment, continuesIntoHistory: Bool = false) {
        _opened = State(initialValue: moments)
        self.startAt = startAt
        self.continuesIntoHistory = continuesIntoHistory
        _selection = State(initialValue: startAt.id)
    }

    /// Deleted here or by its sender: its page goes. An index that couldn't be
    /// read is empty, which isn't everything deleted.
    private var moments: [Moment] {
        let here = model.historyByID
        let shown = opened.filter { !reported.contains($0.id) }
        return here.isEmpty ? shown : shown.filter { here[$0.id] != nil }
    }

    private func settle(on pages: [String]) {
        if let gone = flown, model.historyByID[gone.id] == nil { flown = nil }
        guard let next = GalleryPaging.settle(selection, order: opened.map(\.id), remaining: pages) else {
            return dismiss()
        }
        if next != selection { selection = next }
    }

    /// By id, not a walk of the pages: `selection` is always one of them (`settle`).
    private var current: Moment? {
        guard !reported.contains(selection) else { return nil }
        let here = model.historyByID
        return here.isEmpty ? opened.first { $0.id == selection } : here[selection]
    }

    /// The model's copy: `moments` was taken when the gallery opened, and an
    /// edited caption (here, or the partner's arriving) is newer.
    private func live(_ moment: Moment) -> Moment {
        model.historyByID[moment.id] ?? moment
    }

    var body: some View {
        let partnerName = model.partnerName
        let filterOn = model.contentFilterEnabled
        // Once per body: a padded history is 5,000 pages.
        let pages = moments

        NavigationStack {
            ZStack {
                Theme.Background()

                if pages.isEmpty {
                    ContentUnavailableView("Nothing here yet",
                                           systemImage: "photo.on.rectangle.angled")
                } else {
                    // `settle` keeps `selection` among the pages; the fallback is only for the update that removes it.
                    let index = pages.firstIndex { $0.id == selection } ?? 0
                    let drag = cardDrag(pages, at: index)
                    VStack(spacing: 16) {
                        Spacer(minLength: 0)
                        cardStack(pages, at: index, partnerName: partnerName, filterOn: filterOn)
                            // A pinched photo covers the caption and heart below it, not the reverse.
                            .raisedWhilePinched()
                        pageText(live(pages[index]), partnerName: partnerName, filterOn: filterOn)
                            // Over its buttons: a swipe that starts on "Send a heart back" moves the card, never sends one.
                            .highPriorityGesture(drag)
                        Spacer(minLength: 0)
                        // Clear of the progress bars.
                        Color.clear.frame(height: 24)
                    }
                    .padding(.horizontal, 20)
                    // Under the drag, so a swipe that starts on the bars or "Earlier" still moves the card.
                    .overlay(alignment: .bottom) { bottomRow(pages, at: index) }
                    // The whole page drags the top card, not just the picture.
                    .contentShape(Rectangle())
                    .gesture(drag)
                    .onPreferenceChange(PinchZoomActiveKey.self) { [pinching = $pinching] in pinching.wrappedValue = $0 }
                    .onChange(of: touching) { _, down in
                        guard !down else { return }
                        // After this turn's `onEnded`, which clears the axis of a drag that finished.
                        Task { @MainActor in
                            guard dragAxis != nil else { return }
                            dragAxis = nil
                            springBack()
                        }
                    }
                    // VoiceOver's three-finger swipe.
                    .accessibilityScrollAction { edge in
                        switch edge {
                        case .trailing: step(pages, from: index, by: 1)
                        case .leading: step(pages, from: index, by: -1)
                        default: break
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if let current {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            model.setFavourite(current, !current.isFavourite)
                            starTaps += 1
                        } label: {
                            Image(systemName: current.isFavourite ? "star.fill" : "star")
                                .contentTransition(.symbolEffect(.replace))
                        }
                        // The tap, not the state: swiping between starred and not would buzz.
                        .sensoryFeedback(.selection, trigger: starTaps)
                        .accessibilityLabel("Favourite")
                        .accessibilityValue(current.isFavourite ? "On" : "Off")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    exportButton
                }
                if let current, current.fromMe, current.kind.isSupported || current.canDelete() {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if current.kind.isSupported {
                                Button {
                                    captionDraft = current.caption
                                    editingCaption = current
                                } label: {
                                    Label("Edit caption…", systemImage: "pencil")
                                }
                            }
                            if current.canDelete() {
                                Button(role: .destructive) {
                                    deleting = current
                                } label: {
                                    Label("Delete for both of you…", systemImage: "trash")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("More")
                    }
                }
                if let current, !current.fromMe {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if current.moderatedCaption(revealed: revealedCaptions.contains(current.id),
                                                        filterEnabled: filterOn)?.isPlaceholder == true {
                                Button {
                                    revealedCaptions.insert(current.id)
                                } label: {
                                    Label("Show hidden caption", systemImage: "eye")
                                }
                            }
                            WidgetPictureToggle(moment: current)
                            Button(role: .destructive) {
                                reporting = current
                            } label: {
                                Label("Report…", systemImage: "flag")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("More")
                    }
                }
            }
            .alert("Edit caption", isPresented: $editingCaption.isPresent()) {
                TextField("Caption", text: $captionDraft)
                Button("Save") {
                    if let editing = editingCaption {
                        let words = captionDraft
                        Task { await model.editCaption(of: editing, to: words) }
                    }
                    editingCaption = nil
                }
                Button("Cancel", role: .cancel) { editingCaption = nil }
            } message: {
                Text("\(partnerName) sees the new caption, quietly. Leave it empty to remove it.")
            }
            // Gone from the history, so the stack moves on (`settle`), as after a delete.
            .reportMomentDialog($reporting, model: model) { reported.insert($0.id) }
            .fullScreenCover(item: $viewing) { photo in
                PhotoViewer(photo: photo, zooms: zoomsIntoViewer)
                    .zoomsFrom(photo.id, in: photoZoom, enabled: zoomsIntoViewer)
            }
            .deleteMomentDialog($deleting, model: model)
            .onChange(of: pages.map(\.id)) { _, ids in settle(on: ids) }
            .onChange(of: model.isOffline) { _, offline in
                guard !offline else { return }
                unavailable.removeAll()
                Task {
                    await loadIfNeeded()
                    markCurrentPhotoSeen()
                }
            }
            .task(id: selection) {
                saveState = .idle
                // Paging away from a memo stops it.
                player.stop()
                await loadIfNeeded()
                guard !Task.isCancelled else { return }
                markCurrentPhotoSeen()
            }
            // A memo counts as heard once it plays, not when its page shows —
            // the same rule as the home screen's memo row.
            .onChange(of: player.isPlaying) { _, playing in
                guard playing, let moment = current, moment.isVoice,
                      let url = MomentStore.shared.mediaURL(for: moment),
                      player.currentURL == url else { return }
                model.markSeen(moment, deferringWidgetReload: true)
            }
            // Again as the history changes: their remaining pictures may be deleted under it.
            .task(id: model.history.count) {
                guard continuesIntoHistory else { return }
                hasMore = GalleryPaging.continuation(of: opened, history: model.history).next != nil
            }
            .onDisappear {
                player.stop()
                // One widget reload for the pages seen, not one per page.
                model.flushWidgetReload()
            }
            .alert("Couldn't save", isPresented: saveFailedBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                if case .failed(let message) = saveState { Text(message) }
            }
            .sheet(item: $replying) { kind in
                replyComposer(kind)
            }
        }
    }

    /// A new moment of its own — nothing links it to the one it answers.
    @ViewBuilder
    private func replyComposer(_ kind: ReplyKind) -> some View {
        switch kind {
        case .moment:
            MomentComposerView { image, kind, caption, location in
                Task { await model.sendMoment(image: image, kind: kind, caption: caption, location: location) }
            }
            .presentsModelErrors()
        case .voiceMemo:
            VoiceMemoComposerView { url, duration, waveform, caption in
                Task {
                    await model.sendVoiceMemo(fileURL: url, duration: duration,
                                              waveform: waveform, caption: caption)
                }
            }
            .presentsModelErrors()
        }
    }

    private var saveFailedBinding: Binding<Bool> {
        Binding(
            get: { if case .failed = saveState { return true } else { return false } },
            set: { if !$0 { saveState = .idle } }
        )
    }

    /// The progress bars, and on the last of what's new the way on into the
    /// history, which the bars fade back for as it's pulled.
    private func bottomRow(_ pages: [Moment], at index: Int) -> some View {
        let progress = CardStack.progress(of: selection, pages: pages.map(\.id),
                                          openedWith: continued ? openedIDs : nil)
        return BottomRow(progress: progress,
                         hints: offersMore && index == pages.count - 1,
                         pull: $pull,
                         position: pages.count > 1 ? String(localized: "\(index + 1) of \(pages.count)") : nil,
                         onNext: index + 1 < pages.count ? { step(pages, from: index, by: 1) } : nil,
                         onPrevious: index > 0 ? { step(pages, from: index, by: -1) } : nil,
                         onEarlier: continueIntoHistory)
    }

    private var offersMore: Bool { continuesIntoHistory && hasMore && !continued }

    // MARK: - The stack

    /// The top card and the two under it; the one swiped away last waits off to
    /// the left to come back (`CardStack.window`).
    private func cardStack(_ pages: [Moment], at index: Int, partnerName: String, filterOn: Bool) -> some View {
        var cards = CardStack.window(index: index, count: pages.count).map { (moment: pages[$0], depth: $0 - index) }
        if let flown, !cards.contains(where: { $0.moment.id == flown.id }) { cards.append((flown, -1)) }
        return ZStack {
            ForEach(cards, id: \.moment.id) { card in
                let top = card.depth == 0
                self.card(live(card.moment), partnerName: partnerName, filterOn: filterOn, top: top,
                          pages: pages, index: index)
                    .modifier(CardPose(depth: card.depth, drag: top ? $dragX : .constant(0), width: stackWidth,
                                       reduceMotion: reduceMotion))
                    .zIndex(card.depth < 0 ? 1 : -Double(card.depth))
                    .allowsHitTesting(top)
                    .accessibilityHidden(!top)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stackWidth = $0 }
        // Room for the cards peeking out underneath, the lowest tilted.
        .padding(.bottom, 40)
    }

    @ViewBuilder
    private func card(_ moment: Moment, partnerName: String, filterOn: Bool, top: Bool,
                      pages: [Moment], index: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        Group {
            if moment.isVoice {
                VStack(spacing: 12) {
                    VoicePlaybackCard(moment: moment,
                                      audioURL: MomentStore.shared.mediaURL(for: moment),
                                      player: player)
                    if !MomentStore.shared.hasAudio(for: moment.id) {
                        fetchStatus(for: moment)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !moment.kind.isSupported {
                UnsupportedMomentView(compact: false)
            } else {
                // Own view with its own load, so a card decodes only when it's near the top.
                GalleryImageView(momentID: moment.id,
                                 summary: String(localized: "\(moment.noun) from \(attribution(moment, partnerName: partnerName, filterOn: filterOn))"),
                                 isLoading: loading.contains(moment.id),
                                 isUnavailable: unavailable.contains(moment.id),
                                 isOffline: model.isOffline,
                                 develops: opened.first { $0.id == moment.id }
                                     .map { MomentMotion.develops($0, developed: developed) } ?? false,
                                 isTop: top,
                                 zoom: photoZoom,
                                 // The last card only: from an earlier one it would skip the rest of what's new.
                                 showMore: top && offersMore && index == pages.count - 1
                                     ? { continueIntoHistory() } : nil,
                                 onNext: top && index + 1 < pages.count ? { step(pages, from: index, by: 1) } : nil,
                                 onPrevious: top && index > 0 ? { step(pages, from: index, by: -1) } : nil,
                                 onDeveloped: { developed.insert(moment.id) }) { viewing = $0 }
            }
        }
        // Opaque, so the cards underneath never show through a placeholder. Not clipped: a pinch grows past it.
        .background(shape.fill(Color(uiColor: .secondarySystemGroupedBackground)))
        .shadow(color: .black.opacity(top ? 0.12 : 0.08), radius: top ? 24 : 12, y: top ? 12 : 6)
    }

    private func cardDrag(_ pages: [Moment], at index: Int) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($touching) { _, down, _ in down = true }
            .onChanged { value in
                let x = value.translation.width
                if dragAxis == nil { dragAxis = CardStack.isSideways(value.translation) ? .horizontal : .vertical }
                guard dragAxis == .horizontal, !pinching else { return }
                dragX = CardStack.drawn(x, hasNext: index + 1 < pages.count, hasPrevious: index > 0)
                if offersMore, index == pages.count - 1 { pull.pulled(to: CardStack.pull(x)) }
            }
            .onEnded { value in
                let sideways = dragAxis == .horizontal
                dragAxis = nil
                let armed = pull.armed
                guard sideways, !pinching else { return springBack() }
                switch CardStack.release(translation: value.translation.width,
                                         predicted: value.predictedEndTranslation.width,
                                         width: stackWidth,
                                         hasNext: index + 1 < pages.count, hasPrevious: index > 0,
                                         pullArmed: armed && offersMore) {
                case .next: go(to: pages[index + 1].id, forward: true)
                case .back: go(to: pages[index - 1].id, forward: false)
                case .springBack: springBack()
                case .continueIntoHistory: continueIntoHistory()
                }
            }
    }

    /// VoiceOver's way through, and the scroll action's.
    private func step(_ pages: [Moment], from index: Int, by offset: Int) {
        let to = index + offset
        guard pages.indices.contains(to) else { return }
        go(to: pages[to].id, forward: offset > 0)
    }

    private func go(to id: String, forward: Bool) {
        let motion: Animation = reduceMotion ? .easeInOut(duration: 0.2)
            : forward ? .easeIn(duration: 0.34) : .smooth(duration: 0.36)
        withAnimation(motion) {
            flown = nil
            dragX = 0
            pull = GalleryPaging.PullPastEnd()
            selection = id
        }
    }

    private func springBack() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0.3)) {
            dragX = 0
            pull = GalleryPaging.PullPastEnd()
        }
    }

    /// The last card flies off as any other, and the rest of their pictures follow under it.
    private func continueIntoHistory() {
        guard !continued else { return }
        let onward = GalleryPaging.continuation(of: opened, history: model.history)
        guard let next = onward.next else { return springBack() }
        let leaving = current
        openedIDs = moments.map(\.id)
        continued = true
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .easeIn(duration: 0.34)) {
            opened = onward.pages
            dragX = 0
            pull = GalleryPaging.PullPastEnd()
            selection = next
            flown = leaving
        }
        // Gone once it's off the screen: a card swiped back comes from the history's order.
        Task {
            try? await Task.sleep(for: .seconds(0.4))
            if flown?.id == leaving?.id { flown = nil }
        }
    }

    // MARK: - The words under it

    @ViewBuilder
    private func pageText(_ moment: Moment, partnerName: String, filterOn: Bool) -> some View {
        let attribution = attribution(moment, partnerName: partnerName, filterOn: filterOn)
        VStack(spacing: 5) {
            if let caption = moment.moderatedCaption(revealed: revealedCaptions.contains(moment.id),
                                                     filterEnabled: filterOn) {
                if caption.isPlaceholder {
                    Text(caption.text)
                        .font(Theme.rounded(15))
                        .foregroundStyle(Theme.mutedText)
                } else {
                    let expanded = expandedCaption == moment.id
                    // As many lines as fit; a tap gives it all of them, the picture yielding.
                    Text(caption.text)
                        .font(Theme.rounded(20, .semibold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: expanded)
                        .layoutPriority(expanded ? 1 : 0)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(Theme.Motion.settle) { expandedCaption = expanded ? nil : moment.id }
                        }
                        .accessibilityIdentifier("gallery.caption")
                }
            }
            Button {
                showsFullDate.toggle()
            } label: {
                Text(showsFullDate ? self.attribution(moment, partnerName: model.partnerName,
                                                      filterOn: filterOn, fullDate: true) : attribution)
                    .font(Theme.rounded(13))
                    .foregroundStyle(Theme.mutedText)
                    .multilineTextAlignment(.center)
                    // A 13 pt line is a small target: 44 pt tall to tap.
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                    // Swapped outright, never animated: a cross-fade drew both
                    // wordings at once, and an eased frame slid the new one in.
                    .transaction { $0.animation = nil }
            }
            // No press dimming: with the swap it blinked the line out and back.
            .buttonStyle(UndimmedButtonStyle())
            .accessibilityHint(showsFullDate ? "Shows how long ago" : "Shows the full date and time")
            .accessibilityIdentifier("gallery.attribution")
            // Here, not in the line: a moment without a place gets no view, so no gap.
            .task(id: "\(moment.id)-\(loading.contains(moment.id))") {
                // The full copy carries the place: a page showing only the thumbnail asks again once it lands.
                guard !moment.isVoice, moment.kind.isSupported, !loading.contains(moment.id),
                      places[moment.id] == nil else { return }
                if let place = await PlaceNames.shared.name(for: moment.id) { places[moment.id] = place }
            }
            if let place = places[moment.id] {
                PlaceLine(place: place)
            }
            if moment.fromMe, model.readReceiptsEnabled {
                // Held in place before it's seen, so the eye can blink as "Seen"
                // arrives rather than appear unanimated with its row.
                let seen = seenLine(moment)
                Label(seen ?? String(localized: "Seen"), systemImage: "eye.fill")
                    .font(Theme.rounded(12))
                    .foregroundStyle(Theme.mutedText)
                    // Only the fade and the blink move: the hidden stand-in's words swap outright.
                    .contentTransition(.identity)
                    .symbolEffect(.bounce, value: seen != nil)
                    .opacity(seen == nil ? 0 : 1)
                    .accessibilityHidden(seen == nil)
                    .animation(Theme.Motion.settle, value: seen != nil)
                    .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: seen != nil) { old, new in
                        !old && new
                    }
                    // Last, so the effects above are per moment too: swiping onto a seen card isn't its arrival.
                    .id(moment.id)
            }
            // Answer what you're looking at: the banner's "Send a heart back", here
            // too, or a moment back.
            if !moment.fromMe {
                VStack(spacing: 10) { answerButtons }
                    .padding(.top, 10)
            }
        }
    }

    /// One card's photo. Loads (and re-checks after a CloudKit fetch
    /// finishes) on appearance, decoding off the main thread, and releases the
    /// decode once its card leaves the stack: every decoded photo of a long
    /// history risks a jetsam. Without the full file (past the media cache,
    /// offline) the kept thumbnail stands in, labelled.
    private struct GalleryImageView: View {
        let momentID: String
        /// What VoiceOver reads for the picture itself; the caption is read below it.
        let summary: String
        let isLoading: Bool
        let isUnavailable: Bool
        let isOffline: Bool
        /// Its first look: it develops like a print, once it's on top.
        let develops: Bool
        /// Under the top card, a first look waits undeveloped.
        let isTop: Bool
        /// What the full-screen viewer zooms out of.
        let zoom: Namespace.ID
        /// VoiceOver's way on into the history, the pull's stand-in.
        let showMore: (() -> Void)?
        /// VoiceOver's swipes through the stack.
        let onNext: (() -> Void)?
        let onPrevious: (() -> Void)?
        let onDeveloped: () -> Void
        /// A tap: the whole photo, full screen.
        let onOpen: (ViewedPhoto) -> Void
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        /// `0` washed out, `1` developed.
        @State private var development = 1.0
        @State private var image: UIImage?
        @State private var isPreview = false
        /// `isTop` as it is now, for the load: the property is the value when the load began.
        @State private var onTop = false

        var body: some View {
            // A container, not a `Group`: a group's modifiers attach to each
            // branch, so swapping branches would fire `onDisappear` and drop the image.
            ZStack {
                if let image {
                    // Always the centred square, whatever frame the file keeps.
                    SquareFill {
                        Image(uiImage: image).resizable().scaledToFill()
                            .saturation(0.15 + 0.85 * development)
                            .brightness(0.3 * (1 - development))
                            .blur(radius: 10 * (1 - development))
                    }
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .zoomSource(id: momentID, in: zoom, cornerRadius: 28)
                        // On the clipped square: the filled image's own frame overhangs it.
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(summary)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Shows the whole photo")
                        .accessibilityAction { open(image) }
                        .accessibilityActions {
                            if let onNext { Button("Next moment", action: onNext) }
                            if let onPrevious { Button("Previous moment", action: onPrevious) }
                            if let showMore { Button("Show all their pictures", action: showMore) }
                        }
                        .accessibilityIdentifier("gallery.photo")
                        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        // The square crops it; a tap shows all of it.
                        .onTapGesture { open(image) }
                        // Over the photo, not under it: the page centres its content,
                        // and a note coming and going would shift the picture.
                        .overlay(alignment: .bottom) {
                            if isPreview { previewNote.padding(12) }
                        }
                        // Two-finger, so it never fights the one-finger page swipe.
                        .pinchToZoom()
                } else {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            if isLoading {
                                VStack(spacing: 10) {
                                    ProgressView()
                                    Text("Fetching from iCloud…")
                                        .font(Theme.rounded(13))
                                        .foregroundStyle(Theme.mutedText)
                                }
                            } else if isUnavailable {
                                Label(isOffline ? "Loads when you're back online" : "Couldn't load this one",
                                      systemImage: isOffline ? "wifi.slash" : "icloud.slash")
                                    .font(Theme.rounded(14))
                                    .foregroundStyle(Theme.mutedText)
                            } else {
                                Image(systemName: "photo")
                                    .font(.system(size: 30))
                                    .foregroundStyle(Theme.mutedText)
                            }
                        }
                }
            }
            .onDisappear { image = nil }
            // Keyed on `isLoading` and `isUnavailable` too, so a finished fetch —
            // or the reconnect clearing the failure — re-runs this and picks up the file.
            .task(id: "\(momentID)-\(isLoading)-\(isUnavailable)") {
                guard image == nil || isPreview else { return }
                let id = momentID
                let loaded = await Task.detached(priority: .userInitiated) { () -> (UIImage?, Bool) in
                    if let full = MomentStore.shared.image(for: id) { return (full, false) }
                    return (MomentStore.shared.thumbnail(for: id), true)
                }.value
                guard !Task.isCancelled else { return }
                let firstLook = image == nil && loaded.0 != nil && develops
                if firstLook, !reduceMotion { development = 0 }
                image = loaded.0
                isPreview = loaded.0 != nil && loaded.1
                // The picture arrives (zooming in, from Home's card), then develops.
                if firstLook, onTop { develop(after: 0.35) }
            }
            .onAppear { onTop = isTop }
            .onChange(of: isTop) { _, top in
                onTop = top
                if top, image != nil, development < 1 { develop(after: 0.15) }
            }
        }

        private func develop(after delay: Double) {
            onDeveloped()
            withAnimation(.easeOut(duration: 1.4).delay(delay)) { development = 1 }
        }

        private func open(_ image: UIImage) {
            onOpen(ViewedPhoto(id: momentID, image: image, summary: summary, isPreview: isPreview))
        }

        @ViewBuilder
        private var previewNote: some View {
            Group {
                if isLoading {
                    Label("Fetching full size…", systemImage: "icloud.and.arrow.down")
                } else if isOffline {
                    Label("Preview · full size loads when you're back online", systemImage: "wifi.slash")
                } else if isUnavailable {
                    Label("Preview · full size couldn't load", systemImage: "icloud.slash")
                }
            }
            .font(Theme.rounded(12))
            .foregroundStyle(Theme.mutedText)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
        }
    }

    /// A memo's card is drawn from metadata, so a missing recording is a line
    /// of text under it rather than a placeholder in its place.
    @ViewBuilder
    private func fetchStatus(for moment: Moment) -> some View {
        if loading.contains(moment.id) {
            Label("Fetching from iCloud…", systemImage: "icloud.and.arrow.down")
                .font(Theme.rounded(13))
                .foregroundStyle(Theme.mutedText)
        } else if unavailable.contains(moment.id) {
            Label(model.isOffline ? "Plays once you're back online" : "Couldn't load this one",
                  systemImage: model.isOffline ? "wifi.slash" : "icloud.slash")
                .font(Theme.rounded(13))
                .foregroundStyle(Theme.mutedText)
        }
    }

    @ViewBuilder
    private var answerButtons: some View {
        HeartBackButton(prominent: false)
        // A button, not a `Menu`: a menu tracks its own touch, so a swipe that starts on it picks an item.
        Button {
            choosingReply = true
        } label: {
            Label("Send a moment", systemImage: "paperplane.fill")
        }
        .buttonStyle(SecondaryButtonStyle())
        .confirmationDialog("Send a moment", isPresented: $choosingReply, titleVisibility: .hidden) {
            Button("Photo or doodle") { reply(with: .moment) }
            Button("Voice memo") { reply(with: .voiceMemo) }
        }
    }

    /// A playing memo would bleed into a new recording.
    private func reply(with kind: ReplyKind) {
        player.stop()
        replying = kind
    }

    /// Shows the name attached at send time; falls back to the current partner
    /// name only when the record carries none (or the filter hides it).
    private func attribution(_ moment: Moment, partnerName: String, filterOn: Bool,
                             fullDate: Bool = false) -> String {
        let who = moment.fromMe
            ? String(localized: "You")
            : moment.displaySenderName(fallback: partnerName, filterEnabled: filterOn)
        let when = fullDate
            ? moment.sentAt.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
            : moment.sentAt.relativeWording()
        guard moment.captionEditedAt != nil else { return "\(who) · \(when)" }
        return String(localized: "\(who) · \(when) · Edited")
    }

    /// "Seen 2 hours ago" on own moments — read receipts on, partner confirmed.
    /// `.distantPast` means seen before per-moment timestamps existed.
    private func seenLine(_ moment: Moment) -> String? {
        guard model.readReceiptsEnabled, moment.fromMe,
              let seenAt = moment.seenByPartnerAt else { return nil }
        guard seenAt > .distantPast else { return String(localized: "Seen") }
        return String(localized: "Seen \(seenAt.relativeWording())")
    }

    /// A picture counts as looked at once it's on screen: its file is here
    /// after the load, so "Couldn't load this one" never sends a "Seen".
    private func markCurrentPhotoSeen() {
        guard let moment = current, !moment.isVoice,
              MomentStore.shared.hasImage(for: moment.id) else { return }
        model.markSeen(moment, deferringWidgetReload: true)
    }

    // MARK: - Lazy loading

    private func loadIfNeeded() async {
        guard let moment = current, moment.kind.isSupported,
              !MomentStore.shared.hasMedia(for: moment),
              !loading.contains(moment.id) else { return }

        // Offline there's nothing to fetch; the reconnect re-runs this.
        guard !model.isOffline else {
            unavailable.insert(moment.id)
            return
        }
        loading.insert(moment.id)
        unavailable.remove(moment.id)
        let ok = await model.ensureMedia(for: moment)
        loading.remove(moment.id)
        // Swiping away cancels mid-fetch (or, for the reconnect's retry, moves
        // `selection` on); "user left" isn't "couldn't load".
        if !ok, !Task.isCancelled, selection == moment.id { unavailable.insert(moment.id) }
    }

    // MARK: - Keeping a copy

    /// A photo goes to Photos; a voice memo has nowhere there to go, so it
    /// gets the share sheet instead.
    @ViewBuilder
    private var exportButton: some View {
        if let moment = current, moment.isVoice {
            if let url = MomentStore.shared.mediaURL(for: moment) {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share voice memo")
            } else {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Share voice memo")
                    .accessibilityHint("Not on this device yet")
            }
        } else {
            saveButton
        }
    }

    @ViewBuilder
    private var saveButton: some View {
        switch saveState {
        case .saving:
            ProgressView()
        case .saved:
            Label("Saved", systemImage: "checkmark")
                .labelStyle(.iconOnly)
                .foregroundStyle(Theme.mint)
        default:
            Button {
                Task { await save() }
            } label: {
                Image(systemName: "square.and.arrow.down")
            }
            .disabled(current.map { !MomentStore.shared.hasImage(for: $0.id) } ?? true)
            .accessibilityLabel("Save to Photos")
        }
    }

    private func save() async {
        guard let moment = current,
              let file = MomentStore.shared.imageURL(for: moment.id),
              MomentStore.shared.hasImage(for: moment.id) else { return }
        // Checked after every `await`: the user can page away mid-save, and a
        // late "Saved"/failure would then claim the wrong photo.
        let saving = moment.id
        saveState = .saving

        // Our own file goes as it is. The partner's is anything their build wrote
        // (invariant 23): redrawn, carrying only the place that passed `PhotoLocation`.
        let fromMe = moment.fromMe
        let copy: Data? = fromMe ? nil : await Task.detached(priority: .userInitiated) {
            MomentStore.shared.image(for: saving)?.jpegData(compressionQuality: 0.92)
        }.value
        guard fromMe || copy != nil else {
            if selection == saving { saveState = .failed(String(localized: "Couldn't read that photo.")) }
            return
        }
        let place = PhotoLocation.read(from: file)
        // Filed under when it was sent and where it was taken, as Photos would its own.
        let outcome = await PhotosSaver.save(copy.map { .photo($0) } ?? .photoFile(file),
                                             createdAt: moment.sentAt,
                                             location: place.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) })
        if selection == saving { saveState = outcome }
    }
}

#if DEBUG
#Preview("Gallery") {
    MomentGalleryView(moments: [Snapshot.preview.latestPartnerMoment!],
                      startAt: Snapshot.preview.latestPartnerMoment!)
        .environment(AppModel.previewModel())
        .tint(Theme.accent)
}
#endif

/// A moment of a kind from a newer build (`Moment.Kind.unsupported`): kept in
/// the index so an update shows it, drawn here as a prompt. Never fetched, and
/// opening it isn't seeing it — no "Seen" goes back for it.
struct UnsupportedMomentView: View {
    /// A library tile rather than a gallery page.
    var compact: Bool

    var body: some View {
        // Square at full width, like a photo page.
        SquareFill {
            ZStack {
                Color.primary.opacity(0.06)
                VStack(spacing: compact ? 4 : 10) {
                    Image(systemName: "questionmark.square.dashed")
                        .font(.system(size: compact ? 22 : 40))
                    Text("Update \(AppConfig.appName) to see this")
                        .font(Theme.rounded(compact ? 11 : 16, .medium))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Theme.mutedText)
                .padding(compact ? 6 : 24)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: compact ? 0 : 28, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The heart, sent from wherever their content is: the nudge itself, so the
/// cooldown and its failure handling are `CloudSync.sendNudge`'s.
struct HeartBackButton: View {
    /// The celebration's main button, or a quieter one under a photo.
    var prominent = true
    /// Hearts rise from it once sent — not where the screen closes on sending.
    var bursts = true
    var afterSending: () -> Void = {}

    @Environment(AppModel.self) private var model
    @State private var remaining: TimeInterval = 0
    @State private var burstCount = 0

    var body: some View {
        Button {
            Task {
                // Only a heart that went: a refused tap (the cooldown) sends nothing.
                if await model.sendNudge() == true, bursts { burstCount += 1 }
                afterSending()
            }
        } label: {
            if remaining > 0 {
                Label("Sent · \(Int(remaining.rounded(.up)))s", systemImage: "checkmark")
            } else {
                Label("Send a heart back", systemImage: "heart.fill")
            }
        }
        .buttonStyle(styled)
        .disabled(remaining > 0 || !model.canNudge || model.isSendingNudge)
        .nudgeCooldown(after: model.snapshot.lastNudgeSentAt, remaining: $remaining)
        .overlay(alignment: .top) { HeartBurst(trigger: burstCount) }
    }

    private var styled: AnyButtonStyle {
        prominent ? AnyButtonStyle(PrimaryButtonStyle()) : AnyButtonStyle(SecondaryButtonStyle())
    }
}

/// A tap target that draws its label as is, pressed or not.
struct UndimmedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

/// Either of the app's two button styles, chosen at runtime.
struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView

    init<S: ButtonStyle>(_ style: S) {
        make = { AnyView(style.makeBody(configuration: $0)) }
    }

    func makeBody(configuration: Configuration) -> some View {
        make(configuration)
    }
}

/// Where a card sits in the stack: on top (following the drag), one of the two
/// fanned out under it, unseen beneath those, or flown off to the left.
private struct CardPose: ViewModifier {
    /// 0 on top, negative once swiped away.
    let depth: Int
    @Binding var drag: CGFloat
    let width: CGFloat
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        // Clear of the screen at any tilt.
        let away = -(width * 1.2 + 20)
        let (x, y, angle, scale, opacity): (CGFloat, CGFloat, Double, CGFloat, Double) = switch depth {
        case ..<0: reduceMotion ? (0, 0, 0, 1, 0) : (away, 40, -18, 1, 1)
        // Tilting as it will fly: counter-clockwise to the left.
        case 0: (drag, 0, -18 * Double(drag / away), 1, 1)
        case 1: (0, 24, -3, 0.94, 1)
        case 2: (0, 48, 4, 0.88, 1)
        default: (0, 48, 4, 0.88, 0)
        }
        content
            .scaleEffect(scale)
            .rotationEffect(.degrees(angle))
            .offset(x: x, y: y)
            .opacity(opacity)
    }
}

/// How far through the stack: a red segment per card, or one bar for many.
private struct ProgressBars: View {
    let progress: CardStack.Progress
    /// Off beside the "Earlier" hint, which needs the room.
    var counts = true

    var body: some View {
        HStack(spacing: 6) {
            switch progress.bars {
            case let .segments(count, filled):
                ForEach(0..<count, id: \.self) { n in
                    Capsule()
                        .fill(n < filled ? Theme.accent : Theme.accent.opacity(0.22))
                        .frame(minWidth: 8, maxWidth: 26)
                        .frame(height: 5)
                }
            case let .bar(share):
                Capsule()
                    .fill(Theme.accent.opacity(0.22))
                    .overlay(alignment: .leading) {
                        GeometryReader { box in
                            Capsule().fill(Theme.accent).frame(width: box.size.width * share)
                        }
                    }
                    .frame(minWidth: 60, maxWidth: 160)
                    .frame(height: 5)
            }
            if counts, let position = progress.position {
                Text(String(localized: "\(position.index) of \(position.count)"))
                    .font(Theme.rounded(13))
                    .foregroundStyle(Theme.mutedText)
                    .monospacedDigit()
                    .fixedSize()
                    .padding(.leading, 6)
            }
        }
    }
}

/// The bars and the hint under the stack. Its own view: a pull redraws it, not the gallery.
private struct BottomRow: View {
    let progress: CardStack.Progress?
    let hints: Bool
    @Binding var pull: GalleryPaging.PullPastEnd
    /// For VoiceOver, every card counted: it can't see the bars.
    let position: String?
    let onNext: (() -> Void)?
    let onPrevious: (() -> Void)?
    let onEarlier: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if let progress {
                ProgressBars(progress: progress, counts: !hints)
                    .opacity(hints ? 1 - 0.6 * pull.progress : 1)
                    // One adjustable element: VoiceOver swipes up or down through the stack, whatever the card.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Moments")
                    .accessibilityValue(position ?? "")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: onNext?()
                        case .decrement: onPrevious?()
                        @unknown default: break
                        }
                    }
                    .accessibilityHidden(position == nil)
                    .accessibilityIdentifier("gallery.progress")
            }
            if hints {
                EarlierHint(progress: pull.progress, armed: pull.armed, action: onEarlier)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .animation(.easeInOut(duration: 0.2), value: hints)
        .animation(.easeInOut(duration: 0.2), value: pull.armed)
        .sensoryFeedback(.impact(weight: .light), trigger: pull.armed) { _, new in new }
    }
}

/// Home's gallery, on the last of what's new: their earlier pictures are
/// there, on a tap or a pull. Fills as the page is pulled past the end, and
/// says so once letting go brings them.
private struct EarlierHint: View {
    /// 0 at rest, 1 at the arming line (`GalleryPaging.PullPastEnd.progress`).
    let progress: Double
    let armed: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            Text(armed ? "Let go for earlier pictures" : "Earlier")
            Image(systemName: "chevron.forward")
                .offset(x: reduceMotion ? 0 : 3 * progress)
        }
        .font(Theme.rounded(13, .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        // The secondary buttons' crimson on its tint: muted grey failed contrast on the backdrop's warm corner.
        .foregroundStyle(armed ? Color.white : Theme.accentText)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background {
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.accent.opacity(0.12))
                GeometryReader { box in
                    Rectangle()
                        .fill(Theme.accent.opacity(armed ? 1 : 0.14))
                        .frame(width: box.size.width * (armed ? 1 : progress))
                }
            }
            .clipShape(Capsule())
        }
        .animation(reduceMotion ? nil : Theme.Motion.pop, value: armed)
        // A tap, not a `Button`, so a pull that starts here still moves the card; a finger's height to hit.
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .padding(.vertical, -9)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
        .accessibilityIdentifier("gallery.earlier")
    }
}
