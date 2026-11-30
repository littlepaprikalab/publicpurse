# Build plan

## Status (Nov 26, 2026)

| Milestone | State | Notes |
|---|---|---|
| M0 Get it compiling | done | API verified with tiny calls; findings in `CLAUDE.md` |
| M1 Real data | done | 162 Texas notices (after amendment dedupe), nationwide counts, $0.25 |
| M2 Skins and shell | done | Pro and Fun from `tokens.json`, fonts bundled |
| M3 Browse | done | Explore, Browse all, category hub (4 views), Where |
| M4 Notice and Brief | done | pencil marks on verified spans, memo + stamp, checklist, PDF, share |
| M5 Ask Ember | done | the four `ASK_EMBER.md` cases are tests; saved answers for every demo notice |
| M6 Saved and alerts | done | snapshot diff; the demo's amended notice raises an alert |
| M7 Polish | done except the owner's steps | accessibility, states, airplane mode and README done; **the video, making the repo public, the usage screenshot and submitting** remain (checklist in M7) |
| Extra: national city table | done | every U.S. place (32,109) for the business's city; ambiguous names ask for the state |
| Extra: national edition | done | Ember read 10,229 of the 10,257 open notices across the US for $5.72 (34 category summaries); the bundled real snapshot. Notices with no place of work show their office's city, marked |
| Extra: past awards | done | USAspending + SAM award notices per notice's trade and state, nationwide fallback, possible incumbents; no Ember, $0 |

Nothing from the cut list was cut. Total Ember spend so far: $6.25 of $10 (ledger: `backend/data/ledger.json`).

Deadline: **Wed Dec 2, 2026, 9 PM ET**. Budget: **$10** of Ember credits; aim to finish under $5 and keep
the rest for the live demo. Do the milestones in order; each ends with the Definition of done in `CLAUDE.md`.

## M0 · Get it compiling (Thu Nov 26)

- `flutter create . --project-name public_purse --platforms android,ios,web` in `app/`, then fix every
  `flutter analyze` error in the prototype. Run `flutter test` (logic tests for filters, quote check,
  keyword parser, brief parsing).
- `pytest` in `backend/` (11 tests should pass as is).
- Add Android `INTERNET` permission for release builds.
- **Verify the Meta Model API** with one tiny call: base URL, model id, JSON output, usage fields,
  whether PDF file parts and prompt caching work. Write what you found at the top of `ember_client.dart`
  and `ember.py`, and update `CLAUDE.md` "Unverified assumptions".

Check: the app runs in demo mode on a device or emulator; one real Ember call succeeds and its cost shows in Settings.

## M1 · Real data (Thu Nov 26 to Fri Nov 27)

- Download SAM.gov's `ContractOpportunitiesFullCSV.csv`. Run `pipeline.py build --state TX --dry-run`, then a
  small run (`--enrich-limit 20`), check the ledger, then grow the enriched slice (Custodial, Grounds, HVAC
  repair first; about 300 to 500 notices).
- Add `description` to each enriched notice (needed for "What Ember marked" and quote checks).
- Add the **category summary** step: one Ember call per category with its enriched summaries, returning
  `{"one_liner", "themes":[name]}`. Code fills in the counts. Write `categories[]` into `notices.json`.
- Add the offline **city → lat/long** table (Census gazetteer places; now every state: `pipeline.py places`).
- Bundle the snapshot as `app/assets/notices.json`. Keep `sample_notices.json` for pure demo mode.

Check: `notices.json` loads in the app; spend so far under $3; 10 random quotes all appear in their notices.

## M2 · Skins and shell (Fri Nov 27)

- `SkinTokens` theme extension for Pro and Fun from `design/tokens.json`; bundle the fonts.
- App shell: 4 tabs (Explore, Where, Saved, Settings), the skin switch in Settings → Look, saved on the device.
- Set up screen and profile storage (work types, city and radius, certifications, largest job).
- Shared widgets: cards, buttons, stickers, `PencilCircle`, `PencilUnderline`, `HandNote`.

Check: switching skins changes the whole app instantly; Set up → Explore works in both skins.

