"""Builds the 3-minute demo video: the app on the left in a phone frame, the matching
explanation on the right, title and summary cards full width (plan: docs/DEMO_VIDEO.md).

    (cd app && FILM_OUT=$PWD/../OUT/rec flutter test test/demo_film_test.dart)   # film the app scenes
    python3 tool/video/compose.py --rec OUT/rec --out OUT  [--live phone.mp4] [--spend "about $8.28 of $10"]

Writes OUT/public_purse_demo.mp4 (1920x1080, 30 fps, silent audio track for your voice-over)
and OUT/narration.srt (the draft narration from docs/DEMO_VIDEO.md, timed to the video).
0:41-2:44 comes from the filmed "opening" and "live" scenes (real data; live Ember calls in the
second); --live replaces 1:54-2:44 with a phone recording instead.

Every number on the cards comes from the repo (sources in docs/DEMO_VIDEO.md); the terminal
lines are an excerpt of the real pipeline log from the national read on Nov 26, 2026.
"""
import argparse
import html
import json
import re
import shutil
import subprocess
from pathlib import Path

import voice  # tool/video/voice.py

ROOT = Path(__file__).resolve().parents[2]
FONTS = ROOT / "app" / "assets" / "fonts"

# Phone screen on the left (the 390x844 recording at 780x1688, scaled to fit).
SCR_X, SCR_Y, SCR_W, SCR_H, BEZEL = 258, 80, 425, 920, 14

C = dict(navy="#0E2A47", bg="#F3F5F8", ink="#14202E", muted="#4D5A6A", line="#D6DDE6", gold="#D6AE45",
         gold_dark="#7D5C0F", gold_tint="#F8EFD6", green="#17694A", green_tint="#E5F3EC", on_navy="#BFCADB",
         term="#0A1626")

CRITERIA = ["Impact", "Muse Ember", "Technical depth", "Demo"]
REPO = "github.com/littlepaprikalab/publicpurse"

# ---------------------------------------------------------------- the story, segment by segment
# rail: (done, now) indexes into CRITERIA.

PANELS = {
    "scale": dict(
        rail=({0}, 1), tag="Muse Ember · cheap enough to run on everything",
        big="$5.72", head="Every open federal notice in the US, sorted and read",
        body=["10,229 of the 10,257 read by Ember: the key facts, a plain summary and an exact quote for each claim. (16 were declined by its content filter; 12 had no text.)",
              "Code sorts them into 34 lines of work and maps them.",
              "Reads are cached, so a refresh pays only for new or changed notices."],
        chips=["Real SAM.gov data", "Nov 25, 2026 snapshot"],
        src="README → How Ember is used · backend/data/ledger.json"),
    "impact": dict(
        rail=({1}, {0, 2}), tag="Impact · technical depth",
        head="Maria's evening: the real notices worth it",
        body=["Maria, an example business owner, runs a small building-repair company in Washington, DC. Every notice is real (SAM.gov, Nov 25 snapshot).",
              "25 of the 10,257 fit her trades, her certifications and her calendar. Or she asks in plain English: Ember turns the words into filters, live, for under 1¢.",
              "Then construction within 50 miles, a week's deadlines (tap a bar for its notices), the whole country, and the easy wins.",
              "Every count, distance and ranking is computed in code from the data."],
        chips=["No account", "Any state", "Runs on her phone", "Her key stays on it"],
        src="Real SAM.gov notices · app/assets/notices.json"),
    "receipts": dict(
        rail=({0, 1}, 2), tag="Technical depth · receipts",
        head="Every mark is a quote, checked by code before it's drawn",
        body=["Ember's red pencil marks the notice's own words. If a quote isn't in the notice word for word, the pencil doesn't draw it.",
              "Past awards from USAspending.gov and SAM.gov: 85 similar Maryland contracts in three years, and what they were worth.",
              "The notice itself is 109 words. The details are in its four PDFs, which Ember reads next."],
        src="app/lib/services/quote_check.dart · verify_evidence in backend/pipeline.py"),
    "decide": dict(
        rail=({1, 2}, 0), tag="Impact · decide, live",
        head="A go/no-go memo from a live Ember call",
        body=["In the phone app, the brief reads the notice and all four PDFs (3 MB): beyond text.",
              "MAYBE: attend the mandatory site visit, and check she can take on 347,979 square feet of paving when her largest job is $300K.",
              "Findings carry quotes (a quote from a PDF says \"from the attachment\") and dated next steps."],
        chips=["You decide, price and submit"],
        src="Bid brief: BID, MAYBE or PASS"),
    "live": dict(
        rail=({0, 1, 2}, 3), tag="Demo · live on a real notice",
        head="Live, with its real cost on screen",
        body=["\"What's the catch?\" From the PDFs: two recent, verifiable projects, bonds, and the lowest acceptable price wins. Being new to federal work doesn't count against her.",
              "\"What's the budget?\" Not in the notice or its PDFs, so Ember says so and drafts a question for the contracting officer.",
              "Follow-ups reuse Ember's prompt cache: in this take, 2.6¢ for the first question, 0.1¢ for the next."],
        src="docs/ARCHITECTURE.md → attachments and caching"),
}

