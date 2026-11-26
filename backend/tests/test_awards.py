"""Past awards: no network here. The fetcher and USAspending replies are fakes."""
import sys
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import awards  # noqa: E402
import pipeline  # noqa: E402

TODAY = date(2026, 11, 25)


def rec(id_, who, start, end, value=None, amount=None, zip_="78205", sub="Public Buildings Service",
        agency="General Services Administration", naics="561720", state="TX", source="usaspending"):
    return {"id": id_, "who": who, "amount": amount, "value": value, "start": start, "end": end, "agency": agency,
            "sub_agency": sub, "state": state, "zip": zip_, "what": "JANITORIAL", "naics": naics,
            "url": f"https://www.usaspending.gov/award/{id_}", "source": source}


def test_fetch_asks_by_state_or_nationwide_and_stops_at_the_last_page():
    sent = []

    def post(path, body):
        sent.append((path, body))
        if path.startswith("spending_by_award_count"):
            return {"results": {"contracts": 137}}
        return {"results": [{"Award ID": "A1", "Recipient Name": "X LLC", "Award Amount": 0.0, "Start Date": "2026-01-01",
                             "generated_internal_id": "CONT_AWD_A1"}], "page_metadata": {"hasNext": False}}

    got = awards.fetch_usaspending("561720", "OH", date(2023, 1, 1), TODAY, post=post)
    assert got["count"] == 137 and got["complete"] is True
    assert got["records"][0]["amount"] is None, "0 obligated so far isn't a price"
    assert got["records"][0]["url"] == "https://www.usaspending.gov/award/CONT_AWD_A1"
    assert sent[0][1]["filters"]["place_of_performance_locations"] == [{"country": "USA", "state": "OH"}]
    assert len(sent) == 2, "one count, one page"
    sent.clear()
    awards.fetch_usaspending("561720", "US", date(2023, 1, 1), TODAY, post=post)
    assert sent[0][1]["filters"]["place_of_performance_locations"] == [{"country": "USA"}]


def test_awardee_name_drops_the_address():
    assert awards.clean_awardee("WESCOTT AGRI PRODUCTS, INC Elgin MN 55932 USA") == "WESCOTT AGRI PRODUCTS, INC"
    assert awards.clean_awardee("ACME CLEANING LLC San Antonio TX 78205-1234 USA") == "ACME CLEANING LLC"
    assert awards.clean_awardee("ACME CLEANING LLC") == "ACME CLEANING LLC"


def test_per_year_spreads_the_full_value_over_the_contract():
    r = rec("A", "X", "2025-01-01", "2029-12-31", value=500_000)  # five years
    assert awards.months(r) == 60
    assert round(awards.per_year(r)) == 100_000
    assert awards.per_year(rec("B", "X", "2026-01-01", "2026-02-01", value=9_000)) is None, "under 3 months says little"
    assert awards.per_year(rec("C", "X", "2026-01-01", None, value=9_000)) is None


def test_summary_ranges_are_computed_by_code():
    rs = [rec(str(i), f"Co {i}", "2025-01-01", "2025-12-31", value=v) for i, v in enumerate([40_000, 60_000, 80_000, 100_000, 120_000])]
    s = awards.summarize(rs, count=50)
    assert s["count"] == 50 and s["per_year_n"] == 5
    assert s["per_year"] == [60_000, 80_000, 100_000]
    assert s["months_median"] == 12
    assert len(s["recent"]) == 5 and all("per_year" in r for r in s["recent"])
    assert awards.summarize(rs[:2], count=2)["per_year"] is None, "too few for a range"


def test_an_award_that_ends_before_it_starts_is_counted_but_not_listed():
    rs = [rec("ok", "Fine Co", "2026-01-01", "2026-12-31", value=50_000),
          rec("bad", "Slip Co", "2027-07-01", "2027-05-31", amount=487_000)]
    s = awards.summarize(rs, count=2)
    assert s["count"] == 2 and [r["who"] for r in s["recent"]] == ["Fine Co"]


def test_sam_award_notices_fill_the_lag_without_double_counting():
    usa = {"count": 10, "complete": False, "records": [rec("W91-25-C-0001", "OLD CO", "2025-06-01", "2026-05-31", value=1)]}
    sam = [
        rec("W9125C0001", "OLD CO", "2025-06-01", None, source="sam"),     # same award, written differently
        rec("NEW-1", "NEW CO", "2026-10-01", None, amount=90_000, source="sam"),  # too new for USAspending
        rec("OLD-9", "OLDER CO", "2024-01-01", None, amount=5, source="sam"),     # older than we fetched: maybe counted
    ]
    records, count = awards.merge_sam(usa, sam)
    assert [r["id"] for r in records] == ["W91-25-C-0001", "NEW-1"]
    assert count == 11


