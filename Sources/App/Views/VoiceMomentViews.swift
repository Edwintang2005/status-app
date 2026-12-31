import SwiftUI

/// A voice memo's square tile in the library grid. Drawn entirely from `Moment`
/// metadata, never the audio file, so an evicted recording still renders.
struct VoiceMomentTile: View {
    let moment: Moment

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.accent.opacity(0.30), Theme.warm.opacity(0.22)],
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing)

            WaveformBars(levels: moment.waveform,
                         progress: nil,
                         tint: Theme.accent.opacity(0.85),
                         spacing: 1.5,
                         maxBarWidth: 3)
                .frame(height: 34)
                .padding(.horizontal, 10)
        }
        // Trailing, not leading — the library's send badge (clock or eye) owns bottom-leading.
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 4) {
                Image(systemName: "mic.fill")
                Text(moment.durationLabel).monospacedDigit()
            }
            .font(Theme.rounded(10, .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            // Dark enough for 4.5:1 over the tile's light gradient.
            .background(.black.opacity(0.6), in: Capsule())
            .padding(6)
        }
        .accessibilityLabel(String(localized: "Voice memo, \(moment.durationLabel)"))
    }
}

/// Where one memo stands in its screen's shared player.
private struct MemoPlayback {
    /// `nil` until the recording is on this device.
    let audioURL: URL?
    let player: VoicePlayer
    let moment: Moment

    @MainActor var isPlaying: Bool {
        guard let audioURL else { return false }
        return player.isPlaying(audioURL)
    }

    /// Playing or paused: the counter follows the playhead, a paused scrub included.
    @MainActor var isLoaded: Bool { audioURL != nil && player.currentURL == audioURL }

