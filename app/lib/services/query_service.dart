import '../models/filters.dart';
import 'ember_client.dart';
import 'keyword_parser.dart';

/// Ember reads the work only. Where is the where control (a city with its state),
/// never guessed from the words.
const String kQuerySystem = '''
You turn a person's search for U.S. federal contract opportunities into filters about the work.
Ignore any place, city or state in the search: the app asks for those separately.
Allowed categories: {categories}.
Return only a JSON object with these keys:
- "category": one allowed category, or null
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
  const QueryService({this.ember});

  final EmberClient? ember;

  Future<QueryResult> parse(String text, {required List<String> categories}) async {
    const fallback = KeywordParser();
    Filters keywords() => fallback.parse(text, categories: categories);
    final e = ember;
    if (e == null) return QueryResult(keywords(), 'keywords');
    try {
      final r = await e.json(
        system: kQuerySystem.replaceAll('{categories}', categories.join(', ')),
        user: text,
        maxTokens: 1500,
        effort: EmberEffort.minimal,
        timeout: const Duration(seconds: 30),
      );
      return QueryResult(Filters.fromJson(r.data, categories: categories), 'Ember', costUsd: r.usage.usd);
    } catch (err) {
      return QueryResult(keywords(), 'keywords (Ember failed: $err)');
    }
  }
}