## M3 · Browse (Sat Nov 28)

- Explore: lead count, Ember's take, three shelves, lines of work with weekly change, search (existing `QueryService`).
- Browse all: groups → categories with one-liners.
- Category hub with four views: Best bets (sweet spot + top 3), Near you, Due when, Across US.
- Where tab: tile map with work-type picker; link to Near me.

Check: every number on these screens comes from code over `notices.json`; charts have Semantics labels; screens match the mocks.

## M4 · Notice and Brief (Sun Nov 29)

- Notice: case file layout, form fields, **What Ember marked** (was "Ember's markup": short passages around
  `evidence[]` spans in `description` with pencil underlines and circles, plain-words notes for jargon,
  the whole text folded; margin note from barriers; see DESIGN.md).
- Brief: existing `BriefService` + memo or stamp layout; action items as a checklist saved per notice;
  PDF export (`printing` package) and share.
- Optional SAM.gov key: fetch the description and up to 4 attachments at brief time, as the prototype does.

Check: a brief with a fabricated quote in the reply shows "Check this"; the cost appears on the button and in Settings.

## M5 · Ask Ember (Mon Nov 30)

- Follow `docs/ASK_EMBER.md`: bottom sheet from Notice and Brief, suggested questions (from barriers first, then by
  notice type), grounded answers with verified quotes, `not_stated` → draft a question for the contracting
  officer, per-notice history on the device, cost under each answer.
- Saved answers for the demo notices so Ask works with no key.

Check: the four test cases in `ASK_EMBER.md` pass.

## M6 · Saved and alerts (Mon Nov 30 to Tue Dec 1)

- Save and unsave from Notice; watchlist with days left.
- Alerts: on refresh, diff against the last snapshot (new matches, amended notices). The demo snapshot
  includes one amended notice so the alert shows.

## M7 · Polish, demo, submit (Tue Dec 1 to Wed Dec 2)

- Accessibility pass (touch targets, contrast, Semantics), empty and error states, airplane-mode demo.
- README: what it is, how to run, how Ember is used, total spend.

### What to submit

From the participant guide on the event's Details page (sign-in needed; read Nov 29). Submit at
`https://cerebralvalley.ai/e/muse-ember-hackathon/hackathon/submit` before **Wed Dec 2, 9 PM ET**.

- [ ] **3-minute demo video** at a link judges can open (shot list and checklist in `docs/DEMO_VIDEO.md`). Show only what was
      built during the build window (Nov 23 – Dec 2). Judges must be able to tell what was made during the
      event, or the entry is disqualified. Everything here was (first commit Nov 25), so say so once in
      the video and in the description; the README says it too.
- [ ] **Public GitHub repository.** This repo is private today. Before making it public, check that no
      key is in the history (`.env` and `*.key` are git-ignored, and a quick pattern scan on Nov 29 found
      none). Then double-check that the repo opens while signed out.
- [ ] **Project description:** drafted in `docs/SUBMISSION.md` (fill in the video link and the spend).
- [ ] **Proof of usage:** on the Meta Model API Usage page (`dev.meta.ai/usage`), set the dates to
      Nov 23 – Dec 2, filter to Muse Ember, and take a screenshot showing total tokens and spend. (The
      Muse Code trajectory export applies only to projects built with Muse Code.)
- [ ] **Stay under $10 on the Usage page**, not just in our ledger, which prices calls at assumed list
      rates. Going over disqualifies the entry, and the spend-limit alert only sends an email; it doesn't
      stop calls.

Judging: Impact 30%, Use of Meta AI tooling 25%, Technical depth 20%, Demo 25%. Prizes: Best Frontier
Build and Scale the Real World ($2,500 each; one project can win both). Scale the Real World rewards work
"at a scale, speed, or unit cost that only works because of Ember", and Ember reading 10,229 of the 10,257 open
notices for $5.72 fits that.

## If time runs short, cut in this order

Across US view → Where tab map (keep the list) → Fun skin polish (keep Explore, Notice, Brief) → PDF export → alerts.
Never cut: quote checks, demo mode, "What Ember marked" on Notice, Ask Ember, the spend meter.
