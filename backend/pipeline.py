"""Organize SAM.gov's daily Contract Opportunities file with Muse Ember.

Steps:
  1. Read the CSV and keep open notices (plain code, free).
  2. Sort every notice into a fixed list of plain-English categories,
     100 titles per Ember call (cheap).
  3. For a slice you choose, fill structured fields from the description,
     with exact quotes as evidence. Code checks each quote is really there.
  4. Write notices.json for the app.

Commands:
  python pipeline.py discover --csv ContractOpportunitiesFullCSV.csv
  python pipeline.py build --csv ContractOpportunitiesFullCSV.csv --state TX --dry-run
  python pipeline.py build --csv ContractOpportunitiesFullCSV.csv --state TX --enrich-limit 300
"""

from __future__ import annotations

import argparse
import hashlib
import json
import random
import sys
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timezone
from pathlib import Path

from ember import PRICE_INPUT, PRICE_OUTPUT, CostLedger, EmberClient
from samdata import filter_open, read_notices

HERE = Path(__file__).parent
DATA = HERE / "data"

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
  "city": "place of work, or null",
  "state": "two-letter state, or null",
  "needs_clearance": true | false,
  "barriers": ["up to 4 short phrases, e.g. 'Mandatory site visit', 'Bonding required'"],
  "newcomer_friendly": 1-5,
  "evidence": [{{"field": "scale" | "needs_clearance" | "barriers" | "city", "quote": "exact words copied from the notice"}}]
}}
newcomer_friendly: 5 = small, simple, one local site, no special licenses, clearance or bonding;
3 = some hurdles; 1 = large, complex, clearance or special certifications needed.
Every quote must be copied word for word from the notice text."""

DISCOVER_SYSTEM = """You design a category list for a search app over U.S. federal contract notices.
From the sample titles, propose 30 to 45 plain-English categories a small-business owner would recognize
(e.g. "Custodial", "HVAC repair", "IT help desk"). Each is 1 to 4 words, no codes, no overlap.
Reply with only JSON: {"categories": ["...", ...]}"""


def _hash(*parts: str) -> str:
    return hashlib.sha1("\x1f".join(parts).encode()).hexdigest()[:16]


def _norm(s: str) -> str:
    return " ".join(s.lower().replace("’", "'").replace("“", '"').replace("”", '"').split())


def verify_evidence(evidence: object, text: str) -> tuple[list[dict], list[str]]:
    """Keep only quotes that really appear in the text. Returns (kept, unverified fields)."""
    kept, dropped = [], []
    hay = _norm(text)
    for e in evidence if isinstance(evidence, list) else []:
        if not isinstance(e, dict):
            continue
        q, field = str(e.get("quote") or "").strip(), str(e.get("field") or "").strip()
        if len(q) >= 4 and _norm(q) in hay:
            kept.append({"field": field, "quote": q})
        elif field:
            dropped.append(field)
    return kept, sorted(set(dropped) - {k["field"] for k in kept})


def load_json(path: Path, default):
    return json.loads(path.read_text()) if path.exists() else default


# ---------------------------------------------------------------- sorting


def sort_titles(ember, rows: list[dict], categories: list[str], cache: dict, batch: int = 100, workers: int = 4) -> dict[str, str]:
    """Returns notice_id -> category, using and updating the cache."""
    allowed = set(categories) | {"Unclear"}
    result: dict[str, str] = {}
    todo = []
    for r in rows:
        key = _hash(r["notice_id"], r["title"])
        if cache.get(r["notice_id"], {}).get("key") == key:
            result[r["notice_id"]] = cache[r["notice_id"]]["category"]
        else:
            todo.append((r, key))

    system = SORT_SYSTEM.format(categories=", ".join(categories))

    def run(chunk):
        user = "\n".join(f"{i}: {r['title']}" for i, (r, _) in enumerate(chunk))
        try:
            reply = ember.json(system, user, max_tokens=200 + 25 * len(chunk))
        except Exception as e:
            print(f"  sort batch failed: {e}", file=sys.stderr)
            return []
        labels = {}
        for item in reply.get("labels", []) if isinstance(reply, dict) else []:
            if isinstance(item, dict) and isinstance(item.get("i"), int):
                cat = item.get("category")
                labels[item["i"]] = cat if cat in allowed else "Unclear"
        return [(r, key, labels.get(i, "Unclear")) for i, (r, key) in enumerate(chunk)]

    chunks = [todo[i : i + batch] for i in range(0, len(todo), batch)]
    with ThreadPoolExecutor(max_workers=workers) as pool:
        for done in pool.map(run, chunks):
            for r, key, cat in done:
                result[r["notice_id"]] = cat
                cache[r["notice_id"]] = {"key": key, "category": cat}
    for r in rows:
        result.setdefault(r["notice_id"], "Unclear")
    return result


# ---------------------------------------------------------------- enriching


def clean_fields(reply: dict, row: dict, categories: list[str], fallback_category: str) -> dict:
    """Validate Ember's fields so the app never sees surprises."""

    def s(v, n=120):
        return str(v).strip()[:n] if isinstance(v, (str, int, float)) and str(v).strip() else ""

    cat = reply.get("category")
    score = reply.get("newcomer_friendly")
    barriers = reply.get("barriers")
    state = s(reply.get("state"), 2).upper()
    return {
        "summary": s(reply.get("summary")) or row["title"],
        "category": cat if cat in categories else fallback_category,
        "work_type": reply.get("work_type") if reply.get("work_type") in ("service", "goods", "construction", "other") else "other",
        "scale": s(reply.get("scale"), 80),
        "city": row["city"] or s(reply.get("city"), 60),
        "state": row["state"] or (state if len(state) == 2 and state.isalpha() else ""),
        "needs_clearance": reply.get("needs_clearance") is True,
        "barriers": [s(b, 60) for b in barriers if s(b, 60)][:4] if isinstance(barriers, list) else [],
        "newcomer_friendly": max(1, min(5, int(score))) if isinstance(score, (int, float)) else 0,
    }


