"""Offline place lookup: (city, state) -> (lat, lon), from Census gazetteer files.

Download once (public, free) into backend/data/raw/gaz/:
  https://www2.census.gov/geo/docs/maps-data/data/gazetteer/2024_Gazetteer/2024_Gaz_place_national.zip
  https://www2.census.gov/geo/docs/maps-data/data/gazetteer/2024_Gazetteer/2024_Gaz_zcta_national.zip

Lookup order for a notice: its city, a known alias (bases and installations
aren't Census places), its ZIP code, then nothing. Code only; no Ember.
"""

from __future__ import annotations

import json
import math
import re
import unicodedata
from pathlib import Path

HERE = Path(__file__).parent

# Census place names end in a legal type ("San Antonio city"); drop it.
_LSAD = re.compile(
    r"\s+(city and borough|consolidated government|metropolitan government|metro government|unified government|"
    r"city|town|village|borough|CDP|municipality|comunidad|zona urbana|urban county)$",
    re.IGNORECASE,
)


# Consolidated city-county governments go by the city's name.
_CONSOLIDATED = {"Nashville-Davidson": "Nashville", "Lexington-Fayette": "Lexington", "Butte-Silver Bow": "Butte",
                 "Urban Honolulu": "Honolulu"}


def both_names(name: str) -> list[str]:
    """'El Paso de Robles (Paso Robles)' -> ['El Paso de Robles', 'Paso Robles']: the Census puts the
    name people use in parentheses, so both are kept."""
    m = re.fullmatch(r"(.+?)\s*\((.+)\)", name)
    return [m.group(1).strip(), m.group(2).strip()] if m else [name]


def place_name(census_name: str) -> str:
    """'Indianapolis city (balance)' -> 'Indianapolis'; 'Athens-Clarke County unified government (balance)'
    -> 'Athens'; 'Lynchburg, Moore County metropolitan government' -> 'Lynchburg'. Real hyphenated
    names ('Winston-Salem') are kept."""
    name = re.sub(r"\s*\(balance\)$", "", census_name.strip())
    name = _LSAD.sub("", name).strip()
    name = name.split(", ")[0]
    m = re.fullmatch(r"([^-/]+)[-/].+ County", name)
    if m:
        name = m.group(1)
    return _CONSOLIDATED.get(name, name)


def fold(s: str) -> str:
    """'Cañon City' -> 'Canon City', "O'Fallon" -> 'OFallon': accents folded, apostrophes dropped
    (the app's matching does the same, so either spelling finds the place)."""
    s = unicodedata.normalize("NFKD", s or "")
    s = "".join(c for c in s if not unicodedata.combining(c))
    return re.sub(r"['\u2019\u2018\u02bb`]", "", s)


def norm_city(name: str) -> str:
    """Lowercase, no punctuation, accents folded, 'Saint' and 'St.' alike, common prefixes for bases removed."""
    t = fold(name).lower().strip()
    t = re.sub(r"\(.*?\)", " ", t)
    t = re.sub(r"[^a-z0-9 ]", " ", t)
    t = re.sub(r"\bst\b", "saint", t)
    t = re.sub(r"\bft\b", "fort", t)
    return " ".join(t.split())


def key(city: str, state: str) -> str:
    return f"{norm_city(city)}|{(state or '').upper()[:2]}"


def load_places(path: str | Path, states: set[str] | None = None) -> dict[str, tuple[float, float]]:
    """Census place file -> {"san antonio|TX": (lat, lon)}. When two places share
    a name in one state, keep the larger one (by land area)."""
    best: dict[str, tuple[float, float, float]] = {}
    with open(path, encoding="utf-8", errors="replace") as f:
        header = [h.strip() for h in f.readline().split("\t")]
        ix = {h: i for i, h in enumerate(header)}
        for line in f:
            cols = [c.strip() for c in line.split("\t")]
            if len(cols) < len(header):
                continue
            st = cols[ix["USPS"]]
            if states and st not in states:
                continue
            name = place_name(cols[ix["NAME"]])
            land = float(cols[ix["ALAND"]] or 0)
            lat, lon = float(cols[ix["INTPTLAT"]]), float(cols[ix["INTPTLONG"]])
            for n in both_names(name):
                k = key(n, st)
                if k not in best or land > best[k][2]:
                    best[k] = (round(lat, 4), round(lon, 4), land)
    return {k: (v[0], v[1]) for k, v in best.items()}


