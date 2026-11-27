"""Organize SAM.gov's daily Contract Opportunities file with Muse Ember.

Steps (Ember reads, code counts):
  1. code:  read the CSV; keep biddable notices, one per solicitation (amendments
            are new rows under the same Sol#); split out the home state.
  2. Ember: sort titles into plain-English categories, 100 per call (cached).
            With --national, every open notice in the country, for Across US.
  3. Ember: for the home state, fill structured fields from the description,
            with exact quotes as evidence (cached).
  4. code:  check each quote against the description the app stores; drop misses.
  5. Ember: one summary per category (one-liner and themes); code counts themes.
  6. code:  place each notice on the map (Census gazetteer), weekly change from
            data/history, then write notices.json with the ledger's exact spend.

Commands:
  python pipeline.py discover --csv ContractOpportunitiesFullCSV.csv
  python pipeline.py build --csv ContractOpportunitiesFullCSV.csv --state TX --national --dry-run
  python pipeline.py build --csv ContractOpportunitiesFullCSV.csv --state TX --national --enrich-limit 20
"""

from __future__ import annotations

import argparse
import hashlib
import json
import random
import re
import sys
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

from ember import PRICE_INPUT, PRICE_OUTPUT, CostLedger, EmberClient
from samdata import filter_open, read_notices, version_key

HERE = Path(__file__).parent
DATA = HERE / "data"

# Ember reads this much of each description, and the app stores exactly the same
# text, so every quote that passes here also passes the app's check.
DESC_LIMIT = 6000

STATE_NAMES = {
    "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California", "CO": "Colorado",
    "CT": "Connecticut", "DE": "Delaware", "DC": "District of Columbia", "FL": "Florida", "GA": "Georgia",
    "HI": "Hawaii", "ID": "Idaho", "IL": "Illinois", "IN": "Indiana", "IA": "Iowa", "KS": "Kansas",
    "KY": "Kentucky", "LA": "Louisiana", "ME": "Maine", "MD": "Maryland", "MA": "Massachusetts",
    "MI": "Michigan", "MN": "Minnesota", "MS": "Mississippi", "MO": "Missouri", "MT": "Montana",
    "NE": "Nebraska", "NV": "Nevada", "NH": "New Hampshire", "NJ": "New Jersey", "NM": "New Mexico",
    "NY": "New York", "NC": "North Carolina", "ND": "North Dakota", "OH": "Ohio", "OK": "Oklahoma",
    "OR": "Oregon", "PA": "Pennsylvania", "RI": "Rhode Island", "SC": "South Carolina", "SD": "South Dakota",
    "TN": "Tennessee", "TX": "Texas", "UT": "Utah", "VT": "Vermont", "VA": "Virginia", "WA": "Washington",
    "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming", "PR": "Puerto Rico",
}

SORT_SYSTEM = """You sort U.S. federal contract notices into plain-English categories by title.
Use ONLY these categories: {categories}.
If none fits, use "Unclear".
Reply with only JSON: {{"labels": [{{"i": <number>, "category": "<category>"}}, ...]}},
one entry for every numbered title."""

ENRICH_SYSTEM = """You read one U.S. federal contract notice and fill in fields for a small-business search app.
Use only what the notice says. Do not guess; use null when something is not stated.
Allowed categories: {categories}.
Reply with only JSON:
{{
  "summary": "what they are buying, plain English, 14 words or fewer",
  "category": "one allowed category",
  "work_type": "service" | "goods" | "construction" | "other",
  "scale": "size in a short phrase, e.g. '42,000 sq ft, 1 site, 12 months', or null",
  "value": "the dollar value if the notice states one, e.g. '$250,000 per year', or null",
  "city": "place of work, or null",
  "state": "two-letter state, or null",
  "needs_clearance": true | false,
  "barriers": ["up to 4 short phrases, e.g. 'Mandatory site visit', 'Bonding required'"],
  "site_visit_date": "YYYY-MM-DD if a site visit date is stated, else null",
  "questions_due": "YYYY-MM-DD if a deadline for questions is stated, else null",
  "newcomer_friendly": 1-5,
  "evidence": [{{"field": "scale" | "value" | "needs_clearance" | "barriers" | "city" | "site_visit_date" | "questions_due", "quote": "exact words copied from the notice"}}]
}}
newcomer_friendly: 5 = small, simple, one local site, no special licenses, clearance or bonding;
3 = some hurdles; 1 = large, complex, clearance or special certifications needed.
Every quote must be copied word for word from the notice text."""

SUMMARY_SYSTEM = """You describe one line of U.S. federal contract work for a small-business owner.
You get short summaries of open notices in one category, numbered.
Reply with only JSON:
{"one_liner": "what most of this work is, 8 words or fewer, plain English, no numbers",
 "themes": [{"name": "2 to 4 word theme", "items": [the numbers of the notices in this theme]}]}
Use 2 to 4 themes. Put every notice number in exactly one theme.
Do not count anything and do not write any totals; list the numbers only."""

DISCOVER_SYSTEM = """You design a category list for a search app over U.S. federal contract notices.
From the sample titles, propose 30 to 45 plain-English categories a small-business owner would recognize
(e.g. "Custodial", "HVAC repair", "IT help desk"). Each is 1 to 4 words, no codes, no overlap.
Reply with only JSON: {"categories": ["...", ...]}"""