def test_sam_rows_become_award_records():
    rows = [
        {"type": "Award Notice", "awardee": "ACME LLC Austin TX 78701 USA", "award_number": "N1", "award_date": "2026-09-30",
         "award_amount": "$120,500.00", "agency": "GSA / Region 7", "sub_tier": "PBS", "state": "TX", "naics": "561720",
         "title": "Janitorial", "link": "https://sam.gov/opp/1/view"},
        {"type": "Award Notice", "awardee": "Multiple", "award_number": "Multiple", "award_date": "2026-09-30", "naics": "561720"},
        {"type": "Award Notice", "awardee": "TYPO INC", "award_number": "N2", "award_date": "9202-09-28", "naics": "561720"},
        {"type": "Solicitation", "awardee": "", "naics": "561720"},
    ]
    out = awards.sam_award_records(rows, TODAY)
    assert len(out) == 1
    assert (out[0]["who"], out[0]["amount"], out[0]["agency"], out[0]["source"]) == ("ACME LLC", 120_500.0, "GSA", "sam")


def test_agency_match_is_by_department():
    r = rec("A", "X", "2025-01-01", "2027-01-01", agency="Department of Defense", sub="Department of the Army")
    assert awards.same_agency("DEPT OF THE ARMY / W6QM MICC-FDO FT SAM HOUSTON", r)
    assert not awards.same_agency("VETERANS AFFAIRS, DEPARTMENT OF / 257-NETWORK CONTRACT OFFICE 17", r)
    assert awards.same_agency("GENERAL SERVICES ADMINISTRATION / PBS R7", rec("B", "X", "2025-01-01", "2027-01-01"))


def test_incumbent_is_same_agency_nearby_and_still_running():
    notice = {"naics": "561720", "state": "TX", "agency": "GENERAL SERVICES ADMINISTRATION / PBS", "lat": 29.42, "lon": -98.49,
              "place_source": "sam", "title": "S--CUSTODIAL SVCS FED BLDG"}
    zips = {"78205": (29.42, -98.49), "75201": (32.78, -96.80)}
    rs = [
        rec("near-old", "ENDED CO", "2021-01-01", "2025-01-01", zip_="78205"),      # ended long ago
        rec("far", "DALLAS CO", "2025-01-01", "2027-01-01", zip_="75201"),          # 250 miles away
        rec("near", "HOLDER CO", "2024-01-01", "2026-12-31", value=300_000, zip_="78205"),
        {**rec("chairs", "ONE-OFF CO", "2026-08-31", "2026-09-30", zip_="78205"), "what": "JANITORIAL CARTS"},  # a purchase
        {**rec("other", "OTHER WORK CO", "2025-01-01", "2027-06-30", zip_="78205"), "what": "WINDOW WASHING"},  # different work
    ]
    inc = awards.find_incumbent(notice, rs, zips.get, TODAY)
    assert inc["who"] == "HOLDER CO" and inc["miles"] == 0 and inc["end"] == "2026-12-31"
    assert awards.find_incumbent({**notice, "place_source": "office"}, rs, zips.get, TODAY) is None, "office city isn't the job site"
    assert awards.find_incumbent({**notice, "title": "Window washing"}, rs, zips.get, TODAY)["who"] == "OTHER WORK CO"
    assert awards.find_incumbent({**notice, "title": "Roof repair"}, rs, zips.get, TODAY) is None, "no shared work word"


def test_work_words_ignore_filler_and_join_synonyms():
    assert awards.work_words("S--JANITORIAL SVCS FED BLDG") == {"janitorial"}
    assert awards.work_words("Custodial services") == {"janitorial"}
    assert awards.work_words("Grounds maintenance and mowing") == {"ground"}
    assert awards.api_naics("54171") == "5417" and awards.api_naics("541") is None


def test_build_awards_follows_each_notice_state_and_caches(capsys):
    calls = []

    def fetch(code, st, since, until):
        calls.append((code, st))
        recs = [rec(f"{st}{i}", f"{st} CO {i}", "2025-01-01", "2026-12-31", value=100_000 * (i + 1), state=st, zip_="44101")
                for i in range(4)] if st != "US" else []
        return {"count": 40 if st == "US" else 4, "records": recs, "complete": True}

    notices = [
        {"id": "a", "naics": "561720", "state": "TX", "agency": "GSA", "lat": 29.4, "lon": -98.5, "title": "Janitorial"},
        {"id": "b", "naics": "561720", "state": "OH", "agency": "GENERAL SERVICES ADMINISTRATION / R5", "lat": 41.5, "lon": -81.7,
         "title": "Janitorial services"},
        {"id": "c", "naics": "", "state": "OH"},
    ]
    cache: dict = {}
    out = awards.build_awards(notices, TODAY, [], cache, fetch=fetch, locate_zip={"44101": (41.5, -81.7)}.get, log=lambda s: None)
    assert sorted(calls) == [("561720", "OH"), ("561720", "TX"), ("561720", "US")]
    assert set(out["by_state"]) == {"561720|TX", "561720|OH"}
    assert out["national"]["561720"]["count"] == 40 and "recent" not in out["national"]["561720"]
    assert notices[1]["incumbent"]["who"].startswith("OH CO"), "Ohio job, Ohio holder"
    assert "incumbent" not in notices[0], "Texas job: the Ohio awards are 1,000+ miles away"

    calls.clear()
    awards.build_awards(notices, TODAY, [], cache, fetch=fetch, log=lambda s: None)
    assert calls == [], "a week-old lookup is reused"


