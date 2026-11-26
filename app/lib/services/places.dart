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
  /// accents folded ("Cañon" = "Canon"), apostrophes dropped ("O'Fallon" = "OFallon");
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

    for (final c in s.toLowerCase().runes) {
      if ((c >= 97 && c <= 122) || (c >= 48 && c <= 57)) {
        w.writeCharCode(c);
      } else if (c == 124) {
        endWord();
        out.add(words.join(' '));
        words.clear();
      } else if (c == 39 || c == 0x2019 || c == 0x2018 || c == 0x2bb || c == 96 || (c >= 0x300 && c <= 0x36f)) {
        // apostrophes and combining accents: part of the word, not a break
      } else {
        final f = _fold[c];
        if (f != null) {
          w.write(f);
        } else {
          endWord();
        }
      }
    }
    endWord();
    out.add(words.join(' '));
    return out.join('|');
  }

  /// Accented letter -> plain letters, generated from Unicode's decompositions
  /// (Latin-1 and Latin Extended-A/B), the same folding the pipeline uses.
  static final Map<int, String> _fold = () {
    const from = 'ÀÁÂÃÄÅÇÈÉÊËÌÍÎÏÑÒÓÔÕÖØÙÚÛÜÝàáâãäåçèéêëìíîïðñòóôõöøùúûüýÿĀāĂăĄąĆćĈĉĊċČčĎďĐđĒēĔĕĖėĘęĚěĜĝĞğĠġĢģĤĥĨĩĪīĬĭĮįİıĲĳĴĵĶķĹĺĻļĽľĿŀŁłŃńŅņŇňŌōŎŏŐőŔŕŖŗŘřŚśŜŝŞşŠšŢţŤťŨũŪūŬŭŮůŰűŲųŴŵŶŷŸŹźŻżŽžſƠơƯưǄǅǆǇǈǉǊǋǌǍǎǏǐǑǒǓǔǕǖǗǘǙǚǛǜǞǟǠǡǦǧǨǩǪǫǬǭǰǱǲǳǴǵǸǹǺǻȀȁȂȃȄȅȆȇȈȉȊȋȌȍȎȏȐȑȒȓȔȕȖȗȘșȚțȞȟȦȧȨȩȪȫȬȭȮȯȰȱȲȳ';
    const to = 'aaaaaaceeeeiiiinoooooouuuuyaaaaaaceeeeiiiidnoooooouuuuyyaaaaaaccccccccddddeeeeeeeeeegggggggghhiiiiiiiiiiiijjkkllllllllllnnnnnnoooooorrrrrrssssssssttttuuuuuuuuuuuuwwyyyzzzzzzsoouudddlllnnnaaiioouuuuuuuuuuaaaaggkkoooojdddggnnaaaaaaeeeeiiiioooorrrruuuusstthhaaeeooooooooyy';
    final m = <int, String>{};
    final f = from.runes.toList(), t = to.runes.toList();
    for (var i = 0; i < f.length; i++) {
      m[f[i]] = String.fromCharCode(t[i]);
    }
    m.addAll({0xe6: 'ae', 0xc6: 'ae', 0xdf: 'ss', 0xfe: 'th', 0x153: 'oe', 0x152: 'oe'});
    return m;
  }();

  /// "Dayton, OH" / "Dayton, Ohio" / "Washington, D.C." / "Dayton, OH, USA" -> ("Dayton", "OH").
  /// The state is the first part after the city, as a code or a full name.
  static (String, String) _split(String city, String state) {
    var c = city.trim(), s = state.trim();
    if (s.isEmpty && c.contains(',')) {
      final parts = [for (final p in c.split(',')) if (p.trim().isNotEmpty) p.trim()];
      c = parts.isEmpty ? '' : parts.first;
      s = parts.length > 1 ? parts[1] : '';
    }
    return (c, _code(s));
  }

  /// "OH", "oh", "Ohio", "D.C." -> "OH"/"DC"; a partial or unknown state stays as typed (uppercased).
  static String _code(String s) {
    final t = s.replaceAll('.', '').trim();
    if (t.length <= 2) return t.toUpperCase();
    return stateCode(t) ?? t.toUpperCase();
  }

  /// [typed] without trailing punctuation, as [resolve] reads it.
  static String _clean(String typed) => typed.trim().replaceAll(RegExp(r'[.,;:!?\s]+$'), '');

  /// "San Antonio, TX" or ("San Antonio", "TX") -> (display name, lat, lon).
  /// Strict: a city without its state is never placed, even when only one state
  /// has that name. The state is how the user says which one they mean.
  (String, double, double)? lookup(String city, [String state = '']) {
    final (c, s) = _split(city, state);
    return s.isEmpty ? null : _byKey[_norm('$c|$s')];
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

  /// A place typed with its state: "Dayton, OH", "Dayton OH", "dayton ohio".
  /// A city alone, or a state alone, isn't a place. Returns ("Dayton, OH", lat, lon).
  (String, double, double)? resolve(String phrase) {
    final p = _clean(phrase);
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
    return null;
  }

  /// What to tell someone whose typed city wasn't placed: it needs its state
  /// (naming the one place, or how many states share the name), or it wasn't found
  /// (then: pick the nearest listed town; [blankOk] adds "or leave the city blank").
  String unplacedNote(String typed, {String prefer = '', bool blankOk = false}) {
    final text = _clean(typed);
    final name = text.split(',').first.trim();
    final all = _byCity[_norm(name)] ?? const <String>[];
    if (text.contains(',') || all.isEmpty) {
      return 'We couldn\'t find "$text". Check the spelling, or pick the nearest town from the list (distances are measured from there)${blankOk ? ', or leave the city blank' : ''}.';
    }
    if (all.length == 1) {
      return '"$name" needs its state: pick "${_byKey[all.single]!.$1.replaceFirst('|', ', ')}" from the list, or type it that way.';
    }
    final example = suggest(name, max: 1, prefer: prefer).firstOrNull ?? '$name, OH';
    return '"$name" is in ${all.length} states. Pick yours from the list, or type it with the state, like "$example".';
  }
}

/// "ohio" -> "OH", "washington dc" -> "DC"; null when it isn't a state name.
String? stateCode(String name) {
  final n = name.trim().toLowerCase().replaceAll(RegExp(r'[.,]'), '').replaceAll(RegExp(r'\s+'), ' ');
  if (n == 'washington dc' || n == 'dc' || n == 'district of columbia') return 'DC';
  return _codeByName[n];
}

final Map<String, String> _codeByName = {for (final e in kStateNames.entries) e.value.toLowerCase(): e.key};