def _hash(*parts: str) -> str:
    return hashlib.sha1("\x1f".join(parts).encode()).hexdigest()[:16]


def _norm(s: str) -> str:
    """Matches the app's normalizeForMatch (quote_check.dart): case, curly quotes, any whitespace."""
    s = s.replace("\ufeff", " ").replace("\u200b", " ")
    return " ".join(s.lower().replace("’", "'").replace("‘", "'").replace("“", '"').replace("”", '"').split())


def stable_id(r: dict) -> str:
    """Survives amendments: every version of a solicitation gets the same id."""
    k = version_key(r)
    return "n-" + r["notice_id"] if k.startswith("id|") else "s-" + _hash(k)[:12]


def load_categories(path: str | Path) -> tuple[list[str], dict[str, str]]:
    """categories.json is either a list or {group: [categories]}. Returns (names, group of each)."""
    raw = json.loads(Path(path).read_text())
    if isinstance(raw, list):
        return [str(c) for c in raw], {str(c): "Other" for c in raw}
    names, groups = [], {}
    for g, cats in raw.items():
        if g.startswith("_"):
            continue
        for c in cats:
            names.append(c)
            groups[c] = g
    return names, groups


def verify_evidence(evidence: object, text: str) -> tuple[list[dict], list[str]]:
    """Keep only quotes that really appear in the text. Returns (kept, unverified fields)."""
    kept, dropped = [], []
    hay = _norm(text)
    for e in evidence if isinstance(evidence, list) else []:
        if not isinstance(e, dict):
            continue
        q, field = str(e.get("quote") or "").strip(), str(e.get("field") or "").strip()
        if len(_norm(q)) >= 4 and _norm(q) in hay:  # length checked after normalizing, as in the app
            kept.append({"field": field, "quote": q})
        elif field:
            dropped.append(field)
    return kept, sorted(set(dropped) - {k["field"] for k in kept})


def load_json(path: Path, default):
    try:
        return json.loads(path.read_text()) if path.exists() else default
    except json.JSONDecodeError:
        # A half-written cache from an interrupted run: start that cache over.
        print(f"  {path.name} was unreadable; starting it fresh", file=sys.stderr)
        return default


def save_json(path: Path, data, **kw) -> None:
    """Write to a temp file, then rename, so an interrupted run never leaves half a file."""
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, **kw))
    tmp.replace(path)


class BudgetExceeded(RuntimeError):
    pass


class Budgeted:
    """Stops sending calls once this run's spend passes the cap (--max-usd)."""

    def __init__(self, ember, cap_usd: float):
        self.ember, self.cap, self.start = ember, cap_usd, ember.ledger.usd
        self.ledger = ember.ledger

    def json(self, *a, **kw):
        if self.ledger.usd - self.start >= self.cap:
            raise BudgetExceeded(f"spend cap ${self.cap:.2f} reached")
        return self.ember.json(*a, **kw)


# ---------------------------------------------------------------- sorting


def sort_titles(ember, rows: list[dict], categories: list[str], cache: dict, batch: int = 100, workers: int = 4) -> dict[str, str]:
    """Returns id -> category, using and updating the cache (keyed by the stable id)."""
    allowed = set(categories) | {"Unclear"}
    sig = _hash(*categories)  # a changed category list re-sorts everything
    result: dict[str, str] = {}
    todo = []
    for r in rows:
        key = _hash(r["title"], sig)
        if cache.get(r["id"], {}).get("key") == key and cache[r["id"]].get("category") in allowed:
            result[r["id"]] = cache[r["id"]]["category"]
        else:
            todo.append((r, key))

    system = SORT_SYSTEM.format(categories=", ".join(categories))

    def run(chunk):
        user = "\n".join(f"{i}: {r['title']}" for i, (r, _) in enumerate(chunk))
        try:
            reply = ember.json(system, user, max_tokens=1500 + 25 * len(chunk), effort="minimal")
        except BudgetExceeded:
            return []
        except Exception as e:
            print(f"  sort batch failed: {e}", file=sys.stderr)
            return []
        labels = {}
        items = reply.get("labels") if isinstance(reply, dict) else None
        for item in items if isinstance(items, list) else []:
            if isinstance(item, dict) and isinstance(item.get("i"), int):
                cat = item.get("category")
                labels[item["i"]] = cat if cat in allowed else "Unclear"
        # Titles Ember skipped stay uncached, so the next run retries them.
        return [(r, key, labels[i]) for i, (r, key) in enumerate(chunk) if i in labels]

    chunks = [todo[i : i + batch] for i in range(0, len(todo), batch)]
    with ThreadPoolExecutor(max_workers=workers) as pool:
        for done in pool.map(run, chunks):
            for r, key, cat in done:
                result[r["id"]] = cat
                cache[r["id"]] = {"key": key, "category": cat}
    for r in rows:
        result.setdefault(r["id"], "Unclear")
    return result


# ---------------------------------------------------------------- enriching


