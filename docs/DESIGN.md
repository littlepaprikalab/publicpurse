# Design

Source of truth, in order: `design/mocks/*.dc.html` (28 screens), `design/tokens.json`, this file.
The live canvas with every exploration (skins A to E2) is at
https://claude.ai/artifact/MQctesriRrLxAagZv2uMYg#page-app (owner access).

Open any mock in a browser to see it. The `<x-dc>` wrappers and `support.js` reference come from the
design tool and can be ignored; the layout is plain HTML with inline styles, so read sizes, colors
and copy straight from it.

## Two skins, one app

| | Pro (default) | Fun (optional) |
|---|---|---|
| Feel | A well-run bid desk: newspaper front page, case files, memos | A bounty board: loud, playful, game-like |
| Type | Source Serif 4 (headlines, numbers), Public Sans (body), IBM Plex Mono (codes, dates), Caveat (Ember's notes only) | Bricolage Grotesque (headlines, numbers), DM Sans (body) |
| Color | Navy `#0E2A47`, paper `#F3F5F8`, gold rules `#D6AE45`, pencil red `#B8321A` | Cream `#FFF4E0`, ink `#141414`, lemon, coral, blue, mint, violet, pink |
| Shape | Hairline tables, 10px cards, 8px buttons, square form fields | 2.5px ink outlines, hard offset shadows, pills, 22px cards |
| Signature | **Ember's red pencil**: circles, underlines, margin notes on the notice's own words | Stickers, a stamped GO, a floating ink tab bar |

Users switch in **Settings, then Look**. The choice is saved on the device; default is Pro.

## Ember's red pencil (Pro)

The pencil gives Pro its personality and shows the product's promise: Ember read the notice and is
pointing at what matters.

- Red is only ever Ember's hand. Errors and warnings use amber.
- Every mark sits on the notice's own words, or on a number computed from them.
- At most one or two handwritten notes per screen, at 18px or larger, short ("This is the catch.").
- Marks are drawn with a `CustomPainter`: a hand-drawn ellipse (two overlapping loops) for circles and
  a slightly wavy line for underlines. Paths are in `design/mocks` (search for `stroke="#B8321A"`).
- "What Ember marked" on the Notice screen marks spans the pipeline found and verified (`evidence[]`).
  The margin note ("This is the catch.") comes from the barriers and dates.

## Screen notes

- **Explore (Pro):** the nameplate "Public Purse" is centered between a double rule. The section line
  "The Morning Bulletin" sits above it, and "Texas edition · date" below it.
- **Notice (Pro):** a manila case-file tab with the notice number; numbered form fields with typed (mono)
  values; "What Ember marked"; "Get bid brief · about 5¢".
- **What Ember marked (Notice, both skins).** The `*-Notice` mocks and pictures were updated Nov 26 (replacing
  "Ember's markup" and the "Receipts" quote cards). The first mocks were drawn on a three-sentence demo notice.
  Real descriptions run to 1,000 words of capitals and boilerplate, and showing a 1,100-character slice of them
  read as a wall of text, and as a summary. So the section shows short passages, not the description:
  - Heading "What Ember marked" (Pro) or "Receipts from Ember" (Fun), with "in the notice's own words".
  - One passage per verified quote: its whole sentence, or a ~200-character window with "…" when the
    sentence runs on (`services/excerpts.dart`). Quotes in one sentence share a passage. Order: hurdles,
    clearance and site visit first, then size, value, questions due, place (code ranks, never Ember).
  - A label per passage ("WATCH OUT" in amber, "SIZE", "PLACE"); Pro's pencil marks or Fun's lemon
    highlight on the quote; the margin note once, under the first hurdle (Pro).
  - "*Term*, in plain words: …" under a passage when the marked words use jargon, from the fixed list in
    `services/glossary.dart` (definitions we wrote, not Ember's, never advice; one per term per screen;
    if the marked words hold no term, at most one from the rest of the sentence). Set apart on the page
    background with a book icon, never red.
  - The whole description, with every mark, behind "Read the whole notice (N words)". The pipeline keeps
    the first 6,000 characters (`DESC_LIMIT`, mirrored as `kDescriptionLimit`); for a notice cut there the
    button says "Read the notice text (first N words)" and the text ends "The notice goes on… the rest is on
    SAM.gov". When Ember marked nothing, the screen says so; a notice under 600 characters is then shown whole.
  - Passages and marks are worked out once per notice (not per rebuild), and a line break ends a sentence,
    so text from any pipeline version (or a data URL) splits cleanly.
  - Each passage is one screen-reader stop (label, words, what Ember marked, note, plain words).
- **Brief (Pro):** the memo letterhead "PUBLIC PURSE MEMO", TO / FROM / RE, Ember's handwritten initials,
  a rubber stamp in green ink (BID), MAYBE in amber, PASS in muted gray (not red).
- **Settings:** the Look picker shows both skins. Tapping the other one switches the whole app.
- **Fun:** stickers are short uppercase labels rotated −6° to 6°. White text appears only on blue and ink.

## Charts and maps (both skins)

| Chart | Build with |
|---|---|
| Sweet spot | `CustomPainter` scatter. Gold-tint zone (Pro) or mint (Fun); top 3 drawn bigger and numbered |
| Deadlines by week | 6 bars; week 1 gray ("too soon") |
| Near you | `CustomPainter` with real lat/long around the profile city at 2.4 px/mi, 50 mi dashed ring |
| Tile map | 11 × 8 grid of state tiles (positions in `backend` or the mocks); 5 color bins from `tokens.json`; home state ringed |
| Bars (top states, lines of work) | plain `Container`s; no chart library needed |

Every chart needs a `Semantics` label that states the numbers ("Deadlines by week: this week 14, next week 22, …").

## Flutter implementation

- One `ThemeExtension<SkinTokens>` per skin, built from `tokens.json`. Widgets read tokens, never hard-code hex values.
- Bundle the fonts as assets (all are OFL) rather than fetching them at runtime, so demo mode works offline.
- Shared widgets: `SkinCard`, `SkinButton`, `Sticker` (Fun), `PencilCircle` and `PencilUnderline` (Pro),
  `HandNote` (Pro), `TabBar` (Pro: bottom bar with top indicator; Fun: floating pill).
- Screens share logic and switch only the presentation by skin, through a few `if (skin == Skin.fun)` branches
  or two small widget variants per screen. Don't fork whole screens.
- Screen readers: Flutter merges every line inside one list item into a single stop, and a
  `Semantics(header: true)` without `container: true` flags that whole stop as a heading. Wrap a long block
  in `SeparateStops` (skin_widgets.dart) so each line, card and row is its own stop (Explore, Notice, Brief,
  Saved, Settings and Category do); mark section titles `Semantics(header: true)`, never around a button (the
  web build then drops the heading); use `MergeSemantics` for what reads as one thing (a label and its value,
  a finding with its quote). Name a text field on the field: `Semantics(label: …, child: TextField(…))`, not
  `MergeSemantics` (it swallows the field's own buttons). Give a chart one described stop and hide its axis
  words. Don't put a label on a zero-size box (Flutter drops the node); put it on the visible row it
  describes. Don't use `SelectableText` (the web reads it as an empty edit box); use `Text` in a
  `SelectionArea`. Each plain-words note is its own stop, and "Ember marked: …" shortens long quotes (the
  passage was just read). Length alone is not a problem: a long sentence of a notice is still one passage.
  screens_smoke_test checks structure on every screen (no heading wraps a button; a heading is a title, not
  a block of parts); "Screen reader" in flows_test checks each screen's headings and stops.
- Large text: nothing may overflow, and no word may break in the middle ("Newcome-r"), with the phone at
  200% text on a 320 px phone, which the app draws at its 130% cap (see Sizes). large_text_test opens
  every screen that way, with the app's real fonts (the test font's square glyphs are about twice as
  wide as real type). It does so twice: one factor for every size
  (iPhone, web), and Android's curve (14 and up), which nearly doubles body text but barely grows big
  type (`test/android_scaler.dart`). So `largeText(context)` asks how body text (14) grows, never a big
  size. Real data is harder than the demo set ("Mechanicsburg, PA", "30,461-31,984 sq ft", agencies in
  capitals, "Telecommunications" in a title, counts in the thousands): real_data_layout_test opens the
  screens with the notices whose words are longest, at normal and large text, on 320 and 390 px. Long emails and links may break.
  A title beside a count or link: `OverflowBar` (one line when it fits, stacked when it doesn't).
  A big number beside a wrapping caption, or buttons side by side: `largeText(context)` (above 115%) picks a
  stacked layout, so the default size is untouched; rows that only just fit on a normal phone use
  `tightRow(context)` (also under 360 px wide). Where a word must fit beside something (a title beside the
  back button, a caption beside a number, a segmented label, a value in a two-column grid), check it with
  `wordsFit` (cheap: short words pass unmeasured) and stack when it doesn't: the glance grids and "Also in
  the file" go one per row only for the notice that needs it. A title or value that can hold a long real
  word is `WholeWords`: when a word is wider than the line, the text draws just small enough for it (big
  type down to body size, body text by at most 15%); Ember's marked text does the same. A count is one
  word: in a narrow cell it shrinks to fit (`FittedBox`). On a
  narrow phone a header and its neighbor (count, sticker, buttons, "Mark read") use `OverflowBar`, so they
  stack only when they don't fit. A chart with fixed geometry caps its own words at 130% and leaves out an
  axis word that would overlap the one before it (its label, legend and lists carry the facts). Fixed-height boxes grow by what larger text adds (week
  bars measure their labels) or draw smaller when their box is short (the Look preview).

## Copy voice

- Pro: plain, calm, newspaper or memo. "7 notices worth your evening." "Pursue: bid."
- Fun: playful but clear. "7 look winnable for you." "Show me what I can win."
- Both: short sentences, no jargon without a plain gloss (e.g. "Sources sought: reply, no bid").

## Fonts to bundle (TTF from Google Fonts, all OFL)

| Skin | Family | Weights |
|---|---|---|
| Pro | Source Serif 4 | 400 italic, 600, 600 italic, 700 |
| Pro | Public Sans | 400, 500, 600, 700 |
| Pro | IBM Plex Mono | 400, 500, 600 |
| Pro | Caveat | 600, 700 |
| Fun | Bricolage Grotesque | 500, 700, 800 |
| Fun | DM Sans | 400, 500, 700 |

## States the mocks don't show

The mocks are the happy path. Build these states in each skin's own style (Pro: hairlines, amber tags,
an occasional pencil note; Fun: stickers and chunky cards).

**Loading**
- First load of Explore: skeleton rows in the layout's shape (Pro: pale hairline bars; Fun: cream blocks with outlines). No spinners on whole screens.
- Ember actions (Get bid brief, Ask): say what Ember is doing and what it will cost: "Reading the notice and 2 attachments · about 5¢".
  Briefs take 5–20 seconds; show progress and allow Cancel (a canceled call isn't added to the spend if no usage came back).

**Empty**
- No good fits today: "Nothing fits today" plus the one change that would help most, computed in code
  ("12 more within 100 mi", "Add Grounds: 74 open").
- A category with nothing in the radius: show the nearest ones and their distance.
- Saved is empty: one line on how to save (the bookmark on a notice) and a link to Best bets.

**Errors**
- Ember call failed or timed out: keep the user where they were, show an amber message ("Ember couldn't answer. Try again."), and don't charge the spend meter.
- Invalid or missing key: the action explains and links to Settings → Keys. Demo answers stay available.
- A quote that fails the check: the item stays, labeled "Check this" in amber, without the quote.
- SAM.gov limit reached: the brief continues from the description and says "Attachments not read today".
- Notice files (below "Also in the file"; Pro "Attachments", Fun "Files on SAM.gov"): "Checking SAM.gov for files…"
  while the listing loads; an amber "Couldn't reach SAM.gov's list of files." with Try again; "SAM.gov lists no
  public files for this notice."; on web, a line and Open on SAM.gov; on a made-up demo notice, a line saying it has none.
  "Ember reads it" is in the good color; reasons a file isn't read are muted, not amber.
- Search Ember failure: falls back to keywords and says so under the filter chips (the prototype already does this).

**Where (city and radius)**
- Search results start with a where bar: "Any distance from San Antonio, TX · Change" (the business's city,
  closest first). It's the only way to say where: the search box reads the work, never a place.
  Near you keeps the mock's count and 25/50/100 control and adds one line under it: "Around San Antonio, TX · Change".
  Explore's lead carries the same one-line control, "Within 50 mi of San Antonio, TX · Change" (Pro: under
  "Today's lead"; Fun: at the bottom of the lemon card, and in "Nothing fits today"). Because good fits are defined
  by the business's radius, this one saves: it's the business's area, the same as Set up. Search and Near you
  look elsewhere for that screen only.
- Both open the same sheet: a "City, ST" field with suggestions from every U.S. place (the data's state first),
  "Use my business's city", 25 / 50 / 100 mi (plus Any on search), and a button that says what it will apply.
  A place always carries its state, picked from the list or typed with it; a name alone is never filled in, even when
  only one state has it. Set up and the picker say so in amber ("Kalamazoo" needs its state: pick "Kalamazoo, MI").
  A Finish that can't go ahead never fails silently: the field and its note scroll into view, take focus and are
  read out (a live region). The Fun Explore mock's search placeholder ("Ask: cleaning near me, no clearance") is
  deliberately "Ask: easy cleaning, no clearance" now: the search box reads the work, never a place.
- With a radius, notices farther out and notices that don't say where the work is are counted under the bar,
  each with a one-tap way to include them ("34 more beyond 50 mi · Any distance", "12 don't say where · Show them too").

**Tap a number, get the list**
- Every count you can see leads to its notices, and the list always holds exactly that many (tests check it).
- Due when: each week bar with notices is a button that opens that week's notices, soonest first. A line under the
  chart says so ("Tap a bar to list that week's notices"), and "N more have no deadline yet" has "See them".
- Across US and Where: state bars and map tiles open that state's notices for the line of work. The business's state
  always shows under the top 5; "Show all N states" lists the rest in place. Where the data has only a count (the demo's
  other states, or any other state in a state edition), the tap says so and never opens an empty list. Tiles are smaller
  than 44 px, so the bars (each at least 44 px, with a screen-reader label) are the accessible way in.
- Near you: each "By distance" row opens its notices, closest first ("Tap a row to list its notices" under the heading),
  and "N notices name no place of work" has "See them".
- Short lists end with "See all N" (Top 3 picks, Within N mi, Soonest you can still make, Stated values, Where's Near
  me). It opens the whole list in the same order, so the first rows are the ones just seen. No "Load more": every
  notice is already on the device and the list builds rows as they scroll in.

**Demo mode and data age**
- Demo mode is labeled where it matters: Pro shows a mono "DEMO DATA" tag in the masthead's date line; Fun shows a sticker.
  Saved answers are labeled "saved answer". Free-text questions without a key ask the user to add one.
- The Explore date line shows the data date ("Texas edition · data from Nov 25"). Older than 2 days: an amber note.

**Motion** (all of it off when `MediaQuery.disableAnimations` is true)
- Ask sheet: slides up in 250 ms (ease-out) while the scrim fades in; drag down to close.
- Pencil marks draw themselves (stroke reveal, ~400 ms) the first time a notice opens, then stay still.
- Brief stamp: lands once (scale 1.15 → 1, slight rotate) when the brief finishes.
- Skin switch: 200 ms crossfade.
- Fun cards and buttons press down on tap (shadow shrinks, card shifts 2 px).

**Sizes**
- The mocks are 390 wide. On wider phones keep content at most 480 wide and centered. Tablets are out of scope.
- Text scaling up to 130% must wrap, never clip. Touch targets stay at least 44 px.
