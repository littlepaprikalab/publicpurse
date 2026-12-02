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
| **Impact** (30%) | Who benefits, how much does it matter, could people really use it, does it fit a problem statement? | 3,583 open notices are set aside for small businesses, and about 39,000 contracts for commercial building work alone were awarded in the last three years (the stakes). A "Why it's hard" card shows the problem with real notices: titles that read like codes, two in three with no place of work, deal-breakers buried in the text. A caption says it needs no account, works in any state and runs on a phone (could people really use it). Maria goes from a pile of notices to a go/no-go memo with dated next steps. It fits **both** problem statements (the guide asks for one): "Cheap enough to run on everything" (every open notice, read end to end) and "Beyond text" (it reads the PDF attachments and turns them into a brief and action items) | 0:00, 0:12, 0:41, 1:43, 1:54 |
| **Use of Meta AI tooling** (25%) | Creative? Beyond a basic integration? Anything that surprised them? | Volume: 10,229 of the 10,257 open notices read for $5.72. Search in plain English: Ember turns the words into filters, live, and code finds the matches. Native PDF reading. The prompt cache made visible: a follow-up question's cost next to the first one's. Reasoning effort set per job | 0:23, 0:52, 1:54, 2:27 |
| **Technical depth** (20%) | Is the engineering sound, refined, made with craft? | The safety net: every claim must quote the notice, code checks each quote twice (Python and Dart), and the red pencil draws only on words it found (a claim whose words aren't found says "Check this"; the video doesn't show one, see below). The funnel: every count, distance and ranking is computed in code; Ember reads and turns words into filters. Cost shown before and after each action | 0:41, 1:22 |
| **Demo** (25%) | Does it work, does it hold up live, is it cool to watch? | One continuous live take on a real notice with its real cost. Ember's red pencil. On-screen captions so it reads even with the sound off | 1:43, 2:27 |

**Ways to go past the bar:**
- **Fit both problem statements.** The guide asks whether it fits one of them; it fits both. Say which
  is which in a caption, once each.
- **Show the safety net, not a score:** a percentage of quotes found invites "what about the rest?". Show
  the mechanism instead: the red pencil draws only on the notice's own words, checked by code. An earlier
  cut also showed a real "Check this" (the Lowell snow-removal notice), but it was a false alarm: Ember
  read the job's size from the title, and the check searches only the notice text. A flag means "couldn't
  verify", not "wrong", so it was cut rather than presented as a caught mistake.
- **Make an API feature visible:** a follow-up answer showing a far lower cost than the first one, because
  of the prompt cache. Fill in the real numbers from your take.
- **Show headroom:** say that Ember read the open notices across the US and you still had $[left] of the $10.
- **Prove it's live:** keep the live segment as one continuous shot. If you speed up a wait, label it
  "2×" on screen.

## Shot list

The times add up to 2:55 (the rules allow up to 3:00; the slack between lines was trimmed so no pause runs past about two seconds). The narration is the voice-over script (about 470 words; voiced by ElevenLabs, it runs about 2:45). The live part is voiced as two lines, so the budget question is spoken as it's typed. It rounds
the numbers for the ear ("more than ten thousand"); the exact figures are on screen (sources below). Captions are short lines of on-screen text. They carry the criteria's own words, so
the narration doesn't have to. The "Rehearse" column opens that screen in the web build
(`flutter build web --no-web-resources-cdn`, then serve `app/build/web`).

