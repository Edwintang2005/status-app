# Changelog

What shipped, newest first. Planned work is in [ROADMAP.md](ROADMAP.md).

## Unreleased

For 2.0 (build 165) from 23 December; version 1.9 (build 156) from 20 December;
1.8.4 was build 152, one heading per day it was built, newest first; 1.8.3 was numbered build 151 on 13 December;
build 90 (1.8.2) carried everything up to 8 December but the menu's "Home &
widget" wording; build 89 (1.8.1) everything up to 5 December.

### 2 January 2027

For 2.0; no schema change.

- **Play a celebration again:** while it's still your partner's status, a sparkle on
  their card plays its animation from the start, without the vibration. They aren't
  told, and a surprise has to be opened first.

### 31 December 2026

For 2.0; no schema change.

- **Voice memos play on when you leave the app** or lock the phone, with play,
  pause and scrubbing on the Lock Screen and in Control Centre, titled with the
  memo's caption (if the word filter lets it through), else "Voice memo", beside
  their latest photo or doodle (the photo widget's, so one taken off it stays
  off), else the logo. A call or a spoken direction pauses it, and it picks up after.
  Opening a sheet or paging on still stops it, a draft in the composer waits, and
  force-quitting ends it.
- **The year in review's logo keeps its shape** on the opening and closing cards;
  it was stretched taller. The video also takes about 40% less space. One
  already made gets both after "Make it again".
- **Settings → Storage can delete the saved review video,** which was only in
  Diagnostics. It and downloaded media are now one row each: the size, and a tap to
  free it, with a confirmation that points at that row.
