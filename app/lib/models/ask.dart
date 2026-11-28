enum AskStatus { answered, partly, notStated }

AskStatus parseAskStatus(Object? v) => switch ('${v ?? ''}'.toLowerCase().replaceAll(' ', '_')) {
      'answered' => AskStatus.answered,
      'partly' || 'partial' => AskStatus.partly,
      'not_stated' || 'notstated' || 'not stated' => AskStatus.notStated,
      _ => AskStatus.partly,
    };

class AskQuote {
  const AskQuote(this.quote, this.source, {this.fromAttachment = false});
  final String quote;

  /// "description" or an attachment's name.
  final String source;

  /// From a PDF the phone can't search: shown as "from the attachment; check it".
  final bool fromAttachment;

  Map<String, dynamic> toJson() => {'quote': quote, 'source': source, 'attachment': fromAttachment};
}

/// One question and Ember's grounded answer.
class AskTurn {
  const AskTurn({
    required this.question,
    required this.status,
    required this.answer,
    this.quotes = const [],
    this.estimate = '',
    this.followUps = const [],
    this.officerDraft = '',
    this.droppedQuotes = 0,
    this.note = '',
    this.costUsd = 0,
    this.at,
    this.saved = false,
    this.templateDraft = false,
    this.filtered = false,
  });

  /// The API's safety filter declined this question; there is no answer.
  final bool filtered;

  final String question;
  final AskStatus status;
  final String answer;

  /// Only quotes the app found in the text it sent.
  final List<AskQuote> quotes;

  /// A labeled estimate with its inputs, if Ember gave one.
  final String estimate;
  final List<String> followUps;

  /// 2 or 3 sentences for the contracting officer (copy only; never sent).
  final String officerDraft;

  /// Quotes Ember gave that weren't in the notice: dropped.
  final int droppedQuotes;

  /// What Ember didn't get, e.g. "Ember wouldn't take all 12 PDFs at once…".
  final String note;
  final double costUsd;
  final DateTime? at;

  /// A saved answer bundled for demo mode.
  final bool saved;

  /// The officer draft came from a template, not Ember.
  final bool templateDraft;

  /// Answered, but no quote survived the check: "check it yourself".
  bool get unsupported => !filtered && status != AskStatus.notStated && quotes.isEmpty;

  AskTurn withDraft(String draft, {double cost = 0, bool template = false}) => AskTurn(
        question: question,
        status: status,
        answer: answer,
        quotes: quotes,
        estimate: estimate,
        followUps: followUps,
        officerDraft: draft,
        droppedQuotes: droppedQuotes,
        note: note,
        costUsd: costUsd + cost,
        at: at,
        saved: saved,
        templateDraft: template,
        filtered: filtered,
      );

  Map<String, dynamic> toJson() => {
        'question': question,
        'status': status.name,
        'answer': answer,
        'quotes': [for (final q in quotes) q.toJson()],
        'estimate': estimate,
        'follow_ups': followUps,
        'officer_draft': officerDraft,
        'dropped': droppedQuotes,
        if (note.isNotEmpty) 'note': note,
        'cost_usd': costUsd,
        'at': at?.toIso8601String(),
        'template': templateDraft,
        if (filtered) 'filtered': true,
      };

  static AskTurn? fromJson(Object? j, {bool saved = false}) {
    if (j is! Map || j['question'] is! String) return null;
    return AskTurn(
      question: j['question'] as String,
      status: AskStatus.values.where((s) => s.name == j['status']).firstOrNull ?? parseAskStatus(j['status']),
      answer: '${j['answer'] ?? ''}',
      quotes: [
        for (final q in (j['quotes'] is List ? j['quotes'] as List : const []))
          if (q is Map && q['quote'] is String) AskQuote(q['quote'] as String, '${q['source'] ?? 'description'}', fromAttachment: q['attachment'] == true),
      ],
      estimate: '${j['estimate'] ?? ''}',
      followUps: [for (final f in (j['follow_ups'] is List ? j['follow_ups'] as List : const [])) '$f'],
      officerDraft: '${j['officer_draft'] ?? ''}',
      droppedQuotes: j['dropped'] is num ? (j['dropped'] as num).toInt() : 0,
      note: '${j['note'] ?? ''}',
      costUsd: j['cost_usd'] is num ? (j['cost_usd'] as num).toDouble() : 0,
      at: DateTime.tryParse('${j['at'] ?? ''}'),
      saved: saved,
      templateDraft: j['template'] == true,
      filtered: j['filtered'] == true,
    );
  }
}
