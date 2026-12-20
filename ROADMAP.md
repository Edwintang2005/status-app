# Roadmap

What has shipped is in [CHANGELOG.md](CHANGELOG.md). Re-ranked October 2026 by
impact and feasibility; within each section, the first item is the one to pick.

- **Effort:** S = hours, M = days, L = a week+.
- **Impact:** ★★★ changes how the app feels day to day · ★★ noticeable to most
  pairs · ★ polish, or matters to a few.
- **Research:** 🔬 an open question to settle (with how to probe it) before
  committing · ✓ probed October 2026, findings inline.
- **Schema:** any new CloudKit field or record type needs a Production schema
  deploy ([Documentation/SHIPPING.md](Documentation/SHIPPING.md)). Batch them: see "2.0: the next schema release".

## Read first: how a feature reaches the other phone

Every feature that crosses phones rides one of these carriers, and the carrier
decides how intrusive it is. Choose it before designing anything else.

| Carrier | Push? | Arrives | Good for |
|---|---|---|---|
| `Status` record | Always, visible. The NSE can make it quiet (`.passive`, no sound) but **can't drop it** — no notification-filtering entitlement | Seconds | Things the partner should see now |
| `Nudge` / `Moment` record | Always, visible, with sound | Seconds | Hearts, photos, memos |
| A record type with **no subscription** (like `AnniversaryRequest`, `Receipt`) | Never | At the next refresh anywhere: app open, any other push's NSE pass, or the widget's timeline (hourly when settled, `WidgetReloadPolicy.settled`) | Ambient, no-rush things |
| ~~A **silent** (`content-available`) subscription~~ — **not used** (December 2026, [DECISIONS](Documentation/DECISIONS.md)) | Invisible; wakes the app when iOS allows | iOS throttles them to about two or three an hour (✓ Apple's "Pushing background updates") and **drops them after a force-quit** | Nothing: every carrier must still work after a force-quit |
| Local only | — | — | Suggestions, reminders, memories |

Two consequences shape the ideas below:
- **Anything added to `Status` notifies on every change.** A battery slider or
  a "free" toggle on `Status` would leave a quiet notification each time it
  moves. Those belong on a new **`Presence` record** (one per side,
  `presence-<role>`, every field encrypted), which several ideas below share:
  social battery, free to talk, local time, goodnight together. Carrier: no
  subscription, so it arrives at the next refresh (an hour at worst, even after
  a force-quit); anything that must arrive promptly takes a visible carrier
  instead, made quiet by the NSE (the candle, as a moment).
- **"Both of you did X" moments are judged on each phone.** When a phone
  notices the mutual state (in its refresh, or when its own user acts), it
  posts its *own* local notification. Neither phone ever has to push the
  other. The second person to act hears about it at once; the first hears
  at their next refresh — fine for "goodnight",
  too slow for anything that must be simultaneous (see "hold hands").
- ✓ **Push facts (October 2026):** CloudKit sends at high priority only when a
  subscription sets `alertBody`, `soundName` or a badge (ours do); APNs is
  best effort, may reorder, and keeps only one notification per app for an
  offline device; CloudKit coalesces and "excludes the device where the change
  originates". No latency figures are published — measure before relying on
  seconds.

## 2.0: the next schema release

Deployed early, in **1.9**: one Production deploy carrying every 2.0 change, in
Development first ([Documentation/SHIPPING.md](Documentation/SHIPPING.md),
steps 2–3; each field's encryption is fixed when it's created). How 1.9 builds
it, field by field: [Documentation/RELEASE-1.9.md](Documentation/RELEASE-1.9.md)
(design reviewed December 2026).

**Confirmed for 2.0:**
- **`DatePlan` record** (new type, visible subscription `dateplan-alerts`,
  quiet by default, one per side; whose turn to plan a date — built in 1.9):
  encrypted `settings` (JSON), `events` (JSON), `joinedAt`.
- `Nudge`: plaintext `burst`, `burstAt` (super nudge; 1.9 receives it).
- **A7** more than one date, with **A8** birthdays inside it (More for your
  date): `Dates`, one per side, one encrypted JSON `entries` field. Entry
  shape and who may edit still to design in 2.0; its deletes should carry the
  "deleted" marker correctness #17 asks for.
- **The jar** ("open when…" letters and slips in one; no subscription):
  `JarNote` per note — encrypted `body`, `openWhen`; plaintext `kind`; and a
  `Jar` record per side (`jar-<role>`) — encrypted opened list.

**Candidates — pick for 2.0, or they wait for the deploy after:**
- **`Presence` record** (new type, no subscription): `battery`, `freeUntil`,
  `timeZone`, `goodnightAt`, `togetherAt`, `togetherWhat` — all encrypted.
  Proposed alongside: a plaintext `appBuild`, so a sender can tell whether the
  partner's build reads a new feature (a time capsule on an old build opens at
  once).
- `Status`/`StatusLog`: encrypted `expiresAt` (expiring statuses).
- `Moment`: encrypted `revealAt` (time capsule, send for the morning); a
  `candle` kind with an encrypted `candleUntil` (the candle).
- From elsewhere in this file: `countdownTo` on `Status` (countdown status); a
  strokes asset on `Moment` (**M10**, a drawing replays); an `inset` asset and
  plaintext `layout` on `Moment` (camera swap in the gallery).
