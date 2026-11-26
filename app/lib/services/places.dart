import 'dart:convert';

import '../models/states.dart';

/// Offline city -> lat/long for every U.S. place in the Census gazetteer
/// (assets/places.json, written by `pipeline.py places`; ~32,000 places).
/// Used for the business's own city.
class Places {
  Places(Map<String, List<double>> raw) : _byKey = {for (final e in raw.entries) _norm(e.key): (e.key, e.value[0], e.value[1])} {
    for (final k in _byKey.keys) {
      (_byCity[k.split('|').first] ??= []).add(k);
    }
  }

  factory Places.parse(String json) {
    final m = jsonDecode(json);
    final out = <String, List<double>>{};
    if (m is Map) {
      m.forEach((k, v) {
        if (v is List && v.length == 2 && v[0] is num && v[1] is num) {
          out['$k'] = [(v[0] as num).toDouble(), (v[1] as num).toDouble()];
        }
      });
    }
    return Places(out);
  }

  static final empty = Places(const {});

  final Map<String, (String, double, double)> _byKey;

  /// Normalized city name -> its keys in every state ("franklin" -> 28 of them).
  final Map<String, List<String>> _byCity = {};

  bool get isEmpty => _byKey.isEmpty;

  /// Lowercase letters and digits, single spaces, "st" -> "saint", "ft" -> "fort";
  /// the "|" between city and state is kept. One pass per name: 32,000 at startup.
  static String _norm(String s) {
    final words = <String>[];
    final out = <String>[];
    final w = StringBuffer();
    void endWord() {
      if (w.isEmpty) return;
      final x = w.toString();
      words.add(x == 'st' ? 'saint' : (x == 'ft' ? 'fort' : x));
      w.clear();
    }

    for (final c in s.toLowerCase().codeUnits) {
      if ((c >= 97 && c <= 122) || (c >= 48 && c <= 57)) {
        w.writeCharCode(c);
      } else if (c == 124) {
        endWord();
        out.add(words.join(' '));
        words.clear();
      } else {
        endWord();
      }
    }
    endWord();
    out.add(words.join(' '));
    return out.join('|');
  }

  static (String, String) _split(String city, String state) {
    var c = city.trim(), s = state.trim();
    if (s.isEmpty && c.contains(',')) {
      final parts = c.split(',');
      c = parts.first.trim();
      s = parts.sublist(1).join(',').trim();
    }
    return (c, s.toUpperCase());
  }

  /// "San Antonio, TX" or ("San Antonio", "TX") -> (display name, lat, lon).
  /// With no state: the place in [prefer] (the data's own state), else the only
  /// place with that name; null when several states have one ("Franklin").
  (String, double, double)? lookup(String city, [String state = '', String prefer = '']) {
    final (c, s) = _split(city, state);
    if (s.isNotEmpty) return _byKey[_norm('$c|$s')];
    if (prefer.isNotEmpty) {
      final hit = _byKey[_norm('$c|${prefer.toUpperCase()}')];
      if (hit != null) return hit;
    }
    final all = _byCity[_norm(c)];
    return all != null && all.length == 1 ? _byKey[all.single] : null;
  }

  /// How many states have a place with this name (0 when none).
  int statesNamed(String city) => _byCity[_norm(_split(city, '').$1)]?.length ?? 0;

  /// Up to [max] places starting with [prefix] ("Spring", or "Springfield, I"),
  /// places in [prefer] first, then shortest names.
  List<String> suggest(String prefix, {int max = 6, String prefer = ''}) {
    final (c, s) = _split(prefix, '');
    final p = _norm(c);
    if (p.length < 2) return const [];
    final st = s.toLowerCase();
    final pre = prefer.toLowerCase();
    final hits = [
      for (final e in _byKey.entries)
        if (e.key.startsWith(p) && (st.isEmpty || e.key.split('|').last.startsWith(st))) e,
    ]..sort((a, b) {
        final pa = pre.isNotEmpty && a.key.endsWith('|$pre') ? 0 : 1, pb = pre.isNotEmpty && b.key.endsWith('|$pre') ? 0 : 1;
        if (pa != pb) return pa - pb;
        final la = a.value.$1.length, lb = b.value.$1.length;
        return la != lb ? la - lb : a.value.$1.compareTo(b.value.$1);
      });
    return hits.take(max).map((e) => e.value.$1.replaceFirst('|', ', ')).toList();
  }

