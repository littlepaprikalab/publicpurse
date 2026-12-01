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
| **Impact** (30%) | Who benefits, how much does it matter, could people really use it, does it fit a problem statement? | 3,583 open notices are set aside for small businesses, and about 9,300 janitorial contracts alone were awarded in the last three years (the stakes). A "Why it's hard" card shows the problem with real notices: titles that read like codes, two in three with no place of work, deal-breakers buried in the text. A caption says it needs no account, works in any state and runs on a phone (could people really use it). Maria goes from a pile of notices to a go/no-go memo with dated next steps. It fits **both** problem statements (the guide asks for one): "Cheap enough to run on everything" (every open notice, read end to end) and "Beyond text" (it reads the PDF attachments and turns them into a brief and action items) | 0:00, 0:12, 0:26, 1:33, 1:48 |
| **Use of Meta AI tooling** (25%) | Creative? Beyond a basic integration? Anything that surprised them? | Volume: 10,229 of the 10,257 open notices read for $5.72. Native PDF reading. The prompt cache made visible: a follow-up question's cost next to the first one's. Reasoning effort set per job | 0:26, 1:48, 2:28 |
| **Technical depth** (20%) | Is the engineering sound, refined, made with craft? | The safety net: every claim must quote the notice, code checks each quote twice (Python and Dart), and a claim whose words aren't found says "Check this" instead of being shown as fact; shown on a real flagged notice. The funnel: every count, distance and ranking is computed in code, Ember only reads. Cached reads. Cost shown before and after each action. The test suite passing | 1:08, 2:28 |
| **Demo** (25%) | Does it work, does it hold up live, is it cool to watch? | One continuous live take on a real notice with its real cost. Ember's red pencil. On-screen captions so it reads even with the sound off | 1:48, 2:48 |

**Ways to go past the bar:**
- **Fit both problem statements.** The guide asks whether it fits one of them; it fits both. Say which
  is which in a caption, once each.
- **Show the safety net, not a score:** a percentage of quotes found invites "what about the rest?". Show
  the mechanism instead: every claim needs the notice's own words, and the app says "Check this" when they
  aren't there.
- **Make an API feature visible:** a follow-up answer showing a far lower cost than the first one, because
  of the prompt cache. Fill in the real numbers from your take.
- **Show headroom:** say that Ember read the open notices across the US and you still had $[left] of the $10.
- **Prove it's live:** keep the live segment as one continuous shot. If you speed up a wait, label it
  "2×" on screen.

## Shot list

The times add up to 2:51 (the rules allow up to 3:00; the slack between lines was trimmed so no pause runs past about two seconds). The narration is the voice-over script (about 420 words; voiced by ElevenLabs, it runs about 2:40). It rounds
the numbers for the ear ("more than ten thousand"); the exact figures are on screen (sources below). Captions are short lines of on-screen text. They carry the criteria's own words, so
the narration doesn't have to. The "Rehearse" column opens that screen in the web build
(`flutter build web --no-web-resources-cdn`, then serve `app/build/web`).

