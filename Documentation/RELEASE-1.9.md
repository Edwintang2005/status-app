# 1.9: the 2.0 schema release, and date turns

Planned December 2026; design reviewed and approved (two rounds, the second
a go-ahead). 1.9 puts every CloudKit change 2.0 needs into
Production at once, and ships **date turns** quietly as a preview. 2.0 then
builds the rest — super nudge sending, more than one date with birthdays, the
jar — on a schema that's already live. (Both have since been built; where they
differ from this plan, [DESIGN](DESIGN.md) is right.) Feature behaviour agreed with the user
is in [ROADMAP.md](../ROADMAP.md); this is how it's built.

## 1. What 1.9 ships, and what waits

| | Record work in 1.9 | Built in 1.9 | Built in 2.0 |
|---|---|---|---|
| Date turns | `DatePlan` type, `dateplan-alerts` subscription | **Everything** (low-key) | Announced, polish |
| Super nudge | `Nudge.burst`, `Nudge.burstAt` fields | **Receiving**: a burst's banner wording | Sending, in-app burst |
| More than one date + birthdays | `Dates` type | Schema builder only | Built as Special days |
| The jar | `JarNote`, `Jar` types | Codec and validation only | Everything else |

"Codec" means the record builder, the parser with every ingest bound, the
`Field`/`RecordType` cases and their tests. What's permanent is each field's
name, type and encryption; for `Dates` that's one encrypted Data field, so its
JSON (still to design) is left to 2.0 and 1.9 ships only a builder for seeding.

**Low-key** means: no What's New line, no onboarding, no Home prompt to set it
up. It lives in Settings → Together → **Date turns**. Once one of you sets it
up, the other is invited on Home (that part can't be quiet: it needs both).

### Why the schema must be final now

Production fields can't be removed or re-typed, and a field's encryption is
fixed when it's created (`SHIPPING.md`). Anything 1.9 deploys is permanent, so
every field below is what 2.0 will use. Options added later go inside the JSON
fields, which need no deploy.

### Records older builds skip

A build drops record types it doesn't know (`ParsedDelta`'s `default: break`)
and fetches only fields in its own `Field` enum (`changeFetchKeys`), and the
change token moves on regardless: nothing re-fetches them. People will update
from 1.8 straight to 2.0, skipping 1.9, so **2.0 must re-fetch once anyway**:
a `SchemaCoverage` marker beside `HistoryCoverage` (`MomentIndex.swift`),
clearing the change tokens on first 2.0 launch, quiet because
`Snapshot.newsAfter` and `AnnouncementPolicy.isNews` treat it as old. So 1.9
doesn't need to store the 2.0-only records.

1.9 has the same problem for its own type: a 1.9 partner can set up date turns
while this phone is still on 1.8, which drops `dateplan-<them>` for good. So
`SchemaCoverage` ships in 1.9 at level 1: on the first launch of a build that
requires a higher level than stored, 1.9 *owes* `dateplan-owner` and
`dateplan-participant` by ID (`noteFetched(missed:)`, invariant 2), so
`retryOwedRecords` fetches and applies them and a missing one settles as gone;
then it stores level 1. 2.0 requires level 2, which means the full sweep.
A deletion of a `DatePlan` this phone never held is a no-op — no "Sam left
date turns", no watermark moved — and two briefly owed names must not surface
anywhere (`heldSince`, Diagnostics' "still owed"). Unpaired at that launch: store
level 1 and owe nothing.

Beyond that, 1.9 needs:
- every new field in `Field`, so at least 1.9 fetches them (`burst` and
  `burstAt` matter in 1.9; the rest are fetched and dropped);
- every new record name in `ZoneClearPlan` (§6);
- a generic "update to see this": when a refresh brings a `Dates`, `JarNote`
  or `Jar` record from the partner, Home shows once "Sam is using something
  newer — update Red String to see it" (a `HomeNotice`, dismissible,
  watermarked; it can only happen once 2.0 exists).

## 2. Date turns (built in 1.9)

