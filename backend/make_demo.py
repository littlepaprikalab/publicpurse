"""Builds app/assets/sample_notices.json: made-up demo notices for demo mode.

Keeps the 12 hand-written notices (demo-01 .. demo-12) and adds generated ones
from templates, so charts and shelves look like a real day. Every notice is
marked "demo": true and every quote is copied from its own description, so
the app's quote check passes. Deterministic: same output every run.

  python make_demo.py            # writes ../app/assets/sample_notices.json
"""

from __future__ import annotations

import json
import random
from collections import Counter
from datetime import date, timedelta
from pathlib import Path

from awards import public, summarize
from pipeline import STATE_NAMES, _norm, load_categories

HERE = Path(__file__).parent
OUT = HERE.parent / "app" / "assets" / "sample_notices.json"
TODAY = date(2026, 11, 25)

# Approximate centers; demo data only.
CITIES = {
    "San Antonio": (29.4632, -98.5238), "New Braunfels": (29.6994, -98.1148), "Seguin": (29.5888, -97.9653),
    "Boerne": (29.7947, -98.7320), "San Marcos": (29.8833, -97.9414), "Kerrville": (30.0474, -99.1403),
    "Universal City": (29.5507, -98.2967), "Schertz": (29.5652, -98.2697), "Converse": (29.5091, -98.3166),
    "Austin": (30.2672, -97.7431), "Round Rock": (30.5083, -97.6789), "Killeen": (31.1171, -97.7278),
    "Waco": (31.5493, -97.1467), "Temple": (31.0982, -97.3428), "Houston": (29.7604, -95.3698),
    "Dallas": (32.7767, -96.7970), "Fort Worth": (32.7555, -97.3308), "Corpus Christi": (27.8006, -97.3964),
    "Laredo": (27.5306, -99.4803), "Del Rio": (29.3627, -100.8968), "El Paso": (31.7619, -106.4850),
    "Lubbock": (33.5779, -101.8552), "Amarillo": (35.2220, -101.8313), "Abilene": (32.4487, -99.7331),
    "Big Bend": (29.3586, -103.5408), "Oklahoma City": (35.4676, -97.5164), "Tulsa": (36.1540, -95.9928),
}

AGENCIES = [
    ("Veterans Affairs", "VA clinic"), ("Social Security Administration", "Social Security office"),
    ("General Services Administration", "federal office building"), ("Department of the Army", "Army reserve center"),
    ("Department of the Air Force", "base support building"), ("Department of Agriculture", "USDA service center"),
    ("Internal Revenue Service", "IRS office"), ("U.S. Postal Service", "postal facility"),
]

SET_ASIDES = [
    ("Women-owned small business (WOSB)", 3), ("Total small business", 5), ("", 3),
    ("Service-disabled veteran-owned small business (SDVOSB)", 2), ("8(a)", 1), ("HUBZone", 1),
]

TYPES = [("Solicitation", 5), ("Combined synopsis/solicitation", 4), ("Sources sought", 2), ("Presolicitation", 1)]

NEAR = ["San Antonio", "San Antonio", "San Antonio", "New Braunfels", "Seguin", "Boerne", "San Marcos",
        "Universal City", "Schertz", "Converse", "Kerrville"]
FAR = ["Austin", "Round Rock", "Killeen", "Waco", "Temple", "Houston", "Dallas", "Fort Worth", "Corpus Christi",
       "Laredo", "Del Rio", "El Paso", "Lubbock", "Amarillo", "Abilene"]


def pick(rng, weighted):
    items, weights = zip(*weighted)
    return rng.choices(items, weights=weights)[0]