  /// A place someone typed: "Dayton, OH", "dayton oh", "dayton ohio", or just
  /// "dayton" (then [prefer]'s, else the only one with that name). A bare state
  /// name isn't a place. Returns ("Dayton, OH", lat, lon).
  (String, double, double)? resolve(String phrase, {String prefer = ''}) {
    final p = phrase.trim().replaceAll(RegExp(r'[.,;:!?]+$'), '');
    if (p.isEmpty) return null;
    (String, double, double)? done((String, double, double)? hit) => hit == null ? null : (hit.$1.replaceFirst('|', ', '), hit.$2, hit.$3);
    if (p.contains(',')) return done(lookup(p));
    final words = p.split(RegExp(r'\s+'));
    // A trailing state: "dayton oh", "dayton ohio", "springfield new hampshire".
    for (var k = 3; k >= 1; k--) {
      if (words.length <= k) continue;
      final tail = words.sublist(words.length - k).join(' ').toLowerCase();
      final code = tail.length == 2 && kStateNames.containsKey(tail.toUpperCase()) ? tail.toUpperCase() : stateCode(tail);
      if (code != null) {
        final hit = lookup(words.sublist(0, words.length - k).join(' '), code);
        if (hit != null) return done(hit);
      }
    }
    if (stateCode(p) != null) return null;
    return done(lookup(p, '', prefer));
  }

  static final _placeWord = RegExp(r'\b(near|in|around|outside of|outside|close to|by)\s+');

  /// The first place named after "near", "in", "around", "outside", "close to"
  /// or "by" in a search ("cleaning near fort worth, no clearance"). Tries the
  /// longest run of words first. Returns the place and the span of its words.
  ({String name, double lat, double lon, int start, int end})? findIn(String text, {String prefer = ''}) {
    final lower = text.toLowerCase();
    for (final m in _placeWord.allMatches(lower)) {
      final rest = lower.substring(m.end);
      final words = RegExp(r"[a-z0-9.'-]+").allMatches(rest).take(6).toList();
      // Stop at words that start the rest of a search.
      var n = words.length;
      for (var i = 0; i < words.length; i++) {
        if (const {'no', 'with', 'without', 'for', 'that', 'due', 'and', 'under', 'over', 'this', 'next', 'closing'}.contains(words[i].group(0))) {
          n = i;
          break;
        }
      }
      // "in" and "by" are mostly not about places ("by may", "in house", "in post"), so after
      // them a single word counts only if it isn't an everyday word and the place is in the
      // data's state; a name with a state, or of two or more words, always counts.
      final weak = m.group(1) == 'in' || m.group(1) == 'by';
      for (var k = n; k >= 1; k--) {
        final end = words[k - 1].end;
        final phrase = rest.substring(words.first.start, end);
        final hit = resolve(phrase, prefer: prefer);
        if (hit == null) continue;
        if (k == 1 && kNotPlaces.contains(phrase)) continue;
        if (weak && k == 1 && !hit.$1.endsWith(', ${prefer.toUpperCase()}')) continue;
        return (name: hit.$1, lat: hit.$2, lon: hit.$3, start: m.start, end: m.end + end);
      }
    }
    return null;
  }
}

/// Everyday words that are also some town's name: never a place on their own in a search.
const kNotPlaces = {
  'me', 'here', 'us', 'you', 'home', 'house', 'post', 'park', 'lake', 'harbor', 'harbour', 'airport', 'progress',
  'person', 'office', 'center', 'centre', 'field', 'city', 'town', 'area', 'base', 'building', 'school', 'hospital',
  'clinic', 'bay', 'beach', 'bridge', 'camp', 'canyon', 'church', 'creek', 'falls', 'farm', 'forest', 'garden',
  'grove', 'heights', 'hill', 'hills', 'island', 'junction', 'landing', 'mill', 'mills', 'mount', 'mountain', 'plains',
  'point', 'port', 'prairie', 'ranch', 'ridge', 'river', 'rock', 'springs', 'station', 'summit', 'valley', 'view',
  'village', 'woods', 'plant', 'depot', 'store', 'shop', 'garage', 'parking', 'court', 'prison', 'jail', 'energy',
  'security', 'industry', 'freedom', 'liberty', 'union', 'enterprise', 'opportunity', 'success', 'victory', 'justice',
  'hope', 'faith', 'unity', 'today', 'tomorrow', 'time', 'place', 'state', 'country', 'county', 'region', 'district',
  'world', 'general', 'federal', 'government', 'contract', 'demand', 'stock', 'process', 'order', 'advance', 'total',
  'january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september', 'october', 'november',
  'december', 'jan', 'feb', 'mar', 'apr', 'jun', 'jul', 'aug', 'sep', 'sept', 'oct', 'nov', 'dec', 'monday',
  'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday', 'week', 'month', 'year', 'spring', 'summer',
  'fall', 'winter', 'christmas', 'easter',
};

/// Words that mean "where I am": the business's own city.
const kNearMe = {'me', 'here', 'us', 'home', 'my area', 'my city', 'my location', 'my business', 'my town'};

/// "ohio" -> "OH", "washington dc" -> "DC"; null when it isn't a state name.
String? stateCode(String name) {
  final n = name.trim().toLowerCase().replaceAll(RegExp(r'[.,]'), '').replaceAll(RegExp(r'\s+'), ' ');
  if (n == 'washington dc' || n == 'dc') return 'DC';
  return _codeByName[n];
}

final Map<String, String> _codeByName = {for (final e in kStateNames.entries) e.value.toLowerCase(): e.key};