def _iso_date(v) -> str:
    s = str(v or "").strip()
    return s if re.fullmatch(r"\d{4}-\d{2}-\d{2}", s) else ""


def parse_usd(text: str) -> float | None:
    """'$1.2M per year' -> 1200000.0. Code reads the number; Ember only copied the words."""
    m = re.search(r"\$\s*([\d,]+(?:\.\d+)?)\s*(million|billion|thousand|[mbk])?\b", text or "", re.IGNORECASE)
    if not m:
        return None
    n = float(m.group(1).replace(",", ""))
    mult = {"million": 1e6, "m": 1e6, "billion": 1e9, "b": 1e9, "thousand": 1e3, "k": 1e3}.get((m.group(2) or "").lower(), 1)
    return n * mult


_CODE_OF = {v.lower(): k for k, v in STATE_NAMES.items()}


def state_code(v) -> str:
    """Ember's state as a two-letter code: 'tx' -> 'TX', 'Maryland' -> 'MD', anything else -> ''.
    (Cutting a name to its first two letters made Maryland "MA" and Virginia "VI".)"""
    t = v.strip() if isinstance(v, str) else ""
    if len(t) == 2 and t.isalpha():
        return t.upper()
    return _CODE_OF.get(" ".join(t.split()).lower(), "")


def clean_fields(reply: dict, row: dict, categories: list[str], fallback_category: str) -> dict:
    """Validate Ember's fields so the app never sees surprises."""

    def s(v, n=120):
        return str(v).strip()[:n] if isinstance(v, (str, int, float)) and str(v).strip() else ""

    cat = reply.get("category")
    score = reply.get("newcomer_friendly")
    barriers = reply.get("barriers")
    state = state_code(reply.get("state"))
    return {
        "summary": s(reply.get("summary")) or row["title"],
        "category": cat if cat in categories else fallback_category,
        "work_type": reply.get("work_type") if reply.get("work_type") in ("service", "goods", "construction", "other") else "other",
        "scale": s(reply.get("scale"), 80),
        "value": s(reply.get("value"), 60),
        "city": row["city"] or s(reply.get("city"), 60),
        "state": row["state"] or state,
        "needs_clearance": reply.get("needs_clearance") is True,
        "barriers": [s(b, 60) for b in barriers if s(b, 60)][:4] if isinstance(barriers, list) else [],
        "site_visit": _iso_date(reply.get("site_visit_date")),
        "questions_due": _iso_date(reply.get("questions_due")),
        "newcomer_friendly": max(1, min(5, int(score))) if isinstance(score, (int, float)) else 0,
    }


def enrich(ember, rows: list[dict], categories: list[str], sorted_cats: dict, cache: dict, workers: int = 4,
           checkpoint=None, every: int = 100) -> dict[str, dict]:
    """Full reads, cached by content. [checkpoint] runs every [every] reads (it saves the
    cache), so a long run that's stopped keeps what it paid for."""
    system = ENRICH_SYSTEM.format(categories=", ".join(categories))
    out: dict[str, dict] = {}
    todo = []
    for r in rows:
        key = _hash(r["title"], r["description"][:DESC_LIMIT], system)
        if cache.get(r["id"], {}).get("key") == key:
            out[r["id"]] = cache[r["id"]]["fields"]
        else:
            todo.append((r, key))

    def run(item):
        r, key = item
        desc = r["description"][:DESC_LIMIT]
        text = f"Title: {r['title']}\nAgency: {r['agency']}\nType: {r['type']}\n\n{desc}"
        try:
            reply = ember.json(system, text, max_tokens=3000, effort="low")
        except BudgetExceeded:
            return r, key, None
        except Exception as e:
            print(f"  enrich failed for {r['notice_id']}: {e}", file=sys.stderr)
            return r, key, None
        if not isinstance(reply, dict):
            print(f"  enrich got a non-object reply for {r['notice_id']}", file=sys.stderr)
            return r, key, None
        try:
            fields = clean_fields(reply, r, categories, sorted_cats.get(r["id"], "Unclear"))
        except Exception as e:  # an odd field shape: skip this one, keep the run going
            print(f"  enrich reply for {r['notice_id']} was malformed: {e}", file=sys.stderr)
            return r, key, None
        # Check quotes against the description only: that's the text the app shows and re-checks.
        kept, unverified = verify_evidence(reply.get("evidence"), desc)
        fields["evidence"] = kept
        fields["unverified"] = unverified
        # A stated value or date counts only with a verified quote behind it.
        for field in ("value", "site_visit_date", "questions_due"):
            target = {"site_visit_date": "site_visit"}.get(field, field)
            if fields.get(target) and field not in {k["field"] for k in kept}:
                fields[target] = ""
        fields["value_usd"] = parse_usd(fields["value"]) if fields["value"] else None
        return r, key, fields

    with ThreadPoolExecutor(max_workers=workers) as pool:
        for i, (r, key, fields) in enumerate(pool.map(run, todo), 1):
            if fields is not None:
                out[r["id"]] = fields
                cache[r["id"]] = {"key": key, "fields": fields}
            if checkpoint and i % every == 0:
                checkpoint(i, len(todo))
    return out


# ---------------------------------------------------------------- category summaries