def custodial(rng, i):
    agency, bldg = rng.choice(AGENCIES)
    city = rng.choice(NEAR if rng.random() < 0.55 else FAR)
    sqft = rng.choice([6, 8, 9, 12, 14, 18, 22, 26, 31, 36, 42, 48, 55, 64, 80, 120]) * 1000
    sites = 1 if rng.random() < 0.75 else rng.choice([2, 3, 4])
    nights = rng.choice(["five nights per week", "three days per week", "nightly, Monday through Friday"])
    visit = rng.random() < 0.3
    clearance = rng.random() < 0.08
    bond = sqft >= 60000 and rng.random() < 0.6
    theme = "Office and building cleaning" if "office" in bld(bldg) else rng.choice(["Clinic cleaning", "Base facilities"])
    if "clinic" in bldg:
        theme = "Clinic cleaning"
    parts = [f"The contractor shall provide custodial services {nights} for a {bldg} of approximately {sqft:,} square feet in {city}, Texas."]
    ev = [("scale", f"approximately {sqft:,} square feet")]
    barriers = []
    if sites > 1:
        parts.append(f"Work covers {sites} separate sites within the {city} area.")
        ev.append(("barriers", f"Work covers {sites} separate sites"))
        barriers.append(f"{sites} sites")
    if visit:
        d = TODAY + timedelta(days=rng.randint(4, 12))
        parts.append(f"A site visit will be held on {d:%B} {d.day}, {d.year}; attendance is mandatory.")
        ev.append(("barriers", "attendance is mandatory"))
        barriers.append("Mandatory site visit")
    if clearance:
        parts.append("All contractor personnel must hold a Secret security clearance before starting work.")
        ev.append(("needs_clearance", "must hold a Secret security clearance"))
        barriers.append("Clearance required")
    if bond:
        parts.append("A performance bond of 20 percent of the contract price is required.")
        ev.append(("barriers", "A performance bond of 20 percent"))
        barriers.append("Bonding required")
    parts.append("Offerors shall provide three past performance references from the last three years.")
    parts.append("Award will be made to the lowest priced technically acceptable offer.")
    score = 5 if sqft <= 20000 and sites == 1 else 4 if sqft <= 45000 and sites == 1 else 3 if sites <= 2 else 2
    if bond:
        score -= 1
    if clearance:
        score = 1
    summary = f"{'Nightly' if 'night' in nights else 'Part-week'} cleaning of a {sqft:,} sq ft {bldg}"
    if sites > 1:
        summary = f"Cleaning at {sites} {bldg} sites, about {sqft:,} sq ft"
    return dict(category="Custodial", title=f"S--JANITORIAL SVCS {bldg.upper()} {city.upper()}", summary=summary,
                agency=agency, city=city, naics="561720", scale=f"{sqft:,} sq ft, {sites} site{'s' if sites > 1 else ''}, 12 months",
                needs_clearance=clearance, barriers=barriers, newcomer=max(1, score), text=" ".join(parts), evidence=ev,
                theme=theme, site_visit=visit)


def bld(s):
    return s.lower()


def grounds(rng, i):
    agency, bldg = rng.choice(AGENCIES)
    city = rng.choice(NEAR + FAR)
    acres = rng.choice([3, 5, 8, 12, 20, 35, 60])
    season = rng.random() < 0.5
    parts = [f"The contractor shall provide grounds maintenance, mowing and landscaping for approximately {acres} acres at the {bldg} in {city}, Texas."]
    ev = [("scale", f"approximately {acres} acres")]
    barriers = []
    if season:
        parts.append("Mowing is required every two weeks from March through October.")
        ev.append(("barriers", "every two weeks from March through October"))
        barriers.append("Seasonal schedule")
    parts.append("The contractor shall furnish all equipment, labor and materials.")
    return dict(category="Grounds", title=f"S--GROUNDS MAINT {city.upper()}", summary=f"Mowing and landscaping on {acres} acres at a {bldg}",
                agency=agency, city=city, naics="561730", scale=f"{acres} acres, 1 site", needs_clearance=False, barriers=barriers,
                newcomer=5 if acres <= 8 else 4 if acres <= 20 else 3, text=" ".join(parts), evidence=ev,
                theme="Seasonal mowing" if season else "Landscaping", site_visit=False)


def hvac(rng, i):
    agency, bldg = rng.choice(AGENCIES)
    city = rng.choice(NEAR + FAR)
    units = rng.choice([4, 6, 10, 14, 22, 30])
    parts = [f"The contractor shall provide preventive maintenance and repair for {units} rooftop HVAC units at the {bldg} in {city}, Texas.",
             "Technicians must hold a current EPA Section 608 certification."]
    ev = [("scale", f"{units} rooftop HVAC units"), ("barriers", "must hold a current EPA Section 608 certification")]
    return dict(category="HVAC repair", title=f"J--HVAC PM AND REPAIR {city.upper()}", summary=f"Upkeep and repair of {units} rooftop HVAC units",
                agency=agency, city=city, naics="238220", scale=f"{units} units, 1 site, 12 months", needs_clearance=False,
                barriers=["Licensed technicians"], newcomer=4 if units <= 10 else 3, text=" ".join(parts), evidence=ev,
                theme="Rooftop unit upkeep", site_visit=False)


def pest(rng, i):
    agency, bldg = rng.choice(AGENCIES)
    city = rng.choice(NEAR + FAR)
    parts = [f"The contractor shall provide monthly pest control services at the {bldg} in {city}, Texas.",
             "Applicators must be licensed by the Texas Department of Agriculture."]
    ev = [("barriers", "must be licensed by the Texas Department of Agriculture")]
    return dict(category="Pest control", title=f"S--PEST CONTROL {city.upper()}", summary=f"Monthly pest control at a {bldg}",
                agency=agency, city=city, naics="561710", scale="1 site, monthly, 12 months", needs_clearance=False,
                barriers=["State license"], newcomer=5, text=" ".join(parts), evidence=ev, theme="Recurring service", site_visit=False)


