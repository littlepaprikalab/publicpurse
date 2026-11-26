import '../models/filters.dart';
import 'ember_client.dart';
import 'keyword_parser.dart';
import 'places.dart';

const String kQuerySystem = '''
You turn a person's search for U.S. federal contract opportunities into filters.
Allowed categories: {categories}.
Allowed states: {states}.
Return only a JSON object with these keys:
- "category": one allowed category, or null
- "state": one allowed two-letter state, or null
- "near": a city name in lowercase, or null
- "stage": "Sources sought" if they want early notices to get on an agency's radar, otherwise null
- "needs_clearance": false if they want work that needs no security clearance, otherwise null
- "newcomer_min": 4 if they want easy work a first-time bidder could win, otherwise null
- "due_within_days": a number if they want deadlines within some days (14 for "soon"), otherwise null
Use null for anything they did not ask for. Do not guess.''';

class QueryResult {
  const QueryResult(this.filters, this.source, {this.costUsd = 0});

  final Filters filters;

  /// "Ember" or "keywords", shown under the filter chips.
  final String source;
  final double costUsd;
}

class QueryService {
  const QueryService({this.ember, this.places, this.prefer = ''});

  final EmberClient? ember;

  /// The national city table, so "near X" ranks by distance from X.
  final Places? places;

  /// The state to assume for a city named alone (the data's, else the business's).
  final String prefer;

  Future<QueryResult> parse(
    String text, {
    required List<String> categories,
    required List<String> states,
  }) async {
    const fallback = KeywordParser();
    Filters keywords() => fallback.parse(text, categories: categories, states: states, places: places, prefer: prefer);
    final e = ember;
    if (e == null) return QueryResult(keywords(), 'keywords');
    try {
      final system = kQuerySystem
          .replaceAll('{categories}', categories.join(', '))
          .replaceAll('{states}', states.join(', '));
      final r = await e.json(
        system: system,
        user: text,
        maxTokens: 1500,
        effort: EmberEffort.minimal,
        timeout: const Duration(seconds: 30),
      );
      return QueryResult(
        placeNear(Filters.fromJson(r.data, categories: categories, states: states), text),
        'Ember',
        costUsd: r.usage.usd,
      );
    } catch (err) {
      return QueryResult(keywords(), 'keywords (Ember failed: $err)');
    }
  }

  /// Ember names the city ("near": "fort worth"); code finds it on the map. If Ember
  /// named none, the search's own words may still name one ("cleaning in dayton").
  Filters placeNear(Filters f, String text) {
    final p = places;
    if (p == null || p.isEmpty || f.nearPlaced) return f;
    final named = (f.near ?? '').trim();
    if (named.isNotEmpty) {
      final hit = p.resolve(named, prefer: prefer);
      return hit == null ? f : f.copyWith(near: hit.$1, nearLat: hit.$2, nearLon: hit.$3);
    }
    final found = p.findIn(text, prefer: prefer);
    return found == null ? f : f.copyWith(near: found.name, nearLat: found.lat, nearLon: found.lon);
  }
}
