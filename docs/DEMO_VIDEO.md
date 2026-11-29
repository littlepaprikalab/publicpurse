# Demo video plan (3 minutes)

The video is one of the four things we submit, and it's worth 25% of the score on its own. Judges also
use it for Impact (30%), Use of Meta AI tooling (25%) and Technical depth (20%). So in 3:00 it has to
show four things: who this helps, the scale only Ember makes affordable, the decision the app helps make
(not a dashboard: the rules list "any project where a dashboard is the main feature" as one to avoid),
and why its answers can be trusted.

**Rules for the video:** at most 3 minutes, at a link judges can open. Show only work from the build
window. Everything here qualifies, so say so once, on the opening card.

## Shot list

The times add up to 3:00. Each narration line is a draft, about 150 words a minute. Put the narration
in your own words, but keep the numbers exactly as given (sources are below). The "Rehearse" column
opens that screen in the web build (`flutter build web --no-web-resources-cdn`, then serve `app/build/web`).

| Time | On screen | Narration (draft) | Rehearse |
|---|---|---|---|
| 0:00–0:12 | Title card: "Public Purse · built Nov 23 – Dec 2, 2026 for the Muse Ember Hackathon". Then the SAM.gov bulk CSV scrolling in a terminal or spreadsheet | "Thousands of federal contracts are open right now. For a small business that's never won one, what decides whether you can bid, like a mandatory site visit, a clearance or a set-aside, is buried in long notices and PDFs." | |
| 0:12–0:40 | Terminal: `python pipeline.py build --csv … --national --dry-run` (free; prints the cost estimate). Then the app on the **real snapshot**: Browse all (34 lines of work), then Where (the U.S. tile map) | "So I had Muse Ember read all of them. On November 25, SAM.gov's bulk file had 73,086 rows, and they came down to 10,257 open notices. Ember read every one: the key fields, a plain summary and an exact quote for each claim. Total: $5.72, less than a tenth of a cent a notice. Then code sorts them into 34 lines of work and maps them." | `screen=browse&data=live`, `screen=where&data=live` |
| 0:40–1:05 | Settings → Data → Made-up demo. Explore: "15 notices worth your evening" with the red circle. Tap Custodial → Best bets chart, the sweet spot, "start with these 3" | "Meet Maria. She runs a small cleaning company in San Antonio. This part uses labeled made-up notices, so it works without a key. Her bulletin says 15 notices are worth her evening. The chart puts jobs that are easy to win and still have time to prepare in the top right. Code does every count and ranking; Ember only reads." | `screen=explore&data=demo`, `screen=category&cat=Custodial&data=demo` |
| 1:05–1:35 | "See all 11 in the sweet spot" → "Nightly cleaning of a 42,000 sq ft federal office". Hold on **What Ember marked**: the red pencil circles "attendance is mandatory", with the margin note "This is the catch. Book Dec 3 today." Scroll to **Past awards like this**: similar work running nearby | "She opens a 42,000-square-foot federal office. Ember's red pencil marks the catch: the site visit is mandatory. Every mark uses the notice's own words, and the app checks each quote against the text before drawing it. Below that are past awards like it (with real data they come from USAspending.gov), including a company already doing similar work a mile away." | `screen=notice&id=demo-01&data=demo` |
| 1:35–1:55 | Get bid brief: the MAYBE stamp, findings with quotes, three dated action items | "The bid brief is a go/no-go memo. Here it's Maybe: check references and insurance first. Every finding has its quote, and she gets three dated next steps, starting with the site visit on December 3." | `screen=brief&id=demo-01&data=demo` |
| 1:55–2:30 | **Live, real data.** Settings → Data → Real snapshot (key already saved, off camera). Open a real cleaning notice (candidates below). The button shows the estimated price before the tap; tap it, then hold on the real cost. Ask Ember a question the notice doesn't answer → "The notice doesn't say" + a draft question for the contracting officer | "Now live, on a real notice. On a phone, the brief also reads the notice's PDF attachments. This one cost [X] cents, and the app shows it before and after. When Maria asks something the notice doesn't answer, Ember says so instead of guessing, and drafts a question for the contracting officer." | |
| 2:30–2:50 | Quick cuts: the quote under a finding; `tool/check.sh` passing; Settings → Spend | "Across the national run, 26,770 of Ember's quotes matched the source word for word. 757 claims had a quote that didn't, so the app marks them 'Check this' instead. Every call sets its own reasoning effort, minimal for sorting and low for reading, returns JSON, and follow-up questions reuse Ember's prompt cache." | `screen=settings&data=demo` |
| 2:50–3:00 | Settings → Look → Fun; the same notice in the Fun skin. End card: total Ember spend "$[Y] of $10", the repo URL, "You decide, price and submit." | "Same app, second skin. Everything you've seen cost [Y] dollars of the ten. Public Purse: find your share of federal work." | `screen=notice&id=demo-01&skin=fun&data=demo` |

If a take runs long, cut in this order: the Fun flip, the past-awards line, then the Where map. Never cut
the live segment or the quote check: they carry the Demo and Technical depth scores.

## Numbers to say (and where they come from)

| Number | Source |
|---|---|
| 73,086 rows → 10,257 open notices, 34 lines of work | `app/assets/notices.json` (`counts`, `categories`), from the Nov 25 bulk CSV |
| 10,229 read by Ember for $5.72 (16 declined by Ember's content filter, 12 had no text) | README → Spend |
| 26,770 quotes verified; 757 claims marked "Check this" | counted from `app/assets/notices.json` (`evidence`, `unverified`) on Nov 29 |
| A brief: under 1¢ for most notices (a 3.4 MB PDF: 0.6¢), at most about 10¢ | README → How Ember is used |
| Total spend | read it off the Usage page when you take the proof-of-usage screenshot, not from the ledger: the ledger uses assumed list prices |

Say the snapshot's numbers ("10,257 open on Nov 25") rather than reading counts off the screen. The real
snapshot counts down as deadlines pass (Where showed 8,293 still open on Nov 29), but the demo data stays
fixed at Nov 25.

## Before recording

- **Check the Usage page first** (Nov 23 – Dec 2, Muse Ember). The ledger says about $3.75 is left. Recording
  the live segment a few times costs cents, but going over $10 disqualifies the entry.
- **Record on an Android phone if you can.** Only phones read SAM.gov attachments, because the web build
  can't reach SAM.gov from a browser. If you only have the web build, record it in a phone-sized window,
  drop the "reads the PDF attachments" line, and pick a real notice with a long description.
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

- Upload the video somewhere judges can open without signing in (YouTube unlisted, Loom, or similar). Then
  open the link in a private window to check.
- Put the same facts in the project description: built Nov 23 – Dec 2, $5.72 to read 10,257 notices, the
  quote check, and the total spend that the Usage screenshot shows.
