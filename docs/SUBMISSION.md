# Submission text

Text to paste into the submission form (`https://cerebralvalley.ai/e/muse-ember-hackathon/hackathon/submit`). The description uses the same four headings, in the same order, as the judging criteria and the video's end card.

**Before you paste:**
- The video is on YouTube: https://youtu.be/jr-RbBvCrJU. Set it to Unlisted or Public, not Private, so it plays when signed out. The spend is filled in from the usage page (Dec 2, Nov 23 – Dec 2, all models: 101.1M input, 13.5M output tokens).
- Attach the usage screenshot (Nov 23 – Dec 2, All models: both are Muse Ember) with the token totals and the spend. Muse Code wasn't used, so there's no trajectory to attach.
- Make the repo public first, so the links work when signed out. The file links point at `main`, so merge this branch first.
- The form's Project Description box takes 3,000 characters: paste the section just below (2,876).

---

## Name

Public Purse

## Tagline

The bid team a small business can't afford. Public Purse reads over 10,000 open federal notices, finds the few you can win, and quotes the notice behind every claim.

## Short description

Public Purse helps a small business find federal contracts it can actually win. Muse Ember read 10,229 of the 10,257 open SAM.gov notices for $5.72 (the rest were declined by its content filter or had no text), pulling out the details that decide whether you can bid, each backed by a quote that code checks word for word. The app turns that into a short list, a go/no-go brief with dated next steps, and answers to follow-up questions, live on a phone, usually for under a cent each.

## Project description (the form's box takes 3,000 characters)

3,583 open federal notices on SAM.gov are set aside for small businesses, but what decides whether an owner can bid (a mandatory site visit, a clearance, bonding, a set-aside she qualifies for) is buried in long notices and PDF attachments. Big contractors pay people to read every notice. A small business that has never won a contract can't.

Public Purse is a phone app that does that reading for it. Muse Ember read 10,229 of the 10,257 open notices in the US for $5.72, under a tenth of a cent each, and pulled out the deal-breakers, each with an exact quote.

- Discover: a morning bulletin of the notices worth her evening, a chart of easy wins with time to prepare, a map, and search in plain English.
- Understand: Ember's red pencil marks the catch in the notice's own words. Past awards like it come from USAspending.gov and SAM.gov (code only, no cost).
- Decide: a bid brief (BID, MAYBE or PASS) read from the notice and its PDFs, with quoted findings, risks and dated action items.
- Ask: follow-up questions answered only from the notice. When it doesn't say, Ember says so and drafts a question for the contracting officer.

Impact: every open notice in the US, any state, any line of work. No account and no server; the user's key stays on the phone, and demo mode works offline with no key. It fits both problem statements: "Cheap enough to run on everything" and "Beyond text" (it reads the PDF attachments).

Use of Meta AI tooling: every model call goes to Muse Ember through the Meta Model API. PDFs go in natively as file parts. Prompt caching makes follow-ups cheap: in the live take, $0.0264 for the first question and $0.0012 for the next. Reasoning effort is set per job (minimal for sorting and search, low for reading), with JSON mode throughout.

Technical depth: Ember reads, code counts. Every count, rank, distance, chart and date difference is computed in Dart or Python. Every quote is checked word for word against the source, in the pipeline and again in the app; a quote that isn't found is dropped and its item says "Check this". Every action shows its price before and its cost after. Tests pass, analyze is clean, and it's accessible as built (44 px targets, 4.5:1 contrast, screen-reader labels on every chart and map).

Demo: https://youtu.be/jr-RbBvCrJU. Every notice is real (SAM.gov, Nov 25); Maria is an example business owner. The live part makes real Ember calls on a real notice and its four PDFs, with the cost on screen.

Built Nov 23 – Dec 2, 2026 (first commit Nov 25). Total Ember use: about $8.28 of the $10 credit (101.1M input tokens, 88.4% cached; 13.5M output), including about $1.86 on an earlier idea I dropped for this one. Code and details: https://github.com/littlepaprikalab/publicpurse

An independent tool, not affiliated with SAM.gov or any agency. Not legal or pricing advice: you decide, price and submit.

## Description

The full version, for the README or a form without a limit.

3,583 open federal notices on SAM.gov are set aside for small businesses. But for an owner who has never won a contract, what decides whether she can bid (a mandatory site visit, a clearance, bonding, a set-aside she qualifies for) is buried in long notices and PDF attachments.

Public Purse is a phone app (Flutter: Android, iOS and web) for that owner. In the video she's Maria, an example business owner with a small building-repair company in Washington, DC. Every notice is real.