def test_one_failed_lookup_marks_that_range_partial():
    def fetch(code, st, since, until):
        if st == "TX":
            raise RuntimeError("503")
        return {"count": 0, "records": [], "complete": True}

    out = awards.build_awards([{"id": "a", "naics": "561720", "state": "TX"}], TODAY, [], {}, fetch=fetch, log=lambda s: None)
    assert out["by_state"]["561720|TX"]["partial"] is True
    assert "partial" not in out["national"]["561720"]


def test_awards_subcommand_updates_the_file(tmp_path, monkeypatch):
    monkeypatch.setattr(pipeline, "DATA", tmp_path)
    f = tmp_path / "notices.json"
    f.write_text('{"data_date": "2026-11-25", "notices": [{"id": "a", "naics": "561720", "state": "TX"}]}')

    def fetch(code, st, since, until):
        return {"count": 3, "records": [rec(f"{st}{i}", "X", "2025-01-01", "2025-12-31", value=1000 * (i + 1)) for i in range(3)], "complete": True}

    class Args:
        file, csv, gaz_dir, today = str(f), None, str(tmp_path), None

    out = pipeline.cmd_awards(Args, fetch=fetch)
    assert out["awards"]["since"] == "2023-11-26"
    assert out["awards"]["by_state"]["561720|TX"]["per_year"] == [1500, 2000, 2500]
    assert (tmp_path / "awards_cache.json").exists()


def test_cache_holds_across_days_migrates_old_keys_and_prunes():
    calls = []

    def fetch(code, st, since, until):
        calls.append((code, st))
        return {"count": 0, "records": [], "complete": True}

    notices = [{"id": "a", "naics": "561720", "state": "TX"}]
    cache = {
        "561720|TX|2023-11-26": {"count": 1, "records": [], "fetched": "2026-11-24"},  # old key shape
        "238220|OK": {"count": 1, "records": [], "fetched": "2026-09-01"},  # nobody refreshed it in months
    }
    awards.build_awards(notices, TODAY, [], cache, fetch=fetch, log=lambda s: None)
    assert calls == [("561720", "US")], "the migrated Texas lookup is a day old: reused"
    assert "561720|TX" in cache and "561720|TX|2023-11-26" not in cache
    assert "238220|OK" not in cache, "pruned after 30 days"
    calls.clear()
    from datetime import timedelta
    awards.build_awards(notices, TODAY + timedelta(days=1), [], cache, fetch=fetch, log=lambda s: None)
    assert calls == [], "the next day's build reuses the week-old lookups"


def test_breaker_stops_calling_after_repeated_failures():
    calls = []

    def fetch(code, st, since, until):
        calls.append(code)
        raise RuntimeError("offline")

    notices = [{"id": str(i), "naics": f"5617{i:02d}", "state": "TX"} for i in range(10)]
    out = awards.build_awards(notices, TODAY, [], {}, fetch=fetch, workers=1, log=lambda s: None)
    assert len(calls) == awards.BREAKER, "offline: five tries, then the cache only"
    assert all(s.get("partial") for s in out["by_state"].values())


def test_only_us_states_are_looked_up():
    calls = []

    def fetch(code, st, since, until):
        calls.append(st)
        return {"count": 0, "records": [], "complete": True}

    notices = [{"id": "a", "naics": "561720", "state": "TX"}, {"id": "b", "naics": "561720", "state": "JP"}]
    awards.build_awards(notices, TODAY, [], {}, fetch=fetch, states={"TX"}, log=lambda s: None)
    assert sorted(calls) == ["TX", "US"]


def test_defense_matches_on_sub_agency():
    army = rec("A", "X", "2025-01-01", "2027-01-01", agency="Department of Defense", sub="Department of the Army")
    assert not awards.same_agency("DEPT OF DEFENSE / DEFENSE HEALTH AGENCY", army), "all of Defense is too broad"
    assert awards.same_agency("DEPT OF DEFENSE / W6QM MICC", army, notice_sub="DEPT OF THE ARMY")
    assert not awards.same_agency("DEPT OF DEFENSE / W6QM MICC", army, notice_sub="DEFENSE LOGISTICS AGENCY")


def test_incumbent_words_come_from_the_notice_title_not_embers_summary():
    notice = {"naics": "561720", "state": "TX", "agency": "GENERAL SERVICES ADMINISTRATION / PBS", "lat": 29.42, "lon": -98.49,
              "place_source": "sam", "title": "Building services", "summary": "Window washing at the federal building"}
    rs = [{**rec("w", "WINDOW CO", "2025-01-01", "2027-06-30", zip_="78205"), "what": "WINDOW WASHING"}]
    assert awards.find_incumbent(notice, rs, {"78205": (29.42, -98.49)}.get, TODAY) is None
