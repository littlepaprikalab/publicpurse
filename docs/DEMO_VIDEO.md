# Demo video plan (3 minutes)

The video is one of the four things we submit, and it's worth 25% of the score on its own. Judges also
use it for Impact (30%), Use of Meta AI tooling (25%) and Technical depth (20%). So in 3:00 it has to
show four things: who this helps, the scale only Ember makes affordable, the decision the app helps make
(not a dashboard: the rules list "any project where a dashboard is the main feature" as one to avoid),
and why its answers can be trusted.

**Rules for the video:** at most 3 minutes, at a link judges can open. Show only work from the build
window. Everything here qualifies, so say so once, on the opening card.

## How each criterion shows up

Judges score each submission against the questions in the participant guide. Answer each question with
something they can see on screen, and keep the narration in plain words.

| Criterion | What the guide asks | What the video shows | When |
|---|---|---|---|
| **Impact** (30%) | Who benefits, how much does it matter, could people really use it, does it fit a problem statement? | 3,583 open notices are set aside for small businesses. Maria goes from a pile of notices to a go/no-go memo with dated next steps. It fits **both** problem statements (the guide asks for one): "Cheap enough to run on everything" (every open notice, read end to end) and "Beyond text" (it reads the PDF attachments and turns them into a brief and action items) | 0:00, 0:15, 1:30, 1:45 |
| **Use of Meta AI tooling** (25%) | Creative? Beyond a basic integration? Anything that surprised them? | Volume: 10,257 notices for $5.72. Native PDF reading. The prompt cache made visible: a follow-up question's cost next to the first one's. Reasoning effort set per job. A measured result about Ember itself: 96% of its quoted claims matched the notice word for word | 0:15, 1:45, 2:25 |
| **Technical depth** (20%) | Is the engineering sound, refined, made with craft? | Code checks every quote before the red pencil draws it, and flags the 4% that fail. Code ranks and counts, Ember only reads. Cached reads. Cost shown before and after each action. The test suite passing | 1:05, 2:25 |
| **Demo** (25%) | Does it work, does it hold up live, is it cool to watch? | One continuous live take on a real notice with its real cost. Ember's red pencil. The Fun skin flip. On-screen captions so it reads even with the sound off | 1:45, 2:45 |

**Ways to go past the bar:**
- **Fit both problem statements.** The guide asks whether it fits one of them; it fits both. Say which
  is which in a caption, once each.
- **Report something about Ember they may not know:** across 18,943 quoted claims, 96% of Ember's quotes
  were found word for word. Say it exactly like that. It means the quote was found, not that the claim
  is "96% accurate".
- **Make an API feature visible:** a follow-up answer showing a far lower cost than the first one, because
  of the prompt cache. Fill in the real numbers from your take.
- **Show headroom:** say that Ember read every open notice in the US and you still had $[left] of the $10.
- **Prove it's live:** keep the live segment as one continuous shot. If you speed up a wait, label it
  "2×" on screen.

## Shot list

The times add up to 3:00. The narration is about 380 words, roughly 2:35 at 150 words a minute, which
leaves time for taps and the live waits. Put it in your own words, but keep the numbers exactly as given
(sources are below). Captions are short lines of on-screen text. They carry the criteria's own words, so
the narration doesn't have to. The "Rehearse" column opens that screen in the web build
(`flutter build web --no-web-resources-cdn`, then serve `app/build/web`).

