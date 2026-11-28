# Architecture

**Ember reads, code counts.** Ember turns notice text into fields, summaries and answers. Code does all
counting, ranking, charting and checking.

```
SAM.gov bulk CSV (nightly, public, ~210 MB)
        │
        ▼
backend/pipeline.py  (runs on a laptop)
  1. code:  keep open notices, filter by state; dates, NAICS, set-aside, agency, type come from the CSV
  2. Ember: sort titles into ~40 plain-English categories (batches of 100, cached by hash)
  3. Ember: enrich a chosen slice (summary, scale, city, barriers, clearance, newcomer score, quotes)
  4. code:  verify every quote against the notice text; drop the ones that aren't there
  5. Ember: one summary per category (one-liner, themes; code counts)
  6. code:  past awards (--awards, or the `awards` subcommand): for each trade (NAICS) and state the notices
            have, plus each trade nationwide, USAspending.gov contract awards (public, no key) and the CSV's
            own SAM.gov award notices; ranges and possible incumbents computed in code, no Ember
  7. write data/notices.json (+ ledger with the exact spend)
        │
        ▼  bundled into the app as assets/notices.json for the demo; optionally a URL set in Settings
        │
Flutter app (no server)
  - computes every view from notices.json: counts, shelves, sweet spot, distances, week bins, tile map
  - Ember on user actions only: search → filters, Get bid brief, Ask Ember, officer question
  - attachments at brief or ask time: every public file from SAM.gov's own listing, up to 60 MB in all, no key
    (phones only; browsers are blocked by CORS), with the official API and the user's SAM.gov key as the
    fallback. PDFs and text only (Word/Excel aren't downloaded and don't count). 119 of 120 sampled notices
    (Nov 27) had less than 60 MB; most have under 2 MB. When a notice has more, code ranks the files by name
    (`fileRank` in `sam_client.dart`): what the work is first (statement of work, specs, floor plans, bid
    schedules), then the solicitation, amendments, Q&A and unrecognized names, and last wage determinations,
    clauses, forms and drawings; newest first within each. Ember gets them in that order.
    - Downloads: four at a time from one shared byte budget (11 PDFs: 4.6 s one at a time, 1.4 s four at a
      time). A file counts as stalled after 30 s with no bytes, and after two stalls the files not yet started
      are marked failed instead of waited for. The key route turns Word/Excel/ZIP files away from their headers
      and makes at most 10 file requests (its daily limit is low). Downloaded once per notice per session and
      shared by Brief and Ask; Cancel stops the wait at once and the download finishes in the background for
      next time. Files are kept for the last 3 notices and no more than 60 MB in all; letting a notice go
      stops its download, and stale files are dropped on the next fetch.
    - The Ember request streams: `EmberClient` writes each `EmberFile` as base64 a slice at a time with an
      exact Content-Length, so only the raw bytes are held (no 80 MB base64 or JSON strings) and the screen
      keeps drawing. A request with more than 8 MB of files isn't retried on its own; canceled or timed out
      while still uploading, the upload stops (nothing billed); once fully sent, it finishes and its usage is
      metered.
    - Ember's context window and request limit are not measured. If Ember refuses the files (a 4xx other than a
      bad key, rate limit or safety filter, or a dropped connection), Brief and Ask try again with the best
      PDFs that fit in 6 MB, then with the text only. The refusal is remembered for the notice, so later
      questions don't resend what was refused; the brief, the answer and the file list say what Ember got.
    - Ask sends the same files as the brief: the notice and files first and the question last, so follow-ups
      hit the prompt cache (measured: $0.0058 first question, $0.0006 the next). Brief and Ask use different
      prompts, so each pays for the files once. At 60 MB (~1M tokens) a brief or a first question costs about
      10¢ and a follow-up about 0.4¢; every question uploads the files again (~80 MB at 60 MB). Before the
      files are known, the brief button and the Ask price show the most it could cost ("up to 10¢"), then an
      estimate from the listing; a question counts as cached only within 5 minutes of the last.
    - Quotes are checked against the text that was sent (the first 60,000 characters), not text past the cut.
  - the Notice screen lists the notice's files when it opens: SAM.gov's public listing only (names and sizes;
    no key, no download, no Ember), once per notice per session. Each row says whether Ember reads it or why not
    (Word/Excel, over 60 MB or past 60 MB in all, wouldn't download, too much for Ember at once), by the same rule the download
    follows (`SamPublic.plan`), and opens the file from SAM.gov. Brief and Ask reuse the listing (even one still
    loading), and once it's known the brief's price is estimated from the listed PDF sizes. The listing and the
    downloads expire together after 30 minutes (amendments add files); lists are kept for the last 40 notices.
    Listed sizes can be missing or wrong, so the 60 MB budget is enforced on the bytes as they stream in.
    If every chosen file fails to download (offline), the result isn't kept and the key route is tried.
    A listing arriving ticks `AppState.fileListings`, not `notifyListeners`, so screens below don't rebuild.
    Not on web (CORS) or for made-up demo notices
  - keys in flutter_secure_storage; profile, saved notices, ask history, spend ledger in local storage
```