def enrich(ember, rows: list[dict], categories: list[str], sorted_cats: dict, cache: dict, workers: int = 4) -> dict[str, dict]:
    system = ENRICH_SYSTEM.format(categories=", ".join(categories))
    out: dict[str, dict] = {}
    todo = []
    for r in rows:
        key = _hash(r["notice_id"], r["title"], r["description"])
        if cache.get(r["notice_id"], {}).get("key") == key:
            out[r["notice_id"]] = cache[r["notice_id"]]["fields"]
        else:
            todo.append((r, key))

    def run(item):
        r, key = item
        text = f"Title: {r['title']}\nAgency: {r['agency']}\nType: {r['type']}\n\n{r['description'][:6000]}"
        try:
            reply = ember.json(system, text, max_tokens=1500)
        except Exception as e:
            print(f"  enrich failed for {r['notice_id']}: {e}", file=sys.stderr)
            return r, key, None
        fields = clean_fields(reply, r, categories, sorted_cats.get(r["notice_id"], "Unclear"))
        kept, unverified = verify_evidence(reply.get("evidence"), text)
        fields["evidence"] = kept
        fields["unverified_fields"] = unverified
        return r, key, fields

    with ThreadPoolExecutor(max_workers=workers) as pool:
        for r, key, fields in pool.map(run, todo):
            if fields is not None:
                out[r["notice_id"]] = fields
                cache[r["notice_id"]] = {"key": key, "fields": fields}
    return out


# ---------------------------------------------------------------- output


def to_app_notice(r: dict, category: str, fields: dict | None) -> dict:
    n = {
        "id": r["notice_id"],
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
        "sam_url": r["link"],
        "enriched": False,
    }
    if fields:
        n.update({k: v for k, v in fields.items() if k != "work_type"})
        n["description"] = r["description"][:4000]
        n["enriched"] = True
    return n