GENERATORS = [(custodial, 34), (grounds, 12), (hvac, 9), (pest, 5)]

ONE_LINERS = {
    "Custodial": "Mostly nightly office cleaning",
    "Grounds": "Mowing and landscaping, mostly seasonal",
    "HVAC repair": "Rooftop unit upkeep, many at VA sites",
    "Pest control": "Recurring service at clinics and offices",
    "IT help desk": "Help desk work that needs a clearance",
    "Medical supplies": "Exam gloves, gowns and clinic supplies",
}


def make_extra(rng, n_start: int) -> list[dict]:
    out, i = [], n_start
    for gen, count in GENERATORS:
        for _ in range(count):
            d = gen(rng, i)
            ntype = pick(rng, TYPES)
            set_aside = pick(rng, SET_ASIDES)
            due = TODAY + timedelta(days=rng.choice([3, 5, 6, 8, 9, 11, 13, 15, 17, 19, 21, 24, 26, 29, 33, 37, 41, 46, 52]))
            posted = TODAY - timedelta(days=rng.randint(0, 20))
            lat, lon = CITIES[d["city"]]
            n = {
                "id": f"demo-{i:02d}", "title": d["title"], "summary": d["summary"], "category": d["category"],
                "agency": d["agency"], "notice_type": ntype, "set_aside": set_aside, "naics": d["naics"],
                "city": d["city"], "state": "TX", "lat": lat, "lon": lon,
                "due": due.isoformat(), "posted": posted.isoformat(), "first_posted": posted.isoformat(), "amended": False,
                "enriched": True, "scale": d["scale"], "needs_clearance": d["needs_clearance"], "barriers": d["barriers"],
                "newcomer_friendly": d["newcomer"], "description": d["text"],
                "evidence": [{"field": f, "quote": q} for f, q in d["evidence"]], "unverified": [],
                "contact_name": "Demo Contracting Officer", "contact_email": "officer@example.com",
                "demo": True, "sam_url": "", "_theme": d["theme"],
            }
            if d["site_visit"]:
                import re as _re
                m = _re.search(r"held on (\w+ \d+, \d{4})", d["text"])
                if m:
                    from datetime import datetime as _dt
                    n["site_visit"] = _dt.strptime(m.group(1), "%B %d, %Y").date().isoformat()
            out.append(n)
            i += 1
    return out


# Past awards, made up and shaped like USAspending records. Names are invented.
AWARD_NAMES = {
    "561720": ["Bluebonnet Example Cleaning LLC", "Alamo Sample Janitorial Inc", "Riverwalk Demo Facility Services",
               "Hill Country Example Custodial", "Mission Sample Building Care LLC", "Pecan Demo Services Inc"],
    "561730": ["Live Oak Example Grounds LLC", "Cedar Sample Landscaping", "Mesquite Demo Lawn Care Inc"],
    "238220": ["Example Air & Heat LLC", "Sample Mechanical Demo Inc", "Norther Demo HVAC Services"],
    "561710": ["Example Pest Patrol LLC", "Sample Critter Control Demo"],
}
TYPICAL = {"561720": 120_000, "561730": 55_000, "238220": 160_000, "561710": 24_000}


