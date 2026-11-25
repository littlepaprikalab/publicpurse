# Public Purse

**Find your share of federal work.**

Public Purse helps a small business find federal contracts it can actually win. Muse Ember reads every
open SAM.gov notice overnight. The app shows the handful worth your evening, marks up the fine print that
decides whether you can bid, writes a go/no-go brief, and answers follow-up questions, each with quotes
from the notice itself.

Built for the Muse Ember Hackathon (Cerebral Valley), November to December 2026.

## Status

Kickoff. The specs and designs are complete. `app/` and `backend/` hold the prototype from the design phase.
Start with **`CLAUDE.md`**, then `docs/BUILD_PLAN.md`.

| | |
|---|---|
| `docs/PRODUCT.md` | Who it's for, the core loop, every screen |
| `docs/ARCHITECTURE.md` | Data flow, schemas, what Ember does vs. what code does |
| `docs/DESIGN.md`, `design/` | Two skins (Pro and Fun), tokens, 24 screen mocks |
| `docs/ASK_EMBER.md` | Follow-up questions about a notice |
| `docs/BUILD_PLAN.md` | Milestones to Dec 2 |
| `docs/OPEN_QUESTIONS.md` | Decisions still open, with defaults |

## Run it

```bash
# app (demo mode needs no keys)
cd app
flutter create . --project-name public_purse --platforms android,ios,web
flutter pub get && flutter test && flutter run

# data pipeline
cd backend
pip install -r requirements.txt && python -m pytest -q
python pipeline.py build --csv ~/Downloads/ContractOpportunitiesFullCSV.csv --state TX --dry-run
```

The app calls Ember directly with the key you paste into Settings, kept in the device's secure storage.
There's no server. Don't share builds with a key in them.

Public Purse is an independent tool, not affiliated with SAM.gov or any government agency.
