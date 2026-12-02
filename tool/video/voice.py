"""Voices the narration in docs/DEMO_VIDEO.md with ElevenLabs, one clip per shot-list row.

    ELEVENLABS_API_KEY=… python3 tool/video/voice.py --out OUT/voice [--voice VOICE_ID]

Each clip is cached by a hash of its exact text, voice, model and settings, so a rerun only pays for
lines that changed. Writes OUT/voice/lines.json (start, slot, text, file, seconds, end: where the voice stops) for compose.py
--voice, and says which lines, if any, run longer than their slot. The key is read from the
environment and never printed.
"""
import argparse
import array
import hashlib
import json
import math
import os
import re
import subprocess
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SARAH = "EXAVITQu4vr4xnSDxMaL"  # ElevenLabs premade voice: calm, clear, American
MODEL = "eleven_multilingual_v2"
SETTINGS = {"stability": 0.6, "similarity_boost": 0.75, "style": 0.0, "use_speaker_boost": True}
SAY = {"SAM.gov": "SAM dot gov"}  # how a word is spoken, where the spelling misleads


# Lines that start before their cut (seconds), so they aren't sped up: "Next, a live call to Ember: the bid brief reads the
# notice and all four PDFs" starts while the PDFs are still on screen, "Maria wants more details on the notice" follows
# the 1:54 line with the usual short pause, and "When I ask the budget" lands as the question is typed.
EARLY = {103: 0.9, 127: 0.1, 147: 1.45}  # 1:43, 2:07, 2:27


def placement(line):
    """Where a voiced line sits in the video: (seconds from the start, tempo). A breath after each cut
    (more after the title fades in), or earlier where EARLY says so; a line that would overrun its slot
    is sped up, at most 12%."""
    lead = 0.6 if line["start"] == 0 else -EARLY.get(line["start"], -0.35)
    room = line["slot"] - lead - 0.25
    return line["start"] + lead, min(1.12, max(1.0, line.get("end", line["seconds"]) / room))


def rows():
    """(start seconds, slot seconds, text) for each narration row of the shot list."""
    out = []
    for line in (ROOT / "docs" / "DEMO_VIDEO.md").read_text().splitlines():
        m = re.match(r"\| (\d):(\d\d)–(\d):(\d\d) \|", line)
        if not m:
            continue
        a, b = int(m[1]) * 60 + int(m[2]), int(m[3]) * 60 + int(m[4])
        text = line.split("|")[4].strip().strip('"“”')
        out.append((a, b - a, text))
    return out


def spoken(text):
    for k, v in SAY.items():
        text = text.replace(k, v)
    return text


def seconds(path):
    r = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
                       capture_output=True, text=True, check=True)
    return float(r.stdout.strip())


def voice_end(path):
    """Where to cut a clip (seconds): a breath after its last sound. ElevenLabs clips can end with a
    pop in their last few milliseconds, so the cut always stays 0.1 s clear of the end."""
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", "16000", "-f", "s16le", "-"],
                         capture_output=True, check=True).stdout
    x = array.array("h", raw)
    hop, n = 160, len(x) // 160  # 10 ms
    loud = [i for i in range(n - 6)  # the last 60 ms is where the pop is
            if math.sqrt(sum(v * v for v in x[i * hop:(i + 1) * hop]) / hop) > 32768 * 10 ** (-45 / 20)]
    last = (loud[-1] + 1) * 0.01 if loud else len(x) / 16000
    return round(min(last + 0.15, len(x) / 16000 - 0.1), 3)


def tts(text, voice, prev, nxt, key):
    body = {"text": text, "model_id": MODEL, "voice_settings": SETTINGS, "previous_text": prev, "next_text": nxt}
    req = urllib.request.Request(
        f"https://api.elevenlabs.io/v1/text-to-speech/{voice}?output_format=mp3_44100_128",
        data=json.dumps(body).encode(), headers={"xi-api-key": key, "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--voice", default=SARAH, help="an ElevenLabs voice id (default: Sarah)")
    a = ap.parse_args()
    key = os.environ.get("ELEVENLABS_API_KEY", "")
    a.out.mkdir(parents=True, exist_ok=True)
    lines, paid = [], 0
    rs = rows()
    for i, (start, slot, text) in enumerate(rs):
        say = spoken(text)
        tag = hashlib.sha1(json.dumps([a.voice, MODEL, SETTINGS, say]).encode()).hexdigest()[:10]
        f = a.out / f"{i + 1:02d}-{tag}.mp3"
        if not f.exists():
            if not key:
                raise SystemExit("ELEVENLABS_API_KEY is not set")
            prev = spoken(rs[i - 1][2]) if i else ""
            nxt = spoken(rs[i + 1][2]) if i + 1 < len(rs) else ""
            f.write_bytes(tts(say, a.voice, prev, nxt, key))
            paid += len(say)
        s = seconds(f)
        lines.append({"start": start, "slot": slot, "text": text, "file": str(f), "seconds": round(s, 2), "end": voice_end(f)})
        flag = "  ← longer than its slot" if s > slot - 0.6 else ""
        print(f"{start // 60}:{start % 60:02d}  {s:5.1f} s of {slot} s{flag}")
    (a.out / "lines.json").write_text(json.dumps(lines, indent=1))
    print(f"{paid} characters sent to ElevenLabs this run ({sum(len(spoken(t)) for _, _, t in rs)} in the script)")


if __name__ == "__main__":
    main()