| Time | On screen | Caption | Narration (draft) | Rehearse |
|---|---|---|---|---|
| 0:00–0:15 | Title card, then the SAM.gov bulk CSV scrolling in a terminal or spreadsheet | "Public Purse · built Nov 23 – Dec 2, 2026 for the Muse Ember Hackathon", then "3,583 open federal notices are set aside for small businesses" | "Right now, 3,583 open federal contracts are set aside for small businesses. But for an owner who's never won one, what decides whether she can bid, like a mandatory site visit or a clearance, is buried in long notices and PDFs." | |
| 0:15–0:45 | Terminal: `python pipeline.py build --csv … --national --dry-run` (free; prints the estimate). Then the app on the **real snapshot**: Browse all (34 lines of work), then Where (the U.S. map) | "Cheap enough to run on everything: 10,257 notices read · $5.72", then "Cached by content: a refresh pays only for new or changed notices" | "So Muse Ember read all of them. On November 25, SAM.gov's bulk file had 73,086 rows, which came down to 10,257 open notices. Ember read every one, pulling out the key facts with an exact quote for each, for $5.72 in total, under a tenth of a cent a notice. Reads are cached, so a nightly refresh only pays for new or changed notices." | `screen=browse&data=live`, `screen=where&data=live` |
| 0:45–1:05 | Settings → Data → Made-up demo. Explore: "15 notices worth your evening" with the red circle. Custodial → Best bets chart, the sweet spot | "Made-up demo data: works with no key", then "Code ranks. Ember reads." | "Meet Maria, who runs a small cleaning company in San Antonio. This part uses labeled made-up notices, so it works without a key. 15 notices are worth her evening, and the chart puts the easy-to-win ones with time to prepare in the top right. Code does the counting and ranking; Ember only reads." | `screen=explore&data=demo`, `screen=category&cat=Custodial&data=demo` |
| 1:05–1:30 | "See all 11 in the sweet spot" → "Nightly cleaning of a 42,000 sq ft federal office". Hold on **What Ember marked**: the red pencil circles "attendance is mandatory", with the margin note "This is the catch. Book Dec 3 today." Scroll to **Past awards like this** | "Every mark is a quote, checked by code before it's drawn" | "She opens a 42,000-square-foot federal office. Ember's red pencil marks the catch: the site visit is mandatory. Every mark uses the notice's own words, and the app checks each quote against the text before drawing it. Below are past awards like it. With real data they come from USAspending.gov, and here a company already does similar work a mile away." | `screen=notice&id=demo-01&data=demo` |
| 1:30–1:45 | Get bid brief: the MAYBE stamp, findings with quotes, three dated action items | "Go / no-go, with dated next steps" | "Her bid brief says Maybe: check references and insurance first. Every finding has its quote, and she gets three dated next steps, starting with the December 3 site visit." | `screen=brief&id=demo-01&data=demo` |
| 1:45–2:25 | **Live, one continuous take.** Settings → Data → Real snapshot (key already saved, off camera). Open a real cleaning notice (candidates below). The button shows the estimated price before the tap; tap it and hold on the real cost. Ask Ember a question, then a follow-up (its cost is much lower), then one the notice doesn't answer → "The notice doesn't say" + a draft question for the contracting officer | "LIVE · real notice · real cost", "Beyond text: Ember reads the PDF attachments", "Follow-up from the prompt cache: [Z]¢" | "Now live, on a real notice. On a phone, the brief also reads the notice's PDF attachments, where the details often are. It cost [X] cents, shown before and after. Her follow-up reuses Ember's prompt cache, so it costs [Z]. And when she asks something the notice doesn't answer, Ember says so instead of guessing, and drafts a question for the contracting officer." | |
| 2:25–2:45 | Quick cuts: a finding with its quote; `tool/check.sh` passing; Settings → Spend | "96% of Ember's quoted claims found word for word · 757 flagged 'Check this'", then "Reasoning effort per job · JSON · quotes checked twice (Python and Dart)" | "Across the national run, Ember backed 18,943 claims with quotes. Code found 96% of them word for word in the notice; the other 757 say 'Check this' instead. Each job sets its own reasoning effort, minimal for sorting and low for reading, and every reply is JSON that the app checks." | `screen=settings&data=demo` |
| 2:45–3:00 | Settings → Look → Fun: the same notice in the Fun skin (3 seconds). Then the end card (below) | | "Same app, second skin. Everything you've seen cost [Y] dollars of the ten. Public Purse: find your share of federal work." | `screen=notice&id=demo-01&skin=fun&data=demo` |

