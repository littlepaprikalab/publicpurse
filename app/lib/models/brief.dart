import '../services/quote_check.dart';

enum Verdict { bid, maybe, pass }

extension VerdictLabel on Verdict {
  /// Pro stamp: BID / MAYBE / PASS. Fun: GO / MAYBE / PASS.
  String label({bool fun = false}) => switch (this) {
        Verdict.bid => fun ? 'GO' : 'BID',
        Verdict.maybe => 'MAYBE',
        Verdict.pass => 'PASS',
      };
}

Verdict parseVerdict(Object? v) {
  final s = '${v ?? ''}'.trim().toUpperCase().replaceAll(' ', '-');
  if (s == 'BID' || s == 'GO') return Verdict.bid;
  if (s == 'PASS' || s == 'NO-GO' || s == 'NOGO' || s == 'NO') return Verdict.pass;
  return Verdict.maybe;
}

/// One finding with the notice's own words behind it.
class Finding {
  const Finding({required this.text, this.quote, this.verified = true, this.fromAttachment = false});
  final String text;

  /// The exact words, kept only when the app found them in the text it sent.
  final String? quote;

  /// False when Ember gave a quote the app couldn't find: shown as "Check this".
  final bool verified;

  /// Quoted from a PDF the phone can't search: "From the attachment; check it".
  final bool fromAttachment;

  Map<String, dynamic> toJson() => {'text': text, 'quote': quote, 'verified': verified, 'attachment': fromAttachment};
  static Finding fromJson(Map<String, dynamic> j) => Finding(
        text: '${j['text'] ?? ''}',
        quote: j['quote'] as String?,
        verified: j['verified'] != false,
        fromAttachment: j['attachment'] == true,
      );
}

enum RiskLevel { high, medium, low }

class Risk {
  const Risk(this.level, this.text);
  final RiskLevel level;
  final String text;
  Map<String, dynamic> toJson() => {'level': level.name, 'text': text};
}

/// A dated move. [by] is checked by code: never after the due date.
class ActionItem {
  const ActionItem({required this.text, this.by, this.detail = ''});
  final String text;
  final DateTime? by;
  final String detail;
  Map<String, dynamic> toJson() => {'text': text, 'by': by?.toIso8601String().substring(0, 10), 'detail': detail};
}

/// A go/no-go brief for one notice.
class Brief {
  const Brief({
    required this.verdict,
    required this.headline,
    this.why = '',
    this.note = '',
    this.findings = const [],
    this.risks = const [],
    this.actions = const [],
    this.notes = const [],
    this.costUsd = 0,
    this.saved = false,
    this.fromFields = false,
    this.createdAt,
  });

  final Verdict verdict;

  /// What they're buying (the memo's RE line).
  final String headline;

  /// One line of why (Fun's stamp subtitle).
  final String why;

  /// Ember's short margin note (Pro's red pencil).
  final String note;
  final List<Finding> findings;
  final List<Risk> risks;
  final List<ActionItem> actions;

  /// What the app could and couldn't read, shown under the brief.
  final List<String> notes;
  final double costUsd;

  /// A saved Ember answer (demo mode), not a fresh call.
  final bool saved;

  /// Made from the stored fields only, with no Ember call.
  final bool fromFields;
  final DateTime? createdAt;

  int get unverified => findings.where((f) => !f.verified).length;

