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
  5. Ember: one summary per category (one-liner, themes)          ← to build (M1)
  6. write data/notices.json (+ ledger with the exact spend)
        │
        ▼  bundled into the app as assets/notices.json for the demo; optionally a URL set in Settings
        │
Flutter app (no server)
  - computes every view from notices.json: counts, shelves, sweet spot, distances, week bins, tile map
  - Ember on user actions only: search → filters, Get bid brief, Ask Ember, officer question
  - optional SAM.gov API key: fetches the full description and up to 4 attachments at brief / ask time
  - keys in flutter_secure_storage; profile, saved notices, ask history, spend ledger in local storage
```

## Data contract: `notices.json`

```json
{
  "generated_at": "2026-11-25T08:00:00+00:00",
  "source": "SAM.gov Contract Opportunities, 2,271 open notices",
  "cost_usd": 0.84,
  "counts": {"rows": 70000, "open": 2271, "enriched": 400},
  "categories": [{"name": "Custodial", "group": "Building services", "one_liner": "Mostly nightly office cleaning; 14 close this week", "themes": [["Office and building cleaning", 52]]}],
  "notices": [{
    "id": "SAM notice id",
    "title": "S--JANITORIAL SVCS FED OFC BLDG SAN ANTONIO",
    "summary": "Nightly cleaning of a 42,000 sq ft federal office",
    "category": "Custodial",
    "agency": "…", "notice_type": "Solicitation", "set_aside": "Women-owned small business (WOSB)",
    "naics": "561720", "city": "San Antonio", "state": "TX",
    "posted": "2026-11-18", "due": "2026-12-12", "sam_url": "https://sam.gov/opp/…/view",
    "enriched": true,
    "work_type": "service", "scale": "42,000 sq ft, 1 site, 12 months",
    "needs_clearance": false, "barriers": ["Mandatory site visit"], "newcomer_friendly": 4,
    "description": "full text when available (needed for quote checks and Ember's markup)",
    "evidence": [{"field": "scale", "quote": "approximately 42,000 square feet"}],
    "unverified": ["city"]
  }]
}
```

The prototype writes everything except `categories[]` and `description`. Adding them is part of M1.
`assets/sample_notices.json` (12 made-up notices, `"demo": true`) uses the same shape; demo dates shift
forward so they never go stale.

## What code computes

| View | Rule (tune in code, keep it explainable) |
|---|---|
| Good fits for you (the "7") | category in profile AND within radius AND set-aside is open or one you hold AND days left ≥ 7 |
| Newcomer-friendly shelf | `newcomer_friendly ≥ 4` and no clearance |
| Due within 14 days | `due − today ≤ 14` |
| Sweet spot | x = days left (cap 50), y = newcomer score, dot size = scale bucket; sweet spot = days ≥ 14 and score ≥ 4 |
| Top 3 picks | in the sweet spot, sorted by score, then distance, then days left |
| Near you | distance from the profile city to the notice city, using an offline Census gazetteer lookup (city, state → lat/long) |
| Due when | count by week from today; week 1 is "too soon to prep" |
| Across US / Where | count by state, 5 bins (under 10, 10–24, 25–49, 50–79, 80+) |
| Weekly change | this snapshot vs. the one 7 days earlier, per category |
| Alerts | diff today's snapshot against the last one the app saw: new matches; same id with a later modified date = amended |
| Spend | sum of `usage` from each Ember reply × list prices |

## Ember calls

| Call | Code | Prompt | Output |
|---|---|---|---|
| Sort titles | `pipeline.py sort_titles` | `SORT_SYSTEM` | `{"labels":[{"i":0,"category":"…"}]}` |
| Enrich | `pipeline.py enrich` | `ENRICH_SYSTEM` | fields + `evidence[]` |
| Category summary | to build | see BUILD_PLAN M1 | `{"one_liner","themes":[[name,count]]}`; counts filled in by code |
| Search → filters | `query_service.dart` | `kQuerySystem` | filter JSON; keyword fallback if Ember fails |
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