## Data contract: `notices.json`

```json
{
  "generated_at": "2026-11-25T23:30:00+00:00",
  "data_date": "2026-11-25",
  "edition": {"state": "TX", "name": "Texas"},
  "source": "SAM.gov Contract Opportunities, 10,226 open solicitations",
  "cost_usd": 0.23,
  "counts": {"rows": 73086, "open": 10226, "home": 163, "enriched": 160, "placed": 161},
  "week_ago_date": "2026-11-18",
  "national": {"total": 10257, "place_stated": 9760},
  "categories": [{"name": "Custodial", "group": "Building services", "open": 9, "week_ago": 8, "naics": "561720",
                  "one_liner": "Cleaning and facilities support for government sites",
                  "themes": [["Janitorial services", 5]], "national": 63, "states": {"TX": 9, "VT": 2}}],
  "notices": [{
    "id": "s-1a2b3c4d5e6f (stable across amendments)",
    "notice_id": "latest SAM.gov NoticeId", "sol_number": "W9126G27Q0011",
    "title": "S--JANITORIAL SVCS FED OFC BLDG SAN ANTONIO",
    "summary": "Nightly cleaning of a 42,000 sq ft federal office",
    "category": "Custodial",
    "agency": "…", "notice_type": "Solicitation", "set_aside": "Women-owned small business (WOSB)",
    "naics": "561720", "city": "San Antonio", "state": "TX", "lat": 29.46, "lon": -98.52,
    "place_note": "office (only when the notice named no place and this is the contracting office)",
    "place_source": "sam | ember (read from the text, city quote verified) | office",
    "posted": "2026-11-18 (latest version)", "first_posted": "2026-11-10", "amended": true,
    "due": "2026-12-12", "sam_url": "https://sam.gov/opp/…/view",
    "contact_name": "…", "contact_email": "…",
    "enriched": true, "work_type": "service",
    "scale": "42,000 sq ft, 1 site, 12 months", "value": "$250,000 per year", "value_usd": 250000,
    "needs_clearance": false, "barriers": ["Mandatory site visit"], "newcomer_friendly": 4,
    "site_visit": "2026-12-03", "questions_due": "2026-12-01",
    "description": "the first 6,000 characters: exactly the text Ember read, so the app can re-check quotes",
    "evidence": [{"field": "scale", "quote": "approximately 42,000 square feet"}],
    "unverified": ["city"]
  }]
}
```

What the real file taught us (Nov 25 CSV, 73,086 rows):
- **Amendments are new rows** with a new NoticeId under the same Sol#, and old versions stay Active. The
  pipeline groups by agency + Sol#, keeps the latest version, drops the group if the latest is an award,
  and gives it a stable `id`. Without this, counts were inflated about 2x.
- Only biddable types count as open (no Award Notice, Justification, surplus sales). A notice with no deadline
  counts only if posted in the last 60 days.