- Optional extras, only with their features: `echoes` on `Status` (linked "Me
  too"), `transcript` on `Moment` (voice-memo transcripts), a queryable
  `sentAt` index (On this day, shelved), and whatever older-moment deletes need
  if they ask the partner first.

Left out of 2.0: `bpm` on `Moment` (heartbeat moment, shelved); the other
quiet types (`Whisper`, `Ask`, `SomedayItem`, `Answer`, `FridgeStroke`).

Older builds ignore fields they don't read; a new moment kind shows as
`Moment.Kind.unsupported` ("update to see this").

---

## Tier 1 — next: high impact, ready to build

### Notifications tied to what they announce — run the probes (S) ★
🔬 **On a device**, with a Debug build: Diagnostics → "Notification probes"
records, per process, whether re-adding a delivered *push*'s identifier
replaced it in place (fallback if not: remove, then add quietly) and whether
the widget extension may list and rewrite notifications. By hand: the
expanded banner survives its own banner being rewritten while open.

### Pause notifications for a while (S) ★★
Per-kind levels shipped in 1.6.1 (`NotificationPreferences`: sound, silent,
list only). Left: a temporary override on top — "quiet everything for an hour"
or "quiet hearts until tonight" (the arena review's "quiet nudges for a
while"). A `pausedUntil` in the same per-device preferences, read by
`level(for:)`, so the NSE and the app's posts honour it with no new path. No
schema.

### Expiring statuses (M) ★★★
Raised independently by all three October reviewers. "In a meeting until 3",
"driving · 30 min": the picker offers "for 1 h / until tonight / until I change
it". After `expiresAt`, the card, widgets and history show it dimmed ("was …"),
and the widget timeline gets an entry at the expiry instant. Receivers decide
locally.
- Schema: encrypted `expiresAt` on `Status` (and `StatusLog`), capped through
  `TrustedTime`, hand-written Codable fallback `nil`. The anchor of the next
  schema release.

### Presence, part 1: social battery and free to talk (S–M) ★★★
The first `Presence` features (see "Read first"), and the best fit for "less
intrusive": each person says how open they are *before* anyone reaches out.
- **Social battery** — one slider, 🔋 full to 🪫 drained, drawn as a ring on
  the partner card and around the emoji on the status widgets. Sets
  expectations ("don't expect much tonight") without words. No notification.
- **Free to talk** — a toggle with a duration (30 min / 1 h / until I turn it
  off) that puts a green dot on the partner's Lock Screen widget. When both are
  on, each phone posts its own quiet "You're both free right now" (judged
  locally, see "Read first"). Nobody has to ask first. Pairs with a "call"
  button on the partner card (`facetime://` or `tel:`, from a number they
  choose to share — design question).
- How: `Presence` record, no subscription; app and widget read it from
  `Snapshot`. The widget timeline gets an entry where `freeUntil` ends.
- Limit: with no push, "free" can show up to an hour late, which matters for a
  30-minute window. Design question: also send a quiet banner ("Sam's free to
  talk for 30 min") through a visible carrier. Recommendation: yes, only when
  turned on, never for the battery.
- Open question: whether the battery should decay ("charged 6 h ago") or stay
  until changed. Recommendation: stay, show its age.

### Focus filters: "Sleep Focus → 😴" (S–M) ★★
Built (1.8): your status from Siri and Shortcuts, their status and the days
together read aloud, and the quick-status widget. Left: a `SetFocusFilterIntent`
that sets a status when a Focus turns on. It needs a new **App Intents
extension** target to run while the app isn't (Apple's sample) — iCloud and App
Group entitlements, so invariant 12 applies. It only ever learns the Focus's
parameters, never its name. iOS 18 had reports of it not firing in the
background (FB14715113).
- 🔬 Still to probe: the extension cold-launched on a **locked** phone — it
  writes a status's *encrypted* fields, and this app already sees extensions
  read encrypted fields as empty while locked. Fallback: queue it in the store
  and let the app or the next unlocked refresh publish it (`myStatusPublished`
  down, as `QuickStatus` leaves a send that missed).

### More for your date (S each unless marked) ★★
Built (1.8): round-number milestones (100 to 10,000 days, 10,000 and 100,000
hours), the day itself on Home with its hearts, the Together widget, and "How
long have we been together?". Not built yet, each with its default:
- **A2** — offer the milestone reminders to both of you when a date is set or arrives, rather than leaving the toggle in Settings.
- **A10** — a heads-up 3 days before a yearly anniversary, its own opt-in.
- **A4** — "a year ago today" on the count screen: the moment you shared that day, from this phone's history.
- **A6** — on the day, a "Happy 6 months!" status with a celebration in the picker; the reminder's action opens it.
- **A5** — a keepsake: the year-in-review video, made for the stretch since the last milestone (M).
- **A13** — the year in review opens with the count ("365 days tied together").
- **2.0:** **A7** more than one date (first date, moved in, engaged), each with its milestones; **A8** each other's birthdays, inside A7 (M each). **A11** ("you both opened it today") was declined: [DECISIONS](Documentation/DECISIONS.md).

### Whose turn to plan a date (M) ★★ — 1.9, announced in 2.0
Agreed December 2026. Built in 1.9 as a low-key preview (Settings → Together,
no What's New), announced with 2.0. A weekly accountability nudge, not a planner:
the app never learns what the date is, only that one was planned. You take
turns, and a turn passes only when its holder taps "Planned it".

**Settings.** Either of you sets it up and can edit it at any time; the latest
edit wins and applies from the next turn. Two schedules, each "times per every
N weeks or months", or off:
- **Dates:** presets weekly, fortnightly, every 3 weeks, twice a month, monthly,
  off, plus Custom (every 1–8 weeks, or 1–4 times every 1–12 months; a week
  schedule is always once, since a turn is a week).
- **Fancy dates:** off, or a target of 1–4 every 1–12 calendar months (periods
  aligned to January). More than a period's turns can hold is allowed, with a
  warning that every date would be fancy.
- Dates off and fancy on: the fancy schedule drives the turns, each one fancy.
  Both off: date turns off, settings and history kept.
- Who goes first, and from which week (only before the first turn closes).
- Opt-in per couple: either of you starts it with one confirmation, with no
  acceptance from the other, who is told. Their app acknowledges by itself;
  until it has, it's "Waiting for Sam's iPhone" (a build that can't see it
  yet). Either of you can turn it off, for both.

**A turn.** Weeks run Monday to Sunday; a week belongs to the month its Monday
is in.
- **Monday 12:00:** "It's your week to plan a date", opening the turn screen.
- **The turn screen** (first open that week, or from either notification):
  - **Planned it ✓**, with "Make it the fancy one ✨". More fancy dates than the
    target is fine.
  - **Push to next week.** From the third week in a row holding the turn, also
    **Hand it to Sam**: the turn passes at once, without a plan.
  - While the period still needs fancy dates, how many, and who planned the
    last ones: "Sam planned the last 2 fancy dates."
  - **Last chance:** when, assuming nobody pushes, none of your later turns
    falls in this period and it still needs a fancy date — "This is your last
    date this month, and Sam planned last month's. Make this one the fancy
    one?" — or "every date left this month needs to be fancy". The partner
    gets the same on their last turn in the period.
- **Home banner** all week until planned: "Your week to plan a date". A tap
  opens the turn screen, so after the date it's one tap to Planned it. A row in
  Home's list, not a `.safeAreaInset(edge: .top)` (invariant 21).
- **Sunday 12:00**, if not planned yet: "Did you plan your date?", with banner
  actions Planned it and Push (and a fancy variant while the period still needs
  one), through `AppDelegate`'s banner-action path.
- **A week that ends unplanned** counts as a push: the same reminder and screen
  next Monday. The turn never passes without a plan or a hand-over.
- **When the next turn starts:** a week schedule, N weeks after the week it was
  planned, so every push moves the whole schedule; a month schedule splits each
  period into equal runs of Mondays and starts at the next run after that week,
  so a push moves it only once it crosses into the next run.
- **The partner**, not holding: no reminders. Home says "Sam's turn this week"
  or "Sam's turn, pushed to next week". "Sam planned this week's date" arrives
  as a quiet banner (the carrier below); the "Date turns" preference can make
  it list only.

**How it's built** — the record, turn order, writes, reads, reminders, the
push and screens: [Documentation/RELEASE-1.9.md](Documentation/RELEASE-1.9.md)
§2, which supersedes the first sketch here (December 2026).

**Later:** "pause date turns until…" for holidays (pushes cover it meanwhile);
a short history in Settings — who planned when, which were fancy.

### Super nudge — escalate when they spam the heart (S–M) ★★ — 2.0 (fields and receiving in 1.9)
When one side taps the heart repeatedly in a short window, the other side gets
one *stronger* notification instead of a stack of identical ones.
- **Detect on the sender**: in `CloudSync.sendNudge`, track the current run in
  `Snapshot` (each heart within 60 s of the one before) and write the heart's
  place in it as `burst`, with `burstAt`; a run of 3 or more is a burst.
- **Render on the receiver**: `PushBannerPolicy.decide` (the NSE's nudge row) and
  `NotificationManager.postNudge` read `burst` and swap wording ("is REALLY
  thinking of you ❤️‍🔥"), keep `.timeSensitive`, optionally a distinct sound.
  In-app: bigger haptic + a heart-burst animation (reuse `CelebrationOverlay`
  machinery at lower intensity).
- Watermark logic is unchanged — a burst is still just a count increase.
- Schema: plaintext `burst` and `burstAt` on `Nudge`, deployed and received in 1.9; exact meaning in [Documentation/RELEASE-1.9.md](Documentation/RELEASE-1.9.md) §3.

### "Me too" (S) ★★
One tap on the partner card to take their status as your own ("😴 too").
Answering becomes a single tap with nothing to write.
- How: `setStatus` with their emoji and words (moderated: a filtered or
  reported status can't be copied). It's a normal status, so it notifies them
  like any other — that's the reply.
- Optional later: show the two cards as linked ("both sleepy") with a
  plaintext `echoes` field on `Status`; the first version needs no schema.

### One-tap banner replies (S) ★★
Next to today's heart-back and typed reply: chips such as "❤️", "😂", "📞 later"
that set a short status or send a heart from the banner without opening the
app.
- How: more `UNNotificationAction`s on the existing categories
  (`NotificationManager`), handled in `AppDelegate`'s banner-action path,
  which already wakes the app and awaits the send. No schema.
- Limit: iOS shows only a few actions on a long-press; pick three.

---

## Tier 2 — soon: strong, needs one design decision or a small probe

### Share from anywhere — what's left (S–M) ★★ 🔬
The sheet shipped (November 2026, CHANGELOG): one photo from any share sheet,
captioned and sent as an ordinary `.photo` moment through `Outbox.upload`, its
location kept. Still to do:
- **The partner in the share sheet's top row.**
  - Donate an `INSendMessageIntent` (the partner as an `INPerson`, using
    `moderatedPartnerName`) on every send. Declare `INSendMessageIntent` in the
    extension's `IntentsSupported`.
  - Their name and avatar then sit in the share sheet's suggestion row. Picking
    it opens the sheet with `extensionContext.intent` set.
  - Delete the donations on unlink, block and local reset
    (`INInteraction.deleteAll`), next to `finishUnlink`.
- **Several photos per share**, each its own moment, smallest first.
- 🔬 **Probe on a device:**
  1. Does the sheet's long-lived upload finish after `completeRequest` and the
     extension's termination, and does the app's
     `container.allLongLivedOperationIDs()` list it
     (`Outbox.adoptBackgroundUploads`)? Either way the claim
     (`ShareIntake.isClaimed`) and the fixed record name keep it to one moment;
     if it never finishes, "Send the queue while the app is suspended" would
     send it without opening the app.
  2. The extension's real memory ceiling, with a 48 MP HEIC, a ProRAW and a
     panorama shared from Photos (it never decodes past 2048 px:
     `MomentStore.imported`).
  3. Cold-start time to a usable sheet. `Shared/` is large, so measure before
     trimming.

### Presence, part 2: the candle, goodnight together, their local time (S–M each) ★★
Same `Presence` record as part 1 (the candle is a moment kind); each is a field and a bit of UI.
- **Light a candle** — on a hard day (an exam, a hospital visit, a long shift),
  light a candle that burns on their Lock Screen widget for a few hours and goes
  out on its own. "I'm with you" without needing a reply. A widget timeline of
  a few frames (the flame shortening) up to `candleUntil`. It must reach them
  promptly, so not on `Presence`: a `candle` moment kind with an encrypted
  `candleUntil`, riding the moment push; the NSE words it "🕯️ Sam lit a candle
  for you" and makes it quiet; unreadable, it says "Sent you something 📷"; old
  builds show "update to see this". Defaults: 1, 3 or 6 hours; no putting it out
  early; each of you can light one at once; whether candles show in the
  gallery is open.
- **Goodnight together** — tap "🌙 goodnight". Once both have (within the same
  evening), each phone posts its own soft "you both said goodnight". No
  streaks, no counters.
- **Their local time** — "11:40 pm for Sam" on the partner card, so you can judge
  the moment before sending. Encrypted `timeZone`, written whenever it changes.
- **Under the same sky** — the widget's background follows *their* sky (dawn,
  day, dusk, night) from that time zone. ✓ No API maps a time zone to
  coordinates or sunrise (`TimeZone` has none; WeatherKit's `SunEvents` needs a
  location), so use their local clock's hours — approximate, honest, no location.

### At the same time (S–M) ★★
"Let's both look at the moon at 9 pm." Each phone posts its own gentle local
notification at that moment: a shared moment across distance, no live
connection.
- How: the invitation rides `Presence` (`togetherAt`, encrypted `togetherWhat`)
  or a small no-subscription record; whichever phone sees it schedules its own
  local notification, the sender's at once. Times in the past or more than a
  week out are refused.
- Limit: with no push, an invitation can arrive an hour late, so the picker asks
  for at least an hour's notice, or the invitation also sends a quiet banner
  through a visible carrier.
- 🔬 Shared with "send for the morning": scheduling the local notification from
  the NSE needs a prototype; the app scheduling it on its next run is the
  fallback (fine with an hour's notice).

### A gentle ask (S) ★★
"Would love an update": no buzz, just a small "?" on their widget and partner
card until they next set a status.
- How: an `Ask` record (no subscription), the same shape as
  `AnniversaryRequest` — participant or owner writes their own, the other side
  shows it until a status set after it. Arrives at their next refresh, which is
  the point.

### "Sam peeked" (S) ★★
Your widget quietly shows "💭 Sam looked at your photo · 3:12 pm" or "saw your
status". Looking becomes a message, with no notification.
- How: the data already exists — `Moment.seenByPartnerAt` and
  `Snapshot.myStatusSeenByPartner` from read receipts. Mostly widget layout
  (which line wins: your status or the peek).
- Limits: receipts have no subscription, so a peek shows at the next refresh
  (hourly at worst); only while both have read receipts on.

### The jar: "open when…" letters and slips (M) ★★ — 2.0
Agreed December 2026, for 2.0: the "open when…" letters and the jar in one. Each of you
fills a jar for the other with small sealed notes, written whenever something
comes to mind. No notifications, ever.
- **Two kinds of note.** An **"open when…" letter** carries a label on the
  outside (suggestions: can't sleep, miss me, a bad day, need a laugh, before a
  big day; or your own), picked by the reader when that moment comes. A **plain
  slip** has no label and is drawn at random.
- **The reader:** the jar shows how many notes wait, letters by their labels,
  slips as a count. Drawing a slip tips the jar and a folded note comes out;
  one draw a day ("the lid's back on until tomorrow"), letters any time, and a
  draw never turns up a letter. Opened notes stay on a shelf to reread; the
  reader can take one off it (on this phone). An empty jar is just empty: no
  "write one back?".
- **The writer:** a list of the notes you've written, sealed or opened. Edit or
  take one back until it's opened.
- **Arrival:** no subscription — a new note reaches the jar at the partner's
  next refresh, and a small jar card on Home ("2 new notes") keeps it from
  going unnoticed.
- **Records:** `JarNote`, one per note (`jarnote-<role>-<id>`), author-written:
  encrypted `body` (the `isReadable` probe) and `openWhen` (absent on a slip),
  plaintext `kind` (`text` for now: handwritten, photo and voice notes later
  through it; an older build shows "update to see this"). Opens live in the
  reader's own `jar-<role>` record, a seen-list like receipts, so a note is only
  ever written by its author. On opening, the text is copied into the reader's
  local store (in files, invariant 3), so a note taken back at that instant
  stays read.
- **Opened follows read receipts** (invariant 13): with them off, the writer
  sees "in the jar", never "opened".
- **Trust:** body capped near 1,000 characters, label near 60 (invariant 23);
  both shown only through `Moderation.swift`'s helpers (invariant 20).
- **A fresh start keeps the jar,** sealed and opened alike, like the date: it's
  kept, not history. (Clearing only opened notes would need the writer to know
  what was opened, which receipts-off withholds.) Save memories still writes
  a "Jar" section in `Memories.html`/`.txt`: the notes you opened, from the
  local copies, and the ones you wrote; notes still sealed in your jar are left
  out ("3 notes still sealed in your jar"), and unreadable ones count against
  the archive's completeness like moments.
- Older builds ignore the types; a partner without the update never sees a jar.

### Whisper — a send that doesn't buzz (S–M) ★★
A note, photo or memo marked "no rush". It never pushes; it arrives on the
widget's next refresh or the next app open.
- How: a `Whisper` record type with no subscription, or a "no rush" variant of
  `Moment` whose banner the NSE makes `.passive` (a plaintext flag, as the NSE
  must read it while locked). The second reuses the whole moment pipeline but
  still shows a quiet notification; the first is truly silent. Recommendation:
  the record type, sharing `Moment`'s media handling.

### Time capsule and "send for the morning" (M) ★★
- **Time capsule** — an encrypted `revealAt`: a sealed tile with a countdown,
  the NSE saying "sent you something for <date>", a local notification on the
  day. Client-enforced — fine for a gift, not a secret.
- **Send for the morning** — the same field set to 8 am in the receiver's time
  zone (from `Presence`): it arrives quietly now and chimes then.
- 🔬 Scheduling the later local notification from the NSE: `UNUserNotificationCenter`
  is documented for "your app or app extension" and `add(_:)` from an NSE has
  been used, but Apple neither endorses nor forbids it (another extension type
  failed with Cocoa error 4099). **Probe:** in the NSE, `add` a calendar-trigger
  request before calling the content handler, await it, log the error, and
  check it fires on a locked phone. **Fallback:** the app schedules it on its
  next run, and the banner says "for tomorrow morning" meanwhile.
- Budget: iOS allows 64 pending local notifications per app, shared with
  milestone reminders (up to 12); cap capsules accordingly.

### Statuses that suggest themselves (S) ★★
Recent statuses ranked by time of day and weekday ("☕️" at 8 am, "🚗" at 5:30
pm), on device from the status log, so the most common send is one tap. No
schema.

### Small touches (S each) ★★
From the November 2026 "tasteful additions" list; none needs a schema change.
Siri learning your status routine was built (1.8).
- **A status that's getting old softens** — after ~12 h unchanged, the partner
  card and status widgets show it slightly faded with "since yesterday": a
  gentle "may not be current" without the sender choosing an expiry.
- **Home Screen quick actions** — long-press the icon: Send a heart (with their
  name), Set my status, Send a moment, through Home's own paths.
- **A heart that sounds like the app** — a short plucked-string sound for their
  hearts, set by the notification service, under the per-kind sound setting
  and the silent switch. Hearts only.
- **The string tugs when hearts cross** — the thread under Home's title tugs
  from your side as you send a heart, from theirs as one lands. Still under
  Reduce Motion.
- **The picker remembers your words per emoji** — picking ☕️ fills in what you
  last wrote with it.
- **"2 days ago" on the photo widget** — a small age in the corner, hidden
  when the picture is from today.

### On this day / Memories (M) ★★ — shelved
**Shelved, November 2026:** the shape isn't settled yet. A quiet Home card (and
optionally a widget state, or a morning note) for both: the photo you shared a
year ago today. Starts a conversation without either of you having to.
Respects reported/hidden moments and the fresh start's `clearedBefore`.
Notes from the first design pass:
- `MomentIndex` keeps the newest 5,000 (raised from 500, November 2026) —
  about 18 months for a busy couple — so "a year ago" is usually there; older
  still needs the ledger or the zone. Two ways back: a tiny uncapped
  ledger of every picture's id, kind, date and sender (≈1 MB for 10,000),
  backfilled once by the archive's whole-zone look, media fetched by record
  name on demand (no schema change); or a `CKQuery` on `sentAt` (a queryable
  index: a schema release, and online only).
- Only fresh starts, reports and unlinks remove old moments (own deletes are
  limited to `momentDeleteWindow`), so a ledger has few ways to go stale.
- Open questions: how often (daily when one fits, or a few a week); whether
  memos count; whether both phones should get the same memory (a date-seeded
  pick does that); fallbacks before there's a year of history (six months,
  a month ago).

### Warm acknowledgement (S–M) ★★
Double-tap a photo or status for a quiet "💛 loved this" next to "Seen".
- How: one encrypted map in the `Receipt` record (no subscription, no push),
  so it avoids what sank reactions in September (their own subscription and
  removal pushes nobody could suppress).
- Design: one gesture, one reaction — no emoji picker.

### Draw on their photo (S) ★★
Gallery menu "Draw on this" opens the composer with the partner's full image
(`ensureMedia` first) under `DrawingController.render(over:)`; sends a normal
photo moment. No schema.

### Control Center / Action button heart (S) ★★
A `ControlWidget` (iOS 18, `@available`-gated) over `SendNudgeIntent`, showing
the slashed heart from `lastNudgeFailedAt`. No schema.
- ✓ Probed: runs in the widget extension like `SendNudgeIntent` (about 30 s);
  `StaticControlConfiguration` with a value provider reads the App Group, so the
  slashed heart works. Controls can't be reloaded by a push without our own
  server, so the app and NSE call `ControlCenter.shared.reloadControls(ofKind:)`
  after a heart's outcome. `privacySensitive()` hides state while locked.

### Library grouped by day, and search (M) ★★
`StatusHistoryView.byDay` already does the grouping; the moment library is a
flat grid. Sections by day plus a caption/sender search field.

### Status history: report from the sheet (S) ★
`StatusHistoryView` reloads as statuses land, but offers no report action:
reporting means backing out to the home card. Add "Report…" to partner rows
(reuses `reportPartnerStatus` for the current one; older entries need the
report to carry the entry's `at`).

### Send the queue while the app is suspended (M) ★★ — open question
Offline sends go on the reconnect refresh, but `NWPathMonitor` only runs
while the app does: send offline, lock the phone, regain signal, and nothing
leaves until the app is next opened. Options: a `BGAppRefreshTask` scheduled
on backgrounding whenever `pendingSendCount > 0` (needs the `fetch`
background mode and `BGTaskSchedulerPermittedIdentifiers`; iOS runs it at
its own discretion, often within the hour for an app used daily, never
guaranteed), or a `BGProcessingTask` with `requiresNetworkConnectivity`
(runs later still, usually idle/charging). Either runs `refresh()` + the
recovery pass under the existing upload protection. Long-lived CloudKit
operations don't solve this — they don't wait for a connection — though
moment uploads already under way are long-lived, so one in progress
finishes in the background.

### Moments on weak signal — next steps (M each) ★★
Not picked yet:
- **Thumbnail first.** Save the moment with only its ~50 KB thumbnail so the
  partner sees it at once, then add the full photo as an update of the same
  record. Needs a receiving-side "full photo still on its way" state (gallery,
  widget, `MediaPrefetchPlan`), a re-fetch once the photo lands, and a check
  that `requeueMissingUploads` and the fresh start's purge treat a
  thumbnail-only record as sent. The update fires the subscription again;
  `claimMomentBanner` already keeps that quiet.
- **Smaller photos on a poor network.** Encode at ~1280 px when the path is
  constrained (Low Data Mode) or recent sends failed — roughly 3–4× smaller —
  at the cost of permanent quality unless paired with an upgrade later.

### More moment motion — the rest of the November list (S each, M10 M) ★★
Built: the arrival glow, the zooms into the gallery and the viewer, develop on
first look, the heart burst and the "Seen" blink (`MomentMotion`). Not picked
yet, each with its default:
- **M11** — several new moments: Home's card shows two or three fanned behind it, the count on the stack.
- **M9** — a new voice memo's row breathes once: the waveform bars rise in sequence.
- **M13** — the photo widget pushes a new picture up rather than swapping it (a widget entry transition).
- **M12** — the library pops new tiles in and reflows smoothly on a filter change.
- **M8** — starring a moment sparkles (a bounce and a few sparks; nothing on unstar).
- **M5** — the "Sent to Sam" pill carries a tiny thumbnail of what you sent.
- **M10** — watch a drawing being drawn: on first view it replays its strokes. Needs the strokes sent (a new asset field on `Moment` — a schema release, deployed before the build that reads it).

### Finer detail in doodles: pinch to zoom (S–M) ★★
A fingertip covers too much of a 362 pt canvas for small writing. `PKCanvasView`
is a scroll view with zoom built in: two fingers zoom/pan, one draws; the
2048 px export has ~5.7× headroom. Two traps: the photo must move *inside* the
canvas's content so it zooms with the strokes, and `DrawingController.render`
exports `canvas.bounds` — under zoom that's the visible region, so export the
fixed content square instead or strokes land misaligned. Replaces the
`SheetDragBlocker` (the canvas's own two-finger gestures then win). After,
trace strokes over a grid photo and measure the sent JPEG in the App Group's
`Moments/` — that file is exactly what the partner downloads. (Other doodle
options are in Tier 3.) Checked September 2026: strokes already reach the
partner pixel-aligned with the photo.

### Privacy lock (S–M) ★★
Optional Face ID gate on launch, app-switcher blur, `.privacySensitive()` on the
status widgets' text and an optional "hide when locked" for the photo widget.
No schema.

---

### Celebrations, part 2 (S–M) ★★
Left from the motion review (November 2026), which rebuilt every style on one
motion language — see CHANGELOG 1.7.1.
- **Play it again (M)** — while their current status is a celebration, a small
  sparkle on the partner card replays the overlay without the haptics or the
  read receipt; today a celebration is seen once. The sealed reveal stays
  sealed until opened, and a replay must not move `lastCelebratedAt`.
- **Blow out the candles by breath (S)** — the microphone's level as the
  breath. Not built: a permission prompt in the middle of a surprise spoils it,
  so it would need asking ahead (Settings) and a tap fallback.
- **Sound (S)** — a short sound per style. The app has none today and most
  phones are on silent; it would need its own switch and the ring/silent state.

## Tier 3 — later: bigger builds, or narrower impact

### Countdown status (M–L) ★★
A status that counts down to a date — "see you in 12 days" — on the other
phone, with a celebration on the day; also the long-requested shared countdown
Lock Screen widget. Shelved from the celebration round (October 2026); design
to come. Likely an encrypted `countdownTo` on `Status` (next schema release).

### Weekly recap card (S) ★★
Sundays on Home: hearts, statuses, photos and memos this week, from the local
stores (nudge totals need a weekly baseline in `Snapshot`). No schema. Keep it
warm, not a scoreboard — no comparisons between the two of you.

### Daily question (M) ★★
One gentle prompt a day ("Best bit of today?"); each answer stays sealed until
both have answered. A reason to write something without starting a
conversation. `Answer` records (no subscription; encrypted), prompts bundled
locally and picked by date so both phones agree. Client-enforced seal.

### Tap a rhythm (M) ★★
Tap a pattern on the heart; their phone plays it back as haptics
(Digital Touch-style) — wordless and more personal than a heart. Recording tap
timings and playing a `CHHapticPattern` in the app is straightforward: a new
moment kind (or an encrypted pattern on `Nudge`), played when they open it.
- ✓ A notification can't carry a haptic: `UNNotificationSound` is the only
  sensory payload, and the vibration is the user's setting. So the banner gets
  the standard buzz and the rhythm plays when the partner opens it in the app.
- 🔬 Playing it from the expanded notification needs a new Notification Content
  Extension target, and Apple doesn't document Core Haptics there (the engine
  stops when backgrounded and system haptics can override it). **Probe:** a
  content extension starting a `CHHapticEngine` from an interactive button,
  locked and unlocked. Ship the in-app version first.

### The fridge door (M–L) ★★
One shared doodle canvas on both home-screen widgets, added to whenever, no
notifications. Each side's strokes in its own `FridgeStroke` record so they
never conflict. Widget render cost (PencilKit drawing to an image per
timeline) and a "wipe the door" ritual need design.

### Song of the moment (M) ★★
Share what you're listening to: album art on their widget, a tap plays it in
Apple Music. A new moment kind carrying the catalog ID.
- ✓ Probed: enable the MusicKit App Service on the App ID (automatic developer
  token) and `NSAppleMusicUsageDescription`; catalog search works without an
  Apple Music subscription (iOS 15+) but needs the sender's MusicKit consent
  and an Apple ID. Store the catalog ID *plus* title, artist, artwork URL and
  `Song.url`, and download the artwork into the App Group like other media —
  then the receiver needs no MusicKit and the widget draws a plain image. The
  current song is readable only from Apple Music (`SystemMusicPlayer`), not
  Spotify; the system music picker is iOS 27+.
- 🔬 Still to probe: whether catalog artwork URLs stay valid on the other phone,
  and what a non-subscriber sees opening the link. **App Review 4.5.2(ii):**
  cover art only "in connection with music playback" — label it "Listen in
  Apple Music" and follow the Apple Music identity guidelines.

### Voice-memo transcripts (M) ★★
On-device Speech under the waveform, as the banner body without a caption, and
for VoiceOver. Receiver-side transcription needs no schema; an encrypted
`transcript` field would.

### Someday list (M) ★
A shared list of things to do together; adding to it is a low-key "I want
time with you". Each item is its author's `SomedayItem` record; ticking off the
partner's item needs a `done` marker in your own record (each side writes only
its own records). Silent adds.

### Soundscape (S) ★
Ten seconds of where you are (rain, a café, the sea), no talking: shares the
moment without performing for a memo. A voice memo with a "just listen"
presentation and a loop; a new moment kind or an encrypted flag.

### Remove a stranger without deleting the space (M) ★
The "someone else has joined" card can today only say "unlink". Offer the owner
a confirmed `removeParticipant`, choosing from the share's participant list
(names from `userIdentity`) — not "the author of `status-participant`", which
both participants write. Manual and confirmed only (invariant 9). No schema.

### Storage steward (M–L) ★
An estimate of the shared space's size from locally recorded asset sizes and an
explicit, opt-in "make room" that drops old full-size media but keeps thumbnail,
caption and record. Changes the complete-history promise (copy). Optional plaintext `bytes` on `Moment`. (This
phone's own copies already clear from Settings → Storage; this is about iCloud.)

### Alternate app icons (S) ★
Let each person pick the Home Screen icon from Settings.
- **Assets**: one more `.appiconset` per variant in
  `Sources/App/Resources/AppIcon.xcassets`, a single 1024px PNG each (iOS 17
  needs no other sizes). Candidates: colour/seasonal takes on the red string;
  the fox-and-fish `Logo` as a hidden unlock once the pair has tied the string.
- **Build**: `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` (or
  `…_INCLUDE_ALL_APPICON_ASSETS: YES`) on the app target in `project.yml` —
  Xcode writes `CFBundleAlternateIcons` itself; no Info.plist edits. Then
  `make project` and commit the regenerated project.
- **UI**: a row of icon previews in `SettingsView` calling
  `UIApplication.setAlternateIconName` (nil restores the default); the current
  choice is read back from `alternateIconName`, so nothing is persisted. iOS
  shows a one-time confirmation alert that can't be suppressed.
- Per device, not synced. No schema.

### Scheduled Summary friendly (S) ★
`relevanceScore` and steady thread IDs from the NSE, plus a Settings line
saying the app can go in Scheduled Summary.
- ✓ A weak lever: `relevanceScore` only orders this app's notifications within
  a summary (developers report it's often ignored); an app can *read* whether
  it's scheduled (`scheduledDeliverySetting`) but not change it; `.passive`
  never escapes a summary. Worth it only as a Settings hint when
  `scheduledDeliverySetting` is on.

### Deleting older moments (M) ★
Asked for in a review (30 November 2026): deleting several of your own moments
at once. Delete for both of you stops five minutes after sending (the menu now
says so), so the question is whether older ones can go too, and whether "for
both of you" should then become "from my phone only". Multi-select in the
library comes after that decision; a schema change only if older deletes need
the partner's agreement.

### Undo for five seconds (S) ★
Hold a moment's upload behind an "Undo" toast. Mostly superseded by "Delete
your own moment"; worth it only if people send by accident.

### Camera follow-ups (S each, except where noted) ★
- **Lock Screen camera (M–L):** a `LockedCameraCapture` extension (iOS 18)
  plus a Lock Screen/Control Center control, so the Camera Control or a lock
  screen button opens straight into a moment. New target, entitlements and a
  hand-off of the captured photo to the app on unlock.
- **Back-camera timer cue:** blink the torch through the countdown, like the
  system camera, for a phone propped up facing away.
- **Night mode:** revisit each WWDC; no third-party API as of iOS 26.
- **Both cameras, next (shipped as `DualCameraEngine`):**
  - 🔬 Device probes still owed, on the oldest supported model (XR / SE 2) and a
    current one: multi-cam photo size, heat over two minutes of dual preview
    (the `.tooWarm` fallback's trigger), the real gap between the two shots.
  - A sequential fallback (shoot one, switch, shoot the other ~0.7 s later)
    for when multi-cam can't start; today Both just says it couldn't and
    reverts to one camera.
  - Swap in the gallery (schema): keep both shots as assets (an `inset`
    `CKAsset` and a plaintext `layout`) so the receiver can flip them.
  - The Camera Control's zoom and timer aren't installed on the multi-cam
    session; zoom is a pinch on the back camera only.

### Finer detail in doodles: the other options (S–M each) ★
After pinch to zoom (Tier 2), roughly in order of value:
- **Writing strip** — a magnified strip along the bottom: write large, it lands
  small on the canvas and auto-advances (GoodNotes' zoom box). Best for words.
- **Offset cursor** — ink appears a fixed distance above the fingertip, so the
  finger never hides the line.
- **Precision mode** — finger movement scaled down (e.g. 3:1) around the
  touch-down point; needs strokes synthesised from `PKStrokePoint`s.
- **Move/resize after drawing** — lasso-select strokes and transform them
  (`PKStroke.transform`); draw big, then shrink.
- **Text tool** — typed words in a handwriting-style font, since tiny
  handwriting is the usual fight.

---

## Tier 4 — research first: promising, feasibility unproven

### Their Focus on the partner card (S–M) ★★ 🔬
"Notifications silenced" next to their local time, like Messages, so you know
before you send. Published into `Presence`.
- ✓ Probed: `INFocusStatusCenter` reports only `isFocused` (no name), and is
  built for exactly this sharing ("communicate to others that the user is
  focused or not" — an Apple engineer). It needs the Communication
  Notifications capability, notification permission,
  `NSFocusStatusUsageDescription`, the user's "Share Focus Status" setting, and
  a **SiriKit Intents extension** (a fifth shipping target) handling
  `INShareFocusStatusIntent` to hear changes in the background.
- **Cheaper route (recommended):** reuse the Focus filter from "Set status from
  Shortcuts, Focus and Siri" — a "share that I'm silenced" parameter writes
  `Presence` when the Focus turns on or off. Same App Intents extension, no
  Communication Notifications capability, and the user picks which Focuses
  share. 🔬 Whether App Review allows the Communication Notifications
  capability for a non-messaging app is unknown — another reason to prefer the
  filter.

### Hold hands (M) ★★★ 🔬
Both press and hold the heart within the same short window, and both phones
give a long, soft vibration: "you're holding hands". It only happens when both
reach out, so nobody is interrupted.
- ✓/🔬 Probed: our pushes go at high priority (they carry `alertBody`), but
  Apple publishes no latency figures; APNs is best effort and CloudKit
  coalesces. So **judge the window by server time, not arrival**: each press is
  a record (on `Nudge`, so it pushes visibly); the second presser's NSE sees
  the first press's `modificationDate` within N seconds and fires at once; the
  first presser waits only on the second's push. The buzz is the normal alert
  vibration (no custom pattern, see "tap a rhythm"); `.timeSensitive` to break
  through Focus. **Probe:** measure save-to-NSE time on two phones across
  Wi-Fi/cellular, locked, Low Power Mode and Focus before choosing N.

### Wake up to their voice (M) ★★ 🔬
Record a "good morning" the partner can choose to set as tomorrow's alarm sound.
- ✓ Probed, feasible with caveats (iOS 26+ only): AlarmKit plays a named sound
  from the app bundle or the app's *own* `Library/Sounds` (not the App Group,
  so the memo is copied and converted there), under 30 s, `.caf` safest. It
  breaks through Silent mode and Focus. Needs `NSAlarmKitUsageDescription` and
  the receiver's per-app permission; the receiver chooses to set the alarm.
- 🔬 Risky: Apple acknowledged a custom-sound bug ("being fixed in iOS 26.1"),
  and developers still report `Library/Sounds` files falling back to the
  default sound in 2026; no confirmed success for a runtime file. **Probe:** a
  runtime-written 20 s `.caf` in `Library/Sounds`, scheduled from the app, on
  the current iOS. Frame it as an alarm the receiver sets, never as a way to
  ping them (App Review would read that as misuse).

### Record a memo from the Action button or Control Center (M–L) ★★ 🔬
Make a voice memo as quick as the heart.
- ✓/🔬 Probed, unclear: `AudioRecordingIntent` must start a Live Activity and keep
  it running while recording, which an intent may start locally
  (`LiveActivityIntent`, no push). But developers report starting from the
  Action button or a Shortcut fails with "Target is not foreground", and
  Apple has long said background recording isn't generally allowed. **Probe:**
  an intent conforming to both, in the app target, with the microphone already
  granted and the `audio` background mode, fired from a control and the Action
  button with the app killed. If it fails, the control can only open the app
  straight into the recorder — still one tap fewer than today.

### Heartbeat moment (M) ★★ 🔬 — shelved
**Shelved, December 2026:** left out of the next schema release; its `bpm`
field waits until this is picked up again.
Send your heart rate as a moment; the partner opens it and the phone plays a
synthesised lub-dub at that tempo under an animating heart (Digital Touch did
exactly this). Investigated September 2026; the shape that fits the app:
- **No watch app needed.** The iPhone's Health store already holds the
  watch's heart-rate samples (a few minutes old at rest, more frequent when
  moving). A "send my heartbeat" button reads the latest `heartRate` sample
  via HealthKit (read-only entitlement + `NSHealthShareUsageDescription`) and
  sends it as a new `Moment.Kind` (`heartbeat`) with an encrypted `bpm` field,
  no asset. Rides the existing offline retry, receipts, history, moderation
  and notification paths; a stale or missing sample shows "no recent reading"
  rather than sending nothing.
- **Playback is foreground-only.** iOS has no background or lock-screen
  haptic API, and Live Activities and notifications can't carry a rhythm, so
  the receiver is a "feel" screen in the gallery driving a CoreHaptics
  lub-dub pattern at the received tempo. Beat-by-beat data isn't available
  from public APIs either — HealthKit gives a *rate* — so the rhythm is
  synthesised, which is also what makes latency a non-issue.
- **🔬 App Review risk — decide before building.** Guideline 5.1.3 says HealthKit
  apps "may not store personal health information in iCloud"; an encrypted
  BPM in a CloudKit record is arguably that. Defence: the field is encrypted
  like every other user word, and the review notes describe it as a tempo for
  a haptic pattern, not health data. If that's not acceptable, the fallback is
  "tap a rhythm" above, without HealthKit.
- **Later:** a live session (watchOS target running a workout-style session
  for 1 Hz readings → WatchConnectivity → an ephemeral CloudKit record,
  deleted when the session ends) on top of the same "feel" screen; and if the
  partner also wears a watch, an extended runtime (mindfulness) session can
  tap the wrist with the screen off. Both need both people present at once.

---

### Apple Watch: complications and the Smart Stack (L) ★★ 🔬
The partner's status on the watch face, a heart from the wrist, and a widget
that surfaces in the Smart Stack only when something new arrived. Already free
today: notifications mirror to the watch, and "Send a heart back" runs on the
iPhone, so it works from the wrist.
- **A watch app is required**: a watchOS widget extension ships inside a
  watchOS app (WidgetKit, accessory families). iPhone Lock Screen widgets don't
  carry over.
- **Its own data**: App Groups don't span devices, so the watch needs its own
  CloudKit sync — a slim one, status and nudge records only, no moments.
  CloudKit and `encryptedValues` work on watchOS, and the watch is the same
  iCloud user, so the zone is reachable. Extensions can't use
  WatchConnectivity, and the iPhone app is rarely running to relay. `Shared/`
  needs a watchOS pass (the camera, audio and UIKit-only code fenced off), and
  invariant 12 grows by two entitlements files.
- **watchOS 26 relevance** (`RelevanceConfiguration`, RelevanceKit): the
  widget can show in the Smart Stack only when a status or heart is new.
- 🔬 **Probe first, on a device**: whether a complication's AppIntent button
  sends a heart without opening the watch app (a forum report says it only
  opens it — without that, the heart is a tap into the app); the watch's
  background refresh and push budget for a CloudKit fetch; whether a watch-side
  subscription is worth it beside the mirrored iPhone notifications.

## Correctness and robustness — ranked

Ranked by harm: data loss and trust first. Numbers like #5 are the September
2026 audit's.

1. **#5/#6 A modified partner client can delete or take over your moments** on
   your phone (deletions under either role's name; index keyed by id alone),
   and record names are trusted for authorship. Needs a creator check. (M)
2. **#7 Owner-side block isn't enforced**: an offline block leaves the share
   up, Rejoin reconnects to the blocked person, and a blocked ex can join the
   next link. (M) Includes **"an offline block should still remember the
   partner"**: `recordBlockedPartner` needs the share's participant list from
   the network, so an owner who blocks offline records nobody; cache the
   participant record names on each successful refresh (or `shareCheck()`). (S)
3. **#14 A failed account lookup at pairing** leaves `userRecordName` nil, which
   disables the different-account guard for good. (S)
4. **A replaced zone keeps its zone ID**, so a partner rejoining it skips the
   media wipe (`adoptPairing`'s `lastPairing.sameZone`) and re-sends unsent
   media from the old space. Same after an owner unlink and re-invite. (S)
5. **Re-seat and zone-gone** (S): the 120 s zone-gone window is justified by
   "ten seconds", but a re-seated partner is off the share until they re-tap.
   Show "tap the link once more" while `zoneGoneSeenAt` is set; reword
   `linkEnded` when `lastPairing` is kept; pass `rejoining: true` in
   `acceptShare` for the same zone (#25); clear the change tokens *before*
   erasing media in the wipe; let extensions only stamp the sighting.
6. **Pairing edge cases** (S–M): #24 a join that half-fails leaves the join
    screen over a paired app; #25 re-accepting the same zone posts "👋 just
    joined"; #26 the owner's `sameZone` check is always true; #27 zone-recovery
    edge cases (token-expired retry skips the second-sighting rule;
    `unknownItem` counts as zone gone; unpair ignores the per-zone result); #42
    Rejoin picks the first shared zone. Also: a rejoin's rename
    (`bootstrapAfterPairing`, `.keep`) still throws if the save fails after the
    pairing is committed, so the join reads as failed over a paired app; owe
    it like the opening status (needs `logged: false` carried in the owed
    status).
7. **Store I/O and `flock` waits run on the main actor** from `CloudSync`; now
    that the stores are `Sendable`, drop the `MainActor.run` hops (profile a
    resync). (S)
8. **One shared `isBusy` spans nine overlapping operations.** (S)
9. **The lock-screen heart's account lookup** still precedes its write when the
    shared cache is stale (`sendNudge` → `requirePairing`); running it alongside
    the record fetch needs a `saveNudge` restructure. The app's own refresh can
    still request two widget reloads (apply, then the media prefetch's). (S)
10. **Review notes (September 2026):** a new moment found by a background
    refresh goes out passive if an *older* generic/held moment banner is still
    in Notification Centre (stamp the moment id to match exactly); a
    lock-screen heart whose save lands after the 8 s deadline shows as failed
    although it sent (the trade for never showing a failed one as sent). (S)
11. **The status read receipt** is forward-only by the words' date; after a
    partner's clock ran ahead, a later status with an earlier stamp isn't
    stamped "seen" until the stored stamp is in the past (rare; would need a
    local-only order key on `StatusSeen`). (S)
12. **Fresh start follow-ups** (shipped October 2026; left on file):
    - Verify on the live service, as for the invite handshake: that
      `lastModifiedUserRecordID` names this account (`__defaultOwner__` or its
      own record name) on both databases, so a second device trusts its own
      record. If it doesn't, a second device with an old index still filters
      (the partner's half and `clearedBefore` from the agreement), but won't
      purge.
    - A partner who never opens the app again leaves their half in the zone
      (and in the owner's storage). Each phone hides it; deleting the other
      side's records would undo the creator-check direction (#5/#6). Unlink
      settles it.
    - The asker's archive is taken just before the ask lands: a send in that
      window (an archive's length, normally seconds) is cleared without being
      in the asker's copy — it is in the agreer's, taken after the epoch.
    - A moment push that only carried deletions is reworded quietly by the NSE,
      never dropped (no filtering entitlement).
    - An older build on a second device of either person neither filters nor
      guards the requeue; after a full resync it could re-send cleared moments.
    - `requeueMissingUploads` judges a cleared send by its client `sentAt`, not
      the server time the cut uses: a second device whose clock ran ahead of
      the ask by more than the gap to a send could re-queue that one send after
      a full resync. The index would need each moment's server creation time.
    - Nothing clears until the asker's phone commits, and then this phone's own
      zone pass must finish before its copy is purged: Home and the widget keep
      the history until then (the sheet says "waiting"; a failing pass gets its
      own card). Extensions never purge.
    - Asks need a connection (an ask queued offline would move the epoch); the
      sheet says so rather than queueing.
13. **#21 remainder:** an own second device writing while this phone is locked
    is worded as the partner's (the held record can't be told apart). (—)
14. **CloudKit overhead leftovers** (S each): widget media in parallel
    (`prefetchMedia` fetches thumbnails, then the full photo, one after the
    other); a longer account cache in extensions (the NSE re-looks-up the user
    record once `accountCacheLifetime`, 5 min, passes — it overlaps the fetch, so
    this saves a request, not time).
15. **Coverage still missing (M):** `SharedStore`'s static locks still resolve
    the real container in tests (lock files only; inject a lock directory);
    `CloudSync` itself has no `CKDatabase` seam, so the per-zone fetch error
    path (#16 of the October review) and the CloudKit calls behind the pure
    policies are untested.
16. **A deleted moment can come back from your own second device (S–M).** A
    second device on your account that misses the deletion long enough for its
    change token to expire re-queues the moment on its next full fetch
    (`requeueMissingUploads` checks only `clearedBefore`); a guard like the
    fresh start's would close it.
17. **From the November 2026 review of 1.8 (S each unless marked):**
    - A save that timed out can bring back a date deleted since: a delete
      leaves nothing to compare a late save with. Needs a "deleted" marker
      record (schema).
    - The status-log catch-up waits, invisibly, behind any fresh start that
      isn't idle, including an ask never answered; owed logs aren't counted
      in the footer. The zone-gone path also clears the log, dropping owed ones.
    - The Together widget and Siri keep counting after the partner has left.
    - Siri reads ages with the numeric formatter ("in 0 seconds", "1 day ago")
      where the screen says "just now" / "yesterday".
    - The small quick-status widget shows emoji only, so recents sharing one
      (all the 💬 replies) look the same; a tap gives no feedback on a slow
      link, and a tap on the current status re-sends it.
    - On a milestone day both ends of the red string name the milestone.
    - Favourites keep up to 100 whole moments in the snapshot; the widget needs
      only id, kind, caption and name.
    - Starring changes the day's favourite mid-day; a starred picture can't be
      taken off the widget except by unstarring.
    - Drawing export always makes the long side 2048 px, upscaling a smaller
      photo, and draws a panorama's strokes coarsely.
    - A date edit stamped under a clock far ahead keeps outranking a second
      owner device's newer edits until real time catches up (local stamps
      aren't capped like `heldStamp`), and an edit made before a fetch on a
      slow clock is still superseded at publish.
    - Siri's guard catches opposites only by word ("not", "left", "off", …):
      "back from work" can still set 💼 Work.
    - A reminder's trigger is floating wall-clock time: after flying across
      time zones without opening the app it can ring before the milestone.
    - Tests that test less than they claim: `DrawingExportTests` never renders,
      `CloudSync.publish`'s `markLogged` and the refresh's `fromLogRecords`
      aren't covered, `MilestoneDayTests` reads the wall clock. `onLaunch`
      (the launch-time derive, the unpaired forget) has no test: it reads
      `InviteInbox.shared`, which a test may not; and the Quick status
      widget's own send is untested.

## Privacy, safety and App Review — ranked

1. **Decrypted JSON and media sit in device backups**: exclude the
   re-downloadable `Moments/` cache and say so in the policy. (S)
2. **Support is a personal Gmail** compiled into the binary: use a domain
   alias. (S)
3. **The privacy page loads Google Fonts**: self-host them. (S)
4. **Reports carry no evidence**: `report()` deletes the media before the mail,
   and `mailto:` can't attach. An in-app composer with the thumbnail
   snapshotted first. (M)
5. **An owner's unlink wipes the joiner's copies of their *own* sends**: offer
   "save what you sent" first — changes invariant 8's wipe scope, needs a
   decision. (M)
6. **#37 Diagnostics' "Copy report"** puts participant names/emails on the
    clipboard. (S)
7. **#36 Plaintext metadata**: memo durations, nudge counts, send times,
    receipt times (`kind` must stay plaintext for locked-phone banners). (—)
8. **#34 remainder**: the memories archive writes plaintext to iCloud Drive
    (it's an export; say so in the policy). (S)
9. **#33 The word filter misses** plurals, spaced letters, homoglyphs,
    leetspeak. (M)

## Polish, accessibility and copy — ranked

1. **Widgets** (S each): emoji-only statuses still print "no message"
   (STA-1's widget half); **WID-2** status age on the status widgets (live
   relative time on systemSmall, a coarse age on the Lock Screen, dimmed past
   12 h); **WID-1** the small status widget's heart shows sent/failed, bigger
   target.
2. **Contrast** (S): `mint` on cream is 2.2:1 for the gallery's "Saved" check.
3. **Dynamic Type** (S–M): `Theme.rounded` reads `UIFontMetrics` when a view
   renders and nothing re-renders on a size change (read
   `@Environment(\.dynamicTypeSize)` in a modifier or `@ScaledMetric`, then
   re-enable `.dynamicType` in `DemoSmokeTests`); the 1.35× cap also limits
   prose (Terms, Welcome, the partner's message).
4. **#38 Audio** (S): after granting the microphone the memo sheet must be
   reopened (nothing re-checks permission on return from Settings).
5. **Small UX fixes** (S each):
   - Settings: "Report a problem" is a bare `mailto:` `Link` — a silent no-op
     without Mail; fall back to the clipboard like the report path.
   - The general `noticeMessage` alert is titled "Report copied" in `RootView`
     even though the channel is generic.
   - Voice Control: "Thinking of you" is labelled "Send a nudge".
   - Siri's "Send a nudge" while unpaired returns success silently
     (`SendNudgeIntent` swallows the error); a spoken dialog would be kinder.
   - The anniversary prompt stacks on the invite sheet before anyone has joined.
6. **FIRST-1** (S–M, from the October UX brief): the owner's first run one
   interruption at a time — the notification prompt after the link sheet, no
   date sheet before anyone has joined (a Home card once they have), and a
   "Waiting for your partner" card with the link. Not yet: the owner isn't
   ready to change first run.
7. **"Invite again" from the partner-left card** opens Settings (a new link
   needs the unlink first); a one-tap unlink-and-reinvite would need the unlink
   confirmation hosted on Home. (S)
8. **App Store link in the invite message** once the app's ID is known
   (`AppConfig.appStoreURL`). (S)
9. **Localisation readiness** (M): ~100 mood labels bypass the catalog and key
    `Mood.id` on English; ". Seen %@" fragment; "a \(noun)"; ternary plurals;
    locale-insensitive `uppercased()`; English `alertBody` (needs new
    subscription IDs); stale catalogs (only an Xcode IDE build fills them;
    newer strings such as "Delete for both of you" are missing).
10. **App tint** is `Theme.accentText` (AA crimson for text) app-wide, which
    also darkens toggle tracks and date-picker selection; revert the one line
    in `RedStringApp` if the brighter crimson is preferred there.
11. **UI audit exclusions** for screenshot-checked misreads (wrapped small
    text, the composer's "Camera", navigation-bar glass buttons): re-check on
    each new iOS/Xcode and drop the ones the audit stops raising.
12. **#43 remainder** (by design): in the hours before the start's time of day,
    the count's full-day number is one behind the date-based "months and days"
    (the counter ticks over at the start time).

## Docs and tooling (S each)

- A CI step checking the `AppConfig` IDs against the six entitlements files,
  `project.yml` and `Info.plist` (invariant 12), and a grep for
  `.safeAreaInset(edge: .top)` in `Views/` (invariant 21).
- `make test`/`make build` regenerate the committed project as a side effect.
- CI: checksum the downloaded XcodeGen zip; the simulator picker sorts runtime
  names as strings.
- Dead code: `PairingView.inviteReady` (unreachable, hosts an unconfirmed
  unlink).

## Parked, considered and rejected

In [Documentation/DECISIONS.md](Documentation/DECISIONS.md): what was built and removed,
left as is on purpose, or rejected — read it before proposing one again.
