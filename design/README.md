# Design files

- `tokens.json`: colors, fonts, radii, shadows and rules for both skins, plus the map color bins.
- `screens/*.png`: a picture of every mock at 2x (780 × 1688). **This is the visual target.**
- `mocks/Pro-*.dc.html` and `mocks/Fun-*.dc.html`: the 14 screens in each skin (12 plus two Ask Ember states), exported from the design canvas.

Open a mock in a browser. It references `./support.js` from the design tool, which isn't included and
isn't needed: the screen is plain HTML with inline styles, so sizes, colors and copy can be read directly.
Every screen is 390 × 844. Use the PNG to see it and the HTML to read exact values. (Opened offline, the HTML
falls back to system fonts; the PNGs were rendered with the real fonts.)

States the mocks don't show (loading, empty, errors, demo mode, motion) are specified in `docs/DESIGN.md`.

| Screen | File |
|---|---|
| 1 Set up | `*-Setup.dc.html` |
| 2 Explore | `*-Explore.dc.html` |
| 2a Browse all | `*-BrowseAll.dc.html` |
| 3 Best bets | `*-Category.dc.html` |
| 3b Near you | `*-CatNear.dc.html` |
| 3c Due when | `*-CatDue.dc.html` |
| 3d Across US | `*-CatUS.dc.html` |
| 4 Notice | `*-Notice.dc.html` |
| 4a Ask Ember | `*-Ask.dc.html` |
| 4b Ask: not in the notice | `*-AskOfficer.dc.html` |
| 5 Brief | `*-Brief.dc.html` |
| 6 Where | `*-Where.dc.html` |
| 7 Saved | `*-Saved.dc.html` |
| 8 Settings | `*-Settings.dc.html` |

Counts in the mocks are sample numbers, and the notices are made up.
