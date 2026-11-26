"""Past awards like each open notice: who won similar work, for how much, and
whether someone holds similar work nearby right now (a possible re-bid).

Works for any state: awards are looked up for each notice's own trade (NAICS) and
state, plus a nationwide range per trade for states with too few awards to say much.
Code only, no Ember, so it costs no credits. Sources, both public with no key:

- USAspending.gov contract awards (verified Nov 26, 2026; CORS open):
  POST https://api.usaspending.gov/api/v2/search/spending_by_award/ and .../spending_by_award_count/.
  "Award Amount" is what's been obligated so far (0 for a brand-new order); "Base and All Options Value"
  is the full value with options when reported. Defense awards appear about 90 days late.
- SAM.gov award notices in the bulk CSV the pipeline already reads: the newest awards, with the
  winner and amount but no end date, so they fill USAspending's lag.

Facts, not advice: the app shows ranges and names, never a suggested price.
"""

from __future__ import annotations

import json
import re
import statistics
import sys
import time
import urllib.error
import urllib.request
import threading
from concurrent.futures import ThreadPoolExecutor
from datetime import date, timedelta

USA = "https://api.usaspending.gov/api/v2/search/"
FIELDS = [
    "Award ID", "Recipient Name", "Award Amount", "Base and All Options Value", "Start Date", "End Date",
    "Awarding Agency", "Awarding Sub Agency", "Place of Performance State Code", "Place of Performance Zip5",
    "Description",
]
YEARS_BACK = 3
PAGES = 2  # the 200 most recent per trade and place; the full count comes from the count endpoint
FRESH_DAYS = 7  # awards change slowly: reuse a lookup for a week
INCUMBENT_MILES = 30
RECENT = 5
NATIONWIDE = "US"