# Lines starting with "# " are our labels, drawn dimmer; the rest is the log, verbatim.
TERM_LINES = [
    "# the national read, 06:52 UTC",
    "73,086 rows -> 10,257 open solicitations",
    "  read 10,000 of 10,066; spend this run $5.6582",
    "Wrote data/notices_us.json: 10,257 notices, 13 Unclear, 32 category summaries. "
    "Spend this run $5.7134, all runs $6.2409 over 10475 calls (ledger in data/ledger.json)",
    "# the final rebuild, after filling the gaps, 07:49 UTC",
    "Filled fields for 10,229 notices (739 had a quote that didn't check out). Spend this run $0.0008",
    "Wrote data/notices_us.json: 10,257 notices, 13 Unclear, 34 category summaries. "
    "Spend this run $0.0008, all runs $6.2473 over 10483 calls (ledger in data/ledger.json)",
]
TERM_TIMES = (0.6, 0.8, 0.9, 1.4, 0.7, 1.1, 1.5)  # seconds each line takes to appear; the rest holds


# Zoom strips, in the 780x1688 recording: the red pencil on the Beltsville notice; the brief's MAYBE
# stamp, its pencil note ("Attend mandatory site visit") and the paving risk; the brief's first finding
# (the site visit, with its quote).
CATCH_ZOOM = (30, 600, 720, 400)
VERDICT_ZOOM = (40, 600, 700, 520)
SITE_ZOOM = (30, 680, 720, 370)

# Re-timed takes of a filmed scene, so the phone stays on what the narration names: ("play", from, to),
# ("hold", at, seconds) or ("fade",) for a dissolve into the next step. Nothing after them moves in time.
REMAPS = {
    # The brief appears, then holds on its verdict while "attend the mandatory site visit" is said.
    "live-verdict": ("live", [("play", 0, 5.4), ("hold", 5.4, 30)]),
    # Holds on the first finding (the site visit) for "the site visit on December seventh", scrolls to
    # the references and bonds, then rejoins the take where it was (live 18.6 at 2:01.6).
    "live-findings": ("live", [("hold", 10.0, 4.6), ("play", 10.0, 13.0), ("fade",), ("play", 18.6, None)]),
}


def segments(live_clip):
    """(seconds, kind, details). Adds up to 175 s (the rules allow 180)."""
    return [
        (4, "card", "title"),
        (8, "card", "stakes"),
        (11, "card", "why"),
        (10, "term", None),
        (8, "split", ("scale", [("browse", 0, 4), ("where", 0, 4)])),
        # Real data (app/test/demo_film_test.dart): the "opening" (no Ember calls), then the "live" scene,
        # which starts on the Beltsville notice where the opening ends.
        (41, "split", ("impact", [("opening", 0, 41)])),
        (21, "split", ("receipts", [("opening", 41, 21, (5.0, 9.4, CATCH_ZOOM))])),  # zoom: the red pencil
        (11, "split", ("decide", [("live-verdict", 0, 11, (4.5, 10.6, VERDICT_ZOOM))])),  # zoom: the verdict
        (50, "live", live_clip) if live_clip else (50, "split", ("live", [("live-findings", 0, 50, (0.9, 4.6, SITE_ZOOM))])),
        (11, "card", "end"),
    ]


# ---------------------------------------------------------------- HTML
def css():
    faces = [("Source Serif 4", "SourceSerif4-600.ttf", 600), ("Source Serif 4", "SourceSerif4-700.ttf", 700),
             ("Public Sans", "PublicSans-400.ttf", 400), ("Public Sans", "PublicSans-600.ttf", 600),
             ("Public Sans", "PublicSans-700.ttf", 700), ("IBM Plex Mono", "IBMPlexMono-400.ttf", 400),
             ("IBM Plex Mono", "IBMPlexMono-600.ttf", 600)]
    ff = "".join(f"@font-face{{font-family:'{n}';src:url('file://{FONTS / f}');font-weight:{w}}}" for n, f, w in faces)
    return ff + f"""
*{{box-sizing:border-box;margin:0;padding:0}}
html,body{{width:1920px;height:1080px;overflow:hidden;background:transparent}}
body{{font-family:'Public Sans';color:{C['ink']}}}
.serif{{font-family:'Source Serif 4'}} .mono{{font-family:'IBM Plex Mono'}}
.rail{{display:flex;gap:12px;flex-wrap:wrap}}
.chip{{font-family:'IBM Plex Mono';font-size:19px;letter-spacing:.06em;text-transform:uppercase;padding:7px 16px;border-radius:999px;border:2px solid {C['line']};color:{C['muted']}}}
.chip.done{{background:{C['green_tint']};border-color:{C['green_tint']};color:{C['green']}}}
.chip.now{{background:{C['navy']};border-color:{C['navy']};color:#fff}}
.dark .chip{{border-color:#2B4566;color:{C['on_navy']}}}
.dark .chip.done{{background:#1E4A3A;border-color:#1E4A3A;color:#BFE8D3}}
.dark .chip.now{{background:{C['gold']};border-color:{C['gold']};color:{C['navy']}}}
"""


