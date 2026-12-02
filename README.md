# Public Purse

**Find your share of federal work.**

Public Purse helps a small business find federal contracts it can actually win. Muse Ember reads open
SAM.gov notices overnight. The app shows the handful worth your evening, marks up the fine print that
decides whether you can bid, writes a go/no-go brief, and answers follow-up questions — each backed by
quotes from the notice that the app checks itself.

Built for the Muse Ember Hackathon (Cerebral Valley), November to December 2026. Everything in this
repository was built during the hackathon's build window (Nov 23 – Dec 2, 2026); the first commit is
Nov 25.

Public Purse is an independent tool, not affiliated with SAM.gov or any government agency.
Not legal or pricing advice: you decide, price and submit.

## Try it

```bash
cd app
flutter pub get
flutter run                                   # Android/iOS device or emulator
flutter build web --no-web-resources-cdn      # web; works offline once loaded
```

No key needed. The app opens on clearly labeled **made-up demo data** (72 notices around San Antonio)
with saved Ember briefs and answers, so the whole flow works offline. One tap on Explore (or Settings →
Data) switches to the **real national snapshot** from SAM.gov: all 10,257 open notices across the US on
Nov 25, 2026, read by Ember (10,229 of them; 16 were declined by its content filter and 12 had no text: fields,
a plain summary and quotes checked against the text). Paste a Meta
Model API key in Settings → Keys to run live briefs and questions; the key stays in the device's secure
storage and is sent only to `api.meta.ai`. On phones, briefs also read a notice's attachments from SAM.gov's
public listing, no SAM.gov key needed (a key is the backup), and Ask Ember answers from them too: the files
are downloaded once per notice and reused, and follow-up questions hit Ember's prompt cache.

Each notice also shows **past awards like it**: how many contracts with the same industry code were
awarded in that state in the last 3 years, the middle half of what they were worth per year, the most
recent winners with links, and, when one turns up, a contract for similar work running nearby that this
notice may replace. That comes from USAspending.gov and SAM.gov award notices (public, no key, no Ember),
looked up for each notice's own state, so it works the same for any state. Facts, not a price.

The demo persona is Maria's Clean Co., a women-owned custodial business in San Antonio (editable in Set up).

## How Ember is used

**Ember reads, code counts.** Ember turns notice text into fields, summaries and answers; code does every
count, rank, distance, chart and match.

| Ember's job | When | Effort | Cost |
|---|---|---|---|
| Sort titles into 34 plain-English lines of work | pipeline, 100 per call | minimal | ~$0.001 per 100 |
| Read a notice: summary, size, value, place, barriers, site visit, newcomer score, with quotes | pipeline | low | ~$0.0006 each |
| Category one-liner and themes (Ember lists which notices fit each theme; code counts them) | pipeline | low | tiny |
| Turn a search into filters (keywords without a key) | on search | minimal | under 0.1¢ |
| Bid brief: BID / MAYBE / PASS, quoted findings, risks, dated moves, with the notice's SAM.gov attachments (up to 60 MB, most useful first) | on "Get bid brief" | low | under 1¢ (a 3.4 MB PDF: 0.6¢); at most ~10¢ |
| Answer a question about one notice, or draft a question for the contracting officer | on Ask | low / minimal | ~0.1¢ |

**Receipts or it didn't happen.** Every quote Ember gives is checked against the notice text (and its
SAM.gov form fields) in Python and again in Dart. A quote that isn't found is dropped and the item says
"Check this". Ember's red pencil on the Notice screen is drawn only on verified spans. Stored briefs and
answers are re-checked when shown, in case the notice was amended.

**Cost guard.** Ember runs only on a user action, never in a loop over notices. Each action shows its cost
before and after; Settings has a running spend meter. The pipeline has `--dry-run`, `--max-usd`, and
caches keyed by content.

What we verified about the Meta Model API (`backend/probe_ember.py`): OpenAI-compatible chat completions,
`muse-ember-1.0`, JSON mode, PDF file parts, and prompt caching with `prompt_cache_key`. Ember is a
reasoning model, so every call sets `reasoning_effort` and leaves room in `max_tokens`. Its content
filter occasionally declines a notice; the app says so plainly and never invents an answer.

## Spend

**About $8.28 of the $10 credit** in all, at list prices: $6.25 for the pipeline, about $0.17 for the app's
own calls, and about $1.86 for the first prototype on Nov 23, a web page that called Ember straight from
the browser (outside the pipeline's ledger). The usage page (Nov 23 – Dec 2, both
Muse Ember models) shows 101.1M input tokens (88.4% cached) and 13.5M output tokens.

