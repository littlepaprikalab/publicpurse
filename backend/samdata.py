"""Read SAM.gov's Contract Opportunities bulk CSV into simple dicts.

Column names are matched loosely, because the exact headers should be
confirmed against the file you download. Unknown headers fail loudly.
"""

from __future__ import annotations

import csv
import html
import io
import re
import sys
from datetime import date, datetime
from pathlib import Path

CANDIDATES: dict[str, list[str]] = {
    "notice_id": ["NoticeId", "Notice ID", "noticeId"],
    "title": ["Title"],
    "sol_number": ["Sol#", "Solicitation Number", "SolicitationNumber"],
    "agency": ["Department/Ind.Agency", "Department/Ind. Agency", "Department", "Agency"],
    "sub_tier": ["Sub-Tier", "SubTier"],
    "office": ["Office"],
    "posted": ["PostedDate", "Posted Date"],
    "type": ["Type", "Notice Type", "BaseType"],
    "set_aside": ["SetASide", "Set-Aside", "SetAside"],
    "set_aside_code": ["SetASideCode", "Set-Aside Code"],
    "deadline": ["ResponseDeadLine", "Response Deadline", "ResponseDeadline"],
    "naics": ["NaicsCode", "NAICS Code", "NAICS"],
    "pop_city": ["PopCity", "Place of Performance City"],
    "pop_state": ["PopState", "Place of Performance State"],
    "active": ["Active"],
    "link": ["Link", "UiLink"],
    "description": ["Description"],
}
REQUIRED = ["notice_id", "title"]


def _key(s: str) -> str:
    return re.sub(r"[^a-z0-9]", "", s.lower())


def detect_columns(header: list[str]) -> dict[str, str]:
    """Map our field names to the file's actual headers."""
    by_key = {_key(h): h for h in header}
    found: dict[str, str] = {}
    for field, names in CANDIDATES.items():
        for n in names:
            if _key(n) in by_key:
                found[field] = by_key[_key(n)]
                break
    missing = [f for f in REQUIRED if f not in found]
    if missing:
        raise ValueError(f"CSV is missing {missing}. Headers found: {header[:40]}")
    return found


def parse_date(s: str) -> date | None:
    s = (s or "").strip()
    if not s:
        return None
    m = re.match(r"(\d{4})-(\d{2})-(\d{2})", s)
    if m:
        return date(int(m[1]), int(m[2]), int(m[3]))
    first = s.split()[0]
    for candidate, fmt in ((first, "%m/%d/%Y"), (s, "%b %d, %Y"), (s, "%m/%d/%Y %H:%M")):
        try:
            return datetime.strptime(candidate, fmt).date()
        except ValueError:
            continue
    return None


def clean_text(s: str) -> str:
    """Strip HTML and collapse whitespace."""
    s = re.sub(r"(?is)<(script|style).*?</\1>", " ", s or "")
    s = re.sub(r"(?i)<br\s*/?>|</p>|</li>", "\n", s)
    s = re.sub(r"<[^>]+>", " ", s)
    s = html.unescape(s)
    s = re.sub(r"[ \t]+", " ", s)
    return re.sub(r"\n\s*\n+", "\n\n", s).strip()


def read_notices(path: str | Path) -> list[dict]:
    csv.field_size_limit(min(sys.maxsize, 2**31 - 1))
    raw = Path(path).read_bytes()
    for enc in ("utf-8-sig", "cp1252", "latin-1"):
        try:
            text = raw.decode(enc)
            break
        except UnicodeDecodeError:
            continue
    rows = csv.reader(io.StringIO(text, newline=""))
    header = next(rows)
    cols = detect_columns(header)
    idx = {f: header.index(h) for f, h in cols.items()}

    def get(row: list[str], f: str) -> str:
        i = idx.get(f)
        return row[i].strip() if i is not None and i < len(row) else ""

    out = []
    for row in rows:
        if not row:
            continue
        desc = get(row, "description")
        out.append(
            {
                "notice_id": get(row, "notice_id"),
                "title": get(row, "title"),
                "agency": " / ".join(x for x in (get(row, "agency"), get(row, "office")) if x),
                "type": get(row, "type"),
                "set_aside": get(row, "set_aside"),
                "posted": parse_date(get(row, "posted")),
                "deadline": parse_date(get(row, "deadline")),
                "naics": get(row, "naics"),
                "city": get(row, "pop_city"),
                "state": get(row, "pop_state").upper()[:2],
                "active": get(row, "active").lower() not in ("no", "false", "n"),
                "link": get(row, "link"),
                # Some exports put a link here instead of text; treat that as no text.
                "description": "" if desc.startswith("http") else clean_text(desc),
            }
        )
    return out


def filter_open(
    rows: list[dict],
    today: date,
    state: str | None = None,
    naics_prefix: str | None = None,
) -> list[dict]:
    """Keep active notices whose deadline hasn't passed, newest version per ID."""
    latest: dict[str, dict] = {}
    for r in rows:
        if not r["notice_id"] or not r["active"]:
            continue
        if r["deadline"] and r["deadline"] < today:
            continue
        if state and r["state"] != state.upper():
            continue
        if naics_prefix and not r["naics"].startswith(naics_prefix):
            continue
        prev = latest.get(r["notice_id"])
        if prev is None or (r["posted"] or date.min) >= (prev["posted"] or date.min):
            latest[r["notice_id"]] = r
    return list(latest.values())