def summarize_categories(ember, notices: list[dict], cache: dict, max_items: int = 60) -> dict[str, dict]:
    """One Ember call per category with enriched notices. Ember names themes and
    lists which notices fit each; code counts them."""
    by_cat: dict[str, list[dict]] = {}
    for n in notices:
        if n.get("enriched") and n["category"] != "Unclear":
            by_cat.setdefault(n["category"], []).append(n)
    out = {}
    for cat, items in sorted(by_cat.items()):
        items = sorted(items, key=lambda n: n["id"])[:max_items]
        user = f"Category: {cat}\n" + "\n".join(f"{i}: {n['summary']}" for i, n in enumerate(items))
        key = _hash(user)
        if cache.get(cat, {}).get("key") == key:
            out[cat] = cache[cat]["summary"]
            continue
        try:
            reply = ember.json(SUMMARY_SYSTEM, user, max_tokens=2000, effort="low")
        except BudgetExceeded:
            break
        except Exception as e:
            print(f"  summary failed for {cat}: {e}", file=sys.stderr)
            continue
        if not isinstance(reply, dict):
            continue
        summary = clean_summary(reply, len(items))
        out[cat] = summary
        cache[cat] = {"key": key, "summary": summary}
    return out


def clean_summary(reply: dict, n_items: int) -> dict:
    one = str(reply.get("one_liner") or "").strip()
    one = re.sub(r"\s+", " ", one)[:80]
    if re.search(r"\d", one):  # numbers come from code, never from Ember
        one = ""
    themes, seen = [], set()
    raw = reply.get("themes")
    for t in raw if isinstance(raw, list) else []:
        if not isinstance(t, dict):
            continue
        name = str(t.get("name") or "").strip()[:40]
        got = t.get("items")
        items = {i for i in (got if isinstance(got, list) else []) if isinstance(i, int) and 0 <= i < n_items and i not in seen}
        seen |= items
        if name and items:
            themes.append([name, len(items)])
    themes.sort(key=lambda x: -x[1])
    return {"one_liner": one, "themes": themes[:4]}


# ---------------------------------------------------------------- output


_ACRONYMS = {"JBSA", "AFB", "NAS", "JRB", "VA", "USCG", "NASA", "DLA", "ARS", "NPS", "USDA"}


def nice_city(s: str) -> str:
    """'JBSA RANDOLPH' -> 'JBSA Randolph' (title case, acronyms kept)."""
    return " ".join(w if w.upper() in _ACRONYMS else w.capitalize() for w in (s or "").split())


def city_quoted(fields: dict | None) -> bool:
    """Ember read a city and its quote checked out."""
    f = fields or {}
    quoted = any(e.get("field") == "city" for e in f.get("evidence", []))
    return bool(f.get("city") and quoted and "city" not in f.get("unverified", []))


# A state written right after a city: "NEGAUNEE, MI", "Bremerton, WA 98314", "Silver Spring, MD, is",
# "Fairport Ohio.", "Bremerton, Washington". After a comma, a capital two-letter code or a state's name
# must be followed by the end, punctuation, a ZIP or a lowercase word; with only a space before it, a
# code needs a ZIP and a name needs the end, punctuation or a ZIP. So "Hines VA Medical Center"
# (Veterans Affairs), all-caps prose ("FORT X, IN ACCORDANCE WITH") and "Arlington, Washington
# Boulevard" name no state.
_END = r"\s*$|\s*[.,;:)\]]|\s+\d{5}"
_STATE_ALT = "|".join(re.escape(v) for v in sorted(STATE_NAMES.values(), key=len, reverse=True))
_QUOTED_STATE = re.compile(
    rf",\s*(?:(?P<c1>[A-Z]{{2}})|(?P<n1>(?i:{_STATE_ALT})))(?={_END}|\s+[a-z])"
    rf"|\s+(?:(?P<c2>[A-Z]{{2}})(?=\s+\d{{5}})|(?P<n2>(?i:{_STATE_ALT}))(?={_END}))"
)


def quoted_states(city: str, quote) -> set[str]:
    """Every state a quote writes right after [city], at any of its mentions (as a whole word)."""
    if not city or not isinstance(quote, str):
        return set()
    out = set()
    for hit in re.finditer(rf"(?<!\w){re.escape(city)}(?!\w)", quote, re.IGNORECASE):
        m = _QUOTED_STATE.match(quote, hit.end())
        if m:
            st = m.group("c1") or m.group("c2") or _CODE_OF[(m.group("n1") or m.group("n2")).lower()]
            if st in STATE_NAMES:
                out.add(st)
    return out


def quoted_state(city: str, quote) -> str:
    """The one state a quote writes right after [city], or "" when it names none or several."""
    got = quoted_states(city, quote)
    return next(iter(got)) if len(got) == 1 else ""