def load_zctas(path: str | Path) -> dict[str, tuple[float, float]]:
    out = {}
    with open(path, encoding="utf-8", errors="replace") as f:
        header = [h.strip() for h in f.readline().split("\t")]
        ix = {h: i for i, h in enumerate(header)}
        for line in f:
            cols = [c.strip() for c in line.split("\t")]
            if len(cols) >= len(header):
                out[cols[ix["GEOID"]]] = (round(float(cols[ix["INTPTLAT"]]), 4), round(float(cols[ix["INTPTLONG"]]), 4))
    return out


def load_aliases(path: str | Path = HERE / "place_aliases.json") -> dict[str, str]:
    raw = json.loads(Path(path).read_text()) if Path(path).exists() else {}
    return {key(*k.split("|")): key(*v.split("|")) for k, v in raw.items() if not k.startswith("_")}


class Locator:
    def __init__(self, places: dict, zctas: dict | None = None, aliases: dict | None = None):
        self.places = places
        self.zctas = zctas or {}
        self.aliases = aliases or {}

    def locate(self, city: str, state: str, zip_code: str = "") -> tuple[float, float, str] | None:
        """Returns (lat, lon, how) with how in "city", "alias", "zip", or None."""
        if city and state:
            k = key(city, state)
            if k in self.places:
                return (*self.places[k], "city")
            if k in self.aliases and self.aliases[k] in self.places:
                return (*self.places[self.aliases[k]], "alias")
            # "JBSA Lackland" -> try the alias table without the prefix words.
            short = key(re.sub(r"^(jbsa|nas|naval air station|afb|joint base)\s+", "", norm_city(city)), state)
            if short in self.aliases and self.aliases[short] in self.places:
                return (*self.places[self.aliases[short]], "alias")
        z = (zip_code or "")[:5]
        if z in self.zctas:
            return (*self.zctas[z], "zip")
        return None


def miles(a: tuple[float, float], b: tuple[float, float]) -> float:
    """Great-circle distance in miles."""
    lat1, lon1, lat2, lon2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2
    return 3958.8 * 2 * math.asin(math.sqrt(h))


def write_places(gaz_place_path: str | Path, states: set[str], out: str | Path) -> int:
    """The app's offline lookup for the profile city: {"San Antonio|TX": [lat, lon]}.
    Display names keep their case; the app matches them case-insensitively."""
    best: dict[str, tuple[float, float, float]] = {}
    with open(gaz_place_path, encoding="utf-8", errors="replace") as f:
        header = [h.strip() for h in f.readline().split("\t")]
        ix = {h: i for i, h in enumerate(header)}
        for line in f:
            cols = [c.strip() for c in line.split("\t")]
            if len(cols) < len(header) or cols[ix["USPS"]] not in states:
                continue
            # One Unicode form (the Census file writes "ġ" as g + a combining dot).
            name = unicodedata.normalize("NFC", place_name(cols[ix["NAME"]]))
            land = float(cols[ix["ALAND"]] or 0)
            for n in both_names(name):
                k = f"{n}|{cols[ix['USPS']]}"
                if k not in best or land > best[k][2]:
                    best[k] = (round(float(cols[ix["INTPTLAT"]]), 4), round(float(cols[ix["INTPTLONG"]]), 4), land)
    # Bases and installations aren't Census places: add them at their nearest town
    # (place_aliases.json), so "Fort Cavazos, TX" or "near JBSA" can be placed too.
    raw = json.loads((HERE / "place_aliases.json").read_text()) if (HERE / "place_aliases.json").exists() else {}
    for alias, target in raw.items():
        alias, target = unicodedata.normalize("NFC", alias), unicodedata.normalize("NFC", target)
        if not alias.startswith("_") and alias.split("|")[-1] in states and target in best and alias not in best:
            best[alias] = best[target]
    data = {k: [v[0], v[1]] for k, v in sorted(best.items())}
    Path(out).write_text(json.dumps(data, separators=(",", ":")))
    return len(data)