def demo_awards(notices: list[dict]) -> dict:
    """Made-up awards per trade and state (and nationwide), computed by the same code as real ones.
    demo-01 gets a made-up incumbent, so the re-bid note shows in the demo story."""
    rng = random.Random(1125)
    since = TODAY - timedelta(days=365 * 3)

    def records(naics: str, n: int, state: str) -> list[dict]:
        names = AWARD_NAMES.get(naics, ["Example Contractor LLC", "Sample Services Demo Inc"])
        out = []
        for i in range(n):
            start = since + timedelta(days=rng.randint(0, (TODAY - since).days - 30))
            months = rng.choice([12, 12, 12, 24, 36, 60])
            per_year = TYPICAL.get(naics, 150_000) * rng.lognormvariate(0, 0.55)
            out.append({"id": f"DEMO-{naics}-{state}-{i}", "who": rng.choice(names), "value": round(per_year * months / 12, -2),
                        "amount": None, "start": start.isoformat(), "end": (start + timedelta(days=round(months * 30.44))).isoformat(),
                        "agency": rng.choice(["General Services Administration", "Department of Veterans Affairs", "Department of the Army"]),
                        "what": f"{naics} SERVICES (MADE-UP)", "url": "", "source": "usaspending"})
        return out

    pairs = sorted({(n["naics"], n["state"]) for n in notices if n.get("naics") and n.get("state")})
    by_state, national = {}, {}
    for naics, st in pairs:
        n = 48 if (naics, st) == ("561720", "TX") else rng.randint(2, 14)
        rs = records(naics, n, st)
        by_state[f"{naics}|{st}"] = summarize(rs, count=n + rng.randint(0, n))
    for naics in sorted({p[0] for p in pairs}):
        n = rng.randint(200, 900)
        national[naics] = summarize(records(naics, 60, "US"), count=n, recent=0)

    one = next(n for n in notices if n["id"] == "demo-01")
    one["incumbent"] = public({"who": "Riverwalk Demo Facility Services", "value": 468_000, "amount": 301_000,
                               "start": "2022-02-01", "end": "2027-01-31", "agency": "General Services Administration",
                               "url": "", "source": "usaspending"}, miles=1)
    return {"since": since.isoformat(), "fetched": TODAY.isoformat(), "demo": True,
            "note": "Made-up demo awards, shaped like USAspending.gov records.", "by_state": by_state, "national": national}


def main() -> None:
    rng = random.Random(20261125)
    base = json.loads(OUT.read_text())["notices"]
    hand = [n for n in base if n["id"] in {f"demo-{k:02d}" for k in range(1, 13)}]
    for n in hand:
        n.setdefault("enriched", True)
        n.setdefault("first_posted", n.get("posted", ""))
        n.setdefault("amended", False)
        n.setdefault("unverified", [])
        n.setdefault("contact_name", "Demo Contracting Officer")
        n.setdefault("contact_email", "officer@example.com")
        if n["city"] in CITIES:
            n["lat"], n["lon"] = CITIES[n["city"]]
    # The story's catch: demo-01's site visit, and one amended notice for the alert.
    hand[0]["site_visit"] = "2026-12-03"
    five = next(n for n in hand if n["id"] == "demo-05")
    five["amended"], five["first_posted"], five["posted"] = True, "2026-11-10", "2026-11-24"

    notices = hand + make_extra(rng, 13)
    for n in notices:
        for e in n["evidence"]:
            assert _norm(e["quote"]) in _norm(n["description"]), (n["id"], e["quote"])

    _, groups = load_categories(HERE / "categories.json")
    counts = Counter(n["category"] for n in notices)
    themes: dict[str, Counter] = {}
    for n in notices:
        themes.setdefault(n["category"], Counter())[n.pop("_theme", "Other")] += 1
    weights = {"CA": 9, "VA": 8, "MD": 7, "FL": 6, "TX": 0, "DC": 6, "NY": 5, "GA": 4, "NC": 4, "PA": 4, "WA": 3, "CO": 3,
               "AZ": 3, "IL": 3, "OH": 3, "OK": 2, "NM": 2, "AL": 2, "SC": 2, "TN": 2, "MO": 2, "LA": 2}
    categories = []
    for c, k in sorted(counts.items(), key=lambda x: -x[1]):
        states = {s: max(1, round(k * w * rng.uniform(0.4, 1.0))) for s, w in weights.items() if w}
        states["TX"] = k
        for s in rng.sample(sorted(set(STATE_NAMES) - set(states) - {"PR"}), 18):
            states[s] = rng.randint(1, max(2, k // 2))
        categories.append({
            "name": c, "group": groups.get(c, "Other"), "open": k,
            "week_ago": max(1, round(k / rng.uniform(0.75, 1.2))),
            "naics": Counter(n["naics"] for n in notices if n["category"] == c).most_common(1)[0][0],
            "one_liner": ONE_LINERS.get(c, ""),
            "themes": [[t, v] for t, v in themes[c].most_common(3) if t != "Other"],
            "national": sum(states.values()), "states": states,
        })
    out = {
        "generated_at": "2026-11-25T08:00:00+00:00", "data_date": TODAY.isoformat(),
        "edition": {"state": "TX", "name": "Texas"},
        "source": "made-up demo data", "cost_usd": 0,
        "counts": {"open": len(notices), "home": len(notices), "enriched": len(notices)},
        "national": {"total": sum(c["national"] for c in categories), "place_stated": sum(c["national"] for c in categories)},
        "categories": categories, "notices": notices,
        "awards": demo_awards(notices),
    }
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False))
    print(f"Wrote {OUT.name}: {len(notices)} made-up notices in {len(categories)} categories")


if __name__ == "__main__":
    main()
