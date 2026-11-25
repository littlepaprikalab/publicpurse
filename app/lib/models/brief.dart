import '../services/quote_check.dart';

class BriefItem {
  const BriefItem({
    required this.label,
    required this.value,
    this.quote,
    this.verified = true,
  });

  final String label;
  final String value;

  /// The exact words Ember quoted, if they were found in the source text.
  final String? quote;

  /// False when Ember gave a quote the app could not find in the text it has.
  final bool verified;
}

/// A go/no-go brief for one notice.
class Brief {
  const Brief({
    required this.verdict,
    required this.headline,
    this.items = const [],
    this.risks = const [],
    this.nextSteps = const [],
    this.notes = const [],
    this.costUsd = 0,
    this.demo = false,
  });

  /// GO, MAYBE or NO-GO.
  final String verdict;
  final String headline;
  final List<BriefItem> items;
  final List<String> risks;
  final List<String> nextSteps;

  /// What the app could and couldn't read, shown under the brief.
  final List<String> notes;
  final double costUsd;
  final bool demo;

  static const verdicts = {'GO', 'MAYBE', 'NO-GO'};

  /// Builds a brief from Ember's JSON and checks every quote against
  /// [sourceText]. A quote that isn't there is dropped and the item flagged.
  factory Brief.fromEmber(
    Map<String, dynamic> j, {
    required String sourceText,
    double costUsd = 0,
    List<String> notes = const [],
  }) {
    List<String> strings(Object? v) => v is List
        ? v.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : <String>[];

    final items = <BriefItem>[];
    final raw = j['items'];
    if (raw is List) {
      for (final it in raw) {
        if (it is! Map) continue;
        final label = (it['label'] ?? '').toString().trim();
        final value = (it['value'] ?? '').toString().trim();
        if (label.isEmpty || value.isEmpty) continue;
        final q = it['quote']?.toString().trim();
        final ok = q != null && q.isNotEmpty && quoteFound(q, sourceText);
        items.add(BriefItem(label: label, value: value, quote: ok ? q : null, verified: ok));
      }
    }

    var verdict = (j['verdict'] ?? 'MAYBE').toString().trim().toUpperCase().replaceAll(' ', '-');
    if (verdict == 'NOGO') verdict = 'NO-GO';
    if (!verdicts.contains(verdict)) verdict = 'MAYBE';

    return Brief(
      verdict: verdict,
      headline: (j['headline'] ?? '').toString().trim(),
      items: items,
      risks: strings(j['risks']),
      nextSteps: strings(j['next_steps']),
      notes: notes,
      costUsd: costUsd,
    );
  }
}