- **Diagnostics loses its Year in review rows** (a recap of the last 12 months, and
  the Home card's preview): Settings and Home cover both.
- **"Report a problem" works without Mail:** where no mail app opens, it copies
  the support address and says so, instead of doing nothing.
- **A message shown over a sheet stays up.** The screen underneath tried to show it
  too, which closed the sheet and the message with it; now only the front one does.

### 29 December 2026

For 2.0; no schema change.

- **The photo widget shows when the jar has something new:** a small crimson jar in
  the corner, beside any voice memo badge, until you open the jar or tap "Later" on
  Home. Never how many or what they say. Notes still send no push, so it comes with
  the next refresh.
- **"Seen… ago" stays in its row.** When the heart line above wrapped onto a second
  row as its time changed, "Seen" could be left behind, over your status. Every
  "… ago" now moves with its row.
- **A firmer tap as a jar note opens,** when the slip lands or the seal lifts. The
  one from 25 December couldn't be felt.

### 25 December 2026

For 2.0; no schema change.

- **More photos in the year in review.** The statuses that each filled the screen
  now share one "Some of our statuses" card near the end: the emoji each of you
  used most, and five statuses. The time goes to photos, up to 93 rather than 80.
  The opening card counts moments only: a chatty year's earlier statuses aren't
  kept. A video already made stays as it is until "Make it again".
- **Opening a note takes its time.** A slip waits for the page to settle, then falls
  slowly enough to follow. An "open when…" letter's envelope now opens: the seal
  lifts, the flap folds back and the letter slides out. Reduce Motion skips both.

### 24 December 2026

For 2.0; no schema change, the jar's records were deployed with 1.9.

- **The jar.** Each of you fills one for the other with small sealed notes: slips,
  drawn one a day at random, and "open when…" letters, opened whenever that moment
  comes. A button beside Moments opens it, with a dot while something's new, and
  Home says once that new notes came. No notifications, ever.
- **Yours to keep.** What you've opened stays in "Notes you've opened" to reread;
  swipe one away to take it off this iPhone. Yours for Sam can be changed or taken
  back until Sam opens it. "Opened" shows only while both of you have read receipts on.
- A fresh start keeps the jar, unlinking empties it, and "Save memories" gains a
  "The jar" section: notes you opened and wrote, and how many are still sealed.
- A partner on 1.9 sees no jar, only "using something newer".
- **No eyedropper in "Any colour"** when drawing, on iOS 26 and later. It's iOS's,
  and leaving the app with it up left it stuck over the Home Screen, blocking taps.
- **A long caption opens properly on a small iPhone.** With a voice memo next to it
  in the stack, the photo couldn't shrink and slid under the buttons at the top. Now
  it does, and "Send a heart back" and "Send a moment" step aside until the caption's
  closed. A caption that already fits no longer reacts to a tap. And the card you
  swiped away no longer shows a sliver at the left edge there.
- **A shorter Diagnostics.** Gone, their bugs fixed or their tests done: share sheet
  launches, blank sheets (the status picker still rebuilds a blank one), the
  date-turn reminder probes and the history padding and timing tools.

### 23 December 2026

For 2.0; no schema change, it was deployed with 1.9.

- **Special days.** Settings → Special days keeps your date, each other's
  birthdays and up to 20 days you name (first date, moved in…). Either of you
  can add, change or remove any but your date, which stays with whoever sent
  the invite. The coming ones are listed under the count, and a day has its card
  on Home. A partner on 1.9 sees none of them, and "using something newer".
- **Birthdays, with or without the year.** On Sam's, Home offers a birthday
  cake ready to send. With the year, the list says the age coming up and the
  cake carries it as number candles, a flame to each digit; without, it's the
  usual three. Your own birthday is only listed: no card, reminder or countdown.
- **One Reminders switch** for all of them, on the Special days page: what was
  Milestone reminders, still off until you turn it on, and offered once when you
  add a first day. The morning of each, and a week before Sam's birthday.
- **Super nudges.** Tap the heart three times or more, each within 15 seconds
  of the last, and Sam's phone says you're "really thinking of" them ❤️‍🔥 (1.9
  can already read it). On both phones, with the app open, it's a heartbeat
  haptic and a bigger rise of hearts. A heart that didn't send doesn't count;
  one from your iPad does.
- **Only a super nudge goes through Focus**, once per run. A single heart is now
  an ordinary notification with its sound; it used to break through once every
  ten minutes. Home's note about Time Sensitive being off says so.
- **One unit-test bundle.** The app's sources compile for tests once, not twice
  over for the shared half: about an eighth less build work. Seven tests that
  only repeated others are gone.

### 20 December 2026

Version 1.9 ([RELEASE-1.9.md](Documentation/RELEASE-1.9.md)).

- **Date turns, underneath.** Whose turn it is to plan a date, worked out on
  each phone from both sides' `DatePlan` records: weekly to every few months,
  an optional fancy date per period, push to next week, hand it over from the
  third week. Either of you starts them with one confirm and either can turn
  them off for both; the other phone's app says it has them by itself, and
  until it does the setter sees "Waiting for Sam's iPhone". Reminders on the
  holder's Mondays at noon and a Sunday check-in, re-planned by the app and
  the notification service alike, with a once-only catch-up when none rang.
  The partner hears "Sam started date turns 🗓️", "Sam turned off date turns",
  a settings change, or "It's your turn this week", at their own "Date turns"
  level (with sound by default). Planning and handing over work from the banner.
- **A run of hearts says so.** Three or more in a row read "is really thinking
  of you ❤️‍🔥", replace the run's earlier banners, and break through a Focus
  once per run. A 1.8 sender's hearts read as before.
- **Ready for 2.0's records.** The zone's new types (`Dates`, `JarNote`, `Jar`)
  have codecs and bounds, unlink deletes this side's, and a fresh start keeps
  them. A partner on a newer version gets one quiet Home note to update.
  Records a 1.8 build may have skipped are fetched again once, quietly.
- **Debug: "Create schema records"** in Diagnostics creates every new type in
  the Development schema, and a probe shows each process can schedule and
  remove reminders.
- **Date turns, on screen** (low-key until 2.0): Settings → Together → Date
  turns, with its row in Notifications; a card on Home after the send row
  (yours opens the turn sheet; Sam's turn reads quieter); the turn sheet,
  which also comes up by itself on the first open of each week it's yours,
  with last chance in orange and, from the third week, "Hand it to Sam
  instead". The missed-reminder catch-up stays quiet while the app is open.
- **From a review.** A settings change goes out as the one field it changed,
  on top of the copy in force, so a phone that hadn't caught up can no longer
  turn date turns back on. An edit while on no longer moves the start to next
  Monday. Restarting keeps the turn order and carries on from the week picked.
  A re-plan after Monday's reminder rang no longer adds a second "Your week".
- **Both rhythms off is off.** Turning off the last of Dates and Fancy dates
  turns date turns off for both of you, confirmed like the Turn off row and
  told to Sam the same way; there's no paused state. Fancy dates on their own
  still run.
- **Date-turn confirmations point at what opened them.** Start, Turn off and
  the hand-over asked from the middle of the screen on iOS 26; each now comes
  from its own row.
- Version 1.9, build 156.

### 19 December 2026

From a review: on iPad, delete seemed missing, and the anniversary count
couldn't be found.

- **"Delete for both of you" no longer just disappears.** After the five
  minutes it's allowed for, the gallery's menu and a library tile's long-press
  show it greyed, with "Only within 5 minutes of sending" under it.
- **The partner who joined can ask for your date from Settings.** Only whoever
  sent the invite sets it, yet the other side had no "Our date" row. Now it
  shows the date, or "Ask Sam to set our date", then "Asked Sam". The Together
  widget no longer tells them to set it in Settings: it says to ask their
  partner.
- **Settings says where the count is** once there's a date: "Hold Red String at
  the top of Home to see your count."
- **Red String asks for a rating, now and then.** Apple's own box, after a
  milestone day's hearts have risen, or after a send once you've been paired
  30 days and sent 20 moments; once per version, never over a sheet or an
  error, and Apple shows it at most three times a year. Settings has "Rate
  Red String" for any time.
- **The README shows the App Store screenshots.**
- Version 1.8.4, build 152.

### 16 December 2026

- **Swiping down closes the gallery from anywhere on it again,** not only from
  the bar at the top: the new stack's drag was keeping every touch, downward
  ones too. It now takes only sideways ones.
- **The recap's preview speaks to VoiceOver:** the slide shown while the video
  is being made was hidden from it. Diagnostics' section headings are darker,
  matching Settings.
- **App Store:** the gallery screenshot and the end of the preview show the
  stack.

### 13 December 2026

- **The gallery is a stack of cards.** The picture you're looking at sits on
  the next two, fanned out underneath; swipe it left and it flies off as the
  next one rises, swipe right to bring it back. Red bars under the buttons show
  how far through you are ("2 of 5"), one bar once there are more than eight.
  The same from Home's card and from the library.
- **Their earlier pictures are easier to reach from Home's card.** The stack
  stops at what's new: the last card springs back, even when flicked, and says
  "Earlier" at the bottom. Tap it, or pull the card on and the label fills,
  then reads "Let go for earlier pictures" — let go and the rest of their
  pictures follow under it. A short, deliberate pull does it, on iOS 17 too; easing back before
  letting go cancels.

### 9 December 2026

- **New App Store screenshots and preview.** Seven captioned shots lead with
  the lock screen (the Statuses widget, then a heart arriving) and the Home
  Screen's photo widget, then Home, sending a doodle, the history pager and
  the encryption line. A 29 s preview runs lock screen → heart → arrivals →
  history. All of it is in `AppStore/`, with the composer script, the steps to
  redo it and the store copy. The demo seed now clears pictures an earlier run
  hid, so every capture starts the same.

### 8 December 2026

- **A picture hidden from the widget stays off Home too.** Home's picture card
  shows what the photo widget shows — the one before, once you've hidden the
  newest — until their next picture arrives and ends the hide. The menu now
  says so: "Hide from Home & widget" (and "Show on Home & widget").
- **Home's pictures go on into the whole history.** Opening the card still
  shows just what's new; swipe past the last one, hold for a moment and let go,
  and every picture of theirs follows in date order — even one hidden from the
  widget — moving on to the next one. Easing back before letting go, or a quick
  swipe past the end, leaves it as it was. VoiceOver has "Show all their
  pictures" on the last picture. (On iOS 17 a held pull adds the pictures after
  the one you're on, eased back or not, and the next swipe reaches them.)
- **Rejoining on a new phone keeps your status.** The name typed to rejoin
  left a "just joined" that outranked the status already in your shared space
  and was sent over it; now the space's status is kept, and if it can't be
  read yet, nothing is sent until it can.

### 5 December 2026

- **A full iCloud is named plainly when you create the link.** The shared
  space lives in the iCloud of whoever creates the link, so instead of
  CloudKit's "Quota exceeded" the app now says your iCloud is full, and that
  freeing space or having the other person create the link will get you
  linked.
- **Linking can't fail on its first status.** If "just joined" couldn't send
  straight after linking (no signal, a full iCloud), the app said linking
  failed although it had worked, and the link was never shown. Now you're
  linked and the status sends when it can.

### 4 December 2026

- **A long caption opens in full with a tap** in the gallery. On a smaller
  iPhone a caption that didn't fit stopped mid-word; now tapping it shows
  every line, the picture shrinking to make room, and another tap puts it back.

### 28 November 2026

- **The Together widget counts in years after your first anniversary:** "10
  years, 364 days" rather than 4,016 days, and "10y 364d" on the lock screen.
  The first year still counts days, and the first day says "Day one". Siri
  answers the same way.
- **The milestone card arrives on time,** even with the app already open at
  midnight or when a round number like 100 days ticks over.
- The tests now pass whatever language and region the Mac is set to.
- **Every status you set offline reaches your shared history,** not only the
  last one: set "coffee" then "at work" on a train, and once you're back
  online "coffee" appears in its place in both histories (quietly, no banner)
  and comes back after a reinstall.
- **A slow date change can't undo a newer one.** If changing or removing your
  date timed out and you changed it again, the late change no longer
  overwrites the newer date; a late removal puts the newer date straight back.
  On an owner's second iPhone, the newer date is taken rather than overwritten.
- **Fixes from a review of this release:**
  - Siri never sets the opposite of what you said: "not tired" sets "Not
    tired", never 🥱 Tired; "left work" isn't 💼 Work; "home" isn't "Not home".
  - The Quick status widget stops saying "Not sent yet" once it has sent, and
    sends an unsent status itself, never racing the app's own send.
  - Milestone reminders never arrive before the milestone has begun, however
    far east of your partner you are.
  - The photo widget's Favourites sharpens as each starred photo downloads,
    includes stars made before the update, and turns the day over cleanly.
  - "Don't send" on a photo that finished sending meanwhile deletes it for
    both of you, rather than nothing happening.
  - A date change from a phone whose clock is behind still counts as the newest.
  - "New" on their status: no longer stuck after showing hidden words, reset
    when you unlink, and their very first status glows.
  - "Send now" is always on the waiting list, even when the app thinks it's offline.
  - A full iCloud that refused a photo holds back only photos and memos;
    statuses, receipts and deletes keep going. Once even a status is refused,
    everything but deletes waits an hour, rather than retrying on every refresh.
  - Siri forgets your status suggestions however the link ends (never just
    because the phone hasn't been unlocked yet), and typed banner replies aren't
    taken for your routine.
- **Siri learns your routine.** Statuses you set in the app teach Siri
  Suggestions and Spotlight when you tend to set them, so "At work" can be
  waiting as a suggestion around nine. Unlinking forgets them.
- **Their status says "New"** on the card, with a glow, when it changed since you
  last looked — even if you weren't in the app when it came. It works with
  read receipts off, and tells them nothing.
- **See what's waiting to send.** Tap the offline card or the "waiting" note at
  the bottom of Home for the list — and "Don't send" for a photo, doodle or
  memo sent by mistake that hasn't started uploading. "Send now" is there too.
- **Favourites on the photo widget.** Edit the widget and choose Show:
  Favourites for a different starred moment each day. A new picture from them
  still shows first.
- **The photo widget keeps its photo in StandBy,** where it used to show just
  the caption on black.
- **"iCloud is full" stays until a photo actually fits.** A status getting
  through no longer ends the wait while your photos still can't send.

### 27 November 2026

- **The Together widget, redrawn as a red string.** It runs from your last
  milestone to the next, tied at the start, with a bead showing how far along
  you are — "100 d" to "6 mo · 9 days". On the day itself it's tied off. The
  same string on the lock screen, in both sizes. Like a real thread, it hangs a
  little differently each time the widget redraws.
- **Drawing on a photo keeps the whole photo.** You still draw on the square
  you see, but the sides it hides are kept — it used to be cut to that square.
  Cards and widgets show the middle, as before; open it to see the lot.

### 26 November 2026

- **Set your status without opening the app.** Ask Siri ("Set my Red String
  status to Sleeping"), or just "Set my Red String status" and answer when it
  asks — your words match one of your statuses, or become a new one, with
  nothing to tap. Shortcuts offer your recent statuses and the everyday ones. Or add the new Quick status widget: your four latest
  statuses as buttons, one tap to set (unlock first). Each is sent at once, or
  kept and sent as soon as iCloud can be reached — by the widgets' own refresh,
  without waiting for you to open the app; the widget says "Not sent yet" meanwhile.
- **Ask Siri about them.** "What's my partner up to?" reads their status and
  how long ago they set it — never words you've reported or the filter hides,
  and never an unopened surprise. Both ask you to unlock first.
- **Your date, more often.** Round numbers are milestones now — 100 days,
  1,000 days, 10,000 hours — with the same reminder, which for a round number
  comes when your count actually reaches it. On a milestone day, Home
  says so ("6 months today 💛") the first time you open the app, with a few
  hearts, and takes you to your count. A new Together widget shows your days
  and the next milestone on the lock screen or home screen, and Siri answers
  "How long have we been together?".
- **Version 1.8.**

### 22 November 2026

- **Moments move like the rest of the app.** A photo arriving while Home is
  open makes its card glow and settle, like a new status. Tapping the card
  grows it into the gallery, and tapping a photo grows it to full screen (on
  iOS 18 and later). A picture you haven't seen yet develops like a print the
  first time you open it. "Send a heart back" lets a few hearts float up, and
  when your partner sees your moment, its eye blinks. With Reduce Motion
  nothing moves: only the card's glow fades in and out.
- **See the whole photo.** The gallery shows each picture as a square; tap
  it to see all of it, full screen. Pinch or double-tap to zoom, drag to look
  around, and tap Done or swipe down to go back. A single tap hides Done for
  a clear view.
- **Behind the scenes: the app's model is tested too.** The invite link
  (its close, re-seat and reopen, one at a time) and "save memories" are each
  their own piece, and the app's model now takes its stores and what it asks
  of the phone from outside, so a second set of unit tests runs it over fakes,
  in CI as well. Nothing looks different.
- **Behind the scenes: the screens' decisions are tested.** What "save
  memories" allows before an unlink, a wipe or a fresh start deletes anything
  (an incomplete archive never ends anything; moments with no file left are
  asked about; an archive kept only on this iPhone is shared first) is one rule
  for Settings and the fresh start, with tests. So are Home's choice of notice
  and footer line, the status picker's draft, which gallery page follows a
  removed one, and where a tapped picture opens. Nothing looks different.

### 18 November 2026

- **Celebrations, redesigned on one motion language.** Every style now plays
  the same beats: it waits until the app has finished opening (before, the
  entrance and its haptic were spent behind the launch zoom), the backdrop
  blooms, the hero lands with the haptic on impact, then the words rise and
  the buttons follow. Particles peak in the first two seconds and are gone by
  seven (they ran 8 to 33 s), then only the backdrop breathes. Pieces crossing
  the words fade, so the message stays readable.
- **Each style, rebuilt.** Confetti fires from two cannons at the bottom
  corners and flutters down through the air instead of trickling from one
  point. The trophy falls with weight, squashes as it lands, bursts gold from
  where it lands and catches one shine; its pieces are outlined so they read on
  the gold. Hearts: the hero beats twice, then hearts bloom out from it at
  three depths. Fireworks: rockets with trails, bursts of light that streak and
  twinkle, a finale of three, all kept clear of the words; the hero is a drawn
  burst instead of the framed 🎆 tile. Snow falls at three depths in white,
  already falling when it opens, with one gust. The cake no longer jumps when
  the words arrive; its candles light one by one, lean away as they're blown
  out and send up smoke, then confetti pops from the top. The scratch card no
  longer moves under the finger; its foil shimmers until touched and breaks
  away in pieces when it opens.
- **A celebration lands on Home.** Closing it, the hero flies into the partner
  card's emoji while the rest fades. The cake and a report just fade.
- **Reduce Motion gets a still celebration** — the style's pieces scattered
  around the words, fading in — instead of a plain card. Haptics follow the
  visual moments: a thud for the trophy, a lub-dub for hearts, a light tick
  per firework (five at most).
- **Home moves the same way.** Their new status blurs in and the emoji pops
  (it used to cross-fade), and the emoji eases between its two sizes. "18
  minutes ago" rolls to "now" and ticks over by the minute. Your own status
  row changes with the same blur and its "Seen" / "Not sent yet" line slides
  in; the "Sent to …" pill rises. A celebration you send plays a small burst of
  its pieces from your row once it reaches iCloud. The anniversary count's
  milestone confetti fires from the cannons too.
- **Demo arrivals.** `REDSTRING_DEMO_ARRIVALS=1` (Debug) lands Sam's status 4 s
  after launch and a heart 4 s later, so Home's arrival animations can be
  watched; the UI smoke has a test for it. Unit tests pin the beats' order,
  the clear zone, the confetti's physics and emitters, and the fireworks show.

## 1.7 — announcements, sync and widgets (November 2026)

One heading per day it was built, newest first.

### 14 November 2026

- **Widgets refresh only when something on them changes.** Whether a change
  reloads the widgets used to be decided by hand in about 30 places; now the
  shared store compares what the widgets actually show before and after, so a
  receipt, a watermark or a sync stamp never spends a reload, and nothing drawn
  can be missed. Downloading recent history's pictures no longer reloads them
  either, only the picture the widget shows. A test walks every stored field
  and fails until a new one is classified.
- **The photo widget sharpens as soon as its picture arrives.** When the
  widget's picture finished downloading some other way than a sync — opening
  it in the app, a new phone filling in thumbnails, an expanded banner — the
  widget kept its blurry stand-in until something else refreshed it. Every
  download now checks whether it brought the widget's picture.
- **Behind the scenes: one rule for every retry.** The send loops (statuses,
  captions, deletes, receipts, the date, the fresh start, uploads) each run one
  at a time through the same gate, and every automatic retry's wait — a full
  iCloud, being asked to slow down, a send iCloud refused, a status that keeps
  failing — lives in one tested place. The pairing screen's spinner now sits
  on the button that started the work. Report dialogs, the caption field,
  Save to Photos and the capsule buttons are each one shared piece.
- **Saving memories before an unlink is clearer about what's missing.** A photo
  whose file is no longer in iCloud — deleted, or never uploaded whole — used to
  stop "save then unlink" with "try again", which never helped. Now the archive
  lists it as no longer in iCloud (keeping this iPhone's small copy, if it has
  one) and asks whether to go ahead; a download that merely failed still stops
  it, and asks for a better connection.
- **Saving memories is faster.** Photos and memos are fetched ten to a request
  instead of one at a time, straight into the archive (so clearing the photo
  cache mid-way can't lose them), and a failed batch is retried in smaller
  ones. The year in review fetches its pictures four to a request.
- **Accessibility fixes.** The surprise card's grey text was too faint on its
  pink background and is darker; while a celebration is up, Home behind it is
  hidden from VoiceOver; the invite link is shown whole (it was cut short) and
  read as "Invite link"; Diagnostics' container ID reads as "iCloud container";
  the recap's "Make it again" has a full-size tap target.
- **More screens are tested.** The UI tests now walk onboarding (terms, name,
  pairing, the invite link, the "when did you begin?" ask), Diagnostics, Fresh
  start, the recap and a surprise celebration, check every main screen at the
  largest text size, and check each sheet opens on its first tap. Demo mode
  gains `REDSTRING_DEMO_UNPAIRED=1` for a first launch.
- **A half-typed status survives a stray swipe.** Swiping the status sheet
  down no longer throws away words you've typed; Cancel still does.
- **Banners arrive a little sooner.** Tidying up earlier banners now runs
  alongside a push's downloads instead of after them, and a picture that
  downloads after the deadline no longer reloads the widgets a second time.
- **A long first sync still checks for lost sends.** On a slow connection a
  new phone's first sync can take several tries; the last try now still
  checks whether any photo you sent never reached iCloud, and re-sends it.
- **A long history scrolls more lightly.** The library and the gallery work
  out their list once per redraw rather than several times.
- **"iCloud diagnostics" is now "Diagnostics".**
- **Docs reorganised.** The README is a short front page; the design notes,
  shipping steps and rejected ideas moved to `Documentation/`, each
  invariant has its own page, and CLAUDE.md is a one-screen map. Behind the
  scenes: the pairing calls are their own backend protocol, the shared store
  is split by concern with typed keys, the content filter is read once per
  screen, and demo mode shares the heart's real cooldown claim.
- **Tapping the photo widget opens the photo it shows.** After a long lock the
  widget had already drawn the newest picture, but the app opened the one from
  before the lock: it looked the picture up in its own out-of-date copy of the
  history. It now re-reads the history first.
- **You can tell when syncing isn't working.** After three failed syncs in a
  row, Home's footer says it couldn't sync, with when it last did, and a tap
  tries again; a first sync on a new phone says "Restoring your history…"
  rather than "Syncing…" for minutes. A new phone on a bad connection keeps
  looking for the space to rejoin instead of quietly offering only a new one.
- **Notification settings in one place.** Whether notifications are allowed now
  sits at the top of Notifications, above the per-kind choices, which are
  greyed out while they're off.
- **Fewer iCloud calls.** A status and its history entry save in one request
  instead of two; a caption edit iCloud refuses isn't re-sent on every sync;
  a favourite that won't download is tried hourly, not constantly; a closed
  invite link is checked daily rather than at every launch; the app re-checks
  your iCloud account hourly instead of every five minutes (it still notices a
  switch at once); a heart sent from Siri no longer sets off a full sync.
  Sending a photo no longer writes the history on the main thread as the
  composer closes, and crash reports are read off it at launch.
- **Banners are worded before any picture downloads.** On a slow connection a
  banner could run out of time waiting for the widget's picture and show
  iCloud's generic words; now its words are settled first, then the pictures
  download in the time left (the widget fetches its own if they don't).
  Diagnostics now says which rule worded each banner.
- **Fewer wrong or missing announcements.** Your partner's first new name after
  linking is announced as a rename, not a new status. A partner whose phone
  clock runs ahead can't make a photo look newer than it is. A heart or reply
  sent from a banner that doesn't go through now says so, instead of failing
  silently.
- **The camera lets go.** Location stops when the camera closes without a photo,
  or 30 seconds after one indoors with no fix, and a photo that finishes after
  the camera closed is dropped rather than turning up in the composer.
- **Small fixes.** Two statuses set in the same second no longer get mixed up; a
  damaged value in the fresh start no longer resets what was cleared; a damaged
  snapshot fetches the statuses again; and the gallery's date line swaps
  straight to the full date, with no blink or slide.
- **A long history now finishes syncing on a slow connection.** A phone fetching
  its whole history (a reinstall, a new phone) did it as one download that had
  two minutes to finish; on a weak signal a long history ran out of time, kept
  nothing and started again every time. It now comes down 400 records at a time,
  each saved before the next, so every try gets further — and none of it is
  announced as new. A batch that fails no longer throws away what the earlier
  ones brought, and a long sync hands over what it has after 90 seconds, so a
  heart or photo in it is announced without waiting for the rest.
- **Syncing is gentler and quicker to answer.** When iCloud asks the app to slow
  down, the app's automatic syncs and the widget now wait rather than retrying
  straight away (pulling to refresh still goes). Banner pictures, voice memos,
  replies sent from a banner, statuses, receipts and caption edits now ask iCloud
  for an answer straight away instead of whenever it gets round to it. Two
  processes syncing at once can no longer set each other's place back, a photo
  confirmed sent during a full sync isn't uploaded a second time, and a shared
  space that vanished during a restarted sync is checked twice like any other.
- **The widget no longer looks unlinked after a restart.** Before the phone's
  first unlock it can't read its data; the widget now says "Unlock to see the
  latest" instead of "Open to pair".
- **A year in review with missing pictures isn't kept.** When some pictures
  didn't download, the video used blurry thumbnails or left them out and was
  then kept as the year's. It's now shown with a note, not kept, and the Home
  card stays so it can be made again on a better connection.
- **The heart is called a heart everywhere.** The Home button, banners
  ("sent you a heart ❤️"), the widget, Siri and Settings no longer mix in
  "nudge" and "thinking of you". An invite reads "Send this to your partner"
  rather than "to Partner" before they've a name, and the app's name comes
  from one place.
- **The drawing palette reads its colours.** VoiceOver says "Pink ink" and
  "Thin brush", not "Colour 2" and "Brush size 4"; and reporting a moment in the
  gallery moves on to the next one instead of closing it.

### 13 November 2026

- **When the app syncs is now one tested piece.** Launch, coming to the front,
  pushes, the network returning and an account change all go through a sync
  coordinator, out of the app's main model. Opening the app fetches once, not
  twice; reconnecting with something queued fetches once and then only re-sends,
  instead of fetching three times; and pull-to-refresh, joining, and the fresh
  start's checks now wait for a sync already running rather than returning at
  once on stale state.
- **Records a locked phone couldn't read are fetched again, not given up on.**
  They used to hold the sync position back — every push re-downloaded the whole
  backlog — and after three tries the app gave up on them for good. Now they go
  on a list of records still owed and the sync moves on; the next sync that can
  read fetches just those by ID and files them, so a photo sent while the phone
  was locked is still announced once it's unlocked — the widget catches up too,
  without the app being opened. A re-download a locked phone can't read waits
  for one that can rather than owing a whole history. Only a record unreadable
  for 30 days is given up on.
- **Moment banners rebuilt on one list.** Whichever process syncs a new photo,
  doodle or memo files it as owed a banner, and whoever announces takes the
  whole list — one banner for a burst, the newest to arrive. It replaces an
  eight-moment memory, a time floor read off your partner's clock and four
  separate claim paths. A phone whose clock runs ahead can no longer bury or
  resurrect a moment; after a reinstall or reset only what iCloud received since
  your last complete sync can be announced; and a push no longer reads the
  5,000-moment history to word its banner. A held banner whose moment was
  announced as part of a later burst keeps its place, now worded, rather than
  being withdrawn.
- **Whole-codebase review fixes.**
  - *Save memories, then unlink or fresh start* no longer goes ahead when
    photos or memos couldn't be downloaded: the archive now has to hold every
    file before anything is deleted. Each file is copied as soon as it's on the
    phone (a long archive's early downloads could be tidied away before the
    copy), failed downloads are tried once more after a pause, and the screen
    stays awake while it runs. A moment from a newer version of the app also
    stops it, with "update first" rather than "try again with a better connection".
  - Unlinking from the inviting phone, and replacing an old shared space,
    check iCloud actually deleted it rather than trusting the call.
  - Setting up pushes no longer takes a refusal from iCloud as "already set
    up" and stops checking for a day; each subscription must come back saved.
  - A favourite whose download hangs no longer stops automatic sends until
    relaunch: on-demand downloads are bounded, and topping up favourites runs
    beside the send pass instead of inside it.
  - Before the first unlock after a restart, a push is no longer worded
    "From a shared space you've left": an unreadable store is told apart from
    an unlinked one, and the banner is reworded once the phone can read. The
    widget, which can't read either, comes back in 15 minutes rather than an hour.
  - A "sent you something" banner is kept until a full fetch shows nothing new
    is coming — the expanded banner could remove itself while open.
  - The photo composer's Send can't send twice.
  - The gallery's tappable date line is a full 44 pt target.
  - Long-pressing your partner's status opens the report dialog directly,
    with no lifted card — the likely cause of their status box briefly drawing
    over a sheet opened just after launch.
  - Opening the app keeps the milestone and Christmas notes (their tap is the
    way in), and widgets redraw only on a return from the background.
  - Less work per sync: unchanged state isn't rewritten (and doesn't reload
    widgets), a sync with no moments in it doesn't read the 5,000-moment
    history, arrivals are filed off the main thread, and the gallery looks
    moments up by id instead of scanning the history on every page turn.
  - A corrupt history file is only set aside under the cross-process lock.
  - The UI smoke reports a sheet that needed a second tap, or an audit that
    timed out, instead of passing over it.
  - Docs and comments brought up to date.
- **Faster CI.** The Release check runs as its own job beside the tests and
  builds one architecture rather than two (129 s → 66 s on an M2); the
  simulator boots while the Debug build runs; Debug builds no longer make
  dSYMs (Release and archives still do), and the test bundle no longer
  compiles the accent colour's catalogue. The jobs are now `test` and
  `release` — a branch rule naming `build-and-test` needs updating.
- **The share sheet's keyboard comes back.** Switching away from Photos while
  typing a caption and coming back left the cursor in the field but no
  keyboard; now it returns with the caption as you left it.

### 12 November 2026

- **Ten times the history on the phone.** The library now keeps your newest
  5,000 moments instead of 500 (about 1 MB of details). A phone updating from
  an older build fetches the rest of its history once, on first launch — quietly:
  nothing old is announced or comes back as new — and until that finishes the
  year in review asks iCloud for anything older. A reinstall no longer shows the
  partner's old moments as new either. Thumbnails
  stay for the newest 500, plus favourites, unsent sends and the widget's
  picture; older tiles fetch theirs as you scroll back, so storage stays about
  where it was. Marking moments seen and starring them now save off the main
  thread, so paging the gallery doesn't stutter on a long history.
- **Share sheet launches in Diagnostics.** Each time Red String is picked in
  a share sheet, Diagnostics keeps when it started, how long it took to appear
  and how it ended (sent, saved for the app, cancelled…). One that never made
  it on screen is listed as such — the trace of a sheet that flashed and closed,
  which iOS doesn't log.
- **Favourites.** Star any moment, yours or theirs, from the gallery's
  toolbar or a library tile's long-press menu; the library's filter menu adds
  "Favourites only", alongside the direction and type filters. Local to this
  phone and never sent. A favourite stays in the history past its 5,000-moment
  limit; starring one fetches its full picture and keeps it on the phone (Clear
  downloaded media included), so it opens offline.

### 11 November 2026

- **Share a photo from any app.** "Red String" in the share sheet takes one
  photo, shows it in the app's own style (light or dark) with "To <partner>"
  and a caption, and sends it as an ordinary moment. Read at 2048 px straight
  from the file, so a 48 MP original never fills the sheet's memory. Closed
  early, offline or failed, it's already saved and the app sends it next time;
  the app leaves a send the sheet is still making alone. A fifth shipping
  target and a sixth entitlements file.
- **Photos carry where they were taken.** Red String's camera asks for
  location the first time it opens and tags every shot; a photo picked from
  the library or shared in keeps its own place; a doodle over a photo keeps
  the photo's. Only the full-size picture carries it, never the thumbnail. The
  gallery shows the place under the picture ("Bondi Beach") — nothing for
  moments from before, blank-canvas doodles, or a declined permission — and
  Save to Photos now saves the file itself, so its place goes with it.
- **Tap a moment's time for the full date.** "Sam · 3 months ago" in the
  gallery shows "Tuesday 10 November 2026 at 20:11" on a tap, on every page
  until tapped again.
- **Memories shelved** to the roadmap ("On this day / Memories") with the
  first design pass's notes.
- **Fixes from an audit of the recap and outage work.** A saved recap is
  deleted when a picture in it is reported, deleted or re-captioned, or the
  strong-language filter changes — and a recap still being made then starts
  over rather than keeping it; the Christmas dates are
  Gregorian on every calendar; no "your year together" note or Home card once
  a partner has left; a recap made without iCloud's older moments is shown
  with a note and not kept; the build can no longer hang on a failed encoder,
  let the screen sleep mid-render after a quick leave-and-return, or show an
  error instead of pausing as the app leaves; Diagnostics' widget line keeps
  the last iCloud attempt through redraws; older status banners still in
  iCloud's generic words go once the newest is reworded.
- **Widgets recover from an iCloud outage.** When Apple's sign-in service is
  down, the widget's own checks now wait quietly (hourly) instead of
  spending its refresh budget, and opening the app — or its first fetch to
  work again — redraws every widget, so a frozen widget no longer needs a
  restart. Diagnostics gains a "Widget" line: its last run, whether it
  reached iCloud (and why not), and its next refresh.

### 9 November 2026

- **Year in review.** A short video of the year — the photos and drawings you
  shared as collages of two to four, and your statuses between them, after an
  opening card with the year's counts and before a closing one — made on the
  phone and never uploaded. A Christmas gift: it unwraps at midday on
  25 December with a notification and a Home card (until 31 January), then
  stays in Settings → Memories. The finished video is kept, so it opens again
  at once ("Make it again" picks up newer moments), and it's erased along with
  the history it shows. Leaving the app or locking the phone while it's being
  made pauses it, and it carries on from where it got to when you're back.
  Each slide shows on screen as it's made, and the frames are composed on the
  GPU (on the CPU a year took about five minutes). A year's video is kept
  until the next year's unwraps; Diagnostics can delete saved recaps. Save it to Photos or share it. Diagnostics → "Year in review" makes one from the last
  12 months to test with. It works from what's already on the phone: iCloud
  is read only for a year older than the 500 moments the phone keeps, and
  only missing full pictures download, while the video is already being made.
- **Status banners no longer replace each other.** Each partner status keeps
  its own banner until you clear it or open the app, so the ones you missed
  read as a history. A locked phone's "updated their status" banner still
  gets the words once readable, but only the newest can (the phone knows only
  the latest status); older ones keep their wording.

### 8 November 2026

- **Audit fixes.** From a full audit before the feature pause:
  - **A photo always gets its banner.** A heart or status push that brings a
    photo with it (APNs keeps one notification per app for an offline phone)
    now posts the photo's own banner beside its own, and a photo the widget
    filed with no push is announced by the app's next refresh unless it's
    been seen. Neither later resurfaces as "new" on an unrelated push.
  - **Notifications:** a memo set to "list only" no longer rings when the
    widget filed it first; banners about your own doing ("Your status was
    sent…") offer no reply or heart; a quiet repeat keeps its picture.
  - **App:** a memo tapped on Home plays only if Home is still in front once
    it's fetched (it could play under a sheet and stop a recording); a pinch
    or drag on the small picture that iOS cancels no longer leaves it stuck;
    a delayed Both shot whose small picture can't be taken keeps the big one.
  - **Sending:** status and name changes finish when the phone locks
    mid-save; receipts and the fresh start wait out an iCloud throttle like
    every other automatic send; a photo iCloud refuses outright
    (`SendFailure.rejected`) isn't re-uploaded every refresh.
  - **Polish:** celebrations wait for an open sheet to close; the shutter
    looks live while it can take the small picture; Clear is an undo step;
    status history no longer flashes empty and follows new statuses; the
    voice tile's badge meets 4.5:1; Diagnostics footers are localizable;
    `PairingInfo` decodes field by field; the privacy manifest declares the
    active-keyboards API; tests no longer touch the real App Group; doc drift.
- **Resize the small picture before sending.** In the composer, a Both-cameras
  shot's inset now pinches bigger or smaller (15–60% of the photo's width,
  from 30%), anywhere on the photo, as well as dragging anywhere; it keeps its
  corner as it grows, stays inside the thumbnail's square, and the sent
  picture matches (`DualShotLayout.Placement.share`). VoiceOver: "Make it
  bigger" / "Make it smaller".
- **A delay between the two cameras.** With Both on, a new hourglass button
  sets Off, 1, 2 or 5 seconds: the camera filling the frame fires at the press,
  and the small picture's camera after the delay, with a countdown over the
  inset — time to turn the phone or pose. A press during it takes the small
  picture at once. Remembered on this phone (`CameraSettings.dualDelay`).

### 7 November 2026

- **A blank status picker is measured and rebuilt.** The picker has opened,
  intermittently on a phone, as toolbar and backdrop only until reopened; it
  never does in the simulator. Now, 0.8 s after opening, if its content has no
  size or sits wholly out of view, the picker records what it measured (the
  sheet's space, safe area and content frame) and rebuilds its body once,
  noting whether that fixed it — Diagnostics → "Blank sheets", and "Copy
  report" (`LayoutGlitch`, `SharedStore.layoutGlitches`, newest 10).

### 6 November 2026

- **Fill tool follow-ups.** An outline that stops a few points short still
  holds the fill (`FillPlan.gapRadius`, 3 pt; a narrower space falls back to
  a smaller radius, so it fills too), and tapping a line with the bucket
  recolours that line. One undo step each.
- **Crash and hang reports in Diagnostics.** MetricKit's reports for the app
  and its extensions (crashes with their exception, signal, termination reason
  and blamed frame; hangs; CPU, disk-write and launch reports) are kept on the
  phone, newest 20 (`CrashReport`, `SharedStore.crashReports`), shown under
  "Crashes and hangs" and included in "Copy report". No server.
- **Notification follow-ups.** Hearts stack in their own thread
  (`NotificationThread.hearts`), each still its own banner. A push banner the
  service never touched — no subject, still in CloudKit's words — is worked
  out from its subscription (`BannerUpkeepPolicy.inferredSubject`) and tidied
  like a locked-phone banner by whichever process runs first. Debug builds
  record a per-process banner probe (listing, and whether a rewrite replaced
  the banner in place) under Diagnostics → "Notification probes".
- **UI smoke on the narrowest screen.** Every screen in `DemoSmokeTests` must
  fit the window's width, the drawing palette included (`testDrawingPalette`);
  `make uitest-narrow` runs it on an iPhone SE (3rd generation). Its first
  audit gave the palette's tools 44 pt tap areas (each fills its share of the
  row; the card's padding is 12 so a 375 pt phone has room), and named two
  narrow-screen misreads: text inside a navigation-bar glass button, and the
  status picker's emoji field.

### 5 November 2026

- **Fill tool for drawings.** A paint bucket beside the eraser (a drop before
  iOS 26) fills the area the lines enclose — the whole canvas if none do — in
  the current colour. Fills are PencilKit strokes under the lines
  (`FillPlan`), so undo, the eraser, the 2048 px render and everything
  downstream treat them like ink; filling a filled area again recolours it.
  **No schema change.**

### 4 November 2026

- **Delete your own moment, within five minutes.** "Delete for both of you…"
  in the gallery's menu and on a library tile's long-press, confirmed, for
  your own moments up to `AppConfig.momentDeleteWindow` after sending (or any
  time while it hasn't reached iCloud). Never your partner's: theirs keep only
  Report, and the long-press now also offers "Hide from widget" on the
  picture the widget shows. **No schema change.**
  - Gone from this phone at once — index, files, widget, Home — and owed to
    iCloud like any send (`SharedStore.pendingMomentDeletions`,
    `Outbox.sendDeletions`): offline it waits and counts as "waiting to send",
    confirmed per record, "already gone" is done. Until then every delta skips
    it, so it can't come back. One still uploading — last launch's too — waits
    for its landing (no "Sent" for it), then goes.
  - Your partner's phone files the deletion as before; a moment it had seen,
    removed within a day of its sending and after any fresh start's epoch, is
    owed a notice (`Snapshot.removalNotices`, filed by whichever process folds
    the delta): "Sam removed a moment", at the moment push's own volume, by
    the NSE or the app, whichever claims it first (`claimRemovals`). Its
    original banner is withdrawn by the tidy-up, and an open gallery page
    for it closes.
- **Review fixes for the notification ties and caption edits.**
  - A generic status banner (now tagged since 1.6.3's mobile-data fix) could
    be this phone's own status coming back; it no longer clears the banner
    holding your partner's status unless its reword proves it news.
  - Your own caption edit coming back reads "Your caption edit was sent to …",
    not "Your moment was sent".
  - A caption edit re-saves the moment, which fires the loud moment push; if
    the receiving phone can't word it in time, iOS shows CloudKit's generic
    words. That generic moment banner is now tagged and withdrawn by the next
    refresh once nothing new is left to announce.
  - A banner still showing a moment's old caption (the widget or app filed
    the edit first) is quietly updated to the new words.
  - Press-and-hold on a generic status banner shows its own words until
    it's reworded, not your partner's status.
  - Diagnostics' "Last notification" is saved before the banner is handed
    to iOS, so a timed-out pass isn't lost; the footer's owed-caption count
    no longer rescans the history on every Home render.
- **Hide a picture from the photo widget.** In the gallery, the partner's
  picture the widget is showing has "Hide from widget" in its menu: the
  widget falls back to the one before (fetched in full for it), and "Show in
  widget" puts it back. On this phone only — nothing goes to iCloud or to a
  new device — and only until their next photo or drawing arrives, which
  shows as usual and ends the hide. A memo or your own send doesn't.
  (`Snapshot.widgetHiddenMomentIDs`, `WidgetPicture`, chosen in
  `SharedStore.refreshDerived` like every derived field.)

### 3 November 2026

- **The expanded notification wears the app's look.** Press-and-hold on a
  moment or status banner now shows the app's backdrop — cream and crimson in
  light mode, black with the same glow in dark — with the rounded type and the
  partner's name as an eyebrow, instead of plain system white or grey.
  (`ExpandedBannerView`, `Theme.Background`.)

### 1 November 2026

- **Status notifications on mobile data.** The change fetch ran at CloudKit's
  default priority, which iOS treats as discretionary and may hold back —
  on mobile data, past the notification service's deadline, so the banner
  kept CloudKit's generic words. The fetch, the thumbnail download and the
  invite-close participant lookup now run `.userInitiated`
  (`CloudSync.changesOperation`). A status banner still left generic
  (failed, timed out, unreadable) is now tagged as a held status banner
  (`PushBannerPolicy.Push.unwordedSubject`), so the next refresh — widget,
  app, long-press — rewords it, or withdraws it if it was already announced;
  before, no tidy-up pass could find it. Diagnostics shows how the last push
  went ("Last notification": worded, left generic, failed or timed out, and
  how long it took).
- **Edit your moments' captions.** "Edit caption…" in the gallery's menu on
  your own moments (empty removes it); the moment shows "Edited". **No schema
  change**: only the encrypted `caption` changes, fetched without its assets
  and saved change-tag checked (`CloudSync.updateCaption`). Saved on the phone
  first and owed until it lands (`Moment.captionPublished`,
  `Outbox.republishCaptions`): offline it waits, a moment still uploading
  sends its edit once it lands, and an edit pending here beats the old copy a
  refresh brings back. Your partner's phone files the new words, marks the
  moment edited, and replaces the old notification with a quiet "Sam edited a
  caption: …" (`RefreshResult.editedPartnerMoments`). A cleared caption
  arrives too; a copy with every encrypted field empty still can't wipe one.

### 31 October 2026

- **Notifications are tied to what they announce.** Each banner carries its
  subject (`BannerSubject`), and every later run — the next push, the app, the
  widget, an expanded banner — tidies up (`BannerUpkeep`): a locked phone's
  "Sam sent you a photo" is reworded with the caption and picture once
  readable, a thumbnail that missed the deadline is added, banners for moments
  that are gone or reported are withdrawn, and only the newest status banner
  stays. Rewrites replace in place, quietly, and count as the announcement.
  Tapping a photo or drawing banner opens that moment.
- **Expanded banners show the real thing**: a new notification content
  extension (long-press a moment or status) shows the photo, caption or status
  at once, refreshes, and plays voice memos in place. A fourth target and a
  fifth entitlements file.
- **The widget stops retrying while offline.** A refresh that finds no route
  (`SendFailure.offline`) schedules the next one an hour out, even with records
  held — the 10-minute retries spent WidgetKit's daily budget on fetches that
  couldn't succeed. The push APNs holds while offline wakes the notification
  service on reconnect, and that reloads the widgets.
- **"Reply with a photo" on moment notifications**: beside the heart back, it
  opens the app on the composer with the camera already up
  (`Route.replyWithPhoto`; Home's composer sheet now carries its options in a
  `ComposerRequest` item).

### 30 October 2026

- **Both cameras at once.** The camera's "Both" button runs the front and back
  cameras together (`DualCameraEngine`, an `AVCaptureMultiCamSession`): one
  fills the frame, the other sits inset — tap it to swap, drag it to a corner.
  The shutter takes one photo from each; in the composer the inset can still be
  dragged anywhere, and Send draws them into a single picture
  (`DualShotComposer`), so it sends, notifies and shows like any photo. **No
  schema change.**
  - The inset always sits inside the centred square (`DualShotLayout`), which
    thumbnails crop to, so the widget, library and banner show it too; held
    sideways, it lands in the photo corner that was under it on screen. Its
    white frame is a hairline (0.4% of the short side).
  - Formats step down until `hardwareCost` fits; if the cameras can't run
    together, or the phone gets warm (`systemPressureState` serious or worse),
    it says so and goes back to one camera. The camera always opens on one.

## 1.6.2 — App Review and data safety (October 2026)

- **No schema change.**
- **Privacy manifests** declare `1C8F.1` for the App Group defaults the
  one-time migration reads (all three targets).
- **New invite shares carry no name**: their plaintext title is just the app's
  name. Shares created before keep the old title until a new invite.
- **Copy says what actually happens.** No server can remove content or eject
  anyone: Terms, the site and the report/block dialogs now say reporting hides
  it here at once, Block ends the link, an email to us *opens* for you to send,
  and we respond within 24 hours. "Your own iCloud" became the inviter's iCloud
  where it applies to both; media is "encrypted by iCloud" (end-to-end only
  with Advanced Data Protection). The site's policy and terms are re-dated.
- **The word filter no longer hides ordinary names** ("Dick", the surname
  "Cock"); every other listed word still hides a name, and messages keep the
  whole list.
- **A record that fails to arrive holds the change token**, like an unreadable
  one, instead of being skipped for good; it also counts as present for the
  missing-sends check after a full resync.
- **An unreadable snapshot file is never written over**: `SharedStore.mutate`
  drops the change rather than saving an empty snapshot over every watermark
  (`GroupFileStore` now tells unreadable from absent).
- **"Update Red String to see this."** A moment of a kind from a newer build
  shows in the library and gallery as a placeholder — never fetched, never
  marked seen — instead of not at all.
- **The library opens the gallery again**: it presented with an empty page list
  (its order was read stale inside the sheet); the order now rides in the
  sheet's item. The fresh start's share sheet, the same shape, carries its
  archive the same way.
- **"Report copied" shows over sheets.** Without Mail, a report from the
  library or gallery copied itself silently; every sheet now hosts the notice.
- **Unlink offline always offers "Remove from this iPhone only"**: the offer
  could arrive while the Unlink dialog was still closing, be dropped, and stay
  latched so later tries showed nothing.
- **"Our date" has Save in its toolbar** when editing — under the calendar it
  sat off-screen. The heart's "Sent · 0s" now counts down to 1. The Safety
  footer says reports open an email, matching the terms.
- **Settings → Storage clears downloaded media**: it shows what this iPhone
  holds of photos, drawings and voice memos iCloud still has, and clears them
  (`MomentStore.clearDownloaded`) along with the app's temporary leftovers.
  Thumbnails, the newest ten, the widget's picture and every unsent or
  uploading send stay (`Outbox.mediaToKeep`); an unreadable index clears
  nothing, and not while a memories archive is being written.

## 1.6.1 — fewer CloudKit round trips (October 2026)

- **No schema change.** Sends skip fetches they didn't need: receipts and
  the anniversary request overwrite without reading first (a receipt
  retraction still reads); a status saves from the cached record (a stale
  cache costs one conflict, then the old fetch-and-decide) and its log save
  carries the prune — 1–2 round trips instead of 3–4.
- The owner's share check is one lookup, not two. Receipts are re-sent at
  launch only when a write went unconfirmed (`receiptsUnsettled`), not every
  launch.
- The open app reuses another process's fetch: after a push the notification
  service took whole (it stamps the push), and on foregrounding within 30 s
  of any complete fetch — only while pushes reach the service and every push
  it started on finished whole, and never with no change token. The recovery
  pass (send queue, receipts) and the full-media top-up still run either way.
- **Partner status updates make a sound again.** The notification service
  adds it once it knows the status is the partner's (a claimed update or
  rename, or their record held unreadable) — never to a pass that couldn't
  word the push, which may be our own save coming back. The subscription
  can't be changed in place; Do Not Disturb and Sleep Focus silence it.
- **Quiet banners say what they are.** This phone's own status or moment
  coming back reads "Your status/moment was sent to …" (a moment only when
  its record is in the delta, or, with nothing read, an upload just sent),
  and an already-announced one repeats its words, instead of CloudKit's
  "Sent you something" or "Updated their status". Over the open app quiet
  pushes only go to Notification Centre; the app's own passive posts still
  show.

- **Notifications by kind.** Settings → Notifications sets statuses, hearts,
  photos and doodles, and voice memos each to Sound, Silent (a banner, no
  sound, never through Focus) or List only (straight to Notification
  Centre). Per iPhone; the partner isn't told. The notification service
  applies it to every push (the expiry fallback included) and the app to its
  own posts; a push is never dropped. No schema change.
- **Answer with a moment.** Under the partner's photo, doodle or memo, "Send a
  moment" opens the photo/doodle or voice-memo composer over it; sending returns to
  where you were. A new moment of its own — nothing links the two, and
  nothing changes in CloudKit.

## Review-fix round (October 2026)

- **Mostly code health; no schema change.** `AppModel` split
  into extensions by concern (`+Pairing`, `+Connectivity`, `+Moderation`,
  `+FreshStart`, `+Archive`, `+Notices`); Home split into value-taking cards
  (`HomeCards`, `HomeControls`, `HomeNotices`) SwiftUI can skip; pairing and
  share calls moved onto `SyncBackend`, with `DemoBackend` mirroring what
  `CloudSync` stamps locally.
- **Sharing:** share lookups fail closed (`existingZoneShare`); every owner
  share call goes through one guard (`ownerPairing()`); the participant list
  is judged by `SharePosture`; share saves are confirmed per record
  (`savedShare`); the Diagnostics sweep runs under the invite-change flag.
- **Stores:** shared-store reads cached by file identity; the status log
  cached and corruption-handled like the moment index (its corruption re-fetches
  the cloud log); `clearPairing` removes corrupt copies of what it clears;
  `Snapshot`'s coding keys checked against its properties.
- **Sync:** batched deletions and media fetches, one snapshot read per
  refresh, no widget reload for an empty refresh; `CKError` partial-failure
  helpers; the status log mark only moves for the current status; an
  anniversary changed mid-send is sent again.
- **Widgets and notifications:** widget content built and moderated once per
  timeline; the photo widget draws the full photo, downsampled
  (`WidgetPhoto`); the NSE passes only banner candidates; the lock-screen
  heart's abandoned-claim release is `NudgeCooldownPolicy`.
- **Moderation:** helpers say when they show a placeholder (`ModeratedText`,
  `ModeratedStatus`); views go through them.
- **Tooling:** XcodeGen pinned in `.xcodegen-version` (`make project` checks
  it); CI builds Debug once for the tests, compiles the UI tests, uploads
  results on failure; tests wait on conditions instead of sleeping.

## Shipped (October 2026)

- **Celebration styles** — a celebration status now picks its animation
  (`CelebrationStyle`, one new encrypted `Status` field, `celebrationStyle`:
  **redeploy the schema**). Hearts (💖 *love you lots*), a trophy (🏆 *you did
  it!*), a birthday cake whose candles are tapped out before the words appear
  (🎂), a scratch-off reveal (🔮 *guess what* — the words typed are the news),
  and holiday presets shown only in season (`SeasonalMoods`: 🎄 snow, 🎆
  fireworks, 💝 hearts). Builds before this play confetti with the same words.
  The reveal is sealed — widget, banner, Home, history and the read receipt
  all wait (`Snapshot.partnerStatusSealed`, `ModeratedStatus.sealed`) — until
  it's scratched open or put away. Still preset-only, by design; the words stay
  editable. `REDSTRING_DEMO_CELEBRATION=<style>` plays one in demo mode.
- **Gallery pinch** — a pinched photo now covers its caption, name and heart
  button instead of sliding under them (`raisedWhilePinched()`: the photo's own
  zIndex couldn't reach past its container).
- **Fresh start: keep the app open** — while this phone clears, Home shows a
  card saying so, the fresh start screen repeats it, and the screen stays awake.
- **Custom moment camera** — `UIImagePickerController` replaced by an
  AVFoundation camera (`CameraEngine`/`CameraModel`/`CameraView`): 3 s / 10 s
  self-timer, flash (incl. front screen flash), lens buttons from the device's
  real cameras plus a 2× crop (`CameraLensPlan`), pinch zoom, tap to focus,
  quality-prioritised capture in the dark (the multi-frame low-light
  processing apps can get — Night mode itself has no public API; balanced in
  daylight, where it lagged the shutter), and hardware shutters: volume
  buttons and AirPods stem
  (`AVCaptureEventInteraction`, 17.2+), the Camera Control's click plus zoom,
  exposure and timer controls (`AVCaptureControl`, 18+). Device-only: the
  Simulator has no camera, so the UI smoke doesn't reach it. The last camera,
  flash and timer are remembered per device (`SharedStore.cameraSettings`).
  The front camera frames like the system camera: cropped upright, its full
  width when the phone turns sideways or via the expand button; sideways shots
  are saved level (`CameraTilt` — `RotationCoordinator` never saw the turn in a
  portrait-only app).
- **Whole-app review round** — bugs, battery and accessibility fixes from an
  October audit, each with a regression test (invariants 2, 8, 10, 11, 13–16,
  22, 23 carry the rules).
  - **Sync:** a rename's own echo keeps `wordsSince` (it erased the "Seen" line,
    duplicated history and un-hid a reported status); the unreadable give-up
    starts when an extension saw the records first, and an incomplete batch
    never clears the hold (`TokenAdvancePolicy`); unknown moment kinds are kept
    (`Moment.Kind.unsupported`) and store files decode entry by entry
    (`LossyArray`), salvaging unsent sends from a `.corrupt` sidecar; the
    status log mirrors `readFailed`; partner dates are bounded and `Snapshot`
    decodes field by field; zone-level fetch errors are thrown.
  - **Statuses:** `StatusSavePolicy` — a status after a fast clock is no longer
    reported sent when skipped, an unreadable newer server copy isn't
    overwritten, an identical copy isn't re-saved, a status whose log failed
    retries only the log; the partner's copies order by server save time
    (`serverSavedAt`, local only, ties fall back to `updatedAt`); an unpublished
    local status survives the fold; setting or renaming no longer undoes a
    lock-screen heart; a recreated nudge counter is detected by creation date.
  - **Notifications:** the partner leaving is explained (`partnerLeft`, Home's
    notice, the NSE's quiet "left your shared space", never a heart for a
    missing count); unpaired pushes are quiet and stale subscriptions are
    cleaned up (`subscriptionCleanup`, block and the zone-gone verdict too); a
    >500-moment resync doesn't announce old photos; the worded banner is the
    expiry fallback and the attachment is bounded. The branch table is
    `PushBannerPolicy`, under test.
  - **Sends:** no double upload during a refresh (`uploadsInFlight`); CloudKit's
    retry-after is honoured (`SendFailure.throttled`); "Sent to …" for retried
    sends; clipboard copies expire.
  - **Battery:** widget reloads only when drawn fields moved and never fetch
    after a sibling's reload; one shared refresh across widget kinds; the
    account lookup runs alongside the fetch with a shared cache; batched,
    off-main library thumbnails; a cached index with a dictionary merge; one
    launch fetch; debounced receipts; a parallel, cancellable archive.
  - **UI and accessibility:** the heart's "Sending…" and an AA "Sent" state; a
    notifications-off notice; the invite share explains "install first, then
    tap"; VoiceOver announcements; recording pauses on interruption and stops
    only in the background; report/reveal as accessibility actions; a reported
    or filtered status stamps no "Seen" until revealed; editing the date keeps
    its time zone; text styles on the small widget; hidden-preview text;
    AA footers in Settings.
  - **Feature:** milestone reminders (`MilestoneReminderPlan`, opt-in per
    device, each phone's own 9 am).
  - **Tests:** `PushBannerPolicy`, `TokenAdvancePolicy`, `TimelinePlan`, the
    change fetch's keys read from source, and the demo-mode UI smoke with
    `performAccessibilityAudit()` (`make uitest`). No schema change.

- **UX refresh** — from the October design arena's brief (not kept in the repo; IDs refer to it).
  The easter egg has one lock: a 0.8 s hold on the home title (a thread draws
  while held), then tying the fox to the fish (drag, or tap one then the other)
  opens the count, the logo flying into its header; the logo-hold stage and the
  Settings-title secret are gone, the owner's date is a visible "Our date" row
  (EGG-1/2). Home is partner-first with their last heart on the card (the
  sweep on open had erased it), urgent notices above it, a bar backing that
  fades in under the title, and a soft haptic when something lands while it's in front
  — native banners unchanged (HOME-1/2/3, NOT-1 as adjusted). The status picker
  waits for a change before Set (a preset tap counts), shows your words as the
  placeholder, sends words alone with 💬, has a Recent row and counters; an
  emoji-only status shows as the emoji in the app (STA-1/2). Send failures show
  where they happened instead of alerts, only a full iCloud alerts (once per
  back-off), and alerts have specific titles (ERR-1). Settings is regrouped on
  one page with danger last (SET-1). A moment banner or the photo widget opens
  the moment (`AppModel.pendingRoute`, ROUTE-1); the gallery and the
  celebration send a heart back (MOM-1); the footer pill says "Sent to …"
  (SEND-1); a blank canvas draws on first touch, the voice composer shows the
  cap, and Redo and the drawing's trash ask first (COMP-1, VOI-1); the library
  is "Moments" (LIB-1); Terms open with what the app is (TERMS-1); an AA
  contrast pass via `Theme.mutedText`, 44 pt targets, Reduce Motion fades
  (A11Y-1).

- **Fresh start — clear the history, both agreeing.** For a chapter that has
  ended without the link ending: one person asks (Settings → Fresh start), the
  other gets a Home card (no push, no subscription — it rides any refresh like
  `AnniversaryRequest`) and agrees; Save memories is offered first to both,
  skippable behind a confirmation, and an incomplete archive stops before
  anything is asked or agreed. Moments, status logs and read receipts go from
  both phones and the zone; both current statuses, the heart, the link, the
  date and its request stay. The request doesn't expire; the asker can
  withdraw it until the partner's phone commits.
  - **Records.** One `FreshStart` per side (`freshstart-<role>`, encrypted
    `stage`, `epoch`, `clearedBefore`). The epoch is the ask's *server* save
    time — not either phone's clock — so "before the request" means the same
    on both, and the cut on every record is its server `creationDate`. An ask
    is written once, never re-saved, and never queued offline.
  - **Commit, not just agreement.** Agree names the epoch and is final; the
    asker's app commits on seeing it, and only a committed epoch clears. A
    withdraw and a commit are both writes to the asker's own record judged
    against the server copy under a change tag (`FreshStartPolicy.transition`),
    so a withdraw racing the partner's yes can never leave one phone clearing.
    Both asking at once: the later ask converts into agreement to the earlier.
  - **Each side deletes only its own records**, app only, after re-reading
    both records from the server (`CloudSync.clearHistory`): non-atomic
    batches, each confirmed, re-run whole on failure. Never `status-*`/
    `nudge-*` (read as an unlink), never the `FreshStart` record (the lasting
    mark), never the current status's log record. This phone's own copy is
    purged only after its zone half succeeds (`FreshStartPolicy.purge`): the
    zone's server-time classification wins; what the zone doesn't hold is
    judged by its date — except an own send that never reached iCloud, which
    is kept and sent (it's the only copy, and lands after the epoch).
  - **Resurrection closed** by `Snapshot.freshStart.clearedBefore`, moved only
    by a published commit and never back down: ingestion drops older moments
    and logs (before the readability check, so they never hold the token —
    and the commit in the same delta already counts), `requeueMissingUploads`
    leaves older sends alone, and the upload retry never overlaps a clear.
    Our own record written by another account is never taken as our consent.
  - Extensions only fold the records; the NSE rewords a deletion-only moment
    push quietly. Diagnostics shows both records. Tests: `FreshStartPolicyTests`
    (with a two-phone handshake simulation), `FreshStartIngestTests`,
    `FreshStartOutboxTests`. Schema: new type, see README "Shipping it".
  - **Changed from the first design**: the epoch is server time, not the
    asker's clock; a commit step guards the withdraw race; agreement is final;
    withdrawing writes an idle record instead of deleting it (it carries the
    last clear's mark); unsent own sends are kept, not dropped; the current
    status keeps its log entry.
- **Groundwork**: `ZoneClearPlan` (`.freshStart` vs `.unlink`, which now
  takes the `FreshStart` record too) and a complete memories archive read from
  the whole zone (`SyncBackend.archiveZone`, `ArchiveContents`).

## Shipped (September 2026)

- **Arena review fixes** — from a ten-critic review. A new invite no longer
  reuses a zone with someone on its share (known issue #1): `createPairInvite`
  refuses with `existingPairing`, the pairing screen demotes "Create" under
  Rejoin, and replacing deletes the old space only after a confirmation. A full
  iCloud is named (whose storage — the owner's holds both people's sends) and
  slows automatic retries (`SendFailure`). The owner gets a one-time "\<partner\>'s
  in — close the link?" card into the confirmed re-seat, a warning when more
  than one person is on the share, and the close refuses to re-seat a stranger
  (`tooManyOnShare`). `refresh()` holds its guard for the fetch only, a
  mid-fetch request re-runs instead of being dropped, and the status, receipt,
  anniversary and subscription writes have a deadline. Home: the nav bar keeps the system scroll-edge treatment (the
  title no longer draws over content), AA-safe `Theme.accentText` and a deeper
  `warmDeep`, a Lock Screen widget tip (retired once a Lock Screen widget is installed; the
  steps also live in Settings), and the status receipt isn't stamped under a
  sheet. Tooling: CI (drift check, tests, Debug + Release with warnings as
  errors), Pages deploys only on `docs/**`, strict concurrency `complete` at
  zero warnings.
- **Testability** — `CloudSync.apply`'s decisions moved into a pure
  `ParsedDelta` (tested with real `CKRecord` fixtures, `isReadable` included);
  the zone-gone rule into `ZoneGonePolicy` (a future-dated sighting now
  restamps instead of holding off the verdict); `AppModel`'s offline-send loops
  into `Outbox`, tested against a recording `FakeBackend`; the refresh
  coalescing into `RefreshGate`; `GroupFileStore` and `CrossProcessLock` take a
  directory and are tested for real, contention included. `AppModel` takes an
  injectable backend.
- **Notification-extension media** — downloads moved out of `apply` to after
  the token persist (`prefetchMedia` executing a pure `MediaPrefetchPlan`). The
  NSE does no bulk prefetch: only the widget's picture (one thumbnail) and its
  banner's attachment, never a full photo, each bounded. The widget takes the
  partner's three newest photos and doodles, so newer memos can't crowd out the
  picture it draws; the app plans over the index's newest ten (a push's moments
  are usually filed by the NSE first), on its own task so nothing waits on it.
- **Change review fixes** — ten reviewers, two per change group. The new-invite
  refusal fails closed and also covers a leftover zone that only holds records;
  owner share calls check the iCloud account; Rejoin is not offered into a share
  with a blocked person on it (an unreadable share only when nobody is blocked); member counts skip leavers; the close handshake
  refuses a second tap, and Home's prompt waits for the server's word on the
  link; recovery passes coalesce; launch re-sends a receipt retraction; the
  widget tip counts Lock Screen widgets only; text colours are AA-safe in dark
  mode too; CI pins Xcode 26, gates test-target warnings and checks untracked
  project files.
- **Audit fixes (round six)** — from a full-codebase audit. Invite link:
  Settings' close now re-seats a joined partner behind a confirmation (the
  handshake was Diagnostics-only), a failed close retries its reopen and says
  honestly whether it worked (`SyncError.inviteLeftClosed`), and Settings can
  reopen the link. Renames no longer restamp what the words mean
  (`StatusPayload.wordsSince`, local only): reports, celebrations, receipts,
  history and the card's time key on `wordsAt`; the log records exactly the
  statuses it's missing (`Snapshot.myStatusLoggedAt`). Status, nudge and
  anniversary saves are change-tag checked, so the conflict retries run.
  Everything ingested is bounded (invariant 23: `TrustedTime` caps dates to
  the server's clock, text/waveform/count caps), stored future marks heal,
  the moment cap never drops a pending send, and an unreadable index is
  neither overwritten nor pruned against. Locked-phone status pushes no longer
  announce the previous status; the NSE claims nothing once out of time; a
  late or repeated nudge can't break through Focus; "Reply with a status"
  needs Face ID; a moment re-posted over a generic banner is silent. The
  give-up rule counts only unlocked app refreshes; the latest thumbnail is
  re-fetched if its download failed; images decode with a size cap; the
  gallery marks photos seen when shown and memos when played; the anniversary
  prompt waits for open sheets and counts days across daylight saving;
  bootstrap watermarks only move forward; a lock-screen heart that times out
  shows as failed; the widget's backoff returns to hourly after two hours and
  kinds share a fetch. No schema changes. A review of the round fixed its own
  regressions: re-picking the same status no longer reads as a rename; the
  clock allowance is a day, not five minutes (clocks set ahead split history
  and receipts); own records aren't text-capped; the first rename after
  upgrading doesn't log; conflicts retry up to three times, wrapped or bare;
  one extension batch no longer suppresses the widget's next fetch; the
  anniversary prompt's sheet flag can't stick; the invite-close error says the
  partner may need to re-tap; widget retries are 10/20 min for budget; a stuck
  moment floor still blocks old moments.

- **Audit fixes (round five)** — "zone gone" needs a second sighting two
  minutes on before a device unlinks itself, so the invite-close handshake
  can't wipe the partner's unsent media (`zoneGoneVerdict`,
  `SyncError.zoneUnreachable`), and when it does unlink, unsent media
  survives and is re-sent if the same zone is accepted again
  (`SharedStore.lastPairing`, `adoptPairing`); a change token cleared by an index rebuild
  mid-refresh is no longer written back; media downloads copy to `.part` then
  rename; the status-log prune is non-atomic and survives pre-cloud entries;
  mid-refresh guards compare the pairing's zone, not its existence; every
  moment in a burst is marked announced and a time floor
  (`lastAnnouncedMomentSentAt`) keeps the banner fallback off re-fetched
  history; the lock-screen intent is bounded by the same 8 s deadline as the
  widget; the model's own refresh no longer triggers a second fetch;
  Notification Centre is cleared only on `.active`. UI: an emoji-only status
  shows the emoji alone instead of "Set your status"; composers block pull-to-dismiss
  and confirm Cancel when there's a doodle, a take or a caption; a reported
  status hides its emoji on Home like everywhere else; every sheet hosts the
  error alert and the anniversary prompt waits for Home's sheets to close;
  `Theme.warmDeep` for orange carrying white text and orange text on cream
  (AA); small tertiary text promoted to secondary; headlines follow Dynamic
  Type; the participant's "Since" card is a card, not a disabled button.
- **Audit fixes (round four) + two small features** — moderation now goes
  through one set of presentation helpers (`Moderation.swift`) on every
  surface: the status widget and the notification service honour a reported
  status, the celebration overlay, the home memo row and the status history
  apply the word filter, and names are filtered like any other partner text.
  A record the foreground app itself can't read on three separate refreshes
  no longer pins the change token forever (`SharedStore.noteUnreadableRecords`;
  Diagnostics shows "gave up on"). A stale delta from a concurrent process
  can't regress the partner's status (`RefreshDelta` newer-wins both ways).
  The notification service claims every banner against the watermarks and
  words an unclaimed push honestly: a second device on the same iCloud
  account ("from another device", silent) or an already-announced event
  (silent), never the partner — unless the extension couldn't decrypt the
  delta (locked phone), when the generic banner stays loud; renames are
  judged against the last announced
  status, so they read right whichever process consumed the delta. Settings
  and the invite sheet no longer promise the link closes itself. Smaller:
  status and caption character caps (`AppConfig`), a "Turn on" button for
  never-asked notifications, distinct VoiceOver names for the drawing
  backdrops, the account lookup runs only when the system reports a change,
  unpinned vertical ScrollViews pinned (invariant 18), ~40 strings routed
  through the String Catalog, the dead `hasRequestedNotifications` flag gone,
  `AppModel` reads only its injected store. Features: the "waiting to send"
  footer is tap-to-retry, and the participant can **ask the owner to set the
  anniversary** from the count screen — one `AnniversaryRequest` record, no
  push, the owner gets the date prompt on next open. **Schema: the
  `AnniversaryRequest` record type must exist in Production before release.**
- **Core hardening** — a unit-test target (`make test`, 56 XCTest cases at the time, over
  `Sources/Shared`: Codable fallbacks, watermarks, `MomentIndex` and
  `StatusHistoryLog` merging, `SharedStore`); `CloudSync` split into one
  extension file per concern; banner actions (heart back on every alert, text
  reply on a status alert → sets your status); a Siri App Shortcut over the
  nudge intent; VoiceOver labels on every icon-only control plus adjustable
  waveform scrubbing; `Theme.rounded` follows Dynamic Type; a String Catalog
  per target with all user-facing strings routed through it. Found along the
  way: `MomentIndex.markSeen` stamped fractional seconds — now whole, per the
  persisted-date rule. No schema changes.
- **App Review 1.2 (user-generated content)** — Terms of Use agreed before
  anything else (`TermsView`, versioned via `AppConfig.termsVersion`); report
  on any partner moment (gallery menu, library long-press) or status (long-press
  the card), removing it locally at once and mailing the developer; Block in
  Settings (local wipe, unlink, future invites refused, developer notified); an
  on-device word filter over the partner's text in the app, notifications and
  widgets; the terms and the 24-hour commitment on the support site.
- **Audit fixes (round one)** — a late-finishing status publish no longer
  reverts a newer status locally or on the server (`saveStatus` skips when the
  server copy is newer); the nudge failure path compares whole-second dates, so
  an offline heart tap releases the cooldown and shows the slashed heart again;
  pending uploads join the media-prune keep-set; a failure between closing the
  invite and confirming the partner's private seat reopens the link; `reload()`
  keeps the closed invite link; read-receipt flushes claim the dirty flag before
  the network call so a mid-flight `markSeen` or toggle is never swallowed.
- **Audit fixes (round two)** — an unlink mid-refresh stops the delta being
  filed and the token persisted, and a new pairing wipes local media first;
  `requirePairing`/`unpair` refuse under a different iCloud account; Settings'
  close is `closeUnusedInvite` (refuses once anyone joined; the promote stays in
  Diagnostics); renames publish without a `StatusLog` record and the partner's
  banner says "is now going by …"; the home-row waveform uses a direction-locked
  UIKit pan so vertical scrolls scroll; rejoin keeps the live status instead of
  publishing "just joined"; derived widget fields recompute under the snapshot
  lock; the notification service stamps the category on every exit and delivers
  exactly once; a failed unlink shows its reason inside the local-only dialog;
  `redstring://` is a registered URL scheme; the Siri intent goes through
  `Backend.current`.
- **Catalogue refresh** — 42 new presets across every group (🎴 playing
  cards, 🙇 begging for forgiveness, 🥪 eating a sandwich among them) and a
  pass over the emoji that didn't match their words: 😤 is now frustrated and
  🎯 determined, 🏫 in class with 🧑‍🏫 kept as teaching, 📞 on a call (☎️ takes over one call away), 🧘 yoga
  and 🪷 meditating, 🌃 early night and 🌅 just woke up, 🧖 relaxing, 📋
  running errands, 😋 hungry with 🤤 moved to "drooling" under Us.
- **Catalogue trim + custom emoji** — five short drawers (Us first, ~90
  presets, food folded into Doing; 🃏 for playing cards) and an emoji slot in
  the picker (`EmojiField`: a UIKit text field that opens the emoji keyboard)
  for everything the presets no longer list.
- **Durable status history** — one `StatusLog` record per status change
  (`statuslog-<role>-<seconds>`), written by `CloudSync.publish` alongside the
  `Status` record and folded into `StatusHistoryLog` on refresh; the log now
  survives a reinstall. Each side prunes its own records past
  `AppConfig.statusLogLimit`, and deletions mirror locally. **Schema: the
  `StatusLog` record type must exist in Production before release.**
- **Audit fixes (round three)** — the anniversary (and any encrypted field)
  can no longer vanish from a background refresh: a record whose encrypted
  fields come back empty is skipped and the change token held so it's fetched
  again (`CloudSync.isReadable`, CLAUDE.md invariant 2); held captions, sender
  names and waveforms beat empty re-deliveries; no 💭 placeholder in the status
  log; the status read receipt clears only from a readable receipt.
  Diagnostics counts unreadable records per process. The snapshot fold
  (`RefreshDelta`) and every notification claim (`AnnouncementPolicy`) are
  pure and under `make test`. No schema changes.
- **Status read receipts** — "Seen 2h ago" under your own status. Two
  encrypted fields on the existing `Receipt` record (`statusSeenAt`,
  `statusSeenFor`), stamped only from the foreground home screen. **Schema:
  the two new `Receipt` fields must be deployed.**

## Shipped (August 2026)

- **History filter: sent / received** — segmented control in the library and in
  status history (`HistoryFilter` + `HistoryFilterPicker`); the gallery pages
  within the filtered set.
- **Status history** — local rolling log (`StatusHistoryLog`, cap
  `AppConfig.statusHistoryLimit`, 100) written from `AppModel.setStatus` and
  `CloudSync.apply`, shown by `StatusHistoryView` (tap the partner card).
  Local-only: no CloudKit record, gaps possible, doesn't survive reinstall.
  (Superseded by the September durable status history: `StatusLog` records,
  cap now 300.)
- **Read receipts** — toggle in Settings, on by default, gates both
  sending and display. One `Receipt` record per side (`receipt-<role>`) carrying
  an encrypted seen-map; receiver publishes via `Outbox.flushReceipts`, sender
  folds it into `Moment.seenByPartnerAt`. Eye badge in the library, "Seen …"
  line in the gallery. **Schema: the `Receipt` record type must exist in
  Production before release** (README → "Shipping it").
- **Waveform scrubbing** — swipe across any playback waveform to seek
  (`ScrubbableWaveform` + `VoicePlayer.seek`); scrubbing an idle memo starts it
  from that point.
