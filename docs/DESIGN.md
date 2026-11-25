# Design

Source of truth, in order: `design/mocks/*.dc.html` (24 screens), `design/tokens.json`, this file.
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
- Ember's markup on the Notice screen highlights spans the pipeline found and verified (`evidence[]`).
  Margin notes come from the brief's risks or barriers.

## Screen notes

- **Explore (Pro):** the nameplate "Public Purse" is centered between a double rule. The section line
  "The Morning Bulletin" sits above it, and "Texas edition · date" below it.
- **Notice (Pro):** a manila case-file tab with the notice number; numbered form fields with typed (mono)
  values; Ember's markup of the description text; "Get bid brief · about 5¢".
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

## Copy voice

- Pro: plain, calm, newspaper or memo. "7 notices worth your evening." "Pursue: bid."
- Fun: playful but clear. "7 look winnable for you." "Show me what I can win."
- Both: short sentences, no jargon without a plain gloss (e.g. "Sources sought: reply, no bid").