### Model — `Sources/Shared/Models/DatePlan.swift`

- **`Week`**: a Monday as a calendar date, `"2027-01-04"`. Made with a
  Gregorian calendar, `firstWeekday = 2`, in the phone's time zone; never an
  instant, so two phones in different zones agree. `month` is the Monday's.
  Parsed and formatted with a fixed `en_US_POSIX` Gregorian formatter;
  decoding refuses a string that isn't a valid Monday.
- **`Rhythm`**: `{times, every, unit}`, unit `week` or `month`. Valid: week —
  `every` 1–8 (for `dates`, `times` must be 1: a turn is a week; for `fancy`,
  1–4); month — `times` 1–4, `every` 1–12. Anything else is *not understood*.
- **`DateTurnSettings`**: `rev` (Int), `on` (Bool, absent = true), `dates:
  Rhythm?`, `fancy: Rhythm?` (absent = off), `firstTurn: PairRole`,
  `startsWeek: Week`. Unknown JSON keys
  are ignored. A copy with a not-understood value is *not understood* as a
  whole (below), never half-applied; its `rev` is still read.
- **`DateTurnEvent`**: `{turn, week, kind, fancy, next}`. `kind` is `planned`
  or `handedOver`; an unknown kind (capped at 32 characters) is kept as
  `.other(raw)` and still closes its turn with its `next` (so a newer build's
  events never stall an older one), counting as not fancy; the per-event
  bounds apply to it like any other.
- **`DatePlanSide`** — one side's record: `settings` (or not understood, with
  its `rev`), `joinedAt`, `events`.

### The record — `DatePlan`, `dateplan-<role>`

| Field | Kind | Holds |
|---|---|---|
| `settings` | encrypted Data | `DateTurnSettings` as JSON |
| `events` | encrypted Data | `[DateTurnEvent]` as JSON; always written (`[]`), so it's the `isReadable` probe |
| `joinedAt` | encrypted Date | this side's app has date turns; written without a tap, removed only by unlink |

No plaintext edit stamp: the record is re-saved for every event, so a
server-time-capped stamp (as `Anniversary.updatedAt` uses) stops being bounded
after the next unrelated save. Settings are ordered by a Lamport `rev` inside
the JSON instead: an edit writes `max(my rev, their rev) + 1`; the higher `rev`
wins, a tie goes to the owner's copy. Each side writes only its own record and
reads both. New `PairRole.datePlanRecordName`.

### Whose turn — `DatePlanPolicy.derive(mine:theirs:me:now:calendar:)`

Pure, no I/O. Returns `DateTurnState`:
- **Active** when the effective settings are `on` with a rhythm and both sides
  have `joinedAt`; on but the partner's side without it is **waiting for the
  partner's app** (a 1.8 partner would otherwise stall on their turn). Effective settings: the copy with the higher `rev` (tie: the
  owner's). If that copy isn't understood, the phone keeps the settings it last
  understood (`Snapshot.datePlanUnderstood`), keeps turns and reminders
  running — every turn's start comes from `next`, which needs no settings —
  and shows "Sam changed date turns in a newer version — update to see the
  change". Settings aren't editable here until it's understood (an edit would
  overwrite an option this build can't show).
- **Driving rhythm**: `dates`, or `fancy` when dates are off (every turn
  then fancy by default). Both off is date turns off, for both (the "turned off" banner and notice), settings and history kept; Settings confirms it as "Turn off date turns?".