def rail_html(done, now):
    now = now if isinstance(now, (set, frozenset)) else {now}  # one criterion, or several at once
    out = []
    for i, name in enumerate(CRITERIA):
        cls = "now" if i in now else "done" if i in done else ""
        mark = "✓ " if i in done and i not in now else ""
        out.append(f'<span class="chip {cls}">{mark}{html.escape(name)}</span>')
    return f'<div class="rail">{"".join(out)}</div>'


def page(body, extra=""):
    return f"<!doctype html><html><head><meta charset='utf-8'><style>{css()}{extra}</style></head><body>{body}</body></html>"


def split_bg(p, label="The app's real screens, filmed frame by frame", placeholder=False):
    done, now = p["rail"]
    big = f'<div class="big serif">{html.escape(p["big"])}</div>' if p.get("big") else ""
    body = "".join(f"<li>{html.escape(t)}</li>" for t in p["body"])
    chips = "".join(f'<span class="tag">{html.escape(t)}</span>' for t in p.get("chips", []))
    term = ""
    if p.get("term"):
        term = '<pre class="mini mono">' + "\n".join(html.escape(t) for t in p["term"]) + "</pre>"
    ph = ""
    if placeholder:
        ph = f"""<div class="ph" style="left:{SCR_X}px;top:{SCR_Y}px;width:{SCR_W}px;height:{SCR_H}px">
          <div class="mono" style="color:{C['gold']};font-size:20px;letter-spacing:.1em">YOUR PHONE RECORDING</div>
          <div class="serif" style="font-size:40px;margin:18px 0">40 seconds, live</div>
          <div style="font-size:21px;line-height:1.45;color:{C['on_navy']}">Real notice · Get bid brief · a follow-up question · one the notice doesn't answer.<br><br>Re-run compose.py with --live clip.mp4</div></div>"""
    extra = f"""
.left{{position:absolute;left:0;top:0;width:940px;height:1080px;background:{C['navy']}}}
.cap{{position:absolute;left:0;width:940px;top:1030px;text-align:center;font-family:'IBM Plex Mono';font-size:17px;color:{C['on_navy']};letter-spacing:.04em}}
.right{{position:absolute;left:940px;top:0;width:980px;height:1080px;background:{C['bg']};padding:72px 80px 0 76px}}
.kicker{{font-family:'IBM Plex Mono';font-size:22px;letter-spacing:.1em;text-transform:uppercase;color:{C['gold_dark']};margin-top:58px}}
.big{{font-size:132px;font-weight:700;color:{C['navy']};line-height:1;margin-top:18px}}
.head{{font-family:'Source Serif 4';font-weight:600;font-size:54px;line-height:1.12;margin-top:16px;color:{C['ink']}}}
ul{{list-style:none;margin-top:30px}}
li{{font-size:29px;line-height:1.42;margin-top:16px;padding-left:34px;position:relative}}
li:before{{content:'';position:absolute;left:0;top:15px;width:12px;height:12px;background:{C['gold']}}}
.tags{{margin-top:30px;display:flex;flex-wrap:wrap;gap:10px}}
.tag{{font-family:'IBM Plex Mono';font-size:20px;padding:8px 14px;background:#E7EDF5;color:{C['navy']};border-radius:6px}}
.mini{{margin-top:26px;background:{C['term']};color:#D6DDE6;font-size:21px;line-height:1.5;padding:18px 24px;border-radius:10px;width:560px}}
.src{{position:absolute;left:76px;right:80px;bottom:48px;font-family:'IBM Plex Mono';font-size:18px;color:{C['muted']};border-top:2px solid {C['line']};padding-top:16px;display:flex;justify-content:space-between}}
.src span:last-child{{white-space:nowrap;padding-left:24px}}
.ph{{position:absolute;background:#0A1626;color:#fff;padding:60px 40px;display:flex;flex-direction:column;justify-content:center;text-align:left}}
"""
    body_html = f"""<div class="left"></div>{ph}<div class="cap">{html.escape(label)}</div>
<div class="right">{rail_html(done, now)}<div class="kicker">{html.escape(p['tag'])}</div>{big}
<div class="head">{html.escape(p['head'])}</div><ul>{body}</ul>{'<div class="tags">' + chips + '</div>' if chips else ''}{term}
<div class="src"><span>{html.escape(p['src'])}</span><span>Public Purse</span></div></div>"""
    return page(body_html, extra)