| Time | On screen | Caption | Narration (draft) | Rehearse |
|---|---|---|---|---|
| 0:00–0:23 | Title card with the byline; the stakes card; then **Why it's hard**: real titles that read like codes, two in three notices with no place of work, and the deal-breakers buried in the text | "Public Purse · built Nov 23 – Dec 2, 2026 for the Muse Ember Hackathon", then "3,583 open federal notices are set aside for small businesses" and "~9,300 janitorial contracts awarded in 3 years (USAspending.gov, SAM.gov)", then "Why finding your share is hard" | "I built Public Purse to find federal contracts a small business can actually win. Over thirty-five hundred open notices are set aside for small businesses, but finding yours is hard. Titles read like codes. Two in three don't say where the work is. And the deal-breakers, a site visit, a clearance, bonding, are buried in long notices and PDFs." | |
| 0:23–0:41 | The pipeline log: the national read and the final rebuild (verbatim lines, with our labels dimmed), then the app on the **real snapshot**: Browse all (34 lines of work), then Where (the U.S. map) | "Cheap enough to run on everything: 10,229 notices read · $5.72", then "Cached by content: a refresh pays only for new or changed notices" | "So I had Muse Ember read them: more than ten thousand notices. It pulled out the key facts, each with an exact quote, for five dollars and seventy-two cents: under a tenth of a cent a notice. Reads are cached, so a refresh only pays for what's new." | `screen=browse&data=live`, `screen=where&data=live` |
| 0:41–1:10 | Real snapshot, Maria's profile (Boston, 50 mi). The bulletin → **Review the 2** (her good fits) → back → Custodial → **Near you** (everything within 50 miles) → **Due when** → **Across US** → **Best bets** → tap the Cape Cod Canal dot | "Maria's evening: the real notices worth it", "No account · any state · runs on her phone · her key stays on it" | "Meet Maria, who runs a small cleaning company in Boston. Her business is made up; every notice here is real. Out of the more than ten thousand notices Ember read, two are worth her evening. Within fifty miles there's one cleaning job, and forty-four more farther away. Then what's due soon, and where the work is across the country. Best bets puts the easy wins with time to prepare in the top right." | |
| 1:10–1:35 | The Cape Cod Canal notice. **What Ember marked**: the red pencil underlines "ALL VENDORS MUST HAVE AN ACTIVE REGISTRATION IN SAM.GOV…" ("This is the catch.", zoomed). **Past awards like this**: Germrip LLC, 4 mi away, and 154 Massachusetts awards. Then **Attachments**: its 2 PDFs, each "Ember reads it" | "Every mark is a quote, checked by code before it's drawn" | "She opens the Cape Cod Canal job. Ember's red pencil marks the catch: she needs an active SAM.gov registration when she submits. Every mark is the notice's own words, checked by code before it's drawn. Past awards show who may hold the work now, four miles away, and what similar Massachusetts contracts were worth." | |
| 1:35–1:46 | **Live.** Get bid brief: downloading 2 attachments, a "▶▶" chip, then the memo: MAYBE, "Check SAM and SSHO capability before committing time", and its findings | "A go/no-go memo from a live Ember call" | "Now live. The bid brief reads the notice and its PDF attachments, and says Maybe: check the safety-officer rule and her SAM registration first. Every finding carries its quote." | |
| 1:46–2:22 | **Live, continued.** Action items and "This read cost 2¢"; Ask Ember → "What's the catch?" (answered from the PDF); then "Is there parking for my crew at night?" → "Not in the notice" → the officer draft (name and email hidden) | "LIVE · real notice · real cost", the take's real per-call costs | "Next steps come with dates, and the brief cost two cents. When I ask what the catch is, Ember finds it in the PDF: a Level 3 safety officer and safety plans, not just cleaning. Answers come only from the notice and its attachments, and show the quotes they rest on. The follow-up costs a twentieth as much, because of the prompt cache. And when the notice doesn't say, Ember says so, and drafts a question for the contracting officer. Maria copies it into an email; the app never sends anything. All four calls together cost about three cents." | |
| 2:22–2:39 | A real notice (Lowell snow removal): the amber "Check this: Ember's reading of scale couldn't be matched to the notice text" (zoomed); `tool/check.sh` passing | "When Ember can't point to the exact words, the app says so" | "Like any model, Ember can misquote, so the app never takes its word for it. Every claim needs the notice's own words. When the words aren't there, like on this real notice, the app says 'Check this' instead of showing it as fact." | |
| 2:39–2:51 | The end card: "The bid team a small business can't afford.", the line beneath it, the four proofs and the repo URL, held for the last 12 seconds | | "All of it cost me less than two-thirds of my ten dollars. Public Purse: the bid team a small business can't afford. The code is on GitHub." | |

