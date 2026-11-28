import json
import sys
from datetime import date
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pipeline  # noqa: E402
from ember import CostLedger, extract_json  # noqa: E402
from samdata import detect_columns, filter_open, parse_date, read_notices  # noqa: E402

HEADER = [
    "NoticeId", "Title", "Sol#", "Department/Ind.Agency", "Office", "PostedDate", "Type", "SetASide",
    "ResponseDeadLine", "NaicsCode", "PopCity", "PopState", "Active", "Link", "Description",
]


def write_csv(path: Path, rows: list[list[str]]) -> Path:
    import csv

    with path.open("w", newline="", encoding="cp1252") as f:
        w = csv.writer(f)
        w.writerow(HEADER)
        w.writerows(rows)
    return path


ROWS = [
    ["n1", "S--JANITORIAL SVCS FED BLDG", "S1", "GSA", "Region 7", "2026-11-18", "Solicitation", "WOSB",
     "2026-12-12T14:00:00-06:00", "561720", "San Antonio", "TX", "Yes", "https://sam.gov/x/n1",
     "<p>Custodial services for approximately 42,000 square feet.</p><p>Site visit is mandatory.</p>"],
    ["n2", "Z--ROOF REPAIR", "S2", "VA", "", "2026-11-10", "Solicitation", "", "2026-11-01", "238160",
     "Austin", "TX", "Yes", "", "Old notice, already closed."],
    ["n3", "S--MOWING", "S3", "NPS", "", "2026-11-12", "Sources Sought", "", "", "561730", "Tulsa", "OK", "Yes", "", ""],
    ["n1", "S--JANITORIAL SVCS FED BLDG (OLD)", "S1", "GSA", "", "2026-11-01", "Presolicitation", "", "2026-12-12",
     "561720", "San Antonio", "TX", "Yes", "", "older version"],
    ["n4", "D--HELP DESK café", "S4", "USAF", "", "11/20/2026", "Solicitation", "8(a)", "12/11/2026", "541513",
     "", "", "No", "", "inactive"],
]


class FakeEmber:
    """Stands in for Ember: answers by prompt type and counts calls."""

    def __init__(self, ledger=None, bad_quote=False):
        self.ledger = ledger or CostLedger()
        self.calls = []
        self.bad_quote = bad_quote

    def json(self, system, user, max_tokens=2000, **kw):
        self.calls.append((system, user))
        self.ledger.add(1000, 0, 100)
        if "sort U.S. federal contract notices" in system:
            labels = []
            for line in user.splitlines():
                i, title = line.split(": ", 1)
                cat = "Custodial" if "JANITORIAL" in title else "Grounds" if "MOWING" in title else "Not a real category"
                labels.append({"i": int(i), "category": cat})
            return {"labels": labels}
        if "fill in fields" in system:
            quote = "a bond of one million dollars" if self.bad_quote else "approximately 42,000 square feet"
            return {
                "summary": "Nightly cleaning of a 42,000 sq ft federal building",
                "category": "Custodial",
                "work_type": "service",
                "scale": "42,000 sq ft",
                "city": None,
                "state": "TX",
                "needs_clearance": False,
                "barriers": ["Mandatory site visit"],
                "newcomer_friendly": 9,
                "evidence": [{"field": "scale", "quote": quote}],
            }
        if "describe one line of U.S. federal contract work" in system:
            n = len(user.splitlines()) - 1
            return {"one_liner": "Mostly nightly office cleaning", "themes": [{"name": "Office cleaning", "items": list(range(n))}]}
        if "design a category list" in system:
            return {"categories": ["Custodial", "Grounds", " "]}
        raise AssertionError("unexpected prompt")


def test_detect_columns_and_missing():
    cols = detect_columns(HEADER)
    assert cols["notice_id"] == "NoticeId" and cols["deadline"] == "ResponseDeadLine"
    with pytest.raises(ValueError):
        detect_columns(["Foo", "Bar"])


def test_parse_date_formats():
    assert parse_date("2026-12-12T14:00:00-06:00") == date(2026, 12, 12)
    assert parse_date("12/11/2026") == date(2026, 12, 11)
    assert parse_date("") is None


def test_read_and_filter(tmp_path):
    rows = read_notices(write_csv(tmp_path / "f.csv", ROWS))
    assert len(rows) == 5
    assert "42,000 square feet" in rows[0]["description"] and "<p>" not in rows[0]["description"]
    open_rows = filter_open(rows, date(2026, 11, 25))
    ids = sorted(r["notice_id"] for r in open_rows)
    assert ids == ["n1", "n3"]  # n2 closed, n4 inactive, n1 deduped
    n1 = next(r for r in open_rows if r["notice_id"] == "n1")
    assert n1["type"] == "Solicitation"  # newest version kept
    assert [r["notice_id"] for r in filter_open(rows, date(2026, 11, 25), state="ok")] == ["n3"]


def test_verify_evidence():
    kept, unverified = pipeline.verify_evidence(
        [{"field": "scale", "quote": "Approximately  42,000 square feet"}, {"field": "barriers", "quote": "made up"}, "junk"],
        "Custodial services for approximately 42,000 square feet.",
    )
    assert kept == [{"field": "scale", "quote": "Approximately  42,000 square feet"}]
    assert unverified == ["barriers"]