def bezel():
    x, y = SCR_X - BEZEL, SCR_Y - BEZEL
    return page(f"""<div style="position:absolute;left:{x}px;top:{y}px;width:{SCR_W + 2 * BEZEL}px;height:{SCR_H + 2 * BEZEL}px;
      border:{BEZEL}px solid #070F1A;border-radius:58px;box-shadow:0 0 0 2px #2B4566,0 30px 80px rgba(0,0,0,.45)"></div>""")


def card(kind, spend, by=""):
    dark = "body{background:" + C["navy"] + ";color:#fff}"
    if kind == "title":
        return page(f"""<div class="dark" style="padding:0 150px;height:1080px;display:flex;flex-direction:column;justify-content:center">
          <div class="mono" style="color:{C['gold']};font-size:26px;letter-spacing:.14em">MUSE EMBER HACKATHON · BUILT NOV 23 – DEC 2, 2026</div>
          <div class="serif" style="font-size:150px;font-weight:700;margin-top:24px;line-height:1">Public Purse</div>
          <div style="font-size:46px;margin-top:30px;color:{C['on_navy']}">Find your share of federal work.</div>
          {f'<div style="margin-top:64px;padding-top:28px;border-top:2px solid #2B4566;width:720px;font-size:40px;font-weight:600">{html.escape(by)}</div><div class="mono" style="font-size:22px;margin-top:10px;color:{C["on_navy"]};letter-spacing:.08em">SOLO BUILD</div>' if by else ''}
          <div class="mono" style="font-size:28px;margin-top:44px;color:{C['gold']}">{REPO}</div>
          <div class="mono" style="position:absolute;bottom:60px;font-size:18px;color:{C['on_navy']}">An independent tool, not affiliated with SAM.gov or any agency.</div></div>""", dark)
    if kind == "stakes":
        stat = lambda n, t: f"""<div style="flex:1"><div class="serif" style="font-size:150px;font-weight:700;color:{C['navy']};line-height:1">{n}</div>
          <div style="font-size:36px;line-height:1.3;margin-top:18px;max-width:640px">{t}</div></div>"""
        return page(f"""<div style="background:{C['bg']};height:1080px;padding:80px 150px">{rail_html(set(), 0)}
          <div class="mono" style="font-size:24px;letter-spacing:.1em;color:{C['gold_dark']};margin-top:70px">THE STAKES</div>
          <div style="display:flex;gap:80px;margin-top:30px">{stat('3,583', 'open federal notices are set aside for small businesses')}
          {stat('~39,000', 'contracts for commercial building work alone were awarded in the last three years')}</div>
          <div class="serif" style="font-size:60px;font-weight:600;margin-top:110px;color:{C['ink']}">But finding yours is hard.</div>
          <div class="mono" style="position:absolute;bottom:56px;font-size:19px;color:{C['muted']}">SAM.gov Contract Opportunities, Nov 25, 2026 · USAspending.gov and SAM.gov award notices since Nov 26, 2023 (NAICS 236220)</div></div>""")
    if kind == "why":
        row = lambda head, body: f"""<div style="display:flex;gap:56px;padding:30px 0;border-top:2px solid {C['line']}">
          <div class="serif" style="width:560px;font-size:46px;font-weight:600;line-height:1.15;color:{C['navy']}">{head}</div>
          <div style="flex:1;font-size:30px;line-height:1.4">{body}</div></div>"""
        code = lambda t: f'<div class="mono" style="font-size:25px;background:#E7EDF5;color:{C["ink"]};padding:6px 12px;margin:4px 0;display:inline-block">{html.escape(t)}</div>'
        return page(f"""<div style="background:{C['bg']};height:1080px;padding:80px 150px">{rail_html(set(), 0)}
          <div class="mono" style="font-size:24px;letter-spacing:.1em;color:{C['gold_dark']};margin:56px 0 18px">WHY FINDING YOUR SHARE IS HARD</div>
          {row('Titles read like codes', code('BHC PHIII') + '<br>' + code('Y--NAMA 326209 East Potomac Seawall Design Build'))}
          {row('2 in 3 don’t say where the work is', '6,614 of the 10,257 open notices give only the contracting office’s city.')}
          {row('The deal-breakers are buried', 'A mandatory site visit, a clearance, bonding, a set-aside written as ' + code('SDVOSB Set-Aside (FAR 19.14)') + ' : in long notices and their PDF attachments.')}
          <div class="mono" style="position:absolute;bottom:56px;font-size:19px;color:{C['muted']}">Real SAM.gov notices, Nov 25, 2026 snapshot · app/assets/notices.json</div></div>""")
    if kind == "end":
        rows = [("Impact", "3,583 open federal notices set aside for small businesses; from notice to go/no-go in one tap"),
                ("Muse Ember", "10,229 notices read for $5.72 · PDF attachments read natively · prompt cache for follow-ups"),
                ("Technical depth", "Every claim quotes the notice; code checks each quote, twice, and flags what it can't find"),
                ("Demo", "Live on a real notice, with its real cost")]
        r = "".join(f"""<div style="display:flex;gap:36px;padding:14px 0;border-top:2px solid #2B4566">
          <div class="mono" style="width:300px;color:{C['gold']};font-size:21px;letter-spacing:.08em;text-transform:uppercase;padding-top:4px">✓ {html.escape(a)}</div>
          <div style="flex:1;font-size:27px;line-height:1.3">{html.escape(b)}</div></div>""" for a, b in rows)
        return page(f"""<div class="dark" style="height:1080px;padding:70px 150px">{rail_html({0, 1, 2, 3}, -1)}
          <div class="serif" style="font-size:76px;font-weight:700;line-height:1.08;margin:34px 0 14px">The bid team a small business can't afford.</div>
          <div style="font-size:31px;line-height:1.35;color:{C['on_navy']};margin-bottom:26px;max-width:1500px">Public Purse reads over 10,000 open federal notices, finds the few you can win, and quotes the notice behind every claim.</div>{r}
          <div class="mono" style="margin-top:34px;font-size:46px;color:{C['gold']}">{REPO}</div>
          <div class="mono" style="position:absolute;bottom:56px;left:150px;right:150px;font-size:21px;color:{C['on_navy']};line-height:1.6">
          Built Nov 23 – Dec 2, 2026 by {html.escape(by or 'its builder')} · {html.escape(spend)} · You decide, price and submit.</div></div>""", dark)
    raise ValueError(kind)


