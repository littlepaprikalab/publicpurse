# Ask Ember: follow-up questions about a notice

## Why

The brief answers "should I bid?" Maria's next questions are specific: *Can I bid if I'm not HUBZone?
What happens at the site visit? Do I need my own equipment?* Today she'd scroll a 40-page PDF. Ember has
already read it, so let her ask. This is also where Muse Ember's long context shows best: the whole
notice and its attachments stay in context, and follow-ups are cheap.

## Where it lives

- An **Ask Ember** button on the Notice and Brief screens opens a bottom sheet scoped to that one notice.
- Search on Explore stays as it is: it turns words into filters across all notices. Ask Ember is about one notice.

## Suggested questions (yes, offer them)

People don't know what to ask, especially first-time bidders. Show **every suggestion from the start**, one per line (no
horizontal scroll, no "More questions" button).
They come from two places.

**1. A fixed set by notice type**

| Notice type | Questions |
|---|---|
| Solicitation, Combined synopsis | Can I bid on this? · What do I have to submit, and by when? · How will they pick the winner? · What's the catch? · How big is the job, really? |
| Sources sought, RFI | Should I reply? · What should my reply include? · Draft my reply |
| Presolicitation | When will the real solicitation post? · How do I get ready? |

**2. Questions built from what Ember already found** (from `barriers`, `needs_clearance` and other
fields). These go first, because they're about this notice:

| If the notice has | Ask |
|---|---|
| Site visit | What happens at the Dec 3 site visit, and how do I sign up? |
| Clearance | What clearance is needed, and can I get it in time? |
| Bonding | How much bonding do I need? |
| Brand name or equal | Can I offer an equal product? |
| Wage determination | What wage rates do I have to pay? |
| Multiple sites | How many sites, and how far apart? |

"Can I bid on this?" uses her profile (certifications, location, largest job) as well as the notice.

## How answers work

Every answer is **grounded**: Ember uses only the notice text, the attachments the app sent and her
profile. The reply is JSON:

```json
{
  "status": "answered | partly | not_stated",
  "answer": "plain English, 80 words or fewer",
  "quotes": [{"quote": "exact words from the notice", "source": "description | attachment name"}],
  "estimate": "optional: a labeled estimate, e.g. staffing hours, with the numbers it used",
  "follow_ups": ["up to 3 short questions"]
}
```

- Code checks every quote against the text it sent, the same check the brief uses. A quote that isn't
  found is dropped. If no quote survives, the answer is shown as "Ember couldn't point to the notice
  for this; check it yourself."
- **`not_stated`** is a first-class answer: "The notice doesn't say." Then offer **Draft a question for
  the contracting officer**. Solicitations usually have a question deadline, and asking the officer is
  what a pro would do. Ember drafts 2 or 3 polite sentences; Maria copies them into an email.
  The app never sends anything.
- Estimates (like "about 5 people for 4 hours a night") must say they're estimates and show the
  numbers they came from.
- Each answer ends with the line "You decide, price and submit." Ember doesn't give legal or pricing advice.

## Cost

Send the notice and attachments as the same leading context every time, so follow-ups can use cached
input (at $0.004 per million tokens, if the API caches automatically; verify). Rough numbers for a
notice with 50K tokens of attachments: first question about 0.5¢, follow-ups well under 0.1¢. Show
the cost under each answer and add it to the spend meter.

## History

Questions and answers are stored on the device, per notice, so the sheet reopens where she left off.
Nothing leaves the phone except calls to the Meta Model API.

## Prompt (starting point)

```
You answer a small-business owner's question about one U.S. federal contract notice.
Use only the notice text, the attachments and the business profile below. Never guess.
If the answer is not stated, say so with status "not_stated".
Copy every quote word for word from the notice or an attachment.
Keep the answer under 80 words, in plain English. Label any estimate as an estimate and show its inputs.
Return only the JSON object described.
```

## Design

Mocks: `design/mocks/Pro-Ask`, `Pro-AskOfficer`, `Fun-Ask`, `Fun-AskOfficer` (state 1: an answer with
quotes; state 2: not in the notice, with the officer draft). The Notice screen's bottom bar has an "Ask" button.
In each skin:

- **Pro:** the sheet looks like the memo. The question is set in serif and the answer in body text.
  Quotes are italic serif, with "Found in notice text" checks. A short red-pencil margin note goes on
  `not_stated` answers ("Ask the officer →").
- **Fun:** chat bubbles like the "Ember:" bubble on Best bets, suggested questions as chunky chips,
  and a yellow "ASK THE OFFICER" sticker on `not_stated`.

## Tests

- Quote check: answers with a fabricated quote lose that quote and show the warning.
- `not_stated` always offers the officer draft.
- Suggested questions: a notice with a site visit gets the site-visit question first.
- Demo mode: the 3 most common questions per demo notice have saved answers, so it works with no key.