The pipeline's **$6.25** (10,483 calls) is counted by its ledger,
[`backend/data/ledger.json`](backend/data/ledger.json). The committed file is the ledger after the national read:
10,482 calls, 10,730,010 input tokens (5,174,148 of them cached), 11,340,434 output tokens, $6.2465. The final
rebuild on Nov 26 made one more call ($0.0008), for $6.2473 over 10,483 calls; that last version of the file
wasn't kept, so its token counts aren't known. The ledger prices tokens at list rates.

The Meta Model API usage page (checked Dec 2, Nov 23 – Dec 2) agrees, day by day (Pacific time):

| Day | Model | Input tokens | Output tokens | At list prices |
|---|---|---|---|---|
| Nov 23 | muse-ember-1.0 | 88.2M (83.4M cached) | 2.1M | ~$1.86: the first prototype, a web page calling Ember from the browser (several hundred requests, mostly cached) |
| Nov 25 | muse-ember-1.0 | 10.8M (5.2M cached) | 11.4M | the ledger's national read |
| Nov 24 – Dec 1 | muse-ember-1.0 | the rest, ~1.3M | ~0.1M | trial runs, saved answers, the app's own calls |
| Dec 1 | muse-ember-1.0-long-context | 780.5k (260.1k cached) | 2k | ~$0.05: the video's live take, which reads 3.2 MB of PDFs |
| **Total** | | **101.1M (88.4% cached)** | **13.5M** | **~$8.28** |

The app asks for `muse-ember-1.0`; the API served the live take's large PDF calls on the long-context
model by itself (its price is assumed the same). The page counts credits in tokens, not dollars.

Where it went:

| | |
|---|---|
| API checks (M0, and one live brief with a PDF) | ~$0.008 |
| Texas snapshot + nationwide sort + category summaries (M1) | $0.25 |
| Saved demo answers: 76 briefs, 226 answers (M5) | $0.21 |
| National edition: every open notice read (10,229 of 10,257; 16 declined by Ember's content filter, 12 have no text), 34 category summaries | $5.72 |
| National trial runs (to measure cost per read before the full run) | $0.05 |

## Data

`backend/pipeline.py` turns SAM.gov's public bulk CSV into `notices.json`. What the real file taught us:
amendments are new rows under the same solicitation number (old versions stay active), so we group them
and give each solicitation a stable id; only biddable notice types count; two thirds of open notices name
no place of work, and a contracting office's city is not the place of work (such a notice shows its office's
city marked "(office)" and never counts toward distance). See `docs/ARCHITECTURE.md`.

```bash
cd backend && pip install -r requirements.txt
python pipeline.py build --csv ContractOpportunitiesFullCSV.csv --national --dry-run      # free: about $6.60 to read all
python pipeline.py build --csv ContractOpportunitiesFullCSV.csv --national --enrich-limit 1000000 --max-usd 8 --workers 8 --awards
cp data/notices.json ../app/assets/notices.json
```

Add `--state TX` instead for one state's edition (162 notices for Texas). Reads are cached by content, so
a rerun on the same CSV costs nothing; the full national read took about 50 minutes with 8 workers.

## Checks

```bash
tool/check.sh                      # flutter analyze, flutter test, pytest (one line each; details only on failure)
node tool/walk.js /tmp/walk        # drives the web build by accessible labels, offline and with corrupted storage too
node tool/shoot.js /tmp/shots "Pro-Explore=skin=pro&screen=explore&data=demo"   # screenshots for design checks
```

Tests cover the data contract (both bundled files load and every quote passes the app's own check), the
matching rules, alerts, self-healing storage, the Ember client (retries, cancel, timeouts, billing), the
milestone checks (a fabricated quote shows "Check this"; the four Ask Ember cases), and a smoke test that
opens all 13 screens in both skins with both data sets.

## Repo

| | |
|---|---|
| `app/` | Flutter app (Android, iOS, web) |
| `backend/` | SAM.gov CSV → Ember → `notices.json`; `make_demo.py` for the made-up demo set |
| `design/` | tokens, mocks and screen pictures for the Pro and Fun skins |
| `docs/` | product, architecture, design, Ask Ember, build plan, open questions |
| `tool/` | quiet checks, screenshots, the UX walk |

## License

The code is source-available, not open source: © 2026 Spicy Ginger Labs LLC, all rights
reserved. Anyone may read it, and the Meta Muse Ember Hackathon's organizers and judges may build, run
and test it to judge the submission; nothing else is granted ([`LICENSE`](LICENSE)). Third-party parts
keep their own licenses: the bundled fonts (SIL Open Font License; the symbols fallback is a DejaVu Sans
subset under the Bitstream Vera license; texts in
[`app/assets/fonts/LICENSES.txt`](app/assets/fonts/LICENSES.txt)) and the Dart and pip dependencies. The
notice and award data come from SAM.gov and USAspending.gov, which are public U.S. government records;
the demo notices are made up.