| Time | On screen | Caption | Narration (draft) | Rehearse |
|---|---|---|---|---|
| 0:00–0:23 | Title card with the byline; the stakes card; then **Why it's hard**: real titles that read like codes, two in three notices with no place of work, and the deal-breakers buried in the text | "Public Purse · built Nov 23 – Dec 2, 2026 for the Muse Ember Hackathon", then "3,583 open federal notices are set aside for small businesses" and "~39,000 contracts for commercial building work awarded in 3 years (USAspending.gov, SAM.gov)", then "Why finding your share is hard" | "I built Public Purse to find federal contracts a small business can actually win. Over thirty-five hundred open notices are set aside for small businesses, but finding yours is hard. Titles read like codes. Two in three don't say where the work is. And the deal-breakers, a site visit, a clearance, bonding, are buried in long notices and PDFs." | |
| 0:23–0:41 | The pipeline log: the national read and the final rebuild (verbatim lines, with our labels dimmed), then the app on the **real snapshot**: Browse all (34 lines of work), then Where (the U.S. map) | "Cheap enough to run on everything: 10,229 notices read · $5.72", then "Cached by content: a refresh pays only for new or changed notices" | "So I had Muse Ember read them: more than ten thousand notices. It pulled out the key facts, each with an exact quote, for five dollars and seventy-two cents: under a tenth of a cent a notice. Reads are cached, so a refresh only pays for what's new." | `screen=browse&data=live`, `screen=where&data=live` |
| 0:41–1:03 | Real snapshot, Maria's profile (Washington, DC, 50 mi, four building trades). The bulletin's **25 notices worth your evening** → **Review the 25** (her good fits, easiest first) → back → search **"easy paving jobs, no clearance"**: a live Ember call turns it into filters (Construction and renovation, No clearance, Newcomer 4+), and code finds 36, closest first: the Beltsville job → back | "Maria's evening: the real notices worth it", "No account · any state · runs on her phone · her key stays on it" | "Meet Maria, an example business owner. She runs a small building-repair company in Washington, D.C. Out of more than ten thousand real notices, twenty-five fit her trades, her certifications and her calendar. She can also just ask: Ember turns 'easy paving jobs, no clearance' into filters, and code finds the matches, closest first." | |
| 1:03–1:22 | Construction and renovation → **Near you** (the map, Frederick to Quantico) → **Due when** → tap next week's bar (its 138 notices, soonest first) → back → **Across US** → **Best bets** → tap the Beltsville dot | | "Near her, construction jobs run from Frederick to Quantico. Deadlines come by the week; tap one, and there's every notice due that week. Then where the work is across the country. Best bets puts the easy wins with time to prepare in the top right, and the nearest is eleven miles away." | |
| 1:22–1:43 | The Beltsville parking lots notice. **At a glance**: due Dec 17, "17 days" circled, a small-business set-aside. **What Ember marked**: the red pencil under the place, in the notice's own words (zoomed). **Past awards like this**: 85 Maryland awards in three years. Then **Attachments**: its 4 PDFs, each "Ember reads it" | "Every mark is a quote, checked by code before it's drawn" | "She opens it: a parking-lot repair job in Beltsville, set aside for small businesses. Ember's red pencil marks the notice's own words, checked by code. Past awards show eighty-five similar Maryland contracts. But the notice itself is just a hundred and nine words; the details are in four PDFs." | |
| 1:43–1:54 | **Live.** Get bid brief: downloading 4 attachments, a "▶▶" chip, then the memo. The phone holds on it while a zoom pops out MAYBE, "Attend mandatory site visit; verify milling capacity before bidding" and the HIGH risk "Large asphalt milling scale vs $300K jobs" | "A go/no-go memo from a live Ember call" | "Next, a live call to Ember: the bid brief reads the notice and all four PDFs. It says Maybe: attend the mandatory site visit, and make sure she can handle this much paving." | |
| 1:54–2:07 | **Live, continued.** Findings, each quoting its PDF: the phone holds on the first, and a zoom pops out "Mandatory site visit December 7, 9am" with its quote, then it scrolls to the references and bonds; action items with dates; "This read cost 3¢" | "LIVE · real notice · real cost", the take's real per-call costs | "Every finding quotes the PDF it came from: the site visit on December seventh, two references, wage rules and bonds. Next steps come with dates, and the brief cost three cents." | |
| 2:07–2:27 | **Live, continued.** Ask Ember → "What's the catch?" is tapped as it's said; the answer ("Catch is strict proof, not size…") appears as the narration gives it, then scrolls through its quotes, each naming its PDF (the 1:54 line already says so) | | "Maria wants more details on the notice, so I ask Ember: what's the catch with this job? The PDFs ask for two recent, verifiable projects and bonds, and the lowest acceptable price wins. Being new to federal work won't count against her. Answers come only from the notice." | |
| 2:27–2:44 | **Live, continued.** "What's the budget for this job?" → "Not in the notice" (<1¢) → the officer draft (names and emails hidden) → Copy it | | "When I ask the budget, Ember says the notice doesn't say, and that answer cost a twentieth as much, thanks to the prompt cache. So it drafts a question for the contracting officer. Maria copies it into an email; the app never sends anything. All four calls cost about five cents." | |
| 2:44–2:55 | The end card: "The bid team a small business can't afford.", the line beneath it, the four proofs and the repo URL, held for the last 11 seconds | | "All of it cost me about eight of my ten dollars. Public Purse: the bid team a small business can't afford. The code is on GitHub." | |

**End card** (hold for 11 seconds; it's the last thing judges see before they score, so it follows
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
the live segment, the red pencil or the end card: they carry the Demo, Technical depth and Impact scores.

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

Everything from 0:41 to 2:44 is real: the SAM.gov snapshot (Nov 25), filmed from the app's real screens
(see "Building the video"). Maria is an example business owner: Maria's Build & Repair, placed in Washington, DC
(50 miles; construction and renovation, plumbing and electrical, HVAC, roofing and painting; small
business and WOSB). Of every city and line of work in the snapshot, DC's building trades have the most
open work a small business can bid on nearby (25 good fits; cleaning has at most 3 anywhere), so the
screens show the app narrowing a real pile down to a few. The phone-only path is the one it runs: any
build that isn't a browser reads attachments (`canFetchFiles => !kIsWeb` in `app/lib/state/app_state.dart`).

The Dec 1 take, on the Beltsville parking lots repair (USDA, 11 miles away, a total small-business
set-aside, due Dec 17): the notice is 109 words, and the details are in its four PDFs (3.2 MB: the
solicitation, statement of work, specifications and wage determination). The brief read all four and said
MAYBE ("Attend mandatory site visit; verify milling capacity before bidding"): a site visit on Dec 7,
347,979 square feet of paving against her largest job of $300K, bonds, wage rules, two recent references,
and no federal past performance rated neutral. "What's the catch?" was answered from the PDFs.
"What's the budget for this job?" isn't in the notice or its PDFs, so Ember said so and drafted a question
for the officer. Real costs: brief $0.0265, answers $0.0264 and $0.0012 (the prompt cache), draft
$0.0001; $0.054 in all. The film covers people's names and email addresses (the contracting officer and
USDA staff named in the PDFs) word by word. The opening's search is one more small live call (under 1¢).

