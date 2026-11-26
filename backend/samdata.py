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
    "pop_zip": ["PopZip", "Place of Performance Zip"],
    "pop_country": ["PopCountry", "Place of Performance Country"],
    "office_city": ["City"],
    "office_state": ["State"],
    "contact_name": ["PrimaryContactFullname"],
    "contact_email": ["PrimaryContactEmail"],
    "active": ["Active"],
    "award_number": ["AwardNumber", "Award Number"],
    "award_date": ["AwardDate", "Award Date"],
    "award_amount": ["Award$", "Award Amount"],
    "awardee": ["Awardee"],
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


def parse_datetime(s: str) -> datetime | None:
    """Full timestamp when the file has one (to order same-day versions), else midnight."""
    s = (s or "").strip()
    if not s:
        return None
    try:
        return datetime.fromisoformat(s.replace("Z", "+00:00")).replace(tzinfo=None)
    except ValueError:
        d = parse_date(s)
        return datetime(d.year, d.month, d.day) if d else None


def _rows(path: str | Path, encoding: str):
    with open(path, encoding=encoding, newline="") as f:
        yield from csv.reader(f)


def read_notices(path: str | Path) -> list[dict]:
    """Streams the CSV (the national file is ~230 MB). Tries UTF-8, then cp1252."""
    csv.field_size_limit(min(sys.maxsize, 2**31 - 1))
    for enc in ("utf-8-sig", "cp1252", "latin-1"):
        try:
            return _read(_rows(path, enc))
        except UnicodeDecodeError:
            continue
    raise ValueError(f"Could not decode {path}")


def _read(rows) -> list[dict]:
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
        posted_raw = get(row, "posted")
        pop_state, country = get(row, "pop_state").upper(), get(row, "pop_country").upper()
        # Work abroad: a foreign country, or an ISO region code ("DE-RP", "GA-1") that cut to
        # two letters would read as a U.S. state (Delaware, Georgia). Territories come as USA.
        abroad = (country not in ("", "USA", "US")) or "-" in pop_state or len(pop_state) > 2
        out.append(
            {
                "notice_id": get(row, "notice_id"),
                "sol_number": get(row, "sol_number"),
                "title": get(row, "title"),
                "agency": " / ".join(x for x in (get(row, "agency"), get(row, "office")) if x),
                "sub_tier": get(row, "sub_tier"),
                "type": get(row, "type"),
                "set_aside": get(row, "set_aside"),
                "posted": parse_date(posted_raw),
                "posted_at": parse_datetime(posted_raw),
                "deadline": parse_date(get(row, "deadline")),
                "naics": get(row, "naics"),
                "city": get(row, "pop_city"),
                "state": "" if abroad else pop_state,
                "zip": "" if abroad else get(row, "pop_zip")[:5],
                "country": (country or pop_state.split("-")[0]) if abroad else "",
                "office_city": get(row, "office_city"),
                "office_state": get(row, "office_state").upper()[:2],
                "contact_name": get(row, "contact_name"),
                "contact_email": get(row, "contact_email"),
                "active": get(row, "active").lower() not in ("no", "false", "n"),
                "link": get(row, "link"),
                # Award notices only: who won, for how much (past awards, see awards.py).
                **({"award_number": get(row, "award_number"), "award_date": get(row, "award_date"),
                    "award_amount": get(row, "award_amount"), "awardee": get(row, "awardee")}
                   if get(row, "awardee") else {}),
                # Some exports put a link here instead of text; treat that as no text.
                "description": "" if desc.startswith("http") else clean_text(desc),
            }
        )
    return out


# Notice types you can't bid on: the buy is done, or it's paperwork about one.
NOT_BIDDABLE = ("award notice", "justification", "sale of surplus", "consolidate", "intent to bundle")

# A notice with no deadline counts as open only if it was posted this recently.
NO_DEADLINE_MAX_AGE_DAYS = 60


def biddable(notice_type: str) -> bool:
    t = notice_type.lower()
    return not any(x in t for x in NOT_BIDDABLE)


def version_key(r: dict) -> str:
    """Amendments are new rows with a new NoticeId under the same solicitation
    number, and older versions stay Active. Group them by agency + Sol#."""
    sol = re.sub(r"[^A-Z0-9]", "", r.get("sol_number", "").upper())
    agency = r.get("agency", "").split(" / ")[0].strip().upper()
    return f"{agency}|{sol}" if sol else f"id|{r['notice_id']}"


def filter_open(
    rows: list[dict],
    today: date,
    state: str | None = None,
    naics_prefix: str | None = None,
) -> list[dict]:
    """Keep notices you can still bid on: one row per solicitation (its latest
    version), active, biddable, and not past its deadline. A solicitation whose
    latest row is an award notice is closed. Adds "versions" and "first_posted"."""
    groups: dict[str, list[dict]] = {}
    for r in rows:
        if not r["notice_id"]:
            continue
        groups.setdefault(version_key(r), []).append(r)

    out = []
    for versions in groups.values():
        # Full timestamps, so two versions posted the same day keep their real order.
        versions.sort(key=lambda r: (r.get("posted_at") or datetime.min, r["notice_id"]))
        r = versions[-1]
        if not r["active"] or not biddable(r["type"]):
            continue
        if r["deadline"] and r["deadline"] < today:
            continue
        if not r["deadline"] and (not r["posted"] or (today - r["posted"]).days > NO_DEADLINE_MAX_AGE_DAYS):
            continue
        if state and r["state"] != state.upper():
            continue
        if naics_prefix and not r["naics"].startswith(naics_prefix):
            continue
        posted = [v["posted"] for v in versions if v["posted"]]
        out.append({**r, "versions": len(versions), "first_posted": min(posted) if posted else None})
    return out
