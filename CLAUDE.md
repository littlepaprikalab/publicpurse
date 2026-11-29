# Public Purse: instructions for coding sessions

Public Purse is a Flutter app that helps a small business find federal contracts it can actually win.
Muse Ember (Meta Model API) reads SAM.gov notices; the app turns that into views you can browse,
a go/no-go brief, and answers to follow-up questions, each backed by quotes from the notice.

Built for the Muse Ember Hackathon (Cerebral Valley). **Submissions are due Dec 2, 2026, 9 PM ET.**
Total Ember budget is **$10** of credits, so cost control is a feature, not an afterthought.

## Read these first

1. `docs/PRODUCT.md`: who it's for, the core loop, every screen, what's out of scope
2. `docs/ARCHITECTURE.md`: data flow, schemas, what Ember does vs. what code does
3. `docs/DESIGN.md` + `design/tokens.json` + `design/screens/*.png` (look at these) + `design/mocks/` (exact values):
   the two skins, screen by screen, plus the states the mocks don't show
4. `docs/ASK_EMBER.md`: follow-up questions about a notice
5. `docs/BUILD_PLAN.md`: milestones in order, with acceptance checks. **Work in this order.**
6. `docs/OPEN_QUESTIONS.md`: unresolved decisions. Use the stated default unless the owner answered.

## Repo layout

```
app/        Flutter app (lib/, test/, pubspec.yaml; platform folders are generated, see below)
backend/    Python pipeline: SAM.gov bulk CSV -> Ember -> notices.json (runs on a laptop, not a server)
design/     tokens.json, screens/*.png (what each screen should look like), mocks/*.dc.html (exact sizes, colors, copy)
docs/       specs
```

All of the code was written during the hackathon's build window (Nov 23 – Dec 2); the first commit is Nov 25.
The kickoff commit's starter code was called "Opportunity Explorer"; it has since been compiled and built out
through M7 (status in `docs/BUILD_PLAN.md`).

## Commands

Cloud sessions run `.claude/hooks/session-start.sh`, which installs Flutter 3.50.1 (pinned) in
`/opt/flutter-sdk/flutter`, the app's Dart packages and the backend's Python packages, and skips any step
that is already done. Locally, install Flutter 3.47 or newer yourself.

```bash
tool/check.sh            # analyze + flutter test + pytest; prints one line per step, details only on failure
tool/check.sh test       # or: analyze | test | py
node tool/walk.js OUT    # after `flutter build web --no-web-resources-cdn`: the main flow by accessible labels
node tool/shoot.js OUT "Pro-Explore=skin=pro&screen=explore&data=demo"   # screenshots via debug links

# app
cd app && flutter pub get
flutter run                      # demo mode works with no keys
flutter build web                # web: Ember works (CORS allowed); SAM.gov attachments don't

# backend
cd backend && pip install -r requirements.txt
python pipeline.py build --csv PATH/ContractOpportunitiesFullCSV.csv --state TX --dry-run   # free cost estimate
python pipeline.py build --csv PATH/ContractOpportunitiesFullCSV.csv --national --dry-run    # all states (~$6.60 to read all)
python probe_ember.py            # re-checks the API facts below, < $0.001
python pipeline.py awards --csv PATH/ContractOpportunitiesFullCSV.csv   # past awards into data/notices.json (free, ~4 min for TX)
python pipeline.py places        # every U.S. place -> app/assets/places.json (the business's city, offline)
python make_demo.py              # rebuilds the made-up demo set (app/assets/sample_notices.json)
cd ../app && dart run tool/make_saved_answers.dart --max-usd 0.6   # saved briefs/answers for demo mode (real calls)
```

Debug links (web): `?skin=fun&screen=category&cat=Custodial&view=near&data=demo` opens any screen
(`setup explore browse category notice brief ask askofficer where saved settings`, and `search&q=easy+cleaning`). Link runs never
write to the device and never load the keys.

**Keep test output short.** Use `tool/check.sh`, or `flutter test -r failures-only` and `pytest -q`. Tests
must not print: no `print()` / `debugPrint()` in tests, and assert on values instead of dumping them.
Material is imported through `app/lib/ui.dart` only (Flutter 3.47 deprecated `package:flutter/material.dart`;
see the note in that file).

