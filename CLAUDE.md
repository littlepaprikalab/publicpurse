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

The code in `app/` and `backend/` is a working prototype from the design phase ("Opportunity Explorer").
The backend tests pass. **The Flutter code has never been compiled**; expect to fix analyzer errors first.

## Commands

```bash
# app, first time only: adds android/ios/web folders, keeps lib/ test/ pubspec.yaml
cd app && flutter create . --project-name public_purse --platforms android,ios,web
flutter pub get
flutter analyze
flutter test
flutter run                      # demo mode works with no keys

# backend
cd backend && pip install -r requirements.txt
python -m pytest -q
python pipeline.py build --csv PATH/ContractOpportunitiesFullCSV.csv --state TX --dry-run   # free cost estimate
```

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

## Unverified assumptions (check before relying on them)

- Meta Model API: OpenAI-compatible `POST {base}/chat/completions`, base `https://api.meta.ai/v1`,
  model `muse-ember-1.0`, JSON output, PDF file parts, prompt caching, pricing $0.10 / $0.004 cached /
  $0.50 per million tokens. Keep every API detail inside `EmberClient` (Dart) and `ember.py` (Python)
  so a correction is a one-file change.
- SAM.gov public API keys have a low daily request limit. Treat attachment fetches as scarce.
- Web builds may be blocked by CORS on `api.meta.ai` and `api.sam.gov`. If so, web runs in demo mode only.

## Definition of done (every milestone)

`flutter analyze` is clean, `flutter test` and `pytest` pass, demo mode runs end to end, and the
screen matches its picture in `design/screens/` in both skins (compare a screenshot side by side). Commit small, on a branch, with a message
saying what changed and why.
