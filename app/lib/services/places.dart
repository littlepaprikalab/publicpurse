import 'dart:convert';

/// Offline city -> lat/long, from the Census gazetteer (assets/places.json,
/// written by `pipeline.py places`). Used for the business's own city.
class Places {
  Places(Map<String, List<double>> raw)
      : _byKey = {for (final e in raw.entries) _norm(e.key): (e.key, e.value[0], e.value[1])};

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

  bool get isEmpty => _byKey.isEmpty;

  static String _norm(String s) {
    var t = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9| ]'), ' ');
    t = t.replaceAll(RegExp(r'\bst\b'), 'saint').replaceAll(RegExp(r'\bft\b'), 'fort');
    return t.split('|').map((p) => p.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ')).join('|');
  }

  /// "San Antonio, TX" or ("San Antonio", "TX") -> (display name, lat, lon).
  (String, double, double)? lookup(String city, [String state = '']) {
    var c = city.trim(), s = state.trim();
    if (s.isEmpty && c.contains(',')) {
      final parts = c.split(',');
      c = parts.first.trim();
      s = parts.sublist(1).join(',').trim();
    }
    if (s.isEmpty) s = 'TX';
    return _byKey[_norm('$c|${s.toUpperCase()}')];
  }

  /// Up to [max] places starting with [prefix], shortest names first.
  List<String> suggest(String prefix, {int max = 6}) {
    final p = _norm(prefix.split(',').first);
    if (p.length < 2) return const [];
    final hits = _byKey.entries.where((e) => e.key.startsWith(p)).map((e) => e.value.$1).toList()
      ..sort((a, b) => a.length != b.length ? a.length - b.length : a.compareTo(b));
    return hits.take(max).map((k) => k.replaceFirst('|', ', ')).toList();
  }
}