def _post(path: str, body: dict, tries: int = 4) -> dict:
    data = json.dumps(body).encode()
    for attempt in range(tries):
        req = urllib.request.Request(USA + path, data=data, headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                return json.load(r)
        except urllib.error.HTTPError as e:
            if e.code < 500 and e.code != 429:
                raise RuntimeError(f"USAspending {e.code}: {e.read()[:200]!r}") from e
        except (urllib.error.URLError, TimeoutError, ConnectionError, OSError):
            pass
        time.sleep(3 * 2 ** attempt)  # nationwide queries for busy codes can be slow
    raise RuntimeError(f"USAspending {path} failed after {tries} tries")


def api_naics(code: str) -> str | None:
    """USAspending filters on 2, 4 or 6 digits: a 5-digit code uses its 4-digit parent;
    a 3-digit one is too broad to call "similar"."""
    code = re.sub(r"\D", "", code or "")
    if len(code) in (4, 6):
        return code
    return code[:4] if len(code) == 5 else None


def _filters(naics: str, state: str, since: date, until: date) -> dict:
    where = {"country": "USA"} if state == NATIONWIDE else {"country": "USA", "state": state}
    return {
        "award_type_codes": ["A", "B", "C", "D"],  # contracts: BPA calls, purchase orders, delivery orders, definitive
        "naics_codes": {"require": [api_naics(naics) or naics]},
        "place_of_performance_locations": [where],
        "time_period": [{"start_date": since.isoformat(), "end_date": until.isoformat()}],
    }


def fetch_usaspending(naics: str, state: str, since: date, until: date, post=_post, pages: int = PAGES) -> dict:
    """{"count": all matching contracts, "records": the most recent (up to pages x 100), "complete": all of them?}.
    state is a two-letter code, or "US" for nationwide."""
    f = _filters(naics, state, since, until)
    count = post("spending_by_award_count/", {"filters": f}).get("results", {}).get("contracts", 0)
    records, complete = [], False
    for page in range(1, pages + 1):
        d = post("spending_by_award/", {"filters": f, "fields": FIELDS, "page": page, "limit": 100, "sort": "Start Date", "order": "desc"})
        records += [usa_record(x, naics) for x in d.get("results", []) if isinstance(x, dict)]
        if not d.get("page_metadata", {}).get("hasNext"):
            complete = True
            break
        time.sleep(0.3)  # be polite to a free public API
    return {"count": int(count or 0), "records": [r for r in records if r], "complete": complete}


def _d(s) -> date | None:
    if isinstance(s, date):
        return s
    try:
        return date.fromisoformat(str(s)[:10])
    except ValueError:
        return None


def _num(v) -> float | None:
    try:
        x = float(v)
        return x if x > 0 else None
    except (TypeError, ValueError):
        return None


def usa_record(x: dict, naics: str) -> dict | None:
    rid = str(x.get("Award ID") or "").strip()
    if not rid:
        return None
    gid = str(x.get("generated_internal_id") or "")
    return {
        "id": rid,
        "who": str(x.get("Recipient Name") or "").strip()[:80],
        "amount": _num(x.get("Award Amount")),
        "value": _num(x.get("Base and All Options Value")),
        "start": x.get("Start Date"),
        "end": x.get("End Date"),
        "agency": str(x.get("Awarding Agency") or ""),
        "sub_agency": str(x.get("Awarding Sub Agency") or ""),
        "state": str(x.get("Place of Performance State Code") or ""),
        "zip": str(x.get("Place of Performance Zip5") or "")[:5],
        "what": str(x.get("Description") or "").strip()[:120],
        "naics": naics,
        "url": f"https://www.usaspending.gov/award/{gid}" if gid else "",
        "source": "usaspending",
    }


def clean_awardee(s: str) -> str:
    """'WESCOTT AGRI PRODUCTS, INC Elgin MN 55932 USA' -> 'WESCOTT AGRI PRODUCTS, INC'.
    SAM puts the address after the name: drop the country, zip, state, then the
    mixed-case city words (company names in this field are upper case)."""
    words = re.sub(r"\s+USA$", "", (s or "").strip()).split()
    while words and re.fullmatch(r"\d{5}(-\d{4})?", words[-1]):
        words.pop()
    if words and re.fullmatch(r"[A-Z]{2}", words[-1]):
        words.pop()
    while len(words) > 1 and not words[-1].isupper() and words[-1][:1].isupper():
        words.pop()
    return " ".join(words)[:80]


def sam_award_records(rows: list[dict], today: date) -> list[dict]:
    """Award notices from the bulk CSV. Multi-winner awards ("Multiple") are skipped:
    their totals cover several companies."""
    out = []
    for r in rows:
        if "award" not in r.get("type", "").lower():
            continue
        who = clean_awardee(r.get("awardee", ""))
        num = (r.get("award_number") or "").strip()
        if not who or who.lower().startswith("multiple") or num.lower() == "multiple":
            continue
        when = _d(r.get("award_date") or "")
        if when is None or when.year < 2000 or when > today:
            continue  # typos like 9202-09-28
        out.append({
            "id": num or r.get("notice_id", ""),
            "who": who,
            "amount": _num(re.sub(r"[^0-9.]", "", r.get("award_amount", "") or "")),
            "value": None,
            "start": when.isoformat(),
            "end": None,
            "agency": r.get("agency", "").split(" / ")[0],
            "sub_agency": r.get("sub_tier", ""),
            "state": r.get("state", ""),  # the place of work; an office's state isn't where the work is
            "zip": r.get("zip", ""),
            "what": r.get("title", "")[:120],
            "naics": r.get("naics", ""),
            "url": r.get("link", ""),
            "source": "sam",
        })
    return out


def _key(s: str) -> str:
    return re.sub(r"[^A-Z0-9]", "", (s or "").upper())


_STOP = {"DEPT", "DEPARTMENT", "OF", "THE", "AND", "U", "S", "US", "AGENCY", "FOR"}


def agency_words(s: str) -> frozenset[str]:
    return frozenset(w for w in re.findall(r"[A-Z]+", (s or "").upper()) if w not in _STOP)


def same_agency(notice_agency: str, rec: dict, notice_sub: str = "") -> bool:
    """'DEPT OF THE ARMY / W6QM MICC-FDO FT SAM HOUSTON' ~ 'Department of the Army'. The notice's
    department must match the award's agency or sub-agency. Defense is too big for that to mean
    anything, so a Defense notice must match on its sub-agency (Army ~ Army, DLA ~ DLA)."""
    dept = agency_words(notice_agency.split(" / ")[0])
    if not dept:
        return False
    if "DEFENSE" in dept:
        a, b = agency_words(notice_sub), agency_words(rec.get("sub_agency", ""))
        return bool(a and b) and (a <= b or b <= a)
    for other in (rec.get("sub_agency", ""), rec.get("agency", "")):
        b = agency_words(other)
        if b and (dept <= b or b <= dept):
            return True
    return False


def months(rec: dict) -> int | None:
    s, e = _d(rec.get("start")), _d(rec.get("end"))
    if not s or not e or e <= s:
        return None
    return max(1, round((e - s).days / 30.44))


def per_year(rec: dict) -> float | None:
    """Full value with options when reported, else obligated so far, spread over the contract's length."""
    v = rec.get("value") or rec.get("amount")
    m = months(rec)
    if not v or not m or m < 3:
        return None
    return v * 12 / m


def _quartiles(xs: list[float]) -> list[int] | None:
    if len(xs) < 3:
        return None
    q = statistics.quantiles(sorted(xs), n=4, method="inclusive")
    return [round(q[0]), round(statistics.median(xs)), round(q[2])]


def public(r: dict, miles: float | None = None) -> dict:
    out = {k: r.get(k) for k in ("who", "amount", "value", "start", "end", "agency", "what", "url", "source")}
    py = per_year(r)
    out["per_year"] = round(py) if py else None
    out["months"] = months(r)
    if miles is not None:
        out["miles"] = round(miles)
    return {k: v for k, v in out.items() if v not in (None, "")}


def summarize(records: list[dict], count: int, recent: int = RECENT) -> dict:
    """Ranges (code, not Ember) and the most recent awards for one trade in one place."""
    rates = [x for x in (per_year(r) for r in records) if x]
    lengths = [m for m in (months(r) for r in records) if m]
    # A record that ends before it starts is a data-entry slip: counted, never listed.
    sane = [r for r in records if not (_d(r.get("start")) and _d(r.get("end")) and _d(r.get("end")) < _d(r.get("start")))]
    newest = sorted(sane, key=lambda r: str(r.get("start") or ""), reverse=True)
    with_amount = [r for r in newest if r.get("amount") or r.get("value")]
    out = {
        "count": max(count, len(records)),
        "per_year": _quartiles(rates),
        "per_year_n": len(rates),
        "months_median": round(statistics.median(lengths)) if lengths else None,
    }
    if recent:
        out["recent"] = [public(r) for r in (with_amount or newest)[:recent]]
    return out


def merge_sam(usa: dict, sam: list[dict]) -> tuple[list[dict], int]:
    """USAspending records plus the SAM award notices it doesn't have yet. A SAM award
    older than the oldest record we fetched may already be in USAspending's count, so
    only newer ones (or any, when we fetched everything) are added."""
    records = list(usa.get("records", []))
    seen = {_key(r["id"]) for r in records}
    oldest = min((str(r.get("start") or "") for r in records), default="")
    extra = [r for r in sam if _key(r["id"]) not in seen and (usa.get("complete") or r["start"] >= oldest)]
    return records + extra, int(usa.get("count", 0)) + len(extra)


# Words that say nothing about the work itself, and a few trade synonyms.
_GENERIC = {
    "service", "services", "svcs", "svc", "support", "contract", "base", "option", "options", "year", "years", "period",
    "performance", "requirement", "requirements", "provide", "federal", "government", "agency", "department", "various",
    "multiple", "site", "sites", "location", "locations", "quarter", "order", "purchase", "task", "delivery", "award",
    "annual", "repair", "repairs", "replace", "replacement", "maintenance", "install", "installation", "equipment",
    "system", "systems", "supplies", "supply", "materials", "work", "project", "facility", "facilities", "building",
    "buildings", "center", "medical", "renewal", "renew", "plus", "with", "from", "this", "that", "will", "shall", "general",
    "national", "regional", "district", "army", "navy", "force", "station", "fort", "camp", "texas", "fy26", "fy27",
    "bldg", "clinic", "hospital", "office", "offices", "vamc", "health", "care", "new", "various", "items",
}
_SAME = {"custodial": "janitorial", "cleaning": "janitorial", "housekeeping": "janitorial", "mowing": "grounds",
         "landscaping": "grounds", "landscape": "grounds", "lawn": "grounds", "heating": "hvac", "cooling": "hvac",
         "chiller": "hvac", "boiler": "hvac", "pest": "pest", "exterminating": "pest", "elevators": "elevator",
         "guard": "security", "guards": "security", "linens": "laundry", "linen": "laundry", "garbage": "refuse"}


# One of these shared is enough; otherwise two shared work words are needed.
TRADE_WORDS = {"janitorial", "ground", "laundry", "elevator", "carpet", "pest", "refuse", "trash", "snow", "ambulance",
               "security", "dredging", "refueling", "catering", "shredding", "towing", "roofing", "plumbing", "sprinkler",
               "generator", "hvac", "window", "linen", "uniform", "parking", "shuttle", "vending", "interpreting"}


def work_words(text: str) -> set[str]:
    out = set()
    for w in re.findall(r"[a-z]{4,}", (text or "").lower()):
        w = _SAME.get(w, w)
        if w.endswith("s") and len(w) > 4 and not w.endswith("ss"):
            w = w[:-1]
        if w not in _GENERIC and w + "s" not in _GENERIC:
            out.add(w)
    return out


def find_incumbent(notice: dict, records: list[dict], locate_zip, today: date, notice_sub: str = "") -> dict | None:
    """A contract that may be the one this notice replaces: same department, within 30 miles,
    a service of 6+ months still running (or ended in the last 90 days), and its description
    shares two work words with the notice's title, or one trade word ("janitorial" ~ "custodial").
    Place names in the notice's city don't count. A lead, not a fact: the app shows its description."""
    if "lat" not in notice or notice.get("place_source") == "office":
        return None
    from geo import miles as dist

    # The notice's own title, not Ember's summary: the match should rest on the agency's words.
    mine = work_words(notice.get("title", "")) - work_words(notice.get("city", ""))
    if not mine:
        return None
    best = None
    for r in records:
        if r.get("source") != "usaspending":
            continue  # SAM award notices have no end date: can't tell if they're still running
        end, start = _d(r.get("end")), _d(r.get("start"))
        if not end or not start or end < today - timedelta(days=90) or start > today:
            continue
        shared = mine & work_words(r.get("what", ""))
        if (months(r) or 0) < 6 or not (len(shared) >= 2 or shared & TRADE_WORDS):
            continue  # a one-off purchase, or different work under the same code
        if not same_agency(notice.get("agency", ""), r, notice_sub or notice.get("sub_tier", "")):
            continue
        where = locate_zip(r.get("zip", ""))
        if not where:
            continue
        mi = dist((notice["lat"], notice["lon"]), where)
        if mi > INCUMBENT_MILES:
            continue
        if best is None or (end, -mi) > (_d(best[0]["end"]), -best[1]):
            best = (r, mi)
    return public(best[0], best[1]) if best else None


BREAKER = 5  # consecutive failed lookups before the rest use the cache only
PRUNE_DAYS = 30


def _migrate(cache: dict) -> None:
    """Older caches keyed lookups by 'code|state|since', which changes every day.
    Keep the newest entry per 'code|state'."""
    for k in [k for k in cache if k.count("|") == 2]:
        v = cache.pop(k)
        new = k.rsplit("|", 1)[0]
        if new not in cache or v.get("fetched", "") > cache[new].get("fetched", ""):
            cache[new] = v


def build_awards(notices: list[dict], today: date, sam_rows: list[dict], cache: dict, fetch=fetch_usaspending,
                 locate_zip=lambda z: None, workers: int = 2, log=lambda s: print(s, file=sys.stderr),
                 states: set[str] | None = None, sub_tiers: dict[str, str] | None = None) -> dict:
    """Adds "incumbent" to notices in place; returns the top-level "awards" block.
    Looks up each (trade, state) the notices have, and each trade nationwide. [states] limits
    lookups to U.S. states (foreign places of work have none); [sub_tiers] maps notice_id -> sub-agency."""
    since = today - timedelta(days=365 * YEARS_BACK)
    pairs = sorted({(n["naics"], n["state"]) for n in notices
                    if api_naics(n.get("naics", "")) and re.fullmatch(r"[A-Z]{2}", n.get("state", ""))
                    and (states is None or n["state"] in states)})
    codes = sorted({c for c, _ in pairs})
    jobs = pairs + [(c, NATIONWIDE) for c in codes]
    fresh_after = (today - timedelta(days=FRESH_DAYS)).isoformat()
    _migrate(cache)
    failures = {"in_a_row": 0, "tripped": False}
    lock = threading.Lock()

    def get(job):
        code, st = job
        key = f"{code}|{st}"
        hit = cache.get(key)
        if hit and hit.get("fetched", "") >= fresh_after and not hit.get("failed"):
            return job, hit
        if failures["tripped"]:
            return job, ({**hit, "stale": True} if hit else {"count": 0, "records": [], "failed": True})
        try:
            got = fetch(code, st, since, today)
        except Exception as e:  # one lookup failing shouldn't stop the build
            with lock:
                failures["in_a_row"] += 1
                if failures["in_a_row"] >= BREAKER and not failures["tripped"]:
                    failures["tripped"] = True
                    log(f"  USAspending failed {BREAKER} times in a row; using cached awards for the rest")
            log(f"  USAspending failed for {code} in {st}: {e}")
            return job, ({**hit, "stale": True} if hit else {"count": 0, "records": [], "failed": True})
        with lock:
            failures["in_a_row"] = 0
        got["fetched"] = today.isoformat()
        cache[key] = got
        return job, got

    with ThreadPoolExecutor(max_workers=workers) as pool:
        usa = dict(pool.map(get, jobs))

    # Keep the cache from growing forever: drop lookups nobody has refreshed in a month.
    old = (today - timedelta(days=PRUNE_DAYS)).isoformat()
    for k in [k for k, v in cache.items() if v.get("fetched", "") < old]:
        del cache[k]

    sam = sam_award_records(sam_rows, today)
    by_state, national, records_for = {}, {}, {}
    for code, st in jobs:
        got = usa[(code, st)]
        mine = [r for r in sam if r["naics"] == code and (st == NATIONWIDE or r["state"] == st)]
        records, count = merge_sam(got, mine)
        s = summarize(records, count, recent=0 if st == NATIONWIDE else RECENT)
        if got.get("failed") or got.get("stale"):
            s["partial"] = True
        if st == NATIONWIDE:
            national[code] = s
        else:
            by_state[f"{code}|{st}"] = s
            records_for[(code, st)] = records

    placed = 0
    for n in notices:
        sub = (sub_tiers or {}).get(n.get("notice_id", ""), "")
        inc = find_incumbent(n, records_for.get((n.get("naics"), n.get("state")), []), locate_zip, today, sub)
        if inc:
            n["incumbent"] = inc
            placed += 1
        else:
            n.pop("incumbent", None)
    log(f"Past awards: {len(pairs)} trade+state lookups, {len(codes)} nationwide, {placed} possible incumbents")

    return {
        "since": since.isoformat(),
        "fetched": today.isoformat(),
        "note": "USAspending.gov contract awards and SAM.gov award notices, same NAICS code, last "
                f"{YEARS_BACK} years. A year's worth uses the full value with options when reported, "
                "else what's been paid so far. Facts, not a price suggestion.",
        "by_state": by_state,
        "national": national,
    }