**End card** (hold for about 7 seconds; it's the last thing judges see before they score, so it follows
the guide's order):

```
IMPACT          3,583 open federal notices set aside for small businesses. Notice to go/no-go in one tap.
MUSE EMBER      10,257 notices read for $5.72 · PDF attachments read natively · prompt cache for follow-ups
TECHNICAL DEPTH 96% of quoted claims found word for word; the rest flagged, never shown as fact
DEMO            Live on a real notice: [X]¢
Built Nov 23 – Dec 2, 2026 · $[Y] of $10 spent · github.com/littlepaprikalab/publicpurse
```

If a take runs long, cut in this order: the Fun flip, the past-awards line, then the Where map. Never cut
the live segment, the quote check or the end card: they carry the Demo, Technical depth and Impact scores.

## Numbers to say (and where they come from)

| Number | Source |
|---|---|
| 73,086 rows → 10,257 open notices, 34 lines of work | `app/assets/notices.json` (`counts`, `categories`), from the Nov 25 bulk CSV |
| 3,583 set aside for small businesses | `set_aside` in `app/assets/notices.json`: every small-business program in SAM.gov's set-aside field (Total, Partial, SDVOSB, HUBZone, WOSB, 8(a), VOSB, the Indian small business set-aside, and 16 sole-source awards under those programs), but not Local Area, Buy Indian, Indian Economic Enterprise or "No set aside used". 5,426 notices name no set-aside, so the true count may be higher |
| 10,229 read by Ember for $5.72 (16 declined by Ember's content filter, 12 had no text) | README → Spend |
| 18,943 quoted claims: 18,186 (96%) with a quote found word for word, 757 flagged "Check this" | counted from `app/assets/notices.json` on Nov 29: each (notice, field) with a verified quote in `evidence`, against the fields listed in `unverified` |
| A brief: under 1¢ for most notices (a 3.4 MB PDF: 0.6¢), at most about 10¢ | README → How Ember is used |
| [X], [Z]: the live brief's and the follow-up's costs | read them off the screen in your take |
| [Y]: total spend, and [left] = $10 − [Y] | the Usage page, when you take the proof-of-usage screenshot; not the ledger, which uses assumed list prices |

Say the snapshot's numbers ("10,257 open on Nov 25") rather than reading counts off the screen. The real
snapshot counts down as deadlines pass (Where showed 8,293 still open on Nov 29), but the demo data stays
fixed at Nov 25.

## Before recording

- **Check the Usage page first** (Nov 23 – Dec 2, Muse Ember). The ledger says about $3.75 is left. Recording
  the live segment a few times costs cents, but going over $10 disqualifies the entry.
- **Record on an Android phone if you can.** Only phones read SAM.gov attachments, because the web build
  can't reach SAM.gov from a browser. If you only have the web build, record it in a phone-sized window,
  drop the "reads the PDF attachments" line and caption and the prompt-cache line and caption (with no attachments to send, a follow-up costs about the same as the first question), and pick a real notice with a long description.
  Turn on "Show taps" (Android developer options) so viewers can follow each tap.
- **Never show the key.** Paste it in Settings → Keys before you start recording, and keep the eye icon off.
- **A brief runs live only once per notice;** after that it's saved on the device. So rehearse the live
  segment on one notice and record it on another, or record the first run in one continuous take.
  Before recording, confirm on the phone that the notice lists files under "the notice's files on SAM.gov".
- Real cleaning notices still open on Dec 2 (from the Nov 25 snapshot; check each one before recording):
  - "Janitorial Services for Edinburg, TX" (USDA, due Dec 14, newcomer score 5). Its notice text is
    short, so the attachments carry the details: a good test of reading PDFs.
  - "Janitorial Services, Cape Cod Canal, Buzzards Bay, MA" (Army Corps, due Dec 11, newcomer score 5,
    a possible incumbent 4 mi away from USAspending).
  - "Manchester Janitorial Services" (Manchester, VT, due Jan 4, newcomer score 5).
- The "notice doesn't say" moment has to be live: no saved demo answer shows it. While rehearsing, find
  a question your chosen notice really doesn't answer (for example, "Is there parking for my crew at
  night?"), then ask that one in the take.
- Start in the Pro skin, and turn on Do Not Disturb so no notification lands in the take.

## After recording

- Burn the captions into the video, since some judges watch with the sound off.
- Upload the video somewhere judges can open without signing in (YouTube unlisted, Loom, or similar). Then
  open the link in a private window to check.
- Give the project description the same four headings as the end card (Impact, Use of Meta AI tooling,
  Technical depth, Demo), with the same numbers, plus "built Nov 23 – Dec 2" and the total spend from the
  Usage screenshot.