## Numbers to say (and where they come from)

| Number | Source |
|---|---|
| 73,086 rows → 10,257 open notices, 34 lines of work | `app/assets/notices.json` (`counts`, `categories`), from the Nov 25 bulk CSV |
| About 39,000 contracts for commercial building work awarded in 3 years (39,159 since Nov 26, 2023, NAICS 236220, nationwide) | `awards.national["236220"].count` in `app/assets/notices.json`: USAspending.gov's count plus SAM.gov award notices it doesn't have, without duplicates (`backend/awards.py`) |
| 6,614 of 10,257 open notices give only the contracting office's city ("2 in 3") | `place_source == "office"` in `app/assets/notices.json` (the national log of Nov 26 counted the same 6,614) |
| The example titles and the set-aside code on the "Why it's hard" card | real notices in `app/assets/notices.json` ("BHC PHIII", Fort Myer, VA; "Y--NAMA 326209 East Potomac Seawall Design Build", Washington, DC) |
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
- Real building-trades notices near DC still open on Dec 2 (from the Nov 25 snapshot; check each one before recording):
  - "Parking Lots Repair, National Agricultural Library and Beltsville Agricultural Research Center West"
    (USDA, Beltsville, MD, due Dec 17, newcomer score 4, a total small-business set-aside). Its notice text
    is 109 words, so the four PDFs carry the details: a good test of reading PDFs. The film uses it.
  - "Automatic Door Operator (ADO) Inspection and Maintenance Program" (Senate office buildings,
    Washington, DC, due Dec 21, newcomer score 4, no set-aside).
- The "notice doesn't say" moment has to be live: no saved demo answer shows it. While rehearsing, find
  a question your chosen notice really doesn't answer (for example, "Is there parking for my crew at
  night?"; for the Beltsville notice, "What's the budget for this job?"), then ask that one in the take.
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

- **Every scene** runs on the real SAM.gov snapshot with Maria's made-up profile. Only the live scene
  calls Ember.
- **The live scene** makes real calls: the Beltsville notice, its four SAM.gov attachments, and Muse Ember
  with the key in `MODEL_API_KEY`. The key is read only there; it is never written, logged or shown. The
  waits for Ember are skipped off camera and marked on screen with a "▶▶ N s later" chip, so the cut is
  never hidden. People's names and email addresses are covered word by word, so the rest of an answer
  stays readable. Each run costs about $0.05 of real Ember use (the PDFs are 3.2 MB) and writes
  `live_ledger.json`, the take's per-call costs, which the live panel shows. The take is longer than its
  slot; `compose.py` uses its first 61 seconds.

`tool/video/compose.py` then frames the phone on the left with the matching panel on the right, adds the
full-width cards, and writes `narration.srt`. Shots dissolve into each other over half a second instead of
cutting, and each "▶▶" skip inside a filmed scene (the film logs them in `NAME.skips.json`) dissolves over
0.3 s. Neither moves anything in time: the outgoing shot runs on under the incoming one. Where the narration names
something the take scrolls past, `REMAPS` in `compose.py` holds the phone on it (the brief's verdict, its
first finding) and skips the same seconds of scrolling later, so the rest of the take keeps its timing.

```bash
(cd app && FILM_OUT=$PWD/../OUT/rec flutter test test/demo_film_test.dart)                  # all scenes
(cd app && FILM_OUT=$PWD/../OUT/rec FILM_SCENES=live flutter test test/demo_film_test.dart)   # one scene
python3 tool/video/compose.py --rec OUT/rec --out OUT --spend "about \$8.28 of \$10 spent"
```

The scenes are skipped unless `FILM_OUT` is set, so `tool/check.sh` is unaffected.

The voice-over is the narration column above, voiced by ElevenLabs ("Sarah", a calm, clear premade voice,
`eleven_multilingual_v2`). `tool/video/voice.py` makes one clip per row, passing the neighboring lines so
the delivery runs on, and caches each clip by its exact text: a rebuild only pays for lines that changed.
`compose.py --voice` lays each line in at its slot (never sped up past 12%) and evens the loudness to
-16 LUFS. ElevenLabs clips can end in a pop in their last few milliseconds, so `voice.py` notes where each
voice stops and `compose.py` cuts there, with a short fade in and out. The whole script is about 2,500 characters.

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
