import 'dart:convert';

/// One quote Ember copied from a notice to back up a field it filled in.
class Evidence {
  const Evidence({required this.field, required this.quote});

  final String field;
  final String quote;

  factory Evidence.fromJson(Map<String, dynamic> j) => Evidence(
        field: (j['field'] ?? '').toString(),
        quote: (j['quote'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {'field': field, 'quote': quote};
}

/// A contract notice after the pipeline (or the demo file) organized it.
class Notice {
  const Notice({
    required this.id,
    required this.title,
    required this.summary,
    required this.category,
    this.agency = '',
    this.noticeType = '',
    this.setAside = '',
    this.naics = '',
    this.city = '',
    this.state = '',
    this.due,
    this.posted,
    this.scale = '',
    this.needsClearance = false,
    this.newcomerFriendly = 0,
    this.barriers = const [],
    this.evidence = const [],
    this.description = '',
    this.samUrl = '',
    this.demo = false,
  });

  /// SAM.gov notice ID (or a demo ID).
  final String id;

  /// The title exactly as posted, often cryptic.
  final String title;

  /// Ember's plain-English one-liner.
  final String summary;
  final String category;
  final String agency;
  final String noticeType;
  final String setAside;
  final String naics;
  final String city;
  final String state;
  final DateTime? due;
  final DateTime? posted;
  final String scale;
  final bool needsClearance;

  /// 1 (hard for a first-time bidder) to 5 (very doable). 0 means not scored.
  final int newcomerFriendly;
  final List<String> barriers;
  final List<Evidence> evidence;
  final String description;
  final String samUrl;
  final bool demo;

  bool get scored => newcomerFriendly > 0;

  /// Moves the dates, so the demo data never goes stale.
  Notice shiftedBy(Duration d) => Notice(
        id: id,
        title: title,
        summary: summary,
        category: category,
        agency: agency,
        noticeType: noticeType,
        setAside: setAside,
        naics: naics,
        city: city,
        state: state,
        due: due?.add(d),
        posted: posted?.add(d),
        scale: scale,
        needsClearance: needsClearance,
        newcomerFriendly: newcomerFriendly,
        barriers: barriers,
        evidence: evidence,
        description: description,
        samUrl: samUrl,
        demo: demo,
      );
  bool get isSourcesSought => noticeType.toLowerCase().contains('sources sought');

  factory Notice.fromJson(Map<String, dynamic> j) {
    String s(String k) => (j[k] ?? '').toString().trim();
    List<dynamic> list(String k) => j[k] is List ? j[k] as List<dynamic> : const [];
    final score = j['newcomer_friendly'];
    return Notice(
      id: s('id'),
      title: s('title'),
      summary: s('summary').isEmpty ? s('title') : s('summary'),
      category: s('category').isEmpty ? 'Unclear' : s('category'),
      agency: s('agency'),
      noticeType: s('notice_type'),
      setAside: s('set_aside'),
      naics: s('naics'),
      city: s('city'),
      state: s('state').toUpperCase(),
      due: DateTime.tryParse(s('due')),
      posted: DateTime.tryParse(s('posted')),
      scale: s('scale'),
      needsClearance: j['needs_clearance'] == true,
      newcomerFriendly: score is num ? score.toInt().clamp(0, 5).toInt() : 0,
      barriers: list('barriers').map((e) => e.toString()).where((e) => e.isNotEmpty).toList(),
      evidence: list('evidence')
          .whereType<Map>()
          .map((e) => Evidence.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.quote.isNotEmpty)
          .toList(),
      description: s('description'),
      samUrl: s('sam_url'),
      demo: j['demo'] == true,
    );
  }

  /// The fields sent to Ember when writing a brief.
  Map<String, dynamic> toPromptJson() => {
        'title_as_posted': title,
        'summary': summary,
        'category': category,
        'agency': agency,
        'notice_type': noticeType,
        'set_aside': setAside,
        'naics': naics,
        'place': [city, state].where((e) => e.isNotEmpty).join(', '),
        'response_due': due?.toIso8601String(),
        'scale': scale,
        'needs_clearance': needsClearance,
        'barriers': barriers,
      };
}

/// Reads the pipeline's output: `{"notices": [...]}` or a bare list.
List<Notice> parseNoticesFile(String raw) {
  final decoded = jsonDecode(raw);
  final list = decoded is Map ? decoded['notices'] : decoded;
  if (list is! List) {
    throw const FormatException('Expected a "notices" list');
  }
  return list
      .whereType<Map>()
      .map((e) => Notice.fromJson(Map<String, dynamic>.from(e)))
      .where((n) => n.id.isNotEmpty)
      .toList();
}