def term_card(n_lines, final):
    lines = "\n".join(f'<span style="color:#8FA3BD;font-style:italic">{html.escape(t)}</span>' if t.startswith("# ")
                      else html.escape(t) for t in TERM_LINES[:n_lines])
    caret = "" if final else '<span style="background:#D6DDE6">&nbsp;</span>'
    stat = f"""<div class="serif" style="font-size:60px;font-weight:700;color:{C['gold']};margin-top:30px">10,229 notices read · $5.72 · under 0.1¢ each</div>""" if final else ""
    return page(f"""<div class="dark" style="height:1080px;padding:80px 150px">{rail_html({0}, 1)}
      <div class="serif" style="font-size:60px;font-weight:700;margin-top:44px">Muse Ember read the open notices across the US.</div>
      <div style="margin-top:28px;background:{C['term']};border:2px solid #22344D;border-radius:16px;overflow:hidden">
        <div class="mono" style="background:#12233A;color:{C['on_navy']};font-size:18px;padding:12px 24px">backend/pipeline.py · Nov 26, 2026 · excerpts of the real log (labels in grey are ours)</div>
        <pre class="mono" style="white-space:pre-wrap;color:#D6DDE6;font-size:23px;line-height:1.5;padding:22px 28px;min-height:420px">{lines}{caret}</pre></div>{stat}</div>""",
                "body{background:" + C["navy"] + ";color:#fff}")


# ---------------------------------------------------------------- video
def run(*args):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *map(str, args)], check=True)


ENC = ["-r", "30", "-c:v", "libx264", "-crf", "18", "-preset", "medium", "-pix_fmt", "yuv420p"]
XF = 0.5  # each cut between shots dissolves over this long; nothing after it moves in time
SKIP_XF = 0.3  # and each "▶▶ N s later" skip inside a filmed scene, over this long


def still(png, dur, out, fade_in=0.0, fade_out=0.0):
    vf = ["format=yuv420p"]
    if fade_in:
        vf.append(f"fade=t=in:st=0:d={fade_in}")
    if fade_out:
        vf.append(f"fade=t=out:st={dur - fade_out}:d={fade_out}")
    run("-loop", "1", "-framerate", "30", "-t", dur, "-i", png, "-vf", ",".join(vf), *ENC, "-t", dur, out)


ZOOM_W, ZOOM_Y = 860, 540  # a zoomed-in strip of the phone, centered on the left half