## Rules that matter

1. **Ember reads, code counts.** Ember extracts fields, writes summaries, answers questions. Every count,
   sort, rank, distance, chart, date difference and match score is computed in Dart or Python from the
   data. Never ask the model to count or rank.
2. **Receipts or it didn't happen.** Anything Ember states about a notice carries an exact quote. Code checks
   each quote against the source text (`quote_check.dart`, `verify_evidence` in `pipeline.py`). A quote
   that isn't found is dropped and the item is marked "Check this". Never show an unverified quote as fact.
3. **Cost guard.** Batch title sorting, cache by content hash, `--dry-run` before any big run, and keep the
   ledger. In the app, Ember runs only on a user action (search, brief, ask), never in a loop over notices.
   Show the cost of each action and the running spend in Settings.
4. **Keys stay on the device.** The user pastes their Meta Model API key (and optional SAM.gov key) in
   Settings. Store them with `flutter_secure_storage`. Never log them, never put them in tests, fixtures,
   builds or commits. `.env` and `*.key` are git-ignored.
5. **Demo mode always works.** No key or no network still gives the full flow, using bundled data and
   saved Ember responses. Judges may not have a key.
6. **Not a government site.** No seals, flags, agency logos or "official" wording. Settings carries the line
   "Public Purse is an independent tool, not affiliated with SAM.gov or any agency."
7. **Red means Ember's pencil (Pro skin).** Red is used only for Ember's circles, underlines and margin
   notes. Use amber for warnings and status, never red.
8. **Accessible as built.** 44px touch targets, 4.5:1 text contrast, `Semantics` labels on every chart and
   map, and colors that also differ in lightness.
9. **Not advice.** The brief and answers end with "You decide, price and submit." No legal or pricing
   advice beyond what the notice says.

## Meta Model API: verified Nov 25, 2026 (`backend/probe_ember.py`)

- OpenAI-compatible `POST {base}/chat/completions`, base `https://api.meta.ai/v1`, model `muse-ember-1.0`,
  Bearer key. Errors are `{"error": {"code", "message", ...}}`; a bad key is 401 `invalid_api_key`.
- **Ember is a reasoning model.** Reasoning tokens count against `max_tokens` and are billed as output.
  Too small a budget returns empty content with `finish_reason: "length"`. Always send `reasoning_effort`
  (`minimal | low | medium | high | xhigh | max`; `none` is rejected) and leave room in `max_tokens`.
- `response_format: {"type": "json_object"}` works. PDF file parts work (~2,500 input tokens for a tiny PDF).
- Prompt caching works with `prompt_cache_key` (2,164 of 2,271 tokens cached on a repeat).
- CORS: `api.meta.ai` allows any origin, so web builds can call Ember. `api.sam.gov` does not.
- Still assumed: prices $0.10 / $0.004 cached / $0.50 per million tokens, and rate limits.
  Keep every API detail inside `EmberClient` (Dart) and `ember.py` (Python).
- SAM.gov attachments need no key (verified Nov 26): the website's own endpoints list a notice's files
  (`sam.gov/api/prod/opps/v3/opportunities/{noticeId}/resources`; no `_embedded` = no files; unknown id = 400)
  and download them (`.../opportunities/resources/files/{resourceId}/download`, a redirect to S3). They're
  undocumented and send no CORS header, so `SamPublic` is tried first on phones only, with the official API
  (user's key) as the fallback. Keep all of it in `sam_client.dart`.
- SAM.gov public API keys have a low daily request limit. Treat attachment fetches as scarce.
- USAspending.gov (verified Nov 26): `POST https://api.usaspending.gov/api/v2/search/spending_by_award/` and
  `.../spending_by_award_count/`, no key, CORS open. The sort field must be in `fields`; "Awarding Office" breaks
  the request; NAICS filters take 2, 4 or 6 digits only; "Award Amount" can be 0 for a new order. Keep it in
  `backend/awards.py`. Past awards are facts for the user to read, never a price suggestion.

## Definition of done (every milestone)

`flutter analyze` is clean, `flutter test` and `pytest` pass, demo mode runs end to end, and the
screen matches its picture in `design/screens/` in both skins (compare a screenshot side by side). Commit small, on a branch, with a message
saying what changed and why.