def check_quoted_place(fields: dict | None, row: dict) -> dict | None:
    """Ember's city stands on a verified quote, but its state was never checked: "JANITORIAL SERVICES,
    NEGAUNEE, MI" came back as Negaunee, NY, a place that doesn't exist. When the quote writes the city
    with another state:
    - SAM.gov gave no place: the quote's state wins (it's the notice's own words for that city).
    - SAM.gov gave the state but no city: SAM's state stays and Ember's city goes, with its quote. A city
      the notice puts in another state isn't where the work is (a contractor's facility, a ship-to address).
    SAM.gov's own city, and work abroad, are left alone."""
    if not city_quoted(fields) or row.get("city") or row.get("country"):
        return fields
    named = set().union(*(quoted_states(fields["city"], e.get("quote")) for e in fields.get("evidence", [])
                           if isinstance(e, dict) and e.get("field") == "city"))
    if len(named) != 1 or fields.get("state") in named:
        return fields  # no state named, one that agrees, or quotes that disagree with each other
    st = named.pop()
    if row.get("state"):
        return {**fields, "city": "", "evidence": [e for e in fields.get("evidence", []) if not (isinstance(e, dict) and e.get("field") == "city")]}
    return {**fields, "state": st}


def ember_named_place(fields: dict | None) -> bool:
    """Ember named a city in a U.S. state, and its city quote checked out."""
    f = fields or {}
    return city_quoted(f) and f.get("state") in STATE_NAMES


def to_app_notice(r: dict, category: str, fields: dict | None, place: tuple | None = None) -> dict:
    n = {
        "id": r["id"],
        "notice_id": r["notice_id"],
        "sol_number": r.get("sol_number", ""),
        "title": r["title"],
        "summary": r["title"],
        "category": category,
        "agency": r["agency"],
        "notice_type": r["type"],
        "set_aside": r["set_aside"],
        "naics": r["naics"],
        "city": r["city"],
        "state": r["state"],
        "due": r["deadline"].isoformat() if r["deadline"] else "",
        "posted": r["posted"].isoformat() if r["posted"] else "",
        "first_posted": r["first_posted"].isoformat() if r.get("first_posted") else "",
        "amended": r.get("versions", 1) > 1,
        "sam_url": r["link"] or (f"https://sam.gov/opp/{r['notice_id']}/view" if r["notice_id"] else ""),
        "contact_name": r.get("contact_name", ""),
        "contact_email": r.get("contact_email", ""),
        "enriched": False,
    }
    # SAM.gov gave no place of work: a place Ember read counts only with a verified city quote.
    # Work abroad keeps SAM's city and its country, never a U.S. place.
    unstated = not r["state"]
    abroad = bool(r.get("country"))
    ember_city = False
    if abroad:
        n["country"] = r["country"]
    if r.get("place_from_office"):
        n["city"], n["state"], n["place_note"] = nice_city(r["office_city"]), r["office_state"], "office"
    if fields:
        named = ember_named_place(fields) and not abroad
        skip = {"work_type"} | ({"city", "state"} if unstated and not named else set())
        if not unstated and not r["city"]:
            # SAM gave the state but no city: Ember's city only with a verified quote.
            ember_city = city_quoted(fields)
            if not ember_city:
                skip.add("city")
        n.update({k: v for k, v in fields.items() if k not in skip})
        n["work_type"] = fields.get("work_type", "other")
        n["description"] = r["description"][:DESC_LIMIT]
        n["enriched"] = True
        if r.get("place_from_office") and named:
            n.pop("place_note", None)  # the notice itself named the place (quote verified)
    n["place_source"] = ("office" if n.get("place_note") == "office"
                         else "ember" if (unstated and n["state"]) or ember_city else "sam")
    if place:
        n["lat"], n["lon"] = place[0], place[1]
    return n


def week_ago_counts(history_dir: Path, today: date) -> tuple[dict | None, str]:
    """The snapshot 6 to 8 days before today, if one was saved."""
    for back in (7, 6, 8):
        p = history_dir / f"{(today - timedelta(days=back)).isoformat()}.json"
        if p.exists():
            return load_json(p, None), p.stem
    return None, ""