def split(bg, bez, clip, start, dur, out, zoom=None):
    """The phone clip from `start` for `dur` seconds (last frame held if short), framed on bg.
    zoom = (from, to, (x, y, w, h)): between those seconds, a magnified strip of that part of the
    recording (in its own 780x1688 pixels) fades in over the phone, with a gold edge."""
    base = (f"[1:v]trim=start={start},setpts=PTS-STARTPTS,fps=30,tpad=stop_mode=clone:stop_duration={dur},"
            f"trim=duration={dur},setpts=PTS-STARTPTS")
    phone = (f"scale={SCR_W}:{SCR_H}:force_original_aspect_ratio=decrease:flags=lanczos,crop=min(iw\\,{SCR_W}):min(ih\\,{SCR_H}),"
             f"pad={SCR_W}:{SCR_H}:(ow-iw)/2:(oh-ih)/2:color=black")
    if zoom:
        t0, t1, (x, y, w, h) = zoom
        fc = (f"{base},split[s1][s2];[s1]{phone}[ph];"
              f"[s2]crop={w}:{h}:{x}:{y},scale={ZOOM_W}:-2:flags=lanczos,pad=iw+16:ih+16:8:8:color={C['gold']},format=rgba,"
              f"fade=t=in:st={t0}:d=0.35:alpha=1,fade=t=out:st={t1 - 0.35}:d=0.35:alpha=1[zm];"
              f"[0:v][ph]overlay={SCR_X}:{SCR_Y}[a];[a][2:v]overlay=0:0[b];"
              f"[b][zm]overlay=(940-w)/2:{ZOOM_Y}-h/2:enable='between(t,{t0},{t1})',format=yuv420p")
    else:
        fc = f"{base},{phone}[ph];[0:v][ph]overlay={SCR_X}:{SCR_Y}[a];[a][2:v]overlay=0:0,format=yuv420p"
    run("-loop", "1", "-framerate", "30", "-t", dur, "-i", bg, "-i", clip, "-loop", "1", "-framerate", "30", "-t", dur, "-i", bez,
        "-filter_complex", fc, *ENC, "-t", dur, out)


def soften(clip, skips, out):
    """A copy of a filmed scene where each skip (seconds, from the film's .skips.json) dissolves
    instead of cutting: the last frame before it holds while the new frames fade in."""
    ts = [0.0, *skips]
    ins, fc = [], []
    for i, a in enumerate(ts):
        ins += ["-i", clip]
        end, hold = (f":end={ts[i + 1]}", f",tpad=stop_mode=clone:stop_duration={SKIP_XF}") if i + 1 < len(ts) else ("", "")
        fc.append(f"[{i}:v]trim=start={a}{end},setpts=PTS-STARTPTS,fps=30,settb=AVTB{hold}[p{i}]")
    last = "p0"
    for i, t in enumerate(skips, 1):
        fc.append(f"[{last}][p{i}]xfade=transition=fade:duration={SKIP_XF}:offset={t}[x{i}]")
        last = f"x{i}"
    run(*ins, "-filter_complex", ";".join(fc), "-map", f"[{last}]", *ENC, out)


def remap(clip, steps, out):
    """A re-timed copy of a filmed scene (see REMAPS)."""
    parts = []  # (filter for one input, nominal seconds, fades in)
    fade = False
    for i, st in enumerate(steps):
        if st[0] == "fade":
            fade = True
            continue
        tail = SKIP_XF if i + 1 < len(steps) and steps[i + 1][0] == "fade" else 0
        if st[0] == "hold":
            _, t, secs = st
            f = (f"trim=start={t},setpts=PTS-STARTPTS,fps=30,trim=end_frame=1,"
                 f"tpad=stop_mode=clone:stop_duration={secs + tail},trim=duration={secs + tail}")
        else:
            _, a, b = st
            secs = (b - a) if b is not None else None
            f = f"trim=start={a}" + (f":end={b + tail}" if b is not None else "") + ",setpts=PTS-STARTPTS,fps=30"
        parts.append((f, secs, fade))
        fade = False
    ins, fc, last, t = [], [], None, 0.0
    for i, (f, secs, fades) in enumerate(parts):
        ins += ["-i", clip]
        fc.append(f"[{i}:v]{f},settb=AVTB,format=yuv420p[p{i}]")
        if last is None:
            last = f"p{i}"
        elif fades:
            fc.append(f"[{last}][p{i}]xfade=transition=fade:duration={SKIP_XF}:offset={t:.3f}[j{i}]")
            last = f"j{i}"
        else:
            fc.append(f"[{last}][p{i}]concat=n=2:v=1:a=0[j{i}]")
            last = f"j{i}"
        t += secs or 0
    run(*ins, "-filter_complex", ";".join(fc), "-map", f"[{last}]", *ENC, out)


