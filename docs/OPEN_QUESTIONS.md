# Open questions

Each one has a default, so building isn't blocked. Replace the default when the owner decides.

| # | Question | Why it matters | Default until answered |
|---|---|---|---|
| 1 | ~~What exactly does the Meta Model API support?~~ **Answered in M0** (see `CLAUDE.md`): OpenAI-compatible, `muse-ember-1.0`, JSON mode, PDF file parts and `prompt_cache_key` caching all work; it's a reasoning model. Rate limits still unknown | Ask Ember's cost and the brief's attachment reading depend on it | Text-only fallback stays in case file parts fail for a given PDF |
| 2 | ~~What does the hackathon submission need?~~ **Answered** by the participant guide (event Details page, read Nov 29): a 3-minute demo video, a **public** GitHub repo, a project description, and proof of usage (a screenshot of the Meta Model API Usage page). A hosted build isn't required | The repo is **private** today and must be public before submitting; spending over $10 disqualifies | The checklist is in M7 of `BUILD_PLAN.md` |
| 3 | How do judges try it without a key? | They may not have one or want to paste one | **Built:** the app opens on labeled made-up demo data with saved Ember briefs and answers (76 briefs, 226 answers), works offline; one tap switches to the real national snapshot; a key unlocks live calls |
| 4 | Which platform do judges get? | Web may hit CORS; iOS needs signing | Android APK + a web build + the video. Verified: `api.meta.ai` allows CORS, so the web build can make live Ember calls; `api.sam.gov` doesn't, so web skips attachments. The APK needs a machine with the Android SDK (`flutter build apk`) |
| 5 | How much real data: Texas only, which categories? | Each enriched notice costs Ember credits | **Answered:** every open notice in the US (10,257 on Nov 25), all read by Ember for $5.72. The file is 37 MB, bundled for the demo; after the hackathon the app downloads it instead |
| 6 | Where does `notices.json` live after the demo? | The repo is private, so raw GitHub links won't work for others | Bundle a snapshot in the app; a Settings URL is optional |
| 7 | Read attachments by default? | SAM.gov public keys have a low daily limit; PDFs cost more tokens | Only when the user taps Get bid brief or asks, and only with their own SAM.gov key |
| 8 | Ask Ember limits | Long chats add cost | No hard limit; show the cost per answer; history kept per notice on the device |
| 9 | "Draft my reply" for Sources sought: in v1? | High value, but it's writing, which we said is out of scope | In v1 as a short draft Maria edits; the app never sends it |
| 10 | Brand: is "Public Purse" clear to use? | "Public Purchase" is an existing government e-procurement site; there's a podcast "Winning the Public Purse" | Use it for the hackathon; run a USPTO trademark search and a domain check before going further |
| 11 | Persona details for the demo (Maria's Clean Co., largest job $300K a year) | The fit logic uses the profile | Keep the demo persona; it's editable in Set up |
| 12 | Default skin | Sets the first impression | Pro by default, Fun in Settings → Look |