- Two thirds of open notices name no place of performance. Such a notice is shown at its contracting
  office's city, marked `place_note: "office"` (never used for distance or a possible incumbent), unless the
  notice itself names the place with a verified quote (`place_source: "ember"`). Ember's reading of a place
  without a verified quote is never shown. The all-states edition applies this in every state, so each state's
  tile counts exactly the notices it lists; `national.place_stated` is the sum of the tiles.
- Work abroad (PopCountry not USA, or an ISO region code such as "DE-RP" or "GA-1", which cut to two
  letters read as Delaware and Georgia) keeps its city and gets `country` ("DEU"): never a U.S. state, ZIP,
  office place or past awards. Territories come as USA and keep their code. 236 notices on Nov 25.
- Ember's city fills a blank SAM city, or names the place for a notice SAM leaves blank, only with a
  verified quote and a U.S. state (`place_source: "ember"`). Ember is never told an office's city is the
  place of work: the prompt sends `place: null` and `contracting_office_city`.
- Ember's state is checked against its own city quote (`check_quoted_place`). When the quote writes the city
  with a state ("JANITORIAL SERVICES, NEGAUNEE, MI", "BREMERTON, WA 98314") and Ember said another (Negaunee,
  NY: no such place, so never on the map): with no place from SAM.gov the quote's state wins; when SAM.gov gave
  the state, its state stays and Ember's city goes with its quote (a contractor's facility or ship-to address in
  another state isn't the place of work). The city must appear as a whole word; a two-letter code counts only in
  capitals after a comma or before a ZIP, and a code or name must end the phrase ("Hines VA Medical Center" is
  Veterans Affairs; "Arlington, Washington Boulevard" is a street). Quotes that name two states, or one that
  agrees with Ember, change nothing. Ember's state written out in full becomes its code (it was cut to two
  letters: "Maryland" became MA); the enrich cache keeps cleaned fields, so this reaches new reads only.
  Nov 25 snapshot: 5 of 444 Ember places corrected (26 ms for all 10,257 notices).
- Past awards are looked up for each (trade, state) the notices have, zero results included. A state with no
  entry was never looked up (a territory, a short code), and the app says so rather than "0 awards".
- Counts are as of the data date. The app takes out notices that have closed since (`Snapshot.recountAsOf`,
  redone when the day changes, also with the app left open), so counts, state tiles and lists agree on a
  later day. The week change stays the data date's against 7 days before it.
- The app loads the file as bytes and decodes and parses it in a background isolate (`parseSnapshotBytes`);
  `rootBundle.loadString` would keep the decoded 37 MB for good. Pull to refresh re-reads only a link.
- `value`, `site_visit` and `questions_due` are kept only when their quote checks out.
- `categories[].one_liner` is Ember's words with no numbers; theme counts and every other number are code.
- `week_ago` comes from `data/history/` when a snapshot from 7 days earlier exists, else it's rebuilt
  from the CSV (rows posted by then and still open then).
- `awards` (optional): `by_state["561720|TX"]` and `national["561720"]`, each `{count, per_year: [p25, median, p75]
  | null, per_year_n, months_median, recent: [...], partial?}` (nationwide has no `recent`). Keyed by each
  notice's own state, so any edition works. A notice may carry `incumbent`: a running contract that may be
  the one it replaces. A broken `awards` block only loses the awards.

### Past awards (`backend/awards.py`)
- USAspending `POST /api/v2/search/spending_by_award/` and `/spending_by_award_count/` (verified Nov 26, 2026:
  no key, CORS open). Contracts only (types A–D), place of performance = the state (or the US), last 3 years,
  the 200 most recent plus the full count. NAICS filters take 2, 4 or 6 digits: a 5-digit code uses its
  4-digit parent; 3-digit codes are skipped. Only U.S. states are looked up (a foreign place of work has
  none). Lookups are cached in `data/awards_cache.json` by trade and state, reused for a week, and dropped
  after 30 days unrefreshed, so a daily run refetches nothing new and the file doesn't grow forever.
  After 5 failed lookups in a row the run stops calling USAspending and uses what's cached (marked partial).
  The Texas file needs 91 + 91 lookups, about 4 minutes the first time and seconds after; the national edition
  (2,327 trade+state pairs and 515 codes in the Nov 25 CSV) about 50 minutes the first time, then about
  4 minutes from the cache (285 possible incumbents).
  `build --awards` writes the Ember-built notices.json first, so a slow or offline USAspending never holds
  back (or loses) the paid part.