def dissolves(n, durs):
    """Filter graph joining inputs 0..n-1 (each XF longer than its slot, but the last) with a
    dissolve at every cut. Returns (graph, output label)."""
    fc, last, t = [f"[{i}:v]fps=30,settb=AVTB,format=yuv420p[s{i}]" for i in range(n)], "s0", 0.0
    for i in range(1, n):
        t += durs[i - 1]
        fc.append(f"[{last}][s{i}]xfade=transition=fade:duration={XF}:offset={t:.3f}[d{i}]")
        last = f"d{i}"
    return ";".join(fc), last


def srt(out):
    """Narration rows of docs/DEMO_VIDEO.md as subtitles, for recording the voice-over."""
    rows = [l for l in (ROOT / "docs" / "DEMO_VIDEO.md").read_text().splitlines() if re.match(r"\| \d:\d\d–\d:\d\d \|", l)]
    ts = lambda m: f"00:{int(m.split(':')[0]):02d}:{int(m.split(':')[1]):02d},000"
    blocks = []
    for i, l in enumerate(rows, 1):
        cols = [c.strip() for c in l.split("|")]
        a, b = cols[1].split("–")
        blocks.append(f"{i}\n{ts(a)} --> {ts(b)}\n{cols[4].strip(chr(34) + '“”')}\n")
    out.write_text("\n".join(blocks))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rec", required=True, type=Path, help="folder with the filmed scenes (app/test/demo_film_test.dart)")
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--live", type=Path, help="your phone recording for 1:54-2:44 (50 s used)")
    ap.add_argument("--live-label", default="Live Ember calls · the app's real screens",
                    help="the caption under the live clip (say where it was recorded)")
    ap.add_argument("--by", default="Samantha Chan", help="the builder's name on the title card")
    ap.add_argument("--voice", type=Path, help="folder from tool/video/voice.py: lays each narration line in at its slot")
    ap.add_argument("--captions", type=Path, help="an .ass file from tool/video/captions.py: karaoke captions in a strip under the picture")
    ap.add_argument("--spend", default="about $8.28 of $10 spent (101.1M input and 13.5M output tokens on the usage page, at list prices)",
                    help="the spend line on the end card")
    a = ap.parse_args()
    out, cards, segs = a.out, a.out / "cards", a.out / "segments"
    for d in (cards, segs):
        shutil.rmtree(d, ignore_errors=True)
        d.mkdir(parents=True)

    jobs = []

    def add(name, text, transparent=False):
        (cards / f"{name}.html").write_text(text)
        jobs.append({"html": str(cards / f"{name}.html"), "png": str(cards / f"{name}.png"), "transparent": transparent})
        return cards / f"{name}.png"

    pngs = {k: add(k, card(k, a.spend, a.by)) for k in ("title", "stakes", "why", "end")}
    pngs["bezel"] = add("bezel", bezel(), transparent=True)
    for k, p in PANELS.items():
        live = k in ("decide", "live")
        pngs[k] = add(k, split_bg(p, a.live_label) if live else split_bg(p))
    filmed = (a.rec / "live.mp4").exists()
    live_panel = dict(PANELS["live"])
    ledger = a.rec / "live_ledger.json"
    if not a.live and ledger.exists():  # the filmed take's own costs, from the app's ledger
        name = lambda w: "brief" if w.startswith("Brief") else "officer draft" if w.startswith("Officer") else "answer"
        calls = " · ".join(f"{name(e['what'])} ${e['usd']:.4f}" for e in json.loads(ledger.read_text()))
        live_panel["body"] = live_panel["body"][:2] + [f"This take, all real calls: {calls}. The cheaper answer is the prompt cache."]
    pngs["live"] = add("live", split_bg(live_panel, a.live_label, placeholder=not (a.live or filmed)))
    for n in range(1, len(TERM_LINES) + 1):
        pngs[f"term{n}"] = add(f"term{n}", term_card(n, False))
    pngs["termend"] = add("termend", term_card(len(TERM_LINES), True))
    (cards / "jobs.json").write_text(json.dumps(jobs))
    subprocess.run(["node", str(ROOT / "tool" / "video" / "render_cards.js"), str(cards / "jobs.json")], check=True)

    # Shots: (seconds, how to film it into a file of that length). Each but the last is filmed XF
    # longer, so the next shot can dissolve in over it without anything moving in time.
    shots, total, soft = [], 0.0, {}

    def scene(name):
        """A filmed scene, with its skips softened if the film logged them."""
        if name in REMAPS and name not in soft:
            base, steps = REMAPS[name]
            soft[name] = segs / f"{name}.mp4"
            remap(scene(base), steps, soft[name])
        if name not in soft:
            clip, log = a.rec / f"{name}.mp4", a.rec / f"{name}.skips.json"
            skips = json.loads(log.read_text()) if log.exists() else []
            soft[name] = clip
            if skips:
                soft[name] = segs / f"{name}-soft.mp4"
                soften(clip, skips, soft[name])
        return soft[name]

    def terminal(dur, out):
        parts = []
        for n, s in zip(range(1, len(TERM_LINES) + 1), TERM_TIMES):
            parts.append(segs / f"term{n}.mp4")
            still(pngs[f"term{n}"], s, parts[-1])
        parts.append(segs / "termend.mp4")
        still(pngs["termend"], dur - sum(TERM_TIMES), parts[-1])
        (segs / "term.txt").write_text("".join(f"file '{p}'\n" for p in parts))
        run("-f", "concat", "-safe", "0", "-i", segs / "term.txt", "-c", "copy", out)

    for dur, kind, d in segments(a.live):
        total += dur
        if kind == "card":
            fade = dict(fade_in=0.6 if d == "title" else 0, fade_out=0.8 if d == "end" else 0)
            shots.append((dur, d, lambda n, out, d=d, fade=fade: still(pngs[d], n, out, **fade)))
        elif kind == "term":
            shots.append((dur, "term", lambda n, out: terminal(n, out)))
        elif kind == "split":
            panel, clips = d
            for name, start, length, *zoom in clips:
                shots.append((length, f"{panel}-{name}", lambda n, out, p=panel, c=name, s=start, z=zoom:
                              split(pngs[p], pngs["bezel"], scene(c), s, n, out, *z)))
        elif kind == "live":
            if d:
                shots.append((dur, "live", lambda n, out, d=d: split(pngs["live"], pngs["bezel"], d, 0, n, out)))
            else:
                shots.append((dur, "live", lambda n, out: run(
                    "-loop", "1", "-framerate", "30", "-t", n, "-i", pngs["live"], "-loop", "1", "-framerate", "30", "-t", n,
                    "-i", pngs["bezel"], "-filter_complex", "[0:v][1:v]overlay=0:0,format=yuv420p", *ENC, "-t", n, out)))
    files = []
    for i, (dur, name, make) in enumerate(shots):
        files.append(segs / f"{i:02d}-{name}.mp4")
        make(dur + (XF if i + 1 < len(shots) else 0), files[-1])
    ins = [arg for f in files for arg in ("-i", f)]
    fc, vid = dissolves(len(files), [s[0] for s in shots])
    final = out / "public_purse_demo.mp4"
    enc = ["-c:v", "libx264", "-crf", "18", "-preset", "medium", "-pix_fmt", "yuv420p"]
    if a.voice:
        lines = json.loads((a.voice / "lines.json").read_text())
        chains = []
        for i, ln in enumerate(lines):
            at, tempo = voice.placement(ln)  # shared with captions.py, so words and captions line up
            ms, end = int(at * 1000), ln.get("end", ln["seconds"])
            ins += ["-i", ln["file"]]
            # Cut where the voice stops (a clip can end in a pop) and ease in and out, so no line clicks.
            chains.append(f"[{len(files) + i}:a]asetpts=PTS-STARTPTS,atrim=end={end},afade=t=in:d=0.02,"
                          f"afade=t=out:st={max(0.0, end - 0.12):.3f}:d=0.12,"
                          f"atempo={tempo:.3f},aresample=48000,adelay={ms}|{ms}[v{i}]")
        mix = "".join(f"[v{i}]" for i in range(len(lines)))
        fc += ";" + ";".join(chains) + f";{mix}amix=inputs={len(lines)}:normalize=0,loudnorm=I=-16:TP=-1.5:LRA=11,apad=whole_dur={total}[aud]"
        if a.captions:
            # The picture shrinks a little (to 1738x978, centered on navy) so the captions get their own
            # strip and never cover the phone's buttons or a panel's sources.
            fc += (f";[{vid}]scale=1738:978:flags=lanczos,pad=1920:1080:91:0:color={C['navy']},"
                   f"ass={a.captions}:fontsdir={FONTS},format=yuv420p[vid]")
            vid = "vid"
        run(*ins, "-filter_complex", fc, "-map", f"[{vid}]", "-map", "[aud]",
            *enc, "-c:a", "aac", "-b:a", "160k", "-ar", "48000", "-t", total, "-movflags", "+faststart", final)
    else:
        run(*ins, "-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=48000", "-filter_complex", fc,
            "-map", f"[{vid}]", "-map", f"{len(files)}:a", *enc, "-c:a", "aac", "-b:a", "128k", "-t", total,
            "-movflags", "+faststart", final)
    srt(out / "narration.srt")
    print(f"wrote {final} ({total:.0f} s planned) and {out / 'narration.srt'}")


if __name__ == "__main__":
    main()
