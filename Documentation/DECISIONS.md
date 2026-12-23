# Decisions

Ideas that were built and removed, left as they are on purpose, or rejected,
and why. Moved out of [ROADMAP.md](../ROADMAP.md), which lists only work still
to do. Read this before proposing one of them again.

## Parked, considered and rejected

- **Reactions on a moment** (needs a `Reaction` record type + subscription).
  Built and removed in September 2026 — the UI never felt right; the sync
  design (one `reaction-<role>-<momentID>` record per person per moment,
  encrypted emoji, own subscription, removal pushes that can't be suppressed)
  is in the git history. The warm acknowledgement (Tier 2) is the receipt-based
  replacement.
- **Also considered:** heart variants (adjacent to super nudge; one plaintext
  Int on `Nudge`), a Lock Screen doodle glyph (legibility unproven). The Apple
  Watch is now a Tier 4 item.
- **CarPlay (iOS 26) — left as is, October 2026.** CarPlay offers every
  `systemSmall` widget (Statuses, Their photo) with no CarPlay app; whether one
  goes in a car is the user's choice, so neither is `.disfavoredLocations`-ed.
  Tapping one in the car does nothing, as intended.
- **Thumbnail inside the NSE's change fetch** — would save the banner a round
  trip, but puts media before the token (against invariant 2). Not recommended.
- **Old `StatusLog` entries** logged before the cloud log existed are local-only
  and don't survive a reinstall (documented; nothing to do unless it matters).
- **Silent (`content-available`) pushes as a carrier — rejected, December
  2026.** iOS drops them once the app has been force-quit and throttles them to
  a few an hour, so a feature that leans on one quietly stops working for
  anyone who swipes the app away. Every carrier must still work after a
  force-quit: a visible push (made quiet by the NSE where it should be), or no
  subscription and the next refresh (app open, any push's NSE pass, the
  widget's hourly timeline). `Presence` has no subscription; the candle is a
  moment; date turns have a visible, quiet subscription.
- **"You both opened it today" on the count (A11) — declined, December 2026.**
  A mark on the count screen once both had opened the app that day; it would
  have needed each phone to publish when it was opened. Not wanted.
- **Your own birthday does nothing — December 2026.** No card, reminder or
  countdown on your phone: it's only listed. The partner is reminded a week
  before and that morning; if they forget, nothing follows up and nobody is told.
- **Rejected:** Live Activities started remotely (push-to-start needs a server),
  location sharing, view-once photos, `CKSyncEngine` (owns the change token,
  against invariant 2).