**End card** (hold for 12 seconds; it's the last thing judges see before they score, so it follows
the guide's order):

```
IMPACT          3,583 open federal notices set aside for small businesses. Notice to go/no-go in one tap.
MUSE EMBER      10,229 notices read for $5.72 · PDF attachments read natively · prompt cache for follow-ups
TECHNICAL DEPTH Every claim quotes the notice; code checks each quote, twice, and flags what it can't find
DEMO            Live on a real notice: [X]¢
Built Nov 23 – Dec 2, 2026 · $[Y] of $10 spent
Code, costs and how it works: github.com/littlepaprikalab/publicpurse (start at the README)
```

If a take runs long, cut in this order: the past-awards line, then the Where map. Never cut
the live segment, the quote check or the end card: they carry the Demo, Technical depth and Impact scores.

## Links: where judges find the depth and the costs

Nobody can click a link inside a video, so the video only points, and the clickable links go in the
project description (`docs/SUBMISSION.md`) and the README.
- **In the video:** show the repo URL on the end card and a short caption at the technical-depth moment
  ("How it works: README → How Ember is used · Spend"). Don't show file paths for more than a second or two;
  they're unreadable at video speed and eat time.
- **In the description:** direct links to the README's Spend and "How Ember is used" sections, the
  architecture doc, the quote check (`app/lib/services/quote_check.dart`, `verify_evidence` in
  `backend/pipeline.py`) and the checks (`tool/check.sh`).
- **The ledger is in the repo** (`backend/data/ledger.json`), recovered on Nov 29 from the session that
  ran the national read: 10,482 calls with their token counts. The README explains the one later call.

## The story: one take on real data

Everything from 0:48 to 2:28 is one continuous take on the real SAM.gov snapshot (Nov 25), filmed from
the app's real screens (see "Building the video"). The business is made up: Maria's Clean Co., placed in
Boston (50 miles, custodial and grounds, small business and WOSB), where the real snapshot has open work
nearby. The phone-only path is the one it runs: any build that isn't a browser reads attachments
(`canFetchFiles => !kIsWeb` in `app/lib/state/app_state.dart`).

The Nov 30 take, on the Cape Cod Canal janitorial notice (Buzzards Bay, 45 miles away): the brief read
both PDFs and said MAYBE ("Check SAM and SSHO capability before committing time"); "What's the catch?"
was answered from the PDF (a Level 3 safety officer, safety plans and First Aid/CPR staff); "Is there
parking for my crew at night?" isn't in the notice, so Ember drafted a question for the officer. Real costs:
brief $0.0153, answers $0.0152 and $0.0008 (the prompt cache), draft $0.0001; $0.031 in all. The film hides
the officer's name and email, and a sole proprietor's name in the "Check this" scene's past awards.

## Numbers to say (and where they come from)

| Number | Source |
|---|---|
| 73,086 rows → 10,257 open notices, 34 lines of work | `app/assets/notices.json` (`counts`, `categories`), from the Nov 25 bulk CSV |
| About 9,300 janitorial contracts awarded in 3 years (9,269 since Nov 26, 2023, NAICS 561720, nationwide) | `awards.national["561720"].count` in `app/assets/notices.json`: USAspending.gov's count plus SAM.gov award notices it doesn't have, without duplicates (`backend/awards.py`) |
| 6,614 of 10,257 open notices give only the contracting office's city ("2 in 3") | `place_source == "office"` in `app/assets/notices.json` (the national log of Nov 26 counted the same 6,614) |
| The example titles and the set-aside code on the "Why it's hard" card | real notices in `app/assets/notices.json` (Custodial) |
| 3,583 set aside for small businesses | `set_aside` in `app/assets/notices.json`: every small-business program in SAM.gov's set-aside field (Total, Partial, SDVOSB, HUBZone, WOSB, 8(a), VOSB, the Indian small business set-aside, and 16 sole-source awards under those programs), but not Local Area, Buy Indian, Indian Economic Enterprise or "No set aside used". 5,426 notices name no set-aside, so the true count may be higher |
| 10,229 read by Ember for $5.72 (16 declined by Ember's content filter, 12 had no text) | README → Spend |
| Background, not said in the video: 18,943 quoted claims, 18,186 with a quote found word for word, 757 flagged "Check this" | counted from `app/assets/notices.json` on Nov 29: each (notice, field) with a verified quote in `evidence`, against the fields listed in `unverified` |
| A brief: under 1¢ for most notices (a 3.4 MB PDF: 0.6¢), at most about 10¢ | README → How Ember is used |
| [X], [Z]: the live brief's and the follow-up's costs | read them off the screen in your take |
| [Y]: total spend, and [left] = $10 − [Y] | the Usage page, when you take the proof-of-usage screenshot; not the ledger, which uses assumed list prices |

Say the snapshot's numbers ("10,257 open on Nov 25") rather than reading counts off the screen. The real
snapshot counts down as deadlines pass (Where showed 8,293 still open on Nov 29), but the demo data stays
fixed at Nov 25.

## Before recording (only for a phone or emulator take)

- **Check the Usage page first** (Nov 23 – Dec 2, Muse Ember). The ledger says about $3.75 is left. Recording
  the live segment a few times costs cents, but going over $10 disqualifies the entry.
- **Record in the Android emulator** (or on an Android phone). Any build that isn't a browser reads SAM.gov
  attachments (`canFetchFiles => !kIsWeb` in `app/lib/state/app_state.dart`); the web build can't reach
  SAM.gov from a browser. The emulator needs a computer with hardware virtualization, so it can't run in
  a cloud session: run it on your computer, or connect that computer to the session (Remote Control).
  Turn on visible taps (`adb shell settings put system show_touches 1`), record with
  `adb shell screenrecord --time-limit 120 /sdcard/live.mp4`, then `adb pull /sdcard/live.mp4`, and pass it to
  `compose.py --live`. The caption under the clip says "Recorded live in the phone app" (`--live-label`), which is true for the
  emulator and a real device alike.
  If only the web build is possible, drop the PDF-attachment and prompt-cache lines and captions (with no
  attachments to send, a follow-up costs about the same as the first question).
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
- Paste the project description from `docs/SUBMISSION.md`. It uses the same four headings and numbers
  as the end card; fill in the video link and the total spend from the Usage screenshot.

## Building the video

`app/test/demo_film_test.dart` films the phone scenes from the real app screens through Flutter's test
harness, the way the flow tests drive them. The test clock advances 1/30 s at a time; each frame is
grabbed from the screen and piped to ffmpeg, so every scene plays at a true 30 fps. Taps show a gold ring
(red is reserved for Ember's pencil), and scrolls glide to a named part of the screen.

- **Demo scenes** use the bundled demo data and saved Ember replies, the same as the app with no key.
- **The live scene** makes real calls: the Edinburg, TX janitorial notice from the real snapshot, its
  SAM.gov attachments, and Muse Ember with the key in `MODEL_API_KEY`. The key is read only there; it is
  never written, logged or shown. The waits for Ember are skipped off camera and marked on screen with a
  "▶▶ N s later" chip, so the cut is never hidden. Text with an email address (the contracting officer's
  contact) is covered. Each run costs about $0.002 of real Ember use and writes `live_ledger.json`, the
  take's per-call costs, which the live panel shows.

`tool/video/compose.py` then frames the phone on the left with the matching panel on the right, adds the
full-width cards, and writes `narration.srt`.

```bash
(cd app && FILM_OUT=$PWD/../OUT/rec flutter test test/demo_film_test.dart)                  # all scenes
(cd app && FILM_OUT=$PWD/../OUT/rec FILM_SCENES=live flutter test test/demo_film_test.dart)   # one scene
python3 tool/video/compose.py --rec OUT/rec --out OUT --spend "\$6.31 of \$10 spent"
```

The scenes are skipped unless `FILM_OUT` is set, so `tool/check.sh` is unaffected.

The voice-over is the narration column above, voiced by ElevenLabs ("Sarah", a calm, clear premade voice,
`eleven_multilingual_v2`). `tool/video/voice.py` makes one clip per row, passing the neighboring lines so
the delivery runs on, and caches each clip by its exact text: a rebuild only pays for lines that changed.
`compose.py --voice` lays each line in at its slot (never sped up past 12%) and evens the loudness to
-16 LUFS. The whole script is about 2,140 characters.

Karaoke captions: `tool/video/captions.py` gets each spoken word's timing from the voiced clips with
faster-whisper, run locally (`pip install faster-whisper`; the small `base.en` model downloads once). It
maps the timings onto the script's own words, so the captions read exactly as written, and writes an
`.ass` file. `compose.py --captions` burns it in. The picture shrinks to 1738x978, centered on navy, so the
captions get their own strip and never cover the phone's buttons or a panel's sources. Words are light
grey until spoken, then fill with gold.

```bash
python3 tool/video/voice.py --out OUT/voice                                   # needs ELEVENLABS_API_KEY
python3 tool/video/captions.py --voice OUT/voice                              # OUT/voice/captions.ass
python3 tool/video/compose.py --rec OUT/rec --out OUT --voice OUT/voice --captions OUT/voice/captions.ass
```
