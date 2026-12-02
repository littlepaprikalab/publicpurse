"""Karaoke captions for the voice-over, burned in by compose.py --captions.

    python3 tool/video/captions.py --voice OUT/voice        # writes OUT/voice/captions.ass

Each voiced clip is transcribed locally with faster-whisper (word timestamps; prompted with the
script so it hears the same words). The times are then mapped onto the script's own words, so the
captions read exactly as written ("SAM.gov", not what the recognizer heard). Words it didn't match
get times spread between their matched neighbors. Timings are cached per clip.
"""
import argparse
import difflib
import json
import re
from pathlib import Path

import voice  # tool/video/voice.py: the script, and where each line sits

MAX_CHARS = 60  # one caption line in the strip under the picture
SUNG, UNSUNG, NAVY = "&H004EC1F2", "&H00E0D3C9", "&H00472A0E"  # ASS colors are &HAABBGGRR


def norm(w):
    return re.sub(r"[^a-z0-9]", "", w.lower())


def heard(path, text, model):
    cache = path.with_suffix(".words.json")
    if cache.exists():
        return json.loads(cache.read_text())
    import subprocess
    import numpy as np
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-f", "f32le", "-ac", "1", "-ar", "16000", "-"],
                         capture_output=True, check=True).stdout  # 16 kHz mono, as the model expects
    audio = np.frombuffer(raw, np.float32)

    def run(prompt):
        segs, _ = model.transcribe(audio, language="en", word_timestamps=True, beam_size=5,
                                   initial_prompt=prompt, condition_on_previous_text=False)
        return [{"w": w.word.strip(), "s": w.start, "e": w.end} for s in segs for w in s.words]

    # Prompted with the script, the model spells names the script's way; but now and then it takes the
    # prompt as already said and skips part of the clip, often the first sentence. Then hear it again
    # without the prompt, and keep whichever matches more of the script.
    def matched(ws):
        a, b = [norm(w) for w in voice.spoken(text).split()], [norm(x["w"]) for x in ws]
        return sum(m.size for m in difflib.SequenceMatcher(None, a, b, autojunk=False).get_matching_blocks()) / len(a)

    words = run(voice.spoken(text))
    if matched(words) < 0.9:
        words = max(words, run(None), key=matched)
    cache.write_text(json.dumps(words))
    return words


def timed(text, words, clip_len):
    """The script's words with (start, end) in clip seconds."""
    script = text.split()
    a, b = [norm(w) for w in script], [norm(x["w"]) for x in words]
    t = [None] * len(script)
    for m in difflib.SequenceMatcher(None, a, b, autojunk=False).get_matching_blocks():
        for k in range(m.size):
            t[m.a + k] = (words[m.b + k]["s"], words[m.b + k]["e"])
    # Unmatched runs: share the gap between the anchors around them, by length.
    i = 0
    while i < len(script):
        if t[i] is not None:
            i += 1
            continue
        j = i
        while j < len(script) and t[j] is None:
            j += 1
        lo = t[i - 1][1] if i else 0.0
        hi = t[j][0] if j < len(script) else clip_len
        total = sum(len(w) for w in script[i:j]) or 1
        x = lo
        for k in range(i, j):
            d = (hi - lo) * len(script[k]) / total
            t[k] = (x, x + d)
            x += d
        i = j
    return list(zip(script, t))


def chunks(words):
    """Caption lines: up to MAX_CHARS, broken after punctuation where it reads well."""
    out, cur = [], []
    for w in words:
        if cur and len(" ".join(x[0] for x in cur + [w])) > MAX_CHARS:
            # full: break after the last comma or colon outside a quote, if that leaves a line long enough
            # to read, else here
            k = max((i + 1 for i, x in enumerate(cur) if re.search(r"[,;:]$", x[0])
                     and sum(y[0].startswith("'") - y[0].endswith("'") for y in cur[:i + 1]) == 0
                     and len(" ".join(y[0] for y in cur[:i + 1])) >= 16), default=len(cur))
            out.append(cur[:k])
            cur = cur[k:]
        cur.append(w)
        # a closing quote can follow the punctuation: 'What's the catch?'
        if re.search(r"[.?!;:]['\"”’]?$", w[0]) and len(" ".join(x[0] for x in cur)) >= 24:
            out.append(cur)
            cur = []
    if cur:
        out.append(cur)
    return out


def ts(s):
    return f"{int(s // 3600)}:{int(s % 3600 // 60):02d}:{s % 60:05.2f}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--voice", required=True, type=Path, help="the folder voice.py wrote")
    ap.add_argument("--model", default="base.en")
    a = ap.parse_args()
    from faster_whisper import WhisperModel
    model = WhisperModel(a.model, device="cpu", compute_type="int8")
    lines = json.loads((a.voice / "lines.json").read_text())
    events = []
    for ln in lines:
        at, tempo = voice.placement(ln)
        words = timed(ln["text"], heard(Path(ln["file"]), ln["text"], model), ln["seconds"])
        for ch in chunks([(w, (at + s / tempo, at + e / tempo)) for w, (s, e) in words]):
            events.append(ch)
    out = []
    for n, ch in enumerate(events):
        start = max(ch[0][1][0] - 0.15, out[-1][1] if out else 0)
        end = ch[-1][1][1] + 0.35
        if n + 1 < len(events):
            end = min(end, events[n + 1][0][1][0] - 0.15)
        parts, clock = [], start
        for k, (w, (s, e)) in enumerate(ch):
            if s > clock + 0.01:
                parts.append(f"{{\\k{round((s - clock) * 100)}}}")  # wait, unsung, until the word starts
                clock = s
            nxt = ch[k + 1][1][0] if k + 1 < len(ch) else e
            dur = max(nxt, e if k + 1 == len(ch) else s) - clock
            parts.append(f"{{\\kf{max(1, round(dur * 100))}}}{w} ")
            clock += dur
        out.append((start, end, "".join(parts).rstrip()))
    head = f"""[Script Info]
ScriptType: v4.00+
PlayResX: 1920
PlayResY: 1080
WrapStyle: 2

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Karaoke,Public Sans,42,{SUNG},{UNSUNG},{NAVY},&H00000000,-1,0,0,0,100,100,0,0,1,0,0,2,80,80,30,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""
    body = "".join(f"Dialogue: 0,{ts(s)},{ts(e)},Karaoke,,0,0,0,,{t}\n" for s, e, t in out)
    (a.voice / "captions.ass").write_text(head + body)
    print(f"{len(out)} caption lines → {a.voice / 'captions.ass'}")


if __name__ == "__main__":
    main()