def test_extract_json():
    assert extract_json('```json\n{"a": 1}\n```') == {"a": 1}
    assert extract_json('Sure! {"a": 2} done') == {"a": 2}
    with pytest.raises(ValueError):
        extract_json("no json here")


def test_ledger_math(tmp_path):
    led = CostLedger(tmp_path / "l.json")
    led.add(1_000_000, 500_000, 100_000)
    assert led.usd == pytest.approx(0.05 + 0.002 + 0.05)
    led.save()
    assert CostLedger(tmp_path / "l.json").usd == pytest.approx(led.usd)


def _build_args(tmp_path, csv, **kw):
    ns = dict(csv=str(csv), out=str(tmp_path / "notices.json"), categories=str(pipeline.HERE / "categories.json"),
              state=None, naics=None, enrich_limit=10, enrich_category=None, workers=2, today="2026-11-25", dry_run=False,
              national=False, max_usd=1.0)
    ns.update(kw)
    return type("Args", (), ns)()


def test_build_end_to_end(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    csv = write_csv(tmp_path / "f.csv", ROWS)
    made = []

    def factory(ledger):
        made.append(FakeEmber(ledger))
        return made[-1]

    out = pipeline.cmd_build(_build_args(tmp_path, csv), ember_factory=factory)
    notices = {n["notice_id"]: n for n in out["notices"]}
    assert set(notices) == {"n1", "n3"}
    assert notices["n1"]["id"].startswith("s-") and notices["n1"]["amended"]  # two versions of Sol S1
    n1 = notices["n1"]
    assert n1["enriched"] and n1["category"] == "Custodial"
    assert n1["newcomer_friendly"] == 5  # clamped
    assert n1["evidence"] == [{"field": "scale", "quote": "approximately 42,000 square feet"}]
    assert n1["due"] == "2026-12-12" and n1["state"] == "TX"
    assert notices["n3"]["category"] == "Grounds" and not notices["n3"]["enriched"]  # no description
    assert out["cost_usd"] > 0

    # The app's format: the file loads and has what the Flutter model reads.
    saved = json.loads((tmp_path / "notices.json").read_text())
    assert {"id", "title", "summary", "category", "due", "newcomer_friendly", "evidence", "description"} <= set(saved["notices"][0])
    custodial = next(c for c in saved["categories"] if c["name"] == "Custodial")
    assert custodial == {**custodial, "group": "Building services", "open": 1, "naics": "561720",
                         "one_liner": "Mostly nightly office cleaning", "themes": [["Office cleaning", 1]]}

    # A second run is served from the caches: no new Ember calls.
    calls_before = len(made[0].calls)
    pipeline.cmd_build(_build_args(tmp_path, csv), ember_factory=factory)
    assert len(made[1].calls) == 0 and calls_before > 0


def test_unknown_category_becomes_unclear_and_bad_quotes_flagged(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    rows = ROWS + [["n5", "WEIRD THING", "S5", "X", "", "2026-11-20", "Solicitation", "", "2026-12-30", "999999",
                    "Dallas", "TX", "Yes", "", ""]]
    csv = write_csv(tmp_path / "f.csv", rows)
    out = pipeline.cmd_build(_build_args(tmp_path, csv), ember_factory=lambda ledger: FakeEmber(ledger, bad_quote=True))
    notices = {n["notice_id"]: n for n in out["notices"]}
    assert notices["n5"]["category"] == "Unclear"
    assert notices["n1"]["evidence"] == [] and notices["n1"]["unverified"] == ["scale"]


def test_dry_run_spends_nothing(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    csv = write_csv(tmp_path / "f.csv", ROWS)

    def boom(ledger):
        raise AssertionError("dry run must not create a client")

    est = pipeline.cmd_build(_build_args(tmp_path, csv, dry_run=True), ember_factory=boom)
    assert est["enrich_calls"] == 1 and est["usd"] < 0.01


def test_discover_writes_categories(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    csv = write_csv(tmp_path / "f.csv", ROWS)
    args = type("Args", (), dict(csv=str(csv), sample=50, categories=str(tmp_path / "cats.json")))()
    monkeypatch.setattr(pipeline, "date", type("D", (), {"today": staticmethod(lambda: date(2026, 11, 25)), "min": date.min, "fromisoformat": date.fromisoformat}))
    cats = pipeline.cmd_discover(args, ember_factory=lambda ledger: FakeEmber(ledger))
    assert cats == ["Custodial", "Grounds"]
    assert json.loads((tmp_path / "cats.json").read_text()) == cats


def test_ember_client_request_and_usage(monkeypatch):
    from types import SimpleNamespace

    from ember import EmberClient

    monkeypatch.setenv("EMBER_REASONING_EFFORT", "low")
    c = EmberClient(api_key="test")
    assert str(c.client.base_url).rstrip("/") == "https://api.meta.ai/v1" and c.model == "muse-ember-1.0"
    seen = {}

    def fake_create(**kw):
        seen.update(kw)
        return SimpleNamespace(
            choices=[SimpleNamespace(message=SimpleNamespace(content='{"ok": true}'))],
            usage=SimpleNamespace(prompt_tokens=2000, completion_tokens=300,
                                  prompt_tokens_details=SimpleNamespace(cached_tokens=1000)),
        )

    monkeypatch.setattr(c.client.chat.completions, "create", fake_create)
    assert c.json("sys", "user", effort="minimal", cache_key="n1") == {"ok": True}
    assert seen["model"] == "muse-ember-1.0" and seen["reasoning_effort"] == "low"  # env overrides
    assert seen["response_format"] == {"type": "json_object"} and seen["prompt_cache_key"] == "n1"
    assert c.ledger.usd == pytest.approx(1000 * 0.10e-6 + 1000 * 0.004e-6 + 300 * 0.50e-6)


def test_ember_client_retries_when_reasoning_eats_the_budget(monkeypatch):
    from types import SimpleNamespace

    from ember import EmberClient

    monkeypatch.delenv("EMBER_REASONING_EFFORT", raising=False)
    c = EmberClient(api_key="test")
    budgets = []

    def fake_create(**kw):
        budgets.append(kw["max_tokens"])
        empty = len(budgets) == 1
        return SimpleNamespace(
            choices=[SimpleNamespace(finish_reason="length" if empty else "stop",
                                     message=SimpleNamespace(content="" if empty else '{"ok": 1}'))],
            usage=SimpleNamespace(prompt_tokens=100, completion_tokens=500, prompt_tokens_details=None),
        )

    monkeypatch.setattr(c.client.chat.completions, "create", fake_create)
    assert c.json("sys", "user", max_tokens=500) == {"ok": 1}
    assert budgets == [500, 1000]
    assert c.ledger.calls == 2 and c.ledger.output == 1000  # both attempts were billed


def test_amendments_collapse_and_awards_close(tmp_path):
    rows = read_notices(write_csv(tmp_path / "f.csv", ROWS + [
        ["a1", "Z--PAINT", "P-1", "VA", "", "2026-11-01", "Solicitation", "", "2026-12-20", "238320", "Waco", "TX", "Yes", "", "v1"],
        ["a2", "Z--PAINT", "P-1", "VA", "", "2026-11-10", "Solicitation", "", "2026-12-22", "238320", "Waco", "TX", "Yes", "", "v2"],
        ["b1", "Z--ROOF", "R-9", "VA", "", "2026-11-01", "Solicitation", "", "2026-12-20", "238160", "Waco", "TX", "Yes", "", "x"],
        ["b2", "Z--ROOF", "R-9", "VA", "", "2026-11-20", "Award Notice", "", "", "238160", "Waco", "TX", "Yes", "", "won"],
        ["j1", "J&A", "J-1", "VA", "", "2026-11-20", "Justification", "", "2026-12-20", "238160", "Waco", "TX", "Yes", "", ""],
    ]))
    open_rows = {r["notice_id"]: r for r in filter_open(rows, date(2026, 11, 25))}
    assert "a2" in open_rows and "a1" not in open_rows  # latest version only
    assert open_rows["a2"]["versions"] == 2 and open_rows["a2"]["first_posted"] == date(2026, 11, 1)
    assert "b1" not in open_rows and "b2" not in open_rows  # awarded
    assert "j1" not in open_rows  # not biddable
    assert pipeline.stable_id(open_rows["a2"]) == pipeline.stable_id({**open_rows["a2"], "notice_id": "a1"})


def test_quotes_must_come_from_the_stored_description(tmp_path, monkeypatch):
    """The app re-checks quotes against `description`; a quote from the title alone must not pass."""
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")

    class TitleQuoter(FakeEmber):
        def json(self, system, user, max_tokens=2000, **kw):
            reply = super().json(system, user, max_tokens, **kw)
            if "fill in fields" in system:
                reply["evidence"] = [{"field": "barriers", "quote": "JANITORIAL SVCS FED BLDG"},
                                     {"field": "scale", "quote": "approximately 42,000 square feet"}]
            return reply

    out = pipeline.cmd_build(_build_args(tmp_path, write_csv(tmp_path / "f.csv", ROWS)), ember_factory=lambda ledger: TitleQuoter(ledger))
    n1 = next(n for n in out["notices"] if n["notice_id"] == "n1")
    assert [e["field"] for e in n1["evidence"]] == ["scale"] and n1["unverified"] == ["barriers"]
    for e in n1["evidence"]:
        assert pipeline._norm(e["quote"]) in pipeline._norm(n1["description"])


def test_summary_numbers_come_from_code():
    s = pipeline.clean_summary({"one_liner": "14 close this week", "themes": [
        {"name": "Offices", "items": [0, 1, 1, 9]}, {"name": "Clinics", "items": [1, 2]}, {"name": "", "items": [3]}]}, 4)
    assert s["one_liner"] == ""  # Ember may not state counts
    assert s["themes"] == [["Offices", 2], ["Clinics", 1]]  # dupes, out-of-range and unnamed dropped


def test_parse_usd():
    assert pipeline.parse_usd("$1.2M per year") == 1_200_000
    assert pipeline.parse_usd("about $250,000") == 250_000
    assert pipeline.parse_usd("no value") is None


def test_spend_cap_stops_calls(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    made = []

    def factory(ledger):
        made.append(FakeEmber(ledger))
        return made[-1]

    pipeline.cmd_build(_build_args(tmp_path, write_csv(tmp_path / "f.csv", ROWS), max_usd=0.0), ember_factory=factory)
    assert made[0].calls == []


def test_national_counts_and_categories(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    out = pipeline.cmd_build(_build_args(tmp_path, write_csv(tmp_path / "f.csv", ROWS), state="TX", national=True),
                             ember_factory=lambda ledger: FakeEmber(ledger))
    assert [n["notice_id"] for n in out["notices"]] == ["n1"]
    assert out["edition"] == {"state": "TX", "name": "Texas"}
    cats = {c["name"]: c for c in out["categories"]}
    assert cats["Grounds"]["national"] == 1 and cats["Grounds"]["states"] == {"OK": 1} and cats["Grounds"]["open"] == 0
    assert out["national"] == {"total": 2, "place_stated": 2}
    # The home tile equals the edition's own count for every category.
    for c in out["categories"]:
        assert (c["states"] or {}).get("TX", 0) == c["open"]


def test_corrupt_cache_starts_fresh(tmp_path):
    p = tmp_path / "c.json"
    p.write_text('{"half": ')
    assert pipeline.load_json(p, {}) == {}


def test_locator(tmp_path):
    from geo import Locator, miles

    loc = Locator({"san antonio|TX": (29.46, -98.52), "el paso|TX": (31.85, -106.43)}, {"78205": (29.42, -98.48)},
                  {"jbsa lackland|TX": "san antonio|TX", "fort bliss|TX": "el paso|TX"})
    assert loc.locate("SAN ANTONIO", "TX")[2] == "city"
    assert loc.locate("JBSA Lackland", "TX")[2] == "alias"
    assert loc.locate("Ft. Bliss", "TX")[2] == "alias"
    assert loc.locate("Nowhere", "TX", "78205-1234")[2] == "zip"
    assert loc.locate("Nowhere", "TX") is None
    assert 490 < miles((29.46, -98.52), (31.85, -106.43)) < 510  # straight line, not the drive


def test_odd_replies_do_not_crash_the_build(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")

    class Odd(FakeEmber):
        def json(self, system, user, max_tokens=2000, **kw):
            super().json(system, user, max_tokens, **kw)
            if "sort U.S." in system:
                return {"labels": None}
            if "fill in fields" in system:
                return {"barriers": 3, "evidence": "nope", "newcomer_friendly": "high"}
            return {"one_liner": 7, "themes": [{"name": "x", "items": 3}]}

    out = pipeline.cmd_build(_build_args(tmp_path, write_csv(tmp_path / "f.csv", ROWS)), ember_factory=lambda ledger: Odd(ledger))
    assert {n["notice_id"] for n in out["notices"]} == {"n1", "n3"}
    assert (tmp_path / "data" / "ledger.json").exists()


def test_ledger_is_saved_when_a_run_stops(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")

    class Boom(FakeEmber):
        def json(self, system, user, max_tokens=2000, **kw):
            super().json(system, user, max_tokens, **kw)
            if "describe one line" in system:
                raise KeyboardInterrupt
            return FakeEmber.json(self, system, user, max_tokens, **kw)

    with pytest.raises(KeyboardInterrupt):
        pipeline.cmd_build(_build_args(tmp_path, write_csv(tmp_path / "f.csv", ROWS)), ember_factory=lambda ledger: Boom(ledger))
    assert json.loads((tmp_path / "data" / "ledger.json").read_text())["calls"] > 0


def test_same_day_versions_keep_their_order(tmp_path):
    rows = read_notices(write_csv(tmp_path / "f.csv", [
        ["v2", "Z--PAINT", "P-9", "VA", "", "2026-11-20 16:05:00", "Award Notice", "", "", "238320", "Waco", "TX", "Yes", "", ""],
        ["v1", "Z--PAINT", "P-9", "VA", "", "2026-11-20 09:00:00", "Solicitation", "", "2026-12-20", "238320", "Waco", "TX", "Yes", "", "x"],
    ]))
    # The award came later the same day, so the solicitation is closed (whatever the ids sort to).
    assert filter_open(rows, date(2026, 11, 25)) == []


def test_changing_categories_resorts(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    csv = write_csv(tmp_path / "f.csv", ROWS)
    made = []

    def factory(ledger):
        made.append(FakeEmber(ledger))
        return made[-1]

    pipeline.cmd_build(_build_args(tmp_path, csv), ember_factory=factory)
    cats = tmp_path / "cats.json"
    cats.write_text(json.dumps({"Building services": ["Custodial", "Grounds", "Window washing"]}))
    pipeline.cmd_build(_build_args(tmp_path, csv, categories=str(cats)), ember_factory=factory)
    assert any("sort U.S." in sysmsg for sysmsg, _ in made[1].calls)


def test_office_placed_notices_need_a_verified_place(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    header_rows = ROWS + [
        ["o1", "S--JANITORIAL GA BASE", "O-1", "ARMY", "", "2026-11-20", "Solicitation", "", "2026-12-20", "561720", "", "", "Yes", "", "Work at Fort Benning, Georgia. approximately 42,000 square feet"],
    ]
    csv = write_csv(tmp_path / "f.csv", header_rows)

    class Places(FakeEmber):
        def json(self, system, user, max_tokens=2000, **kw):
            reply = super().json(system, user, max_tokens, **kw)
            if "fill in fields" in system and "Fort Benning" in user:
                reply.update(city="Fort Benning", state="GA", evidence=[{"field": "city", "quote": "Fort Benning, Georgia"}])
            return reply

    # The office is in Texas, but the notice itself (quote verified) puts the work in Georgia.
    monkeypatch.setattr(pipeline, "home_slice", lambda rows, st: [dict(r, place_from_office=True, office_city="San Antonio", office_state="TX") if r["notice_id"] == "o1" else r for r in rows if r["state"] == "TX" or r["notice_id"] == "o1"])
    out = pipeline.cmd_build(_build_args(tmp_path, csv, state="TX"), ember_factory=lambda ledger: Places(ledger))
    assert "o1" not in {n["notice_id"] for n in out["notices"]}
    assert pipeline.ember_named_place({"city": "X", "state": "TX", "evidence": [], "unverified": []}) is False


def test_only_transient_errors_are_retried():
    from ember import EmberClient

    class E(Exception):
        def __init__(self, status):
            self.status_code = status

    assert EmberClient._transient(E(429)) and EmberClient._transient(E(503))
    assert not EmberClient._transient(E(400)) and not EmberClient._transient(E(422)) and not EmberClient._transient(TypeError())


def test_city_table_covers_any_state_and_adds_bases_at_their_town(tmp_path):
    from geo import write_places

    gaz = tmp_path / "gaz.txt"
    gaz.write_text(
        "USPS\tGEOID\tANSICODE\tNAME\tLSAD\tFUNCSTAT\tALAND\tAWATER\tALAND_SQMI\tAWATER_SQMI\tINTPTLAT\tINTPTLONG\n"
        "TX\t1\t1\tKilleen city\t25\tA\t100\t0\t1\t0\t31.0777\t-97.732\n"
        "OH\t2\t2\tDayton city\t25\tA\t100\t0\t1\t0\t39.7797\t-84.1998\n"
        "TX\t3\t3\tDayton city\t25\tA\t50\t0\t1\t0\t30.0466\t-94.8852\n"
    )
    out = tmp_path / "places.json"
    write_places(gaz, {"TX", "OH"}, out)
    d = json.loads(out.read_text())
    assert d["Dayton|OH"] == [39.7797, -84.1998] and d["Dayton|TX"] == [30.0466, -94.8852]
    assert d["Fort Cavazos|TX"] == d["Killeen|TX"], "a base is placed at its town"
    write_places(gaz, {"OH"}, out)
    assert set(json.loads(out.read_text())) == {"Dayton|OH"}, "only the states asked for"


def test_consolidated_cities_keep_their_names():
    from geo import place_name

    assert place_name("Nashville-Davidson metropolitan government (balance)") == "Nashville"
    assert place_name("Indianapolis city (balance)") == "Indianapolis"
    assert place_name("Louisville/Jefferson County metro government (balance)") == "Louisville"
    assert place_name("Urban Honolulu CDP") == "Honolulu"
    assert place_name("Lexington-Fayette urban county") == "Lexington"
    assert place_name("Winston-Salem city") == "Winston-Salem", "a real hyphenated name stays"


def test_build_writes_the_paid_file_before_past_awards(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    csv = write_csv(tmp_path / "f.csv", ROWS)

    def stuck(*a, **k):
        raise KeyboardInterrupt  # Ctrl-C while USAspending is slow

    monkeypatch.setattr(pipeline, "add_awards", stuck)
    with pytest.raises(KeyboardInterrupt):
        pipeline.cmd_build(_build_args(tmp_path, csv, awards=True), ember_factory=lambda ledger: FakeEmber(ledger))
    assert json.loads((tmp_path / "notices.json").read_text())["notices"], "the Ember-built file is already saved"


def test_city_table_keeps_both_census_names_and_one_unicode_form(tmp_path):
    import unicodedata

    from geo import both_names, norm_city, write_places

    assert both_names("El Paso de Robles (Paso Robles)") == ["El Paso de Robles", "Paso Robles"]
    assert norm_city("Cañon City") == norm_city("Canon City") and norm_city("O'Fallon") == "ofallon"
    gaz = tmp_path / "gaz.txt"
    decomposed = unicodedata.normalize("NFD", "Utqiaġvik")  # how the Census file writes it
    gaz.write_text(
        "USPS\tGEOID\tANSICODE\tNAME\tLSAD\tFUNCSTAT\tALAND\tAWATER\tALAND_SQMI\tAWATER_SQMI\tINTPTLAT\tINTPTLONG\n"
        f"AK\t1\t1\t{decomposed} city\t25\tA\t100\t0\t1\t0\t71.2644\t-156.7537\n"
        "CA\t2\t2\tEl Paso de Robles (Paso Robles) city\t25\tA\t100\t0\t1\t0\t35.6285\t-120.6504\n"
        "ID\t3\t3\tBoise City city\t25\tA\t100\t0\t1\t0\t43.5993\t-116.2298\n",
        encoding="utf-8",
    )
    out = tmp_path / "places.json"
    write_places(gaz, {"AK", "CA", "ID"}, out)
    d = json.loads(out.read_text())
    assert d["Paso Robles|CA"] == d["El Paso de Robles|CA"]
    assert d["Barrow|AK"] == d["Utqiaġvik|AK"], "the alias finds the Census name in either Unicode form"
    assert d["Boise|ID"] == d["Boise City|ID"]


def test_long_reads_save_their_progress_as_they_go():
    rows = [{"id": f"s-{i}", "notice_id": f"n{i}", "title": "S--JANITORIAL", "agency": "GSA", "type": "Solicitation",
             "description": "Custodial services for approximately 42,000 square feet.", "city": "San Antonio", "state": "TX"} for i in range(250)]
    calls = []
    cache: dict = {}
    pipeline.enrich(FakeEmber(), rows, ["Custodial"], {}, cache, workers=2, checkpoint=lambda done, total: calls.append((done, total, len(cache))))
    assert calls == [(100, 250, 100), (200, 250, 200)], "the cache is saved every 100 reads, holding what's done"


def _write_with_office(path: Path, rows: list[list[str]]) -> Path:
    """Like write_csv, plus the contracting office's City and State columns."""
    import csv

    with path.open("w", newline="", encoding="cp1252") as f:
        w = csv.writer(f)
        w.writerow(HEADER + ["City", "State"])
        w.writerows(rows)
    return path


def test_all_states_edition_places_like_a_state_edition(tmp_path, monkeypatch):
    """No place of work stated: the office's state (marked) if it's a U.S. one, and never
    a place Ember read without a verified quote. Each state's count matches what it lists."""
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    desc = "Custodial services for approximately 42,000 square feet."
    rows = [
        ["n1", "S--JANITORIAL SVCS FED BLDG", "S1", "GSA", "", "2026-11-18", "Solicitation", "", "2026-12-12", "561720",
         "San Antonio", "TX", "Yes", "", desc, "Dallas", "TX"],
        ["o2", "S--JANITORIAL ARMORY", "S2", "ARMY", "", "2026-11-18", "Solicitation", "", "2026-12-12", "561720",
         "", "", "Yes", "", desc, "NORMAN", "OK"],
        ["o3", "S--JANITORIAL EMBASSY", "S3", "STATE", "", "2026-11-18", "Solicitation", "", "2026-12-12", "561720",
         "", "", "Yes", "", desc, "", ""],
    ]
    # FakeEmber says "TX" for every notice, with no city quote: an unverified place.
    out = pipeline.cmd_build(_build_args(tmp_path, _write_with_office(tmp_path / "f.csv", rows), national=True),
                             ember_factory=lambda ledger: FakeEmber(ledger))
    got = {n["notice_id"]: n for n in out["notices"]}
    assert out["edition"] == {"state": "", "name": "All states"} and set(got) == {"n1", "o2", "o3"}
    assert (got["n1"]["state"], got["n1"]["place_source"]) == ("TX", "sam")
    assert (got["o2"]["city"], got["o2"]["state"], got["o2"]["place_note"], got["o2"]["place_source"]) == ("Norman", "OK", "office", "office")
    assert got["o3"]["state"] == "" and not got["o3"].get("city"), "Ember's unquoted place is not shown"
    custodial = next(c for c in out["categories"] if c["name"] == "Custodial")
    assert custodial["states"] == {"TX": 1, "OK": 1} and custodial["national"] == custodial["open"] == 3
    assert out["national"] == {"total": 3, "place_stated": 2}


def test_all_states_edition_takes_a_verified_place_from_the_notice():
    r = {"id": "s-1", "notice_id": "o4", "sol_number": "", "title": "T", "agency": "", "type": "", "set_aside": "",
         "naics": "", "city": "", "state": "", "deadline": None, "posted": None, "link": "", "description": "Work at Fort Moore, Georgia."}
    fields = {"city": "Fort Moore", "state": "GA", "evidence": [{"field": "city", "quote": "Fort Moore, Georgia"}], "unverified": []}
    n = pipeline.to_app_notice(r, "Custodial", fields)
    assert (n["city"], n["state"], n["place_source"]) == ("Fort Moore", "GA", "ember")
    n = pipeline.to_app_notice(r, "Custodial", {**fields, "unverified": ["city"]})
    assert (n["city"], n["state"]) == ("", ""), "a city quote that didn't check out places nothing"
    assert pipeline.home_slice([r], None) == [r], "no place and no U.S. office: kept, unplaced"
    assert pipeline.home_slice([{**r, "office_state": "OK"}], None)[0]["place_from_office"] is True
    assert pipeline.home_slice([{**r, "office_state": "OK"}], "TX") == []


def test_work_abroad_is_never_a_us_place(tmp_path):
    """ISO region codes ("DE-RP", "GA-1") once cut to two letters became Delaware and Georgia,
    and a German postcode found a California ZIP. Territories come as USA and stay."""
    import csv

    path = tmp_path / "abroad.csv"
    head = HEADER + ["PopCountry", "PopZip", "City", "State"]
    base = ["S--JANITORIAL", "S", "ARMY", "", "2026-11-18", "Solicitation", "", "2026-12-12", "561720"]
    with path.open("w", newline="", encoding="cp1252") as f:
        w = csv.writer(f)
        w.writerow(head)
        for nid, city, st, country, zp in [("a1", "Grafenwoehr", "DE-BY", "DEU", "92655"), ("a2", "Libreville", "GA-1", "GAB", ""),
                                            ("a3", "Yokosuka", "", "JPN", ""), ("g1", "Hagatna", "GU", "USA", "96910"),
                                            ("u1", "Austin", "TX", "", "78701")]:
            w.writerow([nid] + base[:1] + [nid] + base[2:9] + [city, st, "Yes", "", "text", country, zp, "Arlington", "VA"])
    rows = {r["notice_id"]: r for r in read_notices(path)}
    assert [(rows[k]["state"], rows[k]["country"], rows[k]["zip"]) for k in ("a1", "a2", "a3")] == [
        ("", "DEU", ""), ("", "GAB", ""), ("", "JPN", "")]
    assert (rows["g1"]["state"], rows["g1"]["country"], rows["g1"]["zip"]) == ("GU", "", "96910")
    assert (rows["u1"]["state"], rows["u1"]["country"]) == ("TX", "")
    # Not placed by its U.S. office either.
    sliced = {r["notice_id"]: r for r in pipeline.home_slice(list(rows.values()), None)}
    assert not sliced["a1"].get("place_from_office") and set(sliced) == set(rows)
    n = pipeline.to_app_notice({**sliced["a1"], "id": "s-a1"}, "Custodial", {"city": "Grafenwoehr", "state": "DE", "evidence": [
        {"field": "city", "quote": "Grafenwoehr"}], "unverified": []})
    assert (n["city"], n["state"], n["country"], n["place_source"]) == ("Grafenwoehr", "", "DEU", "sam")


def test_sam_state_without_a_city_takes_only_a_quoted_city():
    r = {"id": "s-2", "notice_id": "c1", "sol_number": "", "title": "T", "agency": "", "type": "", "set_aside": "",
         "naics": "", "city": "", "state": "TX", "deadline": None, "posted": None, "link": "", "description": "At Fort Hood."}
    unquoted = {"city": "Killeen", "state": "TX", "evidence": [], "unverified": []}
    n = pipeline.to_app_notice(r, "Custodial", unquoted)
    assert (n["city"], n["state"], n["place_source"]) == ("", "TX", "sam")
    quoted = {"city": "Fort Hood", "state": "TX", "evidence": [{"field": "city", "quote": "Fort Hood"}], "unverified": []}
    n = pipeline.to_app_notice(r, "Custodial", quoted)
    assert (n["city"], n["place_source"]) == ("Fort Hood", "ember")
    assert pipeline.ember_named_place({**quoted, "state": "JP"}) is False, "Ember's place must be in a U.S. state"


def test_a_state_comes_from_the_words_right_after_the_city():
    q = pipeline.quoted_state
    cases = [
        ("Negaunee", "JANITORIAL SERVICES, NEGAUNEE, MI", "MI"),
        ("Bremerton", "1400 FARRAGUT AVE BREMERTON, WA 98314-5001", "WA"),
        ("Bremerton", "Bremerton WA 98314", "WA"),
        ("Silver Spring", "located in Silver Spring, MD, is conducting", "MD"),
        ("Silver Spring", "Silver Spring, MD is conducting", "MD"),
        ("Bremerton", "Naval Base Kitsap (NBK) Bremerton, Washington", "WA"),
        ("Fairport", "Fairport Moorings Project in Fairport Ohio.", "OH"),  # the second mention names it
        ("Charleston", "Charleston, West Virginia", "WV"),
        # Not a state: Veterans Affairs, an all-caps word, an AFB, lowercase letters, no state at all.
        ("Hines", "the Hines VA Medical Center in Illinois", ""),
        ("Fort X", "SERVICES AT FORT X, IN ACCORDANCE WITH", ""),
        ("Ellsworth", "at Ellsworth, AFB, South Dakota.", ""),
        ("Tracy", "Tracy, ca", ""),
        ("Silver Spring", "Silver Spring Washington Adventist Hospital", ""),
        ("Oklahoma", "Deliver To: DLA DISTRIBUTION DEPOT OKLAHOMA", ""),
        ("Hines", "repair of machines, MI facility", ""),  # whole words only
        ("Arlington", "Arlington, Washington Boulevard entrance", ""),  # a street, not the state
        ("Portland", "Portland, OR and Portland, ME", ""),  # two states: neither
        ("Bremerton", None, ""),
    ]
    assert [q(c, quote) for c, quote, _ in cases] == [want for _, _, want in cases]


def test_a_state_name_is_never_cut_to_two_letters():
    """Cutting "Maryland" to its first letters made it Massachusetts, "Virginia" the Virgin Islands."""
    row = {"title": "T", "city": "", "state": ""}
    got = [pipeline.clean_fields({"state": s}, row, ["Custodial"], "Custodial")["state"] for s in ("Maryland", "virginia", "New  York", "tx", "Narnia", None)]
    assert got == ["MD", "VA", "NY", "TX", "", ""]
    assert pipeline.clean_fields({"state": "Maryland"}, {**row, "state": "TX"}, ["Custodial"], "Custodial")["state"] == "TX", "SAM's state stays"


def test_a_quoted_city_brings_its_state_or_goes():
    """"JANITORIAL SERVICES, NEGAUNEE, MI" came back as Negaunee, NY (no such place, so never on the map)."""
    r = {"id": "s-9", "notice_id": "m1", "sol_number": "", "title": "JANITORIAL SERVICES, NEGAUNEE, MI", "agency": "", "type": "",
         "set_aside": "", "naics": "", "city": "", "state": "", "deadline": None, "posted": None, "link": "", "description": ""}
    f = {"city": "Negaunee", "state": "NY", "evidence": [{"field": "city", "quote": "JANITORIAL SERVICES, NEGAUNEE, MI"}], "unverified": []}
    n = pipeline.to_app_notice(r, "Custodial", pipeline.check_quoted_place(f, r))
    assert (n["city"], n["state"], n["place_source"]) == ("Negaunee", "MI", "ember"), "no place from SAM: the quote's state wins"

    # SAM gave the state; Ember's city is the contractor's, in another state: not the place of work.
    r2 = {**r, "state": "WA"}
    f2 = {"city": "Highland Heights", "state": "WA", "unverified": [], "evidence": [
        {"field": "city", "quote": "contractor's facility in Highland Heights, KY"}, {"field": "scale", "quote": "one machine"}]}
    n = pipeline.to_app_notice(r2, "Custodial", pipeline.check_quoted_place(f2, r2))
    assert (n["city"], n["state"], n["place_source"]) == ("", "WA", "sam")
    assert [e["field"] for e in n["evidence"]] == ["scale"], "the city's quote goes with it"

    portland = {"city": "Portland", "state": "ME", "unverified": [], "evidence": [
        {"field": "city", "quote": "Portland, OR 97201"}, {"field": "city", "quote": "Portland, ME 04101"}]}
    agrees = {**f, "state": "MI"}
    for fields, row in ((agrees, r), (f, {**r, "city": "Marquette"}), (f, {**r, "country": "CAN"}), ({**f, "unverified": ["city"]}, r),
                        (portland, r), ({**portland, "state": "WA"}, r)):
        assert pipeline.check_quoted_place(fields, row) is fields, \
            "agreeing, SAM's own city, abroad, an unchecked quote, or quotes naming two states: unchanged"


def test_build_takes_the_state_from_the_city_quote(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    desc = "Janitorial services, approximately 42,000 square feet."
    rows = ROWS[:1] + [
        ["m1", "S--JANITORIAL SERVICES, NEGAUNEE, MI", "M1", "NOAA", "", "2026-11-18", "Solicitation", "", "2026-12-12",
         "561720", "", "", "Yes", "", "JANITORIAL SERVICES, NEGAUNEE, MI. " + desc],
        ["m2", "S--JANITORIAL RENTAL", "M2", "NAVY", "", "2026-11-18", "Solicitation", "", "2026-12-12", "561720", "", "WA", "Yes", "",
         desc + " Return it to the contractor's facility in Highland Heights, KY."],
    ]

    class Places(FakeEmber):
        def json(self, system, user, max_tokens=2000, **kw):
            reply = super().json(system, user, max_tokens, **kw)
            if "fill in fields" in system and "NEGAUNEE" in user:
                reply.update(city="Negaunee", state="NY", evidence=[{"field": "city", "quote": "JANITORIAL SERVICES, NEGAUNEE, MI"}])
            if "fill in fields" in system and "Highland Heights" in user:
                reply.update(city="Highland Heights", state="KY", evidence=[{"field": "city", "quote": "facility in Highland Heights, KY"}])
            return reply

    out = pipeline.cmd_build(_build_args(tmp_path, write_csv(tmp_path / "f.csv", rows), national=True),
                             ember_factory=lambda ledger: Places(ledger))
    got = {n["notice_id"]: n for n in out["notices"]}
    assert (got["m1"]["city"], got["m1"]["state"], got["m1"]["place_source"]) == ("Negaunee", "MI", "ember")
    assert (got["m2"]["city"], got["m2"]["state"], got["m2"]["place_source"]) == ("", "WA", "sam")
    custodial = next(c for c in out["categories"] if c["name"] == "Custodial")
    assert custodial["states"] == {"TX": 1, "MI": 1, "WA": 1}, "each counts in the state it's shown in"


def test_a_state_edition_keeps_a_notice_its_quote_puts_there(tmp_path, monkeypatch):
    """The edition drops a notice Ember places in another state; a wrong state from Ember dropped one
    whose own words put it in the edition's state."""
    monkeypatch.setattr(pipeline, "DATA", tmp_path / "data")
    rows = ROWS + [["t1", "S--JANITORIAL NOAA", "T1", "NOAA", "", "2026-11-20", "Solicitation", "", "2026-12-20", "561720", "", "", "Yes", "",
                    "Janitorial services in Austin, TX. approximately 42,000 square feet"]]

    class Places(FakeEmber):
        def json(self, system, user, max_tokens=2000, **kw):
            reply = super().json(system, user, max_tokens, **kw)
            if "fill in fields" in system and "Austin, TX" in user:
                reply.update(city="Austin", state="NY", evidence=[{"field": "city", "quote": "Janitorial services in Austin, TX"}])
            return reply

    monkeypatch.setattr(pipeline, "home_slice", lambda rows, st: [dict(r, place_from_office=True, office_city="San Antonio", office_state="TX") if r["notice_id"] == "t1" else r for r in rows if r["state"] == "TX" or r["notice_id"] == "t1"])
    out = pipeline.cmd_build(_build_args(tmp_path, write_csv(tmp_path / "f.csv", rows), state="TX"), ember_factory=lambda ledger: Places(ledger))
    got = {n["notice_id"]: n for n in out["notices"]}
    assert (got["t1"]["city"], got["t1"]["state"], got["t1"]["place_source"]) == ("Austin", "TX", "ember")
    assert "place_note" not in got["t1"], "the notice named its place: not the office's"