def estimate(n_sort: int, enrich_rows: list[dict]) -> dict:
    """Rough cost before spending anything. Reasoning tokens are not included."""
    sort_in = (n_sort // 100 + 1) * 450 + n_sort * 18
    sort_out = n_sort * 10
    enrich_in = sum(700 + min(len(r["description"]), 6000) // 4 + 40 for r in enrich_rows)
    enrich_out = len(enrich_rows) * 250
    usd = (sort_in + enrich_in) * PRICE_INPUT + (sort_out + enrich_out) * PRICE_OUTPUT
    return {"sort_calls": n_sort // 100 + 1, "enrich_calls": len(enrich_rows), "input_tokens": sort_in + enrich_in,
            "output_tokens": sort_out + enrich_out, "usd_before_reasoning": round(usd, 4)}


def cmd_build(args, ember_factory=EmberClient) -> dict:
    categories = json.loads(Path(args.categories).read_text())
    rows = read_notices(args.csv)
    today = date.fromisoformat(args.today) if args.today else date.today()
    open_rows = filter_open(rows, today, state=args.state, naics_prefix=args.naics)
    print(f"{len(rows):,} rows -> {len(open_rows):,} open notices" + (f" in {args.state}" if args.state else ""))

    # Which ones get the full read: prefer notices with a description, newest first.
    def pick(rows_, cats=None):
        c = [r for r in rows_ if r["description"]]
        if args.enrich_category and cats is not None:
            c = [r for r in c if cats.get(r["notice_id"]) == args.enrich_category]
        c.sort(key=lambda r: r["posted"] or date.min, reverse=True)
        return c[: args.enrich_limit]

    if args.dry_run:
        est = estimate(len(open_rows), pick(open_rows))
        print("Dry run, nothing sent to Ember:", json.dumps(est, indent=1))
        print("Reasoning tokens are billed as output and are not in this estimate. Test on --enrich-limit 20 first.")
        return est

    DATA.mkdir(exist_ok=True)
    ledger = CostLedger(DATA / "ledger.json")
    ember = ember_factory(ledger=ledger)
    sort_cache = load_json(DATA / "sort_cache.json", {})
    enrich_cache = load_json(DATA / "enrich_cache.json", {})

    cats = sort_titles(ember, open_rows, categories, sort_cache, workers=args.workers)
    (DATA / "sort_cache.json").write_text(json.dumps(sort_cache))
    print(f"Sorted {len(cats):,} notices. Spend so far ${ledger.usd:.4f}")

    to_enrich = pick(open_rows, cats)
    fields = enrich(ember, to_enrich, categories, cats, enrich_cache, workers=args.workers)
    (DATA / "enrich_cache.json").write_text(json.dumps(enrich_cache))
    unverified = sum(1 for f in fields.values() if f.get("unverified_fields"))
    print(f"Filled fields for {len(fields):,} notices ({unverified} had a quote that didn't check out). Spend ${ledger.usd:.4f}")

    notices = [to_app_notice(r, cats[r["notice_id"]], fields.get(r["notice_id"])) for r in open_rows]
    notices.sort(key=lambda n: (not n["enriched"], n["due"] or "9999"))
    ledger.save()
    out = {
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "source": f"SAM.gov Contract Opportunities, {len(open_rows):,} open notices",
        "cost_usd": round(ledger.usd, 6),
        "counts": {"rows": len(rows), "open": len(open_rows), "enriched": len(fields)},
        "notices": notices,
    }
    Path(args.out).write_text(json.dumps(out, separators=(",", ":")))
    unclear = sum(1 for c in cats.values() if c == "Unclear")
    print(f"Wrote {args.out}: {len(notices):,} notices, {unclear:,} Unclear. Total Ember spend ${ledger.usd:.4f} "
          f"over {ledger.calls} calls (ledger in data/ledger.json)")
    return out


def cmd_discover(args, ember_factory=EmberClient) -> list[str]:
    rows = filter_open(read_notices(args.csv), date.today())
    random.seed(7)
    sample = random.sample(rows, min(args.sample, len(rows)))
    ledger = CostLedger(DATA / "ledger.json")
    ember = ember_factory(ledger=ledger)
    reply = ember.json(DISCOVER_SYSTEM, "\n".join(r["title"] for r in sample), max_tokens=3000)
    cats = [str(c).strip() for c in reply.get("categories", []) if str(c).strip()]
    Path(args.categories).write_text(json.dumps(cats, indent=1))
    ledger.save()
    print(f"Wrote {len(cats)} categories to {args.categories}. Edit them, then run build. Spend ${ledger.usd:.4f}")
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
    b.add_argument("--state", help="Two-letter state to keep, e.g. TX")
    b.add_argument("--naics", help="Industry code prefix to keep, e.g. 5617")
    b.add_argument("--enrich-limit", type=int, default=200, help="How many notices get the full read")
    b.add_argument("--enrich-category", help="Only fully read notices in this category")
    b.add_argument("--workers", type=int, default=4)
    b.add_argument("--today", help="YYYY-MM-DD, for testing")
    b.add_argument("--dry-run", action="store_true", help="Estimate cost without calling Ember")

    args = p.parse_args(argv)
    if args.cmd == "discover":
        cmd_discover(args)
    else:
        cmd_build(args)


if __name__ == "__main__":
    main()