- "Award Amount" is what's been paid so far (0 for a new order); "Base and All Options Value" is the full
  value with options when reported. A year's worth = the full value (else paid so far) × 12 / months; under
  3 months says little and is left out. Ranges need 3+ awards; too few in a state falls back to nationwide.
- SAM.gov award notices fill USAspending's lag (defense awards appear ~90 days late). They count only in
  their place of work's state (never the office's), are matched to USAspending by award number, and only
  ones newer than the oldest record fetched are added, so nothing counts twice. "Multiple" awards are skipped.
  Most award notices (10,582 of 11,506 in the Nov 25 CSV) name no place of work, so in practice they fill
  the nationwide numbers more than a state's.
- Possible incumbent: same department (for Defense, the same sub-agency: Army ~ Army, since all of Defense
  matches too much), within 30 miles (award zip → Census ZCTA), a 6+ month contract still running or ended
  in the last 90 days, and its description shares two work words with the notice's own title (not Ember's
  summary), or one trade word like "janitorial" ~ "custodial"; the notice's city name doesn't count. On the
  Nov 25 Texas file: 11 of 162. It's a lead, so the app shows the contract's own description and a link, and
  says "ended" when the contract has.

`assets/sample_notices.json` is made-up demo data from `backend/make_demo.py` (every notice `"demo": true`),
in the same shape. Demo mode runs frozen on its data date (Nov 25, 2026), so the made-up text, its fields
and the saved Ember answers in `assets/demo_answers.json` always agree. Real data counts from the real day
and warns when it's more than 2 days old.

## What code computes

| View | Rule (tune in code, keep it explainable) |
|---|---|
| Good fits for you (the "7") | category in profile AND within radius of the **place of work** (a contracting office's city doesn't count) AND set-aside is open or one you hold AND days left ≥ 7 (or no deadline yet) |
| Nothing fits | the single change that adds the most fits: a bigger radius, or a line of work in the same group as yours |
| Newcomer-friendly shelf | `newcomer_friendly ≥ 4` and no clearance |
| Due within 14 days | `due − today ≤ 14` |
| Sweet spot | x = days left (cap 50), y = newcomer score, dot size = scale bucket; sweet spot = days ≥ 14 and score ≥ 4 |
| Top 3 picks | in the sweet spot, sorted by score, then distance, then days left |
| Near you | distance from the profile city to the notice city, using an offline Census gazetteer lookup (city, state → lat/long) for every U.S. place (`assets/places.json`, about 32,150 entries, 1.1 MB, parsed off the UI thread alongside the data). Strict: a city counts only with its state, picked from the suggestions or typed with it ("Dayton, OH", "Dayton Ohio"); a name alone is never filled in, even in the data's state or when only one state has it, and the app asks for the state ("Springfield" is in 22 states; "Kalamazoo" needs its state: pick "Kalamazoo, MI"). Any common way of writing the state works ("Dayton, OH", "Dayton, Ohio", "Dayton Ohio", "Washington, D.C.", "…, USA"); accents and apostrophes fold ("Canon City" = "Cañon City", "OFallon" = "O'Fallon"); a Census name with another in parentheses keeps both ("Paso Robles"), and Boise and Barrow are aliases; Puerto Rico counts as a state. Set up's Finish waits for the city and stays put with the note (scrolled into view, focused, read out) whenever a typed city isn't on the map: a known name without its state, or a name the list doesn't have (pick the nearest listed town, or leave the city blank). A city with no position would fail every radius check, so it never saves. A saved city with its state but no position is placed once the table loads. Prompts to Ember carry the location only when it's on the map, plus the distance to the notice computed by code. Consolidated city-counties keep the city's name (Nashville, Louisville, Indianapolis, Honolulu, Lexington, Athens, Augusta) |
| Explore: your area | the line under the lead count is the business's city and radius (the profile, same as Set up); changing it saves and good fits recount from it |
| Search: where | only the where bar: a city with its state (picked from the national city table) and 25 / 50 / 100 mi or any distance. The search box reads the work only (what, clearance, newcomer, deadline): no city, state or "near me" is read from the words, by keywords or by Ember (its prompt says to ignore places, and code drops any it names). The bar starts at the business's city, any distance, closest first by 25 / 50 / 100 / 200 mi bands. Within a radius: place of work only (an office's city doesn't count), sorted by best fit, with counts and one-tap links for those farther out and those that don't say where. Near you's "Around <city>" uses the same picker |
| Due when | count by week from today; week 1 is "too soon to prep". Each bar's notices are the list its tap opens, soonest first |
| Across US / Where | count by state, 5 bins (under 10, 10–24, 25–49, 50–79, 80+) when the busiest state has 80+; smaller data gets proportional bins so differences still show, and the legend prints the real ranges. Where the data holds a state's notices (every state in an all-states file, the edition's own state in a state edition), its count is computed from those notices (`stateCounts`), so a tile or bar and the list it opens always agree; other states keep the file's count and a tap says it's a count only. A state's list: easiest to win first, then closest |
| Weekly change | this snapshot vs. the one 7 days earlier, per category |
| Past awards like this | from the pipeline's `awards` block: count in the notice's state since the start date, middle half and median of a year's worth (state, else nationwide), typical length, 5 most recent with links; never a suggested price |
| Possible incumbent (Notice, Brief risk) | the notice's `incumbent` (rule above), shown as "similar work running nearby" |
| Alerts | diff today's snapshot against the last one the app saw: new matches; same id with a later modified date = amended |
| Spend | sum of `usage` from each Ember reply × list prices |

