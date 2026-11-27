# Public Purse: product spec

**Find your share of federal work.**

## Who it's for

Maria Lopez owns Maria's Clean Co., a small custodial company in San Antonio. It's a women-owned
small business (WOSB) that has never won a federal contract. She checks SAM.gov at night, when the
crew is out. Thousands of notices are open, and the details that decide whether she can win (a required
site visit, a security clearance, bonding, a set-aside she qualifies for) are buried in long text and PDFs.

## The job

Help her spend her evening on the 5 to 10 notices she could win, understand each one quickly, decide
go or no-go, and know her next moves. That's the product.

**Are we just visualizing opportunities?** No. The maps and charts are how she *browses* when she has
no search term in mind. The product is the *decision*. The loop is:

| Step | What happens | Where |
|---|---|---|
| Discover | "7 notices fit your firm today"; browse by what, where, when and which | Explore, Browse all, Category hub, Where |
| Understand | One notice as a case file: key facts, dates, what Ember marked in the notice text | Notice |
| Decide | A go/no-go memo with findings, risks and dated action items | Brief |
| Ask | Follow-up questions answered from the notice, with quotes | Ask Ember (sheet on Notice and Brief) |
| Act | Save it, tick off the action items, draft a question for the contracting officer, get alerts when it's amended | Brief, Saved |

## Screens

Both skins have the same 14 screens. Mocks are in `design/mocks/` (`Pro-*` and `Fun-*`).

| # | Screen | Mock | What it does |
|---|---|---|---|
| 1 | Set up | `*-Setup` | What you do, where (radius), certifications. Stored on the device. "Skip, just browse" allowed. |
| 2 | Explore | `*-Explore` | Morning bulletin: lead count of good fits, Ember's one-line take, three shelves (Newcomer-friendly, Due within 14 days, Sources sought), your lines of work with weekly change, plain-English search |
| 2a | Browse all | `*-BrowseAll` | Every line of work by group, with counts and Ember's one-liner per category |
| 3 | Best bets | `*-Category` | Category hub. Sweet-spot chart (x = days left, y = newcomer score, size = job size), Ember's read, top 3 picks |
| 3b | Near you | `*-CatNear` | Map with your radius, counts by distance band |
| 3c | Due when | `*-CatDue` | Deadlines by week. "Too soon to prep" vs. "start on these" |
| 3d | Across US | `*-CatUS` | State tile map and top states for the category |
| 4 | Notice | `*-Notice` | Case file: due date, time left, newcomer fit, form-style facts, what Ember marked (short passages in the notice's words, jargon in plain words), the notice's files on SAM.gov (whether Ember reads each), "Get bid brief" |
| 5 | Brief | `*-Brief` | Memo: recommendation stamp (BID / MAYBE / PASS), findings with quotes, risks, dated action items, PDF export, share |
| 6 | Where | `*-Where` | Nationwide tile map for a chosen line of work; link to Near me |
| 7 | Saved | `*-Saved` | Overnight alerts (amended, new matches) and the watchlist with days left |
| 8 | Settings | `*-Settings` | Business profile, Look (Pro or Fun), spend meter, keys, the not-affiliated line |
| 4a | Ask Ember | `*-Ask` | Bottom sheet from Notice ("Ask" button) and Brief: suggested questions, grounded answers with checked quotes. See `docs/ASK_EMBER.md` |
| 4b | Ask: not in the notice | `*-AskOfficer` | "The notice doesn't say" plus a drafted question for the contracting officer to copy |

## Ember's jobs

| Job | When | Runs where | Rough cost |
|---|---|---|---|
| Sort titles into ~40 plain-English categories | nightly, batches of 100 | pipeline | a few cents per state |
| Enrich a notice: summary, scale, city, barriers, clearance, newcomer score, quotes | nightly, only the slice you choose | pipeline | ~0.1¢ each |
| Category summary: one-liner and themes ("Mostly nightly office cleaning; 14 close this week") | nightly, one call per category | pipeline | tiny |
| Turn a search into filters | on search | app | ~0.05¢ |
| Bid brief | on "Get bid brief" | app | under 1¢ for most notices; up to ~10¢ with 60 MB of attachments |
| Answer a follow-up question | on ask | app | ~0.1 to 1¢; the first question on a notice with 60 MB of files ~10¢, then ~0.4¢ |
| Draft a question to the contracting officer | on request | app | ~0.1¢ |

Code, not Ember, does: counts, ranking, the sweet spot, distances, week bins, the tile map, match
scores, alerts (diffing two snapshots), the spend meter, and checking every quote.

## Skins

Pro is the default: navy, serif, newspaper and memo formats, with Ember's red pencil as its signature.
Fun is optional (Settings, then Look): bright colors, thick outlines, stickers. Same data, same screens.

## Not in v1

Writing proposals, pricing, submitting bids, state and local bids, user accounts or sync, server-side
push notifications (alerts are computed when the app refreshes), and paid data sources.

## What a good demo shows (3 minutes)

1. Open on "Public Purse, The Morning Bulletin: 7 notices worth your evening." Ember read 2,271 overnight.
2. Best bets: the sweet-spot chart, top 3 circled. Open #3, the 42,000 sq ft office.
3. Notice: "What Ember marked" circles "attendance is mandatory": "This is the catch."
4. Ask Ember: tap "Can I bid on this?" Get an answer with a verified quote. Tap "What happens if I miss the site visit?"
5. Get bid brief: BID stamp, 3 dated moves. Show it cost about 5¢, and the whole demo under $1.
6. Settings: flip to Fun, same notice, different personality.