  /// Builds a brief from Ember's JSON. Every quote is checked against
  /// [sourceText]; a quote that isn't there is dropped and its finding marked
  /// "Check this". Dates for action items must fall on or before [due].
  factory Brief.fromEmber(
    Map<String, dynamic> j, {
    required String sourceText,
    DateTime? due,
    DateTime? today,
    bool attachmentsSent = false,
    double costUsd = 0,
    List<String> notes = const [],
  }) {
    String str(Object? v, [int max = 200]) {
      final s = '${v ?? ''}'.trim();
      return s.length > max ? '${s.substring(0, max)}…' : s;
    }

    final findings = <Finding>[];
    final rawFindings = j['findings'] ?? j['items'];
    if (rawFindings is List) {
      for (final it in rawFindings) {
        if (it is! Map) continue;
        final text = str(it['text'] ?? [it['label'], it['value']].where((e) => e != null).join(': '));
        if (text.isEmpty) continue;
        final q = str(it['quote'], 400);
        if (q.isEmpty) {
          findings.add(Finding(text: text, verified: false));
        } else if (quoteFound(q, sourceText)) {
          findings.add(Finding(text: text, quote: q));
        } else if (attachmentsSent) {
          findings.add(Finding(text: text, quote: q, verified: false, fromAttachment: true));
        } else {
          findings.add(Finding(text: text, verified: false));
        }
      }
    }

    final risks = <Risk>[];
    final rawRisks = j['risks'];
    if (rawRisks is List) {
      for (final r in rawRisks) {
        if (r is Map) {
          final text = str(r['text'], 120);
          if (text.isEmpty) continue;
          final level = RiskLevel.values.where((l) => l.name == '${r['level']}'.toLowerCase()).firstOrNull ?? RiskLevel.medium;
          risks.add(Risk(level, text));
        } else if (r is String && r.trim().isNotEmpty) {
          risks.add(Risk(RiskLevel.medium, str(r, 120)));
        }
      }
    }

    final actions = <ActionItem>[];
    final rawActions = j['actions'] ?? j['next_steps'];
    if (rawActions is List) {
      for (final a in rawActions) {
        if (a is String && a.trim().isNotEmpty) {
          actions.add(ActionItem(text: str(a, 80)));
          continue;
        }
        if (a is! Map) continue;
        final text = str(a['text'], 80);
        if (text.isEmpty) continue;
        var by = DateTime.tryParse('${a['by'] ?? ''}');
        if (by != null) by = DateTime(by.year, by.month, by.day);
        // A move dated after the deadline, or before today, is wrong: drop the date.
        if (by != null && ((due != null && by.isAfter(due)) || (today != null && by.isBefore(today)))) by = null;
        actions.add(ActionItem(text: text, by: by, detail: str(a['detail'], 80)));
      }
    }

    return Brief(
      verdict: parseVerdict(j['verdict']),
      headline: str(j['headline'], 120),
      why: str(j['why'], 80),
      note: str(j['note'], 80),
      findings: findings.take(6).toList(),
      risks: risks.take(4).toList(),
      actions: actions.take(5).toList(),
      notes: notes,
      costUsd: costUsd,
      createdAt: today,
    );
  }

  Map<String, dynamic> toJson() => {
        'v': 2,
        'verdict': verdict.name,
        'headline': headline,
        'why': why,
        'note': note,
        'findings': [for (final f in findings) f.toJson()],
        'risks': [for (final r in risks) r.toJson()],
        'actions': [for (final a in actions) a.toJson()],
        'notes': notes,
        'cost_usd': costUsd,
        'from_fields': fromFields,
        'created_at': createdAt?.toIso8601String(),
      };

  /// Reads a cached or saved brief. Quotes were checked when it was made.
  static Brief? fromCache(Object? j, {bool saved = false}) {
    if (j is! Map || j['v'] != 2) return null;
    List<Map<String, dynamic>> list(Object? v) => v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
    return Brief(
      verdict: Verdict.values.where((v) => v.name == j['verdict']).firstOrNull ?? Verdict.maybe,
      headline: '${j['headline'] ?? ''}',
      why: '${j['why'] ?? ''}',
      note: '${j['note'] ?? ''}',
      findings: list(j['findings']).map(Finding.fromJson).toList(),
      risks: [
        for (final r in list(j['risks']))
          Risk(RiskLevel.values.where((l) => l.name == r['level']).firstOrNull ?? RiskLevel.medium, '${r['text'] ?? ''}'),
      ],
      actions: [
        for (final a in list(j['actions'])) ActionItem(text: '${a['text'] ?? ''}', by: DateTime.tryParse('${a['by'] ?? ''}'), detail: '${a['detail'] ?? ''}'),
      ],
      notes: [for (final n in (j['notes'] is List ? j['notes'] as List : const [])) '$n'],
      costUsd: j['cost_usd'] is num ? (j['cost_usd'] as num).toDouble() : 0,
      saved: saved,
      fromFields: j['from_fields'] == true,
      createdAt: DateTime.tryParse('${j['created_at'] ?? ''}'),
    );
  }
}