def estimate(n_sort: int, enrich_rows: list[dict], n_summaries: int = 0) -> dict:
    """Rough cost before spending anything. Ember reasons before it answers, and
    reasoning is billed as output, so output includes a reasoning allowance."""
    sort_calls = -(-n_sort // 100) if n_sort else 0
    sort_in = sort_calls * 450 + n_sort * 18
    sort_out = n_sort * 12 + sort_calls * 300
    enrich_in = sum(800 + min(len(r["description"]), DESC_LIMIT) // 4 + 40 for r in enrich_rows)
    enrich_out = len(enrich_rows) * (350 + 700)
    sum_in, sum_out = n_summaries * 900, n_summaries * 700
    tin, tout = sort_in + enrich_in + sum_in, sort_out + enrich_out + sum_out
    return {"sort_calls": sort_calls, "enrich_calls": len(enrich_rows), "summary_calls": n_summaries,
            "input_tokens": tin, "output_tokens": tout, "usd": round(tin * PRICE_INPUT + tout * PRICE_OUTPUT, 4)}


def home_slice(open_rows: list[dict], state: str | None) -> list[dict]:
    """The edition's notices: place of work in the state, or no place given and the
    contracting office in the state (marked, since the work may be elsewhere).
    The all-states edition keeps every notice and marks office places the same way."""
    st = (state or "").upper()
    out = []
    for r in open_rows:
        if r["state"]:
            if not st or r["state"] == st:
                out.append(r)
        elif not r.get("country") and r.get("office_state") in STATE_NAMES and (not st or r["office_state"] == st):
            out.append({**r, "place_from_office": True})
        elif not st:
            out.append(r)
    return out


def make_locator(gaz_dir: Path, states: set[str]):
    try:
        from geo import Locator, load_aliases, load_places, load_zctas

        places = gaz_dir / "2024_Gaz_place_national.txt"
        zctas = gaz_dir / "2024_Gaz_zcta_national.txt"
        if not places.exists():
            return None
        return Locator(load_places(places, states), load_zctas(zctas) if zctas.exists() else {}, load_aliases())
    except Exception as e:  # a broken geo file shouldn't stop the build
        print(f"  no map positions: {e}", file=sys.stderr)
        return None


def add_awards(out: dict, rows: list[dict], today: date, gaz_dir: Path, fetch=None) -> dict:
    """Past awards for every notice in the file (any state): USAspending + SAM award notices.
    Costs no Ember credits. Lookups are cached for a week in data/awards_cache.json."""
    from awards import build_awards, fetch_usaspending
    from geo import load_zctas

    zf = Path(gaz_dir) / "2024_Gaz_zcta_national.txt"
    zctas = load_zctas(zf) if zf.exists() else {}
    cache = load_json(DATA / "awards_cache.json", {})
    sub_tiers = {r["notice_id"]: r.get("sub_tier", "") for r in rows if r.get("notice_id") and r.get("sub_tier")}
    try:
        out["awards"] = build_awards(out["notices"], today, rows, cache, fetch=fetch or fetch_usaspending,
                                     locate_zip=zctas.get, states=set(STATE_NAMES), sub_tiers=sub_tiers)
    finally:
        DATA.mkdir(exist_ok=True)
        save_json(DATA / "awards_cache.json", cache, separators=(",", ":"))
    return out["awards"]


def cmd_awards(args, fetch=None) -> dict:
    """Adds past awards to an existing notices.json in place (no Ember calls)."""
    out = json.loads(Path(args.file).read_text())
    rows = read_notices(args.csv) if args.csv else []
    today = date.fromisoformat(args.today or out.get("data_date") or date.today().isoformat())
    a = add_awards(out, rows, today, Path(args.gaz_dir), fetch)
    save_json(Path(args.file), out, separators=(",", ":"))
    print(f"Wrote past awards to {args.file}: {len(a['by_state'])} trade+state, {len(a['national'])} nationwide, "
          f"{sum(1 for n in out['notices'] if 'incumbent' in n)} possible incumbents")
    return out


def cmd_build(args, ember_factory=EmberClient) -> dict:
    categories, groups = load_categories(args.categories)
    state = (args.state or "").upper() or None
    national = getattr(args, "national", False)
    cap = getattr(args, "max_usd", 1.0)
    rows = read_notices(args.csv)
    today = date.fromisoformat(args.today) if args.today else date.today()
    open_all = filter_open(rows, today, naics_prefix=args.naics)
    for r in open_all:
        r["id"] = stable_id(r)
    home = home_slice(open_all, state)
    print(f"{len(rows):,} rows -> {len(open_all):,} open solicitations"
          + (f", {len(home):,} in {state}" if state else ""))

    enrich_cats = {c.strip() for c in (args.enrich_category or "").split(",") if c.strip()}

    # Which ones get the full read: notices with a description, newest first.
    def pick(rows_, cats=None):
        c = [r for r in rows_ if r["description"]]
        if enrich_cats and cats is not None:
            c = [r for r in c if cats.get(r["id"]) in enrich_cats]
        c.sort(key=lambda r: r["posted"] or date.min, reverse=True)
        return c[: args.enrich_limit]

    if args.dry_run:
        n_cats = len({c for c in categories}) if home else 0
        est = estimate(len(open_all) if national else len(home), pick(home), min(n_cats, len(pick(home))))
        print("Dry run, nothing sent to Ember:", json.dumps(est, indent=1))
        print(f"Calls stop at --max-usd {cap:.2f}. Caches make re-runs nearly free. Try --enrich-limit 20 first.")
        return est

    DATA.mkdir(exist_ok=True)
    ledger = CostLedger(DATA / "ledger.json")
    try:
        return _build(args, categories, groups, state, national, cap, rows, today, open_all, home, pick, ledger, ember_factory)
    finally:
        ledger.save()  # even when a run stops partway (an error, Ctrl-C), its spend is recorded


def _build(args, categories, groups, state, national, cap, rows, today, open_all, home, pick, ledger, ember_factory) -> dict:
    spent_before = ledger.usd
    ember = Budgeted(ember_factory(ledger=ledger), cap)
    sort_cache = load_json(DATA / "sort_cache.json", {})
    enrich_cache = load_json(DATA / "enrich_cache.json", {})
    summary_cache = load_json(DATA / "summary_cache.json", {})

    try:
        cats = sort_titles(ember, open_all if national else home, categories, sort_cache, workers=args.workers)
    finally:
        save_json(DATA / "sort_cache.json", sort_cache)
    print(f"Sorted {len(cats):,} notices. Spend this run ${ledger.usd - spent_before:.4f}")

    to_enrich = pick(home, cats)

    def checkpoint(done, total):
        save_json(DATA / "enrich_cache.json", enrich_cache)
        ledger.save()
        if done % 500 == 0:
            print(f"  read {done:,} of {total:,}; spend this run ${ledger.usd - spent_before:.4f}", flush=True)

    try:
        fields = enrich(ember, to_enrich, categories, cats, enrich_cache, workers=args.workers, checkpoint=checkpoint)
    finally:
        save_json(DATA / "enrich_cache.json", enrich_cache)
    by_id = {r["id"]: r for r in home}
    fields = {k: check_quoted_place(f, by_id[k]) if k in by_id else f for k, f in fields.items()}
    unverified = sum(1 for f in fields.values() if f.get("unverified"))
    print(f"Filled fields for {len(fields):,} notices ({unverified} had a quote that didn't check out). "
          f"Spend this run ${ledger.usd - spent_before:.4f}")

    # An all-states edition can place a notice anywhere (Ember may name a place SAM.gov left blank).
    states = {state} if state else set(STATE_NAMES)
    locator = make_locator(Path(getattr(args, "gaz_dir", DATA / "raw" / "gaz")), states)

    notices = []
    for r in home:
        f = fields.get(r["id"])
        named = ember_named_place(f) and not r.get("country")
        if r.get("place_from_office") and named and state and f["state"] != state:
            continue  # the notice says the work is in another state: not part of this edition
        place = None
        if locator:
            if r["state"]:
                city, st = r["city"] or (f["city"] if city_quoted(f) else ""), r["state"]
            elif named:
                city, st = f["city"], f["state"]
            elif r.get("place_from_office"):
                city, st = r["office_city"], r["office_state"]
            else:
                city, st = "", ""
            place = locator.locate(city, st, r.get("zip", "")) if st else None
        notices.append(to_app_notice(r, (f or {}).get("category") or cats[r["id"]], f, place))
    notices.sort(key=lambda n: (not n["enriched"], n["due"] or "9999"))

    try:
        summaries = summarize_categories(ember, notices, summary_cache)
    finally:
        save_json(DATA / "summary_cache.json", summary_cache)

    # Counts, NAICS and weekly change: all code.
    home_counts = Counter(n["category"] for n in notices)
    nat_counts: Counter = Counter()
    nat_states: dict[str, Counter] = {}
    if national:
        # One category per notice everywhere: the full read wins over the title sort,
        # and an edition's notices count in the state they're shown in (the office's
        # when the notice gives no place), so each state's tile matches its list.
        final = {n["id"]: n["category"] for n in notices}
        shown_in = {n["id"]: n["state"] for n in notices}
        for r in open_all:
            c = final.get(r["id"]) or cats.get(r["id"], "Unclear")
            nat_counts[c] += 1
            st = r["state"] if r["state"] in STATE_NAMES else shown_in.get(r["id"], "")
            st = st if st in STATE_NAMES else ""
            if st:
                nat_states.setdefault(c, Counter())[st] += 1
    # One folder per edition, so a national run never overwrites a state's snapshot for the same day.
    history_dir = DATA / "history" / (state or "US")
    history_dir.mkdir(parents=True, exist_ok=True)
    prev, prev_date = week_ago_counts(history_dir, today)
    if prev is None:
        # No saved snapshot from a week ago: rebuild that day's open list from the
        # CSV itself (rows posted by then, still open then). Sorting the few that
        # have since closed costs about one call.
        as_of = today - timedelta(days=7)
        then = home_slice(filter_open([r for r in rows if r["posted"] and r["posted"] <= as_of], as_of,
                                      naics_prefix=args.naics), state)
        for r in then:
            r["id"] = stable_id(r)
        enriched_cat = {n["id"]: n["category"] for n in notices}
        missing = [r for r in then if r["id"] not in enriched_cat and r["id"] not in cats]
        try:
            cats.update(sort_titles(ember, missing, categories, sort_cache, workers=args.workers))
        finally:
            save_json(DATA / "sort_cache.json", sort_cache)
        prev = {"home": dict(Counter(enriched_cat.get(r["id"]) or cats.get(r["id"], "Unclear") for r in then))}
        prev_date = as_of.isoformat() + " (rebuilt from the CSV)"
    save_json(history_dir / f"{today.isoformat()}.json", {"home": dict(home_counts), "national": dict(nat_counts)})

    category_rows = []
    for c in categories + ["Unclear"]:
        mine = [n for n in notices if n["category"] == c]
        if not mine and not nat_counts.get(c):
            continue
        naics = Counter(n["naics"] for n in mine if n["naics"]).most_common(1)
        s = summaries.get(c, {})
        category_rows.append({
            "name": c,
            "group": groups.get(c, "Other"),
            "open": len(mine),
            "week_ago": (prev or {}).get("home", {}).get(c, 0) if prev else None,
            "naics": naics[0][0] if naics else "",
            "one_liner": s.get("one_liner", ""),
            "themes": s.get("themes", []),
            "national": nat_counts.get(c, 0) if national else None,
            "states": dict(nat_states.get(c, {})) if national else None,
        })

    ledger.save()
    out = {
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "data_date": today.isoformat(),
        "edition": {"state": state or "", "name": STATE_NAMES.get(state or "", "All states")},
        "source": f"SAM.gov Contract Opportunities, {len(open_all):,} open solicitations",
        "cost_usd": round(ledger.usd, 6),
        "counts": {"rows": len(rows), "open": len(open_all), "home": len(home), "enriched": len(fields),
                   "placed": sum(1 for n in notices if "lat" in n)},
        "week_ago_date": prev_date,
        "national": {"total": len(open_all),
                     "place_stated": sum(sum(c.values()) for c in nat_states.values())} if national else None,
        "categories": category_rows,
        "notices": notices,
    }
    # Write the paid part first: past awards (free, network-bound) can't hold it back.
    save_json(Path(args.out), out, separators=(",", ":"))
    if getattr(args, "awards", False):
        add_awards(out, rows, today, Path(getattr(args, "gaz_dir", DATA / "raw" / "gaz")))
        save_json(Path(args.out), out, separators=(",", ":"))
    unclear = sum(1 for n in notices if n["category"] == "Unclear")
    print(f"Wrote {args.out}: {len(notices):,} notices, {unclear:,} Unclear, {len(summaries)} category summaries. "
          f"Spend this run ${ledger.usd - spent_before:.4f}, all runs ${ledger.usd:.4f} over {ledger.calls} calls "
          f"(ledger in data/ledger.json)")
    return out


def cmd_discover(args, ember_factory=EmberClient) -> list[str]:
    rows = filter_open(read_notices(args.csv), date.today())
    random.seed(7)
    sample = random.sample(rows, min(args.sample, len(rows)))
    ledger = CostLedger(DATA / "ledger.json")
    ember = ember_factory(ledger=ledger)
    reply = ember.json(DISCOVER_SYSTEM, "\n".join(r["title"] for r in sample), max_tokens=4000)
    cats = [str(c).strip() for c in reply.get("categories", []) if str(c).strip()]
    Path(args.categories).write_text(json.dumps(cats, indent=1))
    ledger.save()
    print(f"Wrote {len(cats)} categories to {args.categories}. Group them, then run build. Spend ${ledger.usd:.4f}")
    return cats


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)

    d = sub.add_parser("discover", help="Have Ember propose categories from sample titles")
    d.add_argument("--csv", required=True)
    d.add_argument("--sample", type=int, default=2000)
    d.add_argument("--categories", default=str(HERE / "categories.json"))

    b = sub.add_parser("build", help="Sort, fill fields and write notices.json")
    b.add_argument("--csv", required=True)
    b.add_argument("--out", default=str(DATA / "notices.json"))
    b.add_argument("--categories", default=str(HERE / "categories.json"))
    b.add_argument("--state", help="Home state (the edition), e.g. TX")
    b.add_argument("--national", action="store_true", help="Also sort every open notice in the US, for Across US")
    b.add_argument("--naics", help="Industry code prefix to keep, e.g. 5617")
    b.add_argument("--enrich-limit", type=int, default=200, help="How many notices get the full read")
    b.add_argument("--enrich-category", help="Only fully read these categories (comma-separated)")
    b.add_argument("--max-usd", type=float, default=1.0, help="Stop calling Ember once this run spends this much")
    b.add_argument("--gaz-dir", default=str(DATA / "raw" / "gaz"), help="Census gazetteer files, for map positions")
    b.add_argument("--workers", type=int, default=4)
    b.add_argument("--today", help="YYYY-MM-DD, for testing")
    b.add_argument("--dry-run", action="store_true", help="Estimate cost without calling Ember")
    b.add_argument("--awards", action="store_true", help="Add past awards from USAspending.gov (free, no key)")

    aw = sub.add_parser("awards", help="Add past awards (USAspending + SAM award notices) to an existing notices.json")
    aw.add_argument("--file", default=str(DATA / "notices.json"))
    aw.add_argument("--csv", help="The same SAM.gov CSV, for its award notices (optional)")
    aw.add_argument("--gaz-dir", default=str(DATA / "raw" / "gaz"))
    aw.add_argument("--today", help="YYYY-MM-DD; defaults to the file's data date")

    pl = sub.add_parser("places", help="Write the app's offline city table for the given states")
    pl.add_argument("--states", default="ALL", help="Comma-separated, e.g. TX,OK; ALL (the default) for every state")
    pl.add_argument("--gaz-dir", default=str(DATA / "raw" / "gaz"))
    pl.add_argument("--out", default=str(HERE.parent / "app" / "assets" / "places.json"))

    args = p.parse_args(argv)
    if args.cmd == "discover":
        cmd_discover(args)
    elif args.cmd == "awards":
        cmd_awards(args)
    elif args.cmd == "places":
        from geo import write_places

        states = set(STATE_NAMES) if args.states.upper() == "ALL" else set(args.states.upper().split(","))
        n = write_places(Path(args.gaz_dir) / "2024_Gaz_place_national.txt", states, args.out)
        print(f"Wrote {n:,} places to {args.out}")
    else:
        cmd_build(args)


if __name__ == "__main__":
    main()