- **Discover:** a morning bulletin of the notices worth her evening, a "sweet spot" chart of jobs that are easy to win and still have time to prepare, a map, and search in plain English.
- **Understand:** each notice as a case file. Ember's red pencil marks the catch in the notice's own words and explains the jargon. Past awards like it come from USAspending.gov and SAM.gov award notices, including a possible incumbent nearby (code only, no Ember, no cost).
- **Decide:** a bid brief with BID, MAYBE or PASS, findings that each carry a quote, risks, and dated action items. On a phone it also reads the notice's PDF attachments, up to 60 MB.
- **Ask:** follow-up questions answered only from the notice, with checked quotes. When the notice doesn't say, Ember says so and drafts a question for the contracting officer.
- **Act:** save notices, tick off action items, and get an alert when a saved notice is amended.

### Impact

- Big contractors pay people to read every notice. A small business that has never won a contract can't, so Public Purse does that reading for it, at under a tenth of a cent a notice.
- The stakes: in commercial building work alone, about 39,000 federal contracts were awarded in the last three years (USAspending.gov and SAM.gov award notices).
- It covers every open notice in the US, not a sample, and works the same for any state and any line of work. It's built for small businesses new to federal work, but any business can set its own lines of work, radius and certifications; a larger firm could use it as a first pass over the national feed.
- No account and no server: it runs on the phone, and the user's key stays in the phone's secure storage. Demo mode works offline with no key, so anyone can try the whole flow.
- It fits both of the hackathon's problem statements. "Cheap enough to run on everything": the open notice, read end to end on real data. "Beyond text": Ember reads the PDF attachments and turns them into a decision and dated action items.

### Use of Meta AI tooling

Every model call goes to Muse Ember through the Meta Model API.

- **Volume.** On Nov 25, SAM.gov's bulk file had 73,086 rows, which came down to 10,257 open notices. Ember read 10,229 of them for $5.72, under a tenth of a cent each; 16 were declined by its content filter and 12 had no text. It sorted them into 34 lines of work and pulled out the key facts, each with a quote. Reads are cached by content, so a refresh pays only for new or changed notices.
- **PDFs, natively.** Briefs and answers send the notice's attachments as PDF file parts, most useful first (statement of work before clauses and forms). They're streamed, so a 60 MB bundle doesn't stall the phone.
- **Prompt caching.** Ask sends the notice and its files first and the question last, with a prompt cache key, so follow-ups hit the cache. In the video's live take, the first question (reading four PDFs) cost $0.0264 and the next $0.0012.
- **Reasoning effort per job:** minimal for sorting titles and turning a search into filters, low for reading notices, briefs and answers. Every reply comes back in JSON mode.
- **A safety net around Ember:** like any model, Ember can misquote, so every fact it pulls out must come with the notice's exact words, and the app never takes its word for it (see Receipts below).

### Technical depth

