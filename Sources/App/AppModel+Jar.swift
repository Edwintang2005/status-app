import Foundation

// The jar (`JarContents`): opening the partner's notes and writing ours. Every
// change lands in `JarStore` first, then goes out through the outbox (invariant 11).
extension AppModel {
    // MARK: - The reader's side

    func canDrawSlip(now: Date = Date()) -> Bool { jar.canDraw(now: now, calendar: .current) }
    func hasDrawnToday(now: Date = Date()) -> Bool { jar.hasDrawn(now: now, calendar: .current) }

    /// Today's slip, opened from here on.
    func drawSlip(now: Date = Date()) -> JarHeld? {
        var luck = SystemRandomNumberGenerator()
        var drawn: JarHeld?
        changeJar { drawn = $0.draw(now: now, calendar: .current, using: &luck) }
        if drawn != nil { publishOpened() }
        return drawn
    }

    func openLetter(_ letter: JarHeld, now: Date = Date()) -> JarHeld? {
        var opened: JarHeld?
        changeJar { opened = $0.openLetter(letter.id, now: now) }
        if opened != nil { publishOpened() }
        return opened
    }

    /// This phone only; the writer isn't told.
    func removeFromJar(_ note: JarHeld) {
        changeJar { $0.remove(note.id) }
    }

    func markJarLookedIn() {
        guard jar.newCount > 0 else { return }
        changeJar { $0.lookedIn() }
    }

    func dismissJarNotice() {
        changeJar { $0.waveNotice() }
    }

    // MARK: - The writer's side

    /// `false` when it couldn't be kept, which has said so: the words stay on screen.
    func writeJarNote(body: String, openWhen: String?, now: Date = Date()) -> Bool {
        guard isPaired else { return false }
        guard jar.hasRoom else {
            errorTitle = String(localized: "The jar's full")
            errorMessage = String(localized: "It holds \(JarNote.liveLimit) notes. Take one back to make room.")
            return false
        }
        let note = JarNote(id: UUID().uuidString, body: Self.trimmed(body), openWhen: openWhen.map(Self.trimmed))
        var kept = false
        guard changeJar({ kept = $0.write(note, now: now) }), kept else { return false }
        publishJar()
        return true
    }

    func editJarNote(_ id: String, body: String, openWhen: String?) -> Bool {
        var kept = false
        let receipts = readReceiptsEnabled
        guard changeJar({
            kept = $0.edit(id, body: Self.trimmed(body), openWhen: openWhen.map(Self.trimmed), receipts: receipts)
        }) else { return false }
        guard kept else {
            errorTitle = String(localized: "That note's been opened")
            errorMessage = String(localized: "\(partnerName) opened it while you were writing, so it's theirs to keep as it was.")
            return false
        }
        publishJar()
        return true
    }

    func takeBackJarNote(_ id: String) {
        changeJar { $0.takeBack(id) }
        publishJar()
    }

    /// For the memories archive: what was opened and what was written, never what's still sealed.
    var jarArchive: ArchiveContents.Jar {
        let filterEnabled = contentFilterEnabled
        return ArchiveContents.Jar(
            opened: jar.openedNotes.reversed().map { note, _ in
                ArchiveContents.JarLine(at: note.writtenAt, fromMe: false,
                                        label: note.shownLabel(filterEnabled: filterEnabled)?.text,
                                        words: note.shownBody(filterEnabled: filterEnabled).text)
            },
            written: jar.own.sorted { ($0.writtenAt, $0.id) < ($1.writtenAt, $1.id) }.map {
                ArchiveContents.JarLine(at: $0.writtenAt, fromMe: true, label: $0.openWhen, words: $0.body)
            },
            sealed: jar.waitingCount)
    }

    /// - Returns: whether it was kept; a file that can't be written says so.
    @discardableResult
    private func changeJar(_ change: (inout JarContents) -> Void) -> Bool {
        let kept = stores.jar.mutate(change) != nil
        reload()
        if !kept {
            errorTitle = String(localized: "Couldn't open the jar")
            errorMessage = String(localized: "This iPhone couldn't read its copy just now. Try again in a moment.")
        }
        return kept
    }

    private func publishJar() {
        Task {
            await Self.withUploadProtection("jar", in: environment) { _ = await outbox.republishJar() }
            reload()
        }
    }

    private func publishOpened() {
        Task {
            await Self.withUploadProtection("jar-opened", in: environment) { await outbox.flushJarOpened() }
            reload()
        }
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