    @MainActor var timeLabel: String {
        isLoaded ? Self.clock(player.elapsed) : moment.durationLabel
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// The gallery's card for a voice memo: a big play control over the waveform,
/// with the played portion filling in as it goes. The stack draws the card's surface.
struct VoicePlaybackCard: View {
    let moment: Moment
    /// `nil` while the recording is still being fetched, or if it couldn't be.
    let audioURL: URL?
    /// Owned by the enclosing screen, so dismissing it stops the audio.
    let player: VoicePlayer

    private var playback: MemoPlayback { MemoPlayback(audioURL: audioURL, player: player, moment: moment) }

    var body: some View {
        VStack(spacing: 26) {
            // Tap or swipe anywhere on the waveform to scrub.
            ScrubbableWaveform(moment: moment,
                               audioURL: audioURL,
                               player: player,
                               tint: Theme.accent,
                               trackTint: Color.primary.opacity(0.18),
                               spacing: 3)
                .frame(height: 110)

            HStack(spacing: 14) {
                // A tap, not a `Button`: a button keeps its press through a short drag, so a swipe
                // starting here would play the memo rather than move the gallery's card.
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 66, height: 66)
                    .background(Theme.accent, in: Circle())
                    .shadow(color: Theme.accent.opacity(0.4), radius: 14, y: 6)
                    .contentShape(Circle())
                    .onTapGesture(perform: toggle)
                    .disabled(audioURL == nil)
                    .opacity(audioURL == nil ? 0.4 : 1)
                    .accessibilityElement()
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")
                    .accessibilityAction { toggle() }

                VStack(alignment: .leading, spacing: 2) {
                    Text(playback.timeLabel)
                        .font(Theme.rounded(28, .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("voice memo")
                        .font(Theme.rounded(13))
                        .foregroundStyle(Theme.mutedText)
                }

                Spacer(minLength: 0)
            }
        }
        .padding(26)
    }

    private func toggle() {
        guard let audioURL else { return }
        player.toggle(audioURL, memo: moment)
    }
}

/// The home screen's row for the partner's latest memo, heard or not: one
/// short row with a play button — playing it here is the whole interaction.
struct VoiceMemoRow: View {
    let moment: Moment
    /// `nil` until the recording is on this device.
    let audioURL: URL?
    /// Owned by the enclosing screen, so leaving it stops the audio.
    let player: VoicePlayer
    var filterEnabled = SharedStore.shared.contentFilterEnabled
    /// Play, pause, or fetch-then-play — the enclosing screen decides;
    /// marking the memo heard is its business, not this view's.
    let onTap: () -> Void
    /// Fires when a scrub starts, so the enclosing screen can mark it heard.
    var onScrub: (() -> Void)? = nil

    private var playback: MemoPlayback { MemoPlayback(audioURL: audioURL, player: player, moment: moment) }

    // Not a Button: a wrapping Button claims touches before the waveform's
    // scrub gesture can, so the card takes a tap gesture instead.
    var body: some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            // One element: double-tap plays, swipe up/down scrubs.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(moment.durationLabel)")
            .accessibilityValue(accessibilityValue)
            .accessibilityHint(playback.isPlaying ? "Pauses" : "Plays")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
            .accessibilityAdjustableAction { direction in
                guard let audioURL else { return }
                onScrub?()
                player.seek(audioURL, by: direction == .increment ? 0.1 : -0.1, memo: moment)
            }
    }

    private var accessibilityValue: String {
        // The adjustable action's only feedback, so it names the position.
        if playback.isLoaded {
            let at = playback.timeLabel
            return playback.isPlaying ? String(localized: "Playing, \(at)") : String(localized: "Paused, \(at)")
        }
        return !moment.seen && !moment.fromMe ? String(localized: "New") : ""
    }

    private var content: some View {
        HStack(spacing: 14) {
            Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Theme.accent, in: Circle())

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(Theme.rounded(15, .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(playback.timeLabel)
                        .font(Theme.rounded(13))
                        .monospacedDigit()
                        .foregroundStyle(Theme.mutedText)
                }

                // Swipe sideways to scrub; taps still reach the row, and a
                // vertical swipe still scrolls the home screen.
                ScrubbableWaveform(moment: moment,
                                   audioURL: audioURL,
                                   player: player,
                                   tint: Theme.accent,
                                   trackTint: Theme.accent.opacity(0.22),
                                   spacing: 2,
                                   maxBarWidth: 3,
                                   scrollSafe: true,
                                   onScrubStart: onScrub)
                    .frame(height: 22)
            }
        }
        .card(padding: 14)
        .overlay(alignment: .topTrailing) {
            if !moment.seen && !moment.fromMe {
                // warmDeep: `warm` is 2.3:1 on the card, too faint for the only "new" cue.
                Circle()
                    .fill(Theme.warmDeep)
                    .frame(width: 10, height: 10)
                    .offset(x: -6, y: 6)
            }
        }
    }

    /// Partner text goes through the filter like everywhere else (invariant 20).
    private var title: String {
        if let caption = moment.displayCaption(filterEnabled: filterEnabled) { return caption }
        if moment.fromMe { return String(localized: "Your voice memo") }
        let sender = moment.displaySenderName(fallback: "", filterEnabled: filterEnabled)
        return sender.isEmpty
            ? String(localized: "Voice memo")
            : String(localized: "\(sender) sent a voice memo")
    }
}

#if DEBUG
private let sampleMemo = Moment(
    kind: .voice,
    caption: "listen to this",
    senderName: "Sam",
    fromMe: false,
    duration: 14,
    waveform: (0..<48).map { abs(sin(Double($0) / 2.5)) * 0.85 + 0.1 }
)

#Preview("Voice memo views") {
    ScrollView {
        VStack(spacing: 20) {
            VoiceMemoRow(moment: sampleMemo, audioURL: nil, player: VoicePlayer()) {}
            HStack(spacing: 8) {
                SquareFill { VoiceMomentTile(moment: sampleMemo) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .frame(width: 104)
                Spacer()
            }
            VoicePlaybackCard(moment: sampleMemo, audioURL: nil, player: VoicePlayer())
                .card(padding: 0)
        }
        .padding()
    }
    .background(Theme.Background())
}
#endif
