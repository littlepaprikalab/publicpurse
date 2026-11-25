"""Checks what the Meta Model API supports, with a few tiny calls (well under $0.001).

  MODEL_API_KEY=... python probe_ember.py

Prints, for each check, the HTTP status, the usage block and what it means.
Never prints the key. Results are summarized at the top of ember.py and
app/lib/services/ember_client.dart.
"""

from __future__ import annotations

import base64
import json
import os
import sys
import time
import urllib.error
import urllib.request

BASE = os.environ.get("EMBER_BASE_URL", "https://api.meta.ai/v1")
MODEL = os.environ.get("EMBER_MODEL", "muse-ember-1.0")


def post(body: dict) -> tuple[int, dict, float]:
    req = urllib.request.Request(
        f"{BASE}/chat/completions",
        data=json.dumps(body).encode(),
        headers={"Authorization": "Bearer " + os.environ["MODEL_API_KEY"], "Content-Type": "application/json"},
    )
    t = time.time()
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return r.status, json.load(r), time.time() - t
    except urllib.error.HTTPError as e:
        raw = e.read()[:800]
        try:
            return e.code, json.loads(raw), time.time() - t
        except json.JSONDecodeError:
            return e.code, {"raw": raw.decode(errors="replace")}, time.time() - t


def tiny_pdf(text: str) -> bytes:
    """A one-page PDF with one line of text, built by hand (no dependencies)."""
    stream = f"BT /F1 14 Tf 72 720 Td ({text}) Tj ET".encode()
    objs = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
        b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    out, offsets = bytearray(b"%PDF-1.4\n"), []
    for i, o in enumerate(objs, 1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % i + o + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    out += b"".join(b"%010d 00000 n \n" % off for off in offsets)
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, xref)
    return bytes(out)


def show(name: str, status: int, data: dict, secs: float) -> None:
    print(f"\n== {name}: HTTP {status} in {secs:.1f}s")
    if status != 200:
        print(json.dumps(data)[:600])
        return
    msg = (data.get("choices") or [{}])[0].get("message", {})
    print("content:", (msg.get("content") or "")[:300].replace("\n", " "))
    print("finish_reason:", (data.get("choices") or [{}])[0].get("finish_reason"))
    print("usage:", json.dumps(data.get("usage")))
    print("top-level keys:", sorted(data.keys()))


def main() -> int:
    if not os.environ.get("MODEL_API_KEY"):
        print("Set MODEL_API_KEY first.", file=sys.stderr)
        return 2

    # 1. JSON mode with a tiny prompt.
    s, d, t = post({
        "model": MODEL,
        "max_tokens": 200,
        "response_format": {"type": "json_object"},
        "messages": [
            {"role": "system", "content": 'Reply with only JSON: {"ok": true, "word": "<one word>"}'},
            {"role": "user", "content": "Say hello."},
        ],
    })
    show("json mode", s, d, t)

    # 2. Prompt caching: the same long prefix twice; the second reply should report cached tokens.
    prefix = "Notice text:\n" + ("The contractor shall clean all restrooms, offices and hallways nightly. " * 160)
    body = {
        "model": MODEL,
        "max_tokens": 120,
        "messages": [
            {"role": "system", "content": 'Answer in JSON: {"answer": "..."}. Use only the notice.'},
            {"role": "user", "content": prefix + "\n\nQuestion: how often is cleaning done?"},
        ],
    }
    for i in (1, 2):
        s, d, t = post(body)
        show(f"cache check, call {i}", s, d, t)

    # 3. A PDF file part, the OpenAI-style way.
    pdf = base64.b64encode(tiny_pdf("The site visit is mandatory on December 3.")).decode()
    s, d, t = post({
        "model": MODEL,
        "max_tokens": 200,
        "messages": [
            {"role": "system", "content": 'Reply with only JSON: {"quote": "<the sentence in the file>"}'},
            {"role": "user", "content": [
                {"type": "text", "text": "What does the attached file say?"},
                {"type": "file", "file": {"filename": "notice.pdf", "file_data": f"data:application/pdf;base64,{pdf}"}},
            ]},
        ],
    })
    show("pdf file part", s, d, t)
    return 0


if __name__ == "__main__":
    sys.exit(main())