## Ember calls

| Call | Code | Prompt | Output |
|---|---|---|---|
| Sort titles | `pipeline.py sort_titles` | `SORT_SYSTEM` | `{"labels":[{"i":0,"category":"…"}]}` |
| Enrich | `pipeline.py enrich` | `ENRICH_SYSTEM` | fields + `evidence[]` |
| Category summary | `pipeline.py summarize_categories` | `SUMMARY_SYSTEM` | `{"one_liner","themes":[{name, items:[i]}]}`; code counts the items |
| Search → filters | `query_service.dart` | `kQuerySystem` | filter JSON about the work (never a place); keyword fallback if Ember fails |
| Bid brief | `brief_service.dart` | `kBriefSystem` | verdict, items with quotes, risks, next steps |
| Ask Ember | to build | `docs/ASK_EMBER.md` | status, answer, quotes, follow-ups |
| Officer question | to build | "Draft 2–3 polite sentences asking the contracting officer: {question}. Cite the section if known." | text |

All calls go through `EmberClient` (`ember_client.dart`, `ember.py`): OpenAI-compatible chat completions,
JSON output (or `extractJson` from the text), and usage → cost. If the API differs from the assumption,
change only these two files.

**Quote checks** normalize whitespace, case and curly quotes, then require the quote to appear in the
text that was sent. Quotes from PDFs can't be checked on the phone. Show those as "From the attachment;
check it" rather than as verified.

## Storage on the device

| What | Where |
|---|---|
| Meta Model API key, SAM.gov key | `flutter_secure_storage` |
| Profile, skin choice, saved notices, ask history, ledger, last snapshot id | `shared_preferences` (or a small JSON file) |
| Cached briefs and answers | JSON file keyed by notice id + content hash |

## Platforms

Android and iOS first. Web is useful for judges, but `api.meta.ai` and `api.sam.gov` may block browser
calls (CORS). If they do, web runs in demo mode only and says so.

## Security notes

Putting the API key on the device was a deliberate choice for the hackathon: there's no server, and each
user brings their own key. Don't ship a build with a key in it. If this goes beyond the hackathon, move
Ember calls behind a small proxy.