- **Turns**: numbered from 0. With no events, `holder(n)` is `firstTurn` for
  even `n`, the other side for odd. Once any exists, parity is anchored on the
  lowest-turn event across both sides: its writer held that turn, so holders
  alternate from there and a late or stale settings edit can't flip it (if
  both sides wrote that same lowest turn, the effective `firstTurn` decides).
  An event counts only if its
  writer held its turn (a stale phone can't take a turn); the same side's
  duplicate of a turn keeps the earlier week (your own two devices). Current
  turn = highest counted event's turn + 1, starting at that event's `next` or
  `startsWeek`, whichever is later (a restart moves `startsWeek` on, so turns
  carry on from the restart, in the same order); none yet: turn 0 at `startsWeek`. Only a started turn can be closed: an
  upcoming one can't be planned early.
- **Start**: a turn whose start week is after this week is *upcoming* ("your
  turn starts Monday 12 Jan"). Weeks held = this week − start week; anything
  over 0 was pushed.
- **`next`** (written into each event by its writer): `handedOver` → this
  week. `planned` in week W: a week rhythm → W + `every` weeks; a month
  rhythm → split each period of `every` months (aligned to January) into
  `times` equal runs of its Mondays (run *i* starts at Monday
  ⌊i·M/times⌋ of the period's M); `next` is the first run start after W.
  Monthly is "the first Monday of the next month".
- **Fancy**: periods of `fancy.every` months aligned to January (week unit:
  blocks from `startsWeek`). Needed = `times` − planned-fancy events whose
  week falls in the period (both sides). Projection assumes nobody pushes:
  walk the turns from the current one, each planned in its own start week.
  **Last chance**: you hold the turn, the period still needs one, and none of
  your later projected turns falls inside it. **All fancy**: needed ≥ turns
  left in the period. **Fairness**: the last three fancy events, by whom.

### Writes

Local changes are **operations**, not a whole record, so a stale second device
can't undo anything it didn't do: `setSettings(settings)` (Start's whole plan,
its `rev` assigned at publish), `edit(field)` (every later change, one field —
`on`, `dates`, `fancy`, `firstTurn` or `startsWeek` — applied to the copy in
force when it's saved, so a stale device's rhythm change keeps a turn-off),
`setJoined(Date)` (by the setter when starting, and by the other side's app on
first sight of settings that are `on`; never removed), and
`close(event)` (Planned it ± fancy, hand-over).

Every action is one `SharedStore.mutate` (invariant 1): derive from the
snapshot, check the action still applies (Planned it carries the turn number
it was shown for; refused if that turn is closed, upcoming or not mine), append
its operation, each with an id, to `Snapshot.datePlanPending`, and apply it to
the local view at once. Then `Outbox.republishDatePlan` (invariant 11), copying
`republishAnniversary`: `SingleFlight`, `withDeadline`, `noteSendFailed`, go
again while operations remain.

`CloudSync.publishDatePlan`, in `withZoneRecovery` and `retryingConflicts`:
fetch `dateplan-<me>`, and `dateplan-<partner>` so an edit lands on their
latest copy (unreadable or missing: the copy held); apply the pending operations to it — events by turn
(union, the earlier week on a duplicate, then pruned to 60: the highest turns
kept), settings with `rev = max(fetched mine, known theirs) + 1`, `joinedAt`
only if an operation sets it; save `.ifServerRecordUnchanged`; `confirmSaved`
(invariant 22). Settling removes exactly the operations that save carried, by
id; anything added meanwhile stays pending and goes next (invariant 16). The
saved record becomes `Snapshot.datePlanMine`. Pushes write nothing: they're
`Snapshot.dateTurnPushedWeek`, this phone only.

### Reads

- A `DatePlan` case in `ParsedDelta` (both names) and its delete in the
  `deletedIDs` loop (partner's deleted = they left); the `isReadable` probe;
  fold in `RefreshDelta` — the server copy of mine replaces `datePlanMine`, and
  pending operations are re-applied on top for the local view; an unreadable
  record is owed (invariant 2), never a removal.
- **Ingest bounds** (invariant 23, partner and own alike), **per event, never
  the whole side**: at most 60 events (the highest turns kept); `turn` ≤
  100,000; every week a real Monday no more than a year ahead of server time,
  with no lower bound beyond the 1900 floor `Anniversary` uses (old events are
  history, and the highest-turn event anchors the current turn however old);
  `next` ≥ its week (a hand-over's equals it) and within 13 months of it;
  `startsWeek` a real Monday within a year ahead; `joinedAt` capped by the
  record's server time (`TrustedTime.plausible`); `rev` saturates at 1,000,000
  (an over-limit one reads as the limit, so a planted maximum can't lock
  editing; an edit at the limit stays at it and the owner's tie rule decides). An event
  failing them is dropped and logged; bad settings are *not understood*.
- Hand-written Codable for everything in `Snapshot` (invariant 5), each new
  property with its `CodingKeys` case.

### Reminders — `DateTurnReminderPlan` (pure) + `DateTurnReminders` (Shared)

- Only the holder, only while active. Pending: the Monday 12:00 of the turn's
  start week if still ahead; once started, a **repeating** Monday 12:00
  trigger (every unplanned week repeats even if the app is never opened) and
  this Sunday 12:00 unless planned or pushed this week. The repeating one
  carries fixed wording (no fancy or last-chance line), and it replaces the
  start-week one-shot only once a process runs after the turn starts — a phone
  never woken after that first Monday gets one reminder. Accepted. At most three;
  replaced by prefix `dateturn-` (the 64-request budget is shared with
  milestones, 12, and recap).
- **Removed wherever the plan ends**: every process that folds the partner
  leaving the link, the link ending, a deleted partner `DatePlan`, either side
  leaving date turns, or the state turning inactive or no longer mine removes
  the pending `dateturn-` requests — the NSE included — so no "your week"
  reminder outlives the plan. 🔬 Removing pending requests from the NSE is
  probed with the scheduling (below); if it can't, the repeating trigger is
  dropped for a single next Monday, so a stale reminder fires once at most.
- Wording: Monday "It's your week to plan a date", with "— this month's fancy
  one is still to do" or the last-chance line when they apply; Sunday "Did you
  plan your date?".
- Category `dateTurn` (and `dateTurnFancy` while one's needed): actions
  **Planned it ✓**, **Planned — the fancy one ✨**, **Push to next week**,
  `.authenticationRequired` (they change shared state), handled in
  `AppDelegate`'s action path on the main actor (invariant 25), awaiting the
  outbox; failure posts `postActionFailed`. A tap opens the turn screen.
- Scheduling lives in Shared so both the app and the NSE can call it. The app
  re-plans after every refresh and action (beside `syncMilestoneReminders`).
- **Catch-up**: each scheduled Monday is recorded
  (`Snapshot.dateTurnRemindersScheduled`, turn + week). After a refresh, if
  the current turn-week's Monday 12:00 has passed and it was never scheduled
  in time, post "It's your week to plan a date" at once, claimed once per
  turn-week (`dateTurnAnnounced`, invariant 10).

### The push — `dateplan-alerts`

A visible `CKDatabaseSubscription` on `DatePlan`: generic `alertBody`
"Date turns updated 🗓️", no sound, mutable content; in `registerSubscription`
and `SubscriptionID.all`. Not silent: those are dropped after a force-quit
([DECISIONS](DECISIONS.md)).

- `PushBannerPolicy.Push.dateTurns`. The NSE refreshes, then words it from
  what moved, each claimed against a watermark: a partner's newly closed turn
  (`lastSeenPartnerDateTurn`) — "Sam planned this week's date" / "…the fancy
  one ✨" / "Sam handed you this week's date", plus "You're up from Monday 12
  Jan" or "It's your turn this week" when it starts mine (claiming
  `dateTurnAnnounced` for that turn-week, so the app's catch-up doesn't post it
  again — a re-plan claims it too when the coverage it replaces rang this week); settings (`lastSeenPartnerDatePlanRev`) — "Sam changed date turns to
  every 2 weeks"; "Sam started date turns 🗓️"; "Sam turned off date turns. Either of you can
  turn them back on in Settings." A push from my own other device says so
  (invariant 10). Nothing new or unreadable: CloudKit's words stand.
- Subscriptions belong to the account: an own device still on 1.8 gets the
  push with CloudKit's generic words ("Date turns updated 🗓️"), as its NSE
  routes an unknown subscription to `.other`. Accepted.
- Preference: a new `NotificationPreferences.dateTurns` level, default
  **sound**, covering the push and the reminders; a row in Settings →
  Notifications. The subscription is silent, so the plan adds the sound to a
  partner's worded news; our own device and CloudKit's words stay silent.
- **The NSE schedules and removes the reminders** after its refresh when the
  state changed. 🔬 A calendar-trigger `add`, and removing pending requests,
  from the NSE are unproven (it already adds immediate ones:
  `NotificationService.swift:249`): Diagnostics records each attempt's result
  per process (beside the banner probes). If scheduling fails, the banner
  already says when the turn starts and the app plus catch-up cover the rest;
  if removal fails, see the fallback above.

### Screens

Approved mockups (December 2026): the "Date turns: UI mockups" canvas,
https://claude.ai/artifact/FXj9L1cQ7jqp1DDE45iW1S. Copy below is final.

- **Settings → Together**: a **Date turns** row (`NavigationLink`, after
  Milestone reminders, before Lock Screen widget) whose value is the dates
  rhythm ("Every week"), "Off", or "Waiting for Sam". Settings →
  Notifications gains a **Date turns** `levelPicker` (default Silent).
- **Date turns page** (pushed, inline title "Date turns"; a `Form` like
  `FreshStartView`: `Theme.Background`, hidden scroll background,
  `SettingsHeader`/`SettingsFooter` styling). Sections:
  - *While waiting for the partner's app*, first: a row with an orange iPhone
    glyph, "Waiting for Sam's iPhone" / "Sam may need to update Red String";
    footer "Date turns are on, but turns won't start until Sam's iPhone has
    them. Nothing to do on your side: they start by themselves once it does."
  - **Dates**: menu `Picker` "How often" (Every week, Every 2 weeks, Every 3
    weeks, Twice a month, Once a month, Custom…, Off). Footer: "Whoever's turn
    it is hears on Monday at noon. The turn passes once they've planned one."
  - **Fancy dates**: menu `Picker` "How often" (Once a month, Twice a month,
    Every 2 months, Every 3 months, Custom…, Off). Footer: "Whoever plans a
    date can say it's the fancy one. Near the end of the month, if there
    hasn't been one, whoever's turn it is hears about it." Plus the warning if
    fancy needs more than a period's turns.
  - **Starting**: "Week of" (compact `DatePicker`, snapped to its Monday) and
    "First turn" (menu: Me / Sam); both locked once a turn has closed. Off
    after turns have closed, "Week of" picks when they carry on and "Next
    turn" shows who's next, locked: a restart keeps the order. A draft's past
    start moves to next Monday; while on, the start in force is kept.
  - Off: **Start date turns** (a plain `.tint(.primary)` row), footer "Turns it
    on for both of you. Sam is told, and can change these or turn them off
    too." It confirms with a `confirmationDialog` "Start date turns?" whose
    message restates the rhythm and first turn, e.g. "A date every week, a
    fancy one each month, and you go first from Monday 4 January. Sam is told,
    and can change these or turn them off." On: **Turn off date turns**
    (`role: .destructive`), footer "Turns it off for both of you. Sam is told."
  - Not understood (a newer build's settings): the rows disabled, with "Sam
    changed date turns in a newer version — update to see the change".
- **Partner told** (dismiss-only `HomeNotice`, no acceptance): calendar glyph,
  "Sam started date turns", one line of plan ("A date every week, a fancy one
  each month. Sam goes first, from Monday 4 January."), **See settings**
  (opens the Date turns page) and ✕. Likewise "Sam turned off date turns".
- **Home row** (its own card after the send row, not a `HomeNotice`; not a top
  inset, invariant 21; no chevron, since it opens a sheet): holder — calendar
  glyph, "Your week to plan a date", and in `warmText` the fancy line when the
  period needs one ("January's fancy date is still to do"); a tap opens the
  turn screen. Partner — a quieter card: "Sam's turn to plan a date" / "Yours
  comes after Sam's planned one"; once planned, "Sam planned a date" (or "…a
  fancy date", star glyph) / "Your turn next, week of 25 January". Nothing
  when inactive or waiting for the partner's app (Settings only).
- **Turn screen** (sheet, swipe to dismiss, ✕): shown on the first app open of
  a turn-week (`dateTurnScreenShown`, turn + week), from either reminder, or
  the Home row. Eyebrow "WEEK OF 11 JANUARY" (plus "· PUSHED ONCE" / "· THIRD
  WEEK"), title "It's your week to plan a date" (third week on: "Still your
  turn to plan a date"; last chance: "Last chance for January's fancy date"),
  a muted line under it. While the period needs a fancy date, an orange box:
  "January still needs a fancy date" / "Sam planned December's". Last chance
  swaps the accent for `warmDeep`, lists the last three fancy dates and who
  planned them, and turns the switch on. **Make this the fancy one** switch
  (on by default when dates are off). **Planned it** (primary; "Planned a
  fancy date" when the switch is on at last chance), **Push to next week**
  (secondary) with "Pushing keeps the turn yours. We'll ask again next
  Monday." (last chance: "Pushing into February: January goes without a fancy
  date."). From the third week held, an underlined text link **Hand it to Sam
  instead** under Push, never a third button, confirmed by a
  `confirmationDialog` "Hand the turn to Sam?" — "It becomes Sam's turn this
  week, and Sam gets the reminder. Yours comes back after Sam's planned one."
- **Notifications**: Monday 12:00 "Your week to plan a date 🗓️" (+ the fancy
  line); Sunday 12:00 "Did you plan a date this week?" / "Mark it planned, or
  push it to next week." with actions Planned it, Planned a fancy one (only
  while the period needs one), Push to next week. Partner pushes: "Sam started
  date turns 🗓️", "Sam planned a date. Your turn's next week.", "Sam changed
  date turns to every fortnight.", "Sam turned off date turns. Either of you
  can turn them back on in Settings."

### Lifecycle

- Fresh start keeps it (not in `ZoneClearPlan.freshStart`). Unlink deletes
  `dateplan-<role>` (§6) and clears the local state and `dateturn-` requests.
  A new pairing starts empty.
- Demo mode: `DemoBackend` stubs; `DemoSeeder` seeds an active plan with a
  fancy month half done; `REDSTRING_DEMO_DATETURN=mine|theirs|lastchance`.

### Tests

`DatePlanPolicyTests`: turn order and parity; stale-writer events ignored;
duplicates; week and month `next` (twice a month, monthly, every 5 months, a
period with 4 vs 5 Mondays); pushes moving week schedules and not month ones
within a run; hand-over; dates off; fancy needed/last chance/all fancy/fairness
across a period boundary; a week straddling two months; two time zones; DST
weeks; a not-understood newer copy keeping the last understood running; `rev`
ordering and its tie; parity frozen once an event exists; an upcoming turn
refused. `DatePlanCodableTests` (and `ForwardCompatTests`: unknown keys,
unknown kind). `IngestTests` for every bound, per event (a hand-over's
`next` = week accepted; a two-year-old anchor event kept).
`DateTurnReminderPlanTests` (what's pending in each state, catch-up, removal
on every way the plan ends). `PushBannerPolicyTests` rows. `CloudSyncSeamTests`:
operations applied over a second own device's save, a stale device's edit not
undoing a turn-off, the partner's automatic `joinedAt` written once, conflict retry, settling only the carried operations. The 1.9
`SchemaCoverage` owe-by-ID (`AppModelTests`). `OutboxTests`,
`ZoneClearPlanTests`, `SnapshotCodableTests`. UI smoke: the turn screen and
the Home row fit narrow screens (`assertFitsScreen`).

## 3. Super nudge — the fields in 1.9, receiving in 1.9

The fields are a wire contract every 1.9 receiver freezes, so their meaning is
fixed now:
- **`Nudge.burst`**, plaintext Int: this heart's place in its run. A run
  continues while each heart comes within 60 s of the one before; a heart
  more than 60 s after the last starts a new run at 1. A heart that isn't
  part of a run of 3 or more still carries its place (1, 2). The run's identity
  is `count − burst` (the count before it began), so it doesn't shift while
  the run goes on. Clamped 0–50 at ingest; the 2.0 sender stops at 50 too.
  Past the cap `count − burst` would shift, so the receiver treats a heart at
  the cap, or within 60 s of the last honoured one, as the run already seen.
- **`Nudge.burstAt`**, plaintext Date: the `sentAt` of the save that wrote
  `burst`. A receiver honours `burst` only when `burstAt == sentAt`, so a value
  left on the record by an earlier save — an own device on 1.8 sends with
  cached system fields and changed keys only (`CloudSync+Nudges.swift:72-88`),
  never touching `burst` — is ignored.
- Both plaintext because the NSE must read them on a locked phone; a count and
  a date are allowed by invariant 4. `Field.burst` and `Field.burstAt` added so
  they're fetched.
- **1.9 writes `burst = 0`, `burstAt = sentAt` on every save**, the cached path
  included (1.9 doesn't send runs yet).
- **1.9 receives**: parsed into `StatusPayload.nudgeBurst` (nil unless
  honoured). The NSE's heart row (`PushBannerPolicy`) and
  `NotificationManager.postNudge`, when the count rose and the honoured
  `burst ≥ 3`: "Sam is really thinking of you ❤️‍🔥", and earlier banners of
  that run are removed so one stronger one stands (as far as `BannerUpkeep`
  can list and remove them — the banner probes; if it can't, they stack). A
  run may break through Focus once (watermark: its identity), outside the
  10-minute `nudgeBreakthroughInterval`, still capped by the receiver's
  preference.
- **2.0 sends** (built): the next `burst` comes from the heart being saved over,
  its place and time kept in `nudgeRecordCache` (invariant 7), not from a run
  kept beside the cooldown; in-app a bigger haptic and `HeartBurst(strong:)`.
- **2.0's run gap is 15 s**, not 60 (`heartRunGap`, sender and receiver): the
  sender decides the place, so 1.9 reads it unchanged, but it takes a run
  starting within 60 s of the last as the same one: no second breakthrough.
- **2.0 receivers** make only a strong run time-sensitive; an ordinary heart is
  a normal alert with sound, and `nudgeBreakthroughInterval` is gone.
- Older receivers ignore both: ordinary hearts. Tests: `PushBannerPolicyTests`
  (a stale `burst` with a mismatched `burstAt` ignored), `IngestTests`
  (clamp), `AnnouncementPolicyTests` (one breakthrough per run, a run's
  identity stable as it grows).

## 4. More than one date, with birthdays — the record in 1.9

*Since built for 2.0 as Special days ([DESIGN](DESIGN.md)): `rev` per entry and
tombstones as below; the `together` date was left out of `Dates` instead of
mirrored, so `Anniversary` stays its only copy.*

The entry model was 2.0's to design. What 1.9 fixes is only what can't change later:

| Field | Kind | Holds |
|---|---|---|
| `entries` | encrypted Data | the dates as JSON (shape in 2.0); always written, the probe |

`Dates`, one per side, `dates-<role>`, no subscription. One encrypted JSON
field keeps every shape open: per-side last-writer-wins entries with
tombstones (so a late save can't bring back a deleted date — correctness #17),
birthdays with or without a year, a main date, all fit. Two constraints for
2.0's design, from this review: order edits by a Lamport `rev` per entry, not
a wall-clock stamp (§2 says why); and keep the `together` date mirrored into
`Anniversary` so 1.x partners keep their count — noting that the mirror waits
for the owner's phone to run, and that a `dates-owner` record existing doesn't
prove the owner is still on 2.0.

1.9 ships `RecordType.dates`, `Field.entries`, the record name, its
`ZoneClearPlan` entry, and a seeding builder. Fresh start keeps it; unlink
deletes it.

## 5. The jar — the records in 1.9

### `JarNote`, `jarnote-<role>-<uuid>`

| Field | Kind | Holds |
|---|---|---|
| `body` | encrypted String | the note; the probe |
| `openWhen` | encrypted String | the label; absent on a slip |
| `kind` | plaintext String | `text` (later kinds through it; unknown shows "update to see this") |

Written only by its author; editing overwrites, taking back deletes (allowed
while sealed as far as the author can tell; a reader who already opened it
keeps the local copy). Body ≤ 1,000 characters, label ≤ 60, at most 500 live
notes per side; partner text only through `Moderation.swift`'s helpers
(invariant 20), with report and hide like moments.

### `Jar`, `jar-<role>`

| Field | Kind | Holds |
|---|---|---|
| `opened` | encrypted Data | JSON `{noteID: openedAt}`; the probe |

A record of its own, not a `Receipt` field: receipts are deleted whole by a
fresh start, and the jar is kept. Published only while read receipts are on
(invariant 13's gate, claim and settle, copied from receipts; never
un-opened). With receipts off, opened is this phone's alone. The draw limit
(one a day) is local.

Neither type has a subscription. Fresh start keeps both; unlink deletes the
author's notes and `jar-<role>`. 1.9 ships the codecs and validation (2.0
may revise them; only the fields are permanent),
`Field.body`/`openWhen`/`kind`/`opened`, names and `ZoneClearPlan` entries.

## 6. Shared changes in 1.9

- **`CloudSync.RecordType`**: `datePlan`, `dates`, `jarNote`, `jar`.
  **`Field`**: `settings`, `events`, `joinedAt`, `burst`, `burstAt`,
  `entries`, `body`, `openWhen`, `opened` (`kind` exists already, plaintext on
  `Moment`; schema fields belong to their record type, so `JarNote.kind` is its
  own field, plaintext too).
- **`PairRole`** names: `dateplan-`, `dates-`, `jar-`, and the `jarnote-<role>-`
  prefix with its parser. None may start with `moment-` or `statuslog-`.
- **`ZoneClearPlan`**: `.unlink` deletes all four of this side's; `.freshStart`
  none of them. A participant unlinking must remove what it wrote into the
  owner's zone.
- **`SubscriptionID`**: `dateTurns = "dateplan-alerts"`, in `all`.
- **Schema seeding (Debug only)**: Diagnostics → "Create schema records"
  builds one record of each new type with **every** field set, through the
  real builders (for `Dates`, a placeholder JSON in `entries`), saves them in a throwaway private zone
  (`SchemaSeedZone`, so no partner ever fetches them), confirms each save,
  then deletes the zone. Plus `Nudge.burst`/`burstAt` written by a real nudge
  in a Debug build, and the subscription registered by a paired Debug device.
- **SHIPPING.md**: step 2 gains the seeding action and date turns on both
  Debug phones; step 3's checklist gains `DatePlan`, `Dates`, `JarNote`,
  `Jar`, `Nudge.burst`/`burstAt` and the `dateplan-alerts` subscription, and
  checks each new field's **type and encrypted flag** in the Production
  listing against the tables here, not just that the types exist.
- Version 1.9 in `project.yml`, `make project`. No entitlement or `AppConfig`
  ID change (invariant 12).

## 7. Order of work

1. Codecs and validation for `DatePlan`, `JarNote`, `Jar` and the burst
   fields, the `Dates` seeding builder, with tests (no UI).
2. `ZoneClearPlan`, record names, `Field`/`RecordType`, schema seeding.
3. Date turns: policy and tests → snapshot and outbox → CloudSync publish and
   ingest → reminders → push and NSE wording → screens → demo.
4. Burst receiving.
5. Development schema on two Debug phones, deploy to Production, verify the
   Production listing, then archive 1.9.

## Open questions

- Dates (§4): the entry model, and whether either partner may edit any date
  (today only the inviter sets it), are 2.0's to settle; 1.9 doesn't depend
  on the answer.
- Jar opened state with receipts off is per phone (a second phone shows a note
  opened elsewhere as sealed until opened there).