- **Ember reads, code counts.** Every count, rank, distance, chart, date difference and match score is computed in Dart or Python. The model is never asked to count or rank.
- **Receipts.** Every quote is checked against the source text, in Python in the pipeline and again in Dart in the app. A quote that isn't found is dropped and its item says "Check this". The red pencil draws only on verified words, and saved briefs are re-checked when shown, in case the notice was amended.
- **Real data, handled with care.** Amendments arrive as new rows under the same solicitation number, so the pipeline groups them. Two thirds of open notices name no place of work, and a contracting office's city is never counted as the place of work.
- **Cost guard.** Every action shows its price before and its cost after, Settings keeps a running spend meter, and the pipeline has `--dry-run` and `--max-usd`.
- **Built to hold up.** `flutter analyze` is clean, and the Flutter and Python test suites pass. They cover the data contract (every bundled quote passes the app's own check), the Ember client (retries, cancel, timeouts, billing), the four Ask Ember cases, a fabricated quote showing "Check this", and a smoke test that opens every screen in both skins with both data sets. Accessible as built: 44 px touch targets, 4.5:1 contrast, screen-reader labels on every chart and map, and no overflow at 200% text on a 320 px phone. A browser script walks the main flow by accessible labels.

### Demo

Video: https://youtu.be/jr-RbBvCrJU. Every notice in it is real (SAM.gov, Nov 25); Maria is an example business owner. The live part makes real Ember calls on a real notice and its PDFs, with their cost on screen.

Try it: https://github.com/littlepaprikalab/publicpurse. Run `cd app && flutter run`; demo mode needs no key. Paste a Meta Model API key in Settings for live briefs and questions.

### Built during the hackathon, under budget

Everything was built during the build window (Nov 23 – Dec 2, 2026); the first commit is Nov 25. Total Muse Ember use: 101.1M input tokens (88.4% cached) and 13.5M output tokens, about $8.28 of the $10 credit at list prices (usage page screenshot attached). Reading every open notice across the US was the biggest item ($5.72), and the app's own calls were about $0.17. The rest, about $1.86 on Nov 23, went to an earlier hackathon idea, dropped for this one. About $1.72 was left.

### Where to look

- How Ember is used, with the cost of each job: https://github.com/littlepaprikalab/publicpurse#how-ember-is-used
- Every dollar spent: https://github.com/littlepaprikalab/publicpurse#spend and the token ledger, https://github.com/littlepaprikalab/publicpurse/blob/main/backend/data/ledger.json
- Data flow, and what Ember does versus what code does: https://github.com/littlepaprikalab/publicpurse/blob/main/docs/ARCHITECTURE.md
- The quote check: https://github.com/littlepaprikalab/publicpurse/blob/main/app/lib/services/quote_check.dart and verify_evidence in https://github.com/littlepaprikalab/publicpurse/blob/main/backend/pipeline.py
- The Ember clients: https://github.com/littlepaprikalab/publicpurse/blob/main/app/lib/services/ember_client.dart and https://github.com/littlepaprikalab/publicpurse/blob/main/backend/ember.py
- All checks in one command: https://github.com/littlepaprikalab/publicpurse/blob/main/tool/check.sh

Public Purse is an independent tool, not affiliated with SAM.gov or any agency. It isn't legal or pricing advice: you decide, price and submit.

---

The form also asks the questions below. The team ID (from the dev.meta.ai URL) and "How likely are you to build with Meta Model API?" are yours to fill in.

## Describe your use of Meta products to build the submitted project

Every model call in Public Purse goes to Muse Ember (muse-ember-1.0) through the Meta Model API's OpenAI-compatible chat completions endpoint. I didn't use Muse Code. Ember does the reading; code does the counting.

- Reading every open notice: a Python pipeline sent SAM.gov's Nov 25 bulk file through Ember. It read 10,229 of the 10,257 open notices for $5.72 (16 were declined by its content filter and 12 had no text), sorted them into 34 lines of work, and pulled out the facts that decide whether a small business can bid (site visit, clearance, bonding, set-aside, scale), each with an exact quote. Reads are cached by content hash, so a refresh pays only for new or changed notices.
- Search in plain English: Ember turns a request like "easy paving jobs, no clearance" into filters, and code finds and ranks the matches.
- Bid briefs from the PDFs: on a phone, the app downloads the notice's attachments and sends them to Ember as PDF file parts, most useful first, for a BID, MAYBE or PASS memo with findings, risks and dated action items.
- Follow-up questions: Ask Ember answers only from the notice and its PDFs. The notice and files go first and the question last, with a prompt cache key, so follow-ups hit the cache. In the video's live take the first answer cost $0.0264 and the next $0.0012.
- Tuned per job: reasoning effort is minimal for sorting titles and parsing a search, and low for reading notices, briefs and answers. Every reply uses JSON mode.
- Checked, not trusted: every quote Ember returns is checked word for word against the source, in Python in the pipeline and again in Dart in the app. A quote that isn't found is dropped and its item says "Check this".

In all: 101.1M input tokens (88.4% cached) and 13.5M output tokens, about $8.28 of the $10 credit, including about $1.86 on an earlier hackathon idea I dropped for this one. The usage screenshot is attached.

## Why are Meta's models important to your solution?

Public Purse only works if reading everything is cheap enough to be routine, and Muse Ember makes it so.

- Cheap enough to read every notice. The deal-breakers are buried in the text, so titles and codes aren't enough; something has to read every open notice in full. Ember read 10,229 of them for $5.72, under a tenth of a cent each. At that price a small business gets the reading that big contractors pay staff to do.
- It reads the PDFs, not just the text. What decides a bid (the site visit, references, bonds, wage rules) is usually in the attachments. Ember takes PDFs natively, so one call reads the notice and all its files: the live brief in the video read four PDFs (3.2 MB) for about 3 cents.
- Prompt caching makes follow-ups nearly free. Once a notice and its files are cached, the next question costs about a twentieth as much ($0.0264, then $0.0012 in the live take), so an owner can keep asking.
- It quotes its sources. The app's trust model depends on exact quotes that code can verify. Ember returns a quote with every fact in JSON mode, and a quote that doesn't match the source is caught and flagged instead of shown as fact.
- It runs from the phone. The Meta Model API accepts calls straight from the app and the browser, so there's no server: the user's own key stays on their phone, and demo mode works with no key at all.

## X post (optional)

Public Purse: the bid team a small business can't afford. Muse Ember read 10,000+ open federal notices for $5.72 and quotes the notice behind every claim. Go/no-go briefs from the PDFs, on a phone. @MetaForDevs @cerebral_valley https://youtu.be/jr-RbBvCrJU
