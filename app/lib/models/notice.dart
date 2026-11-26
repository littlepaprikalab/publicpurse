import 'dart:convert';
import 'dart:typed_data';

import 'awards.dart';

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

/// Plain day (no time), so day math never drifts across time zones.
DateTime? _day(Object? v) {
  final d = DateTime.tryParse((v ?? '').toString().trim());
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Whole calendar days from [a] to [b], ignoring the time of day. Computed in
/// UTC, so a daylight-saving change (a 23- or 25-hour day) can't drop a day.
int daysBetween(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// [d] plus [n] calendar days (not n x 24 hours).
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// A contract notice after the pipeline (or the demo file) organized it.
class Notice {
  const Notice({
    required this.id,
    required this.title,
    required this.summary,
    required this.category,
    this.noticeId = '',
    this.solNumber = '',
    this.agency = '',
    this.noticeType = '',
    this.setAside = '',
    this.naics = '',
    this.city = '',
    this.state = '',
    this.country = '',
    this.lat,
    this.lon,
    this.placeNote = '',
    this.placeSource = '',
    this.due,
    this.posted,
    this.firstPosted,
    this.amended = false,
    this.samUrl = '',
    this.contactName = '',
    this.contactEmail = '',
    this.enriched = false,
    this.workType = '',
    this.scale = '',
    this.value = '',
    this.valueUsd,
    this.needsClearance = false,
    this.newcomerFriendly = 0,
    this.barriers = const [],
    this.siteVisit,
    this.questionsDue,
    this.evidence = const [],
    this.unverified = const [],
    this.description = '',
    this.demo = false,
  });

  /// Stable across amendments (the pipeline groups versions by solicitation).
  final String id;

  /// The latest SAM.gov notice id, for API lookups. Falls back to [id].
  final String noticeId;
  final String solNumber;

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

  /// The country code when the work is abroad ("DEU"); empty for U.S. work.
  final String country;
  final double? lat;
  final double? lon;

  /// "office" when the notice named no place and the contracting office's city is shown.
  final String placeNote;

  /// Where the place came from: "sam" (the notice's form), "ember" (read from
  /// the text, quote verified) or "office". Empty in older files.
  final String placeSource;
  final DateTime? due;

  /// Date of the latest version (the "modified" date for alerts).
  final DateTime? posted;
  final DateTime? firstPosted;
  final bool amended;
  final String samUrl;
  final String contactName;
  final String contactEmail;

  /// True when Ember read the full description.
  final bool enriched;
  final String workType;
  final String scale;

  /// The dollar value as the notice states it, and code's reading of it.
  final String value;
  final double? valueUsd;
  final bool needsClearance;

  /// 1 (hard for a first-time bidder) to 5 (very doable). 0 means not scored.
  final int newcomerFriendly;
  final List<String> barriers;
  final DateTime? siteVisit;
  final DateTime? questionsDue;
  final List<Evidence> evidence;

  /// Fields Ember filled whose quote didn't check out.
  final List<String> unverified;
  final String description;
  final bool demo;

  bool get scored => newcomerFriendly > 0;
  bool get hasPlace => lat != null && lon != null;
  String get place => [city, state.isNotEmpty ? state : country].where((e) => e.isNotEmpty).join(', ');

  /// The place as shown to people: an office's city says it's the office's.
  String get placeShown => place.isEmpty || placeNote != 'office' ? place : '$place (office)';
  String get samId => noticeId.isNotEmpty ? noticeId : id;

  String get _type => noticeType.toLowerCase();
  bool get isSourcesSought => _type.contains('sources sought') || _type.contains('rfi') || _type.contains('request for information');
  bool get isPresolicitation => _type.contains('presolicitation');
  bool get isSolicitation => _type.contains('solicitation') && !isPresolicitation;

  /// Short label for the stage, with a plain gloss where the term is jargon.
  String get stageLabel {
    if (isSourcesSought) return 'Sources sought';
    if (isPresolicitation) return 'Presolicitation';
    if (_type.contains('combined')) return 'Combined';
    if (_type.contains('special')) return 'Special notice';
    if (isSolicitation) return 'Solicitation';
    return noticeType;
  }

  /// Whole days from [today] to the deadline; null when there's no deadline.
  int? daysLeft(DateTime today) => due == null ? null : daysBetween(today, due!);

  String? quoteFor(String field) {
    for (final e in evidence) {
      if (e.field == field) return e.quote;
    }
    return null;
  }

  /// Moves every date, so the demo data never goes stale.
  Notice shiftedBy(Duration d) => copyWith(
        due: due?.add(d),
        posted: posted?.add(d),
        firstPosted: firstPosted?.add(d),
        siteVisit: siteVisit?.add(d),
        questionsDue: questionsDue?.add(d),
      );

  Notice copyWith({
    DateTime? due,
    DateTime? posted,
    DateTime? firstPosted,
    DateTime? siteVisit,
    DateTime? questionsDue,
    String? description,
    bool? amended,
  }) =>
      Notice(
        id: id,
        noticeId: noticeId,
        solNumber: solNumber,
        title: title,
        summary: summary,
        category: category,
        agency: agency,
        noticeType: noticeType,
        setAside: setAside,
        naics: naics,
        city: city,
        state: state,
        country: country,
        lat: lat,
        lon: lon,
        placeNote: placeNote,
        placeSource: placeSource,
        due: due ?? this.due,
        posted: posted ?? this.posted,
        firstPosted: firstPosted ?? this.firstPosted,
        amended: amended ?? this.amended,
        samUrl: samUrl,
        contactName: contactName,
        contactEmail: contactEmail,
        enriched: enriched,
        workType: workType,
        scale: scale,
        value: value,
        valueUsd: valueUsd,
        needsClearance: needsClearance,
        newcomerFriendly: newcomerFriendly,
        barriers: barriers,
        siteVisit: siteVisit ?? this.siteVisit,
        questionsDue: questionsDue ?? this.questionsDue,
        evidence: evidence,
        unverified: unverified,
        description: description ?? this.description,
        demo: demo,
      );

  factory Notice.fromJson(Map<String, dynamic> j) {
    String s(String k) => (j[k] ?? '').toString().trim();
    List<dynamic> list(String k) => j[k] is List ? j[k] as List<dynamic> : const [];
    double? num_(String k) => j[k] is num ? (j[k] as num).toDouble() : null;
    final score = j['newcomer_friendly'];
    return Notice(
      id: s('id'),
      noticeId: s('notice_id'),
      solNumber: s('sol_number'),
      title: s('title'),
      summary: s('summary').isEmpty ? s('title') : s('summary'),
      category: s('category').isEmpty ? 'Unclear' : s('category'),
      agency: s('agency'),
      noticeType: s('notice_type'),
      setAside: s('set_aside'),
      naics: s('naics'),
      city: s('city'),
      state: s('state').toUpperCase(),
      country: s('country').toUpperCase(),
      lat: num_('lat'),
      lon: num_('lon'),
      placeNote: s('place_note'),
      placeSource: s('place_source'),
      due: _day(j['due']),
      posted: _day(j['posted']),
      firstPosted: _day(j['first_posted']),
      amended: j['amended'] == true,
      samUrl: s('sam_url'),
      contactName: s('contact_name'),
      contactEmail: s('contact_email'),
      enriched: j['enriched'] == true,
      workType: s('work_type'),
      scale: s('scale'),
      value: s('value'),
      valueUsd: num_('value_usd'),
      needsClearance: j['needs_clearance'] == true,
      newcomerFriendly: score is num ? score.toInt().clamp(0, 5) : 0,
      barriers: list('barriers').map((e) => e.toString()).where((e) => e.isNotEmpty).toList(),
      siteVisit: _day(j['site_visit']),
      questionsDue: _day(j['questions_due']),
      evidence: list('evidence')
          .whereType<Map>()
          .map((e) => Evidence.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.quote.isNotEmpty)
          .toList(),
      unverified: list('unverified').map((e) => e.toString()).toList(),
      description: s('description'),
      demo: j['demo'] == true,
    );
  }

  /// The fields sent to Ember when writing a brief or answering a question.
  Map<String, dynamic> toPromptJson() => {
        'title_as_posted': title,
        'summary': summary,
        'category': category,
        'agency': agency,
        'notice_type': noticeType,
        'solicitation_number': solNumber,
        'set_aside': setAside,
        'naics': naics,
        // An office's city is not where the work is: say so, or Ember places the work there.
        'place': placeNote == 'office' ? null : place,
        if (placeNote == 'office' && place.isNotEmpty) 'contracting_office_city': place,
        'response_due': due?.toIso8601String().substring(0, 10),
        'site_visit': siteVisit?.toIso8601String().substring(0, 10),
        'questions_due': questionsDue?.toIso8601String().substring(0, 10),
        'scale': scale,
        'value': value,
        'needs_clearance': needsClearance,
        'barriers': barriers,
      };
}

/// One line of work, with Ember's one-liner and code's counts.
class CategoryInfo {
  const CategoryInfo({
    required this.name,
    this.group = 'Other',
    this.open = 0,
    this.weekAgo,
    this.naics = '',
    this.oneLiner = '',
    this.themes = const [],
    this.national,
    this.states = const {},
    this.openAtData,
  });

  final String name;
  final String group;

  /// Open in the edition (home state).
  final int open;

  /// Open in the edition 7 days before the data date, if known.
  final int? weekAgo;
  final String naics;

  /// Ember's words; never contains a number. Counts are added by code.
  final String oneLiner;
  final List<(String, int)> themes;

  /// Open nationwide, and by state where the notice names one.
  final int? national;
  final Map<String, int> states;

  /// [open] on the data date, before notices that closed since were taken out.
  /// The week change compares the data date with 7 days before it, not today.
  final int? openAtData;

  /// Weekly change in percent, or null when there's nothing to compare.
  double? get weekChangePct {
    final w = weekAgo;
    if (w == null || w == 0) return null;
    return ((openAtData ?? open) - w) * 100 / w;
  }

  factory CategoryInfo.fromJson(Map<String, dynamic> j) {
    final themes = <(String, int)>[];
    for (final t in (j['themes'] is List ? j['themes'] as List : const [])) {
      if (t is List && t.length == 2 && t[1] is num) themes.add((t[0].toString(), (t[1] as num).toInt()));
    }
    final states = <String, int>{};
    if (j['states'] is Map) {
      (j['states'] as Map).forEach((k, v) {
        if (v is num) states[k.toString()] = v.toInt();
      });
    }
    return CategoryInfo(
      name: (j['name'] ?? '').toString(),
      group: (j['group'] ?? 'Other').toString(),
      open: j['open'] is num ? (j['open'] as num).toInt() : 0,
      weekAgo: j['week_ago'] is num ? (j['week_ago'] as num).toInt() : null,
      naics: (j['naics'] ?? '').toString(),
      oneLiner: (j['one_liner'] ?? '').toString(),
      themes: themes,
      national: j['national'] is num ? (j['national'] as num).toInt() : null,
      states: states,
    );
  }
}

/// Everything in one notices.json.
class Snapshot {
  const Snapshot({
    required this.notices,
    this.categories = const [],
    this.dataDate,
    this.generatedAt,
    this.editionState = '',
    this.editionName = '',
    this.source = '',
    this.costUsd = 0,
    this.readCount = 0,
    this.nationalTotal,
    this.nationalPlaced,
    this.demo = false,
    this.awards,
    this.allStates = false,
  });

  final List<Notice> notices;
  final List<CategoryInfo> categories;

  /// The day the data describes ("data from Nov 25").
  final DateTime? dataDate;
  final DateTime? generatedAt;
  final String editionState;
  final String editionName;
  final String source;
  final double costUsd;

  /// How many open notices Ember sorted ("read 10,226 notices").
  final int readCount;
  final int? nationalTotal;
  final int? nationalPlaced;
  final bool demo;

  /// Past awards like each notice (USAspending + SAM award notices), if the pipeline added them.
  final AwardsIndex? awards;

  bool get hasNational => nationalTotal != null;

  /// A file covering every state: the pipeline's national edition says so with an empty
  /// edition state. A file with no edition at all (older, or a custom link) is not one.
  final bool allStates;

  /// Where the file's notices are, in words: "Texas", or "the US".
  String get editionPlace => allStates
      ? 'the US'
      : editionName.isNotEmpty
          ? editionName
          : (editionState.isNotEmpty ? editionState : 'this data');

  /// The state to mark as home on maps: the edition's, or for an all-states file the business's own.
  String homeState(String businessState) => allStates ? businessState : editionState;

  AwardsView? awardsFor(Notice n) => awards?.forNotice(n.id, n.naics, n.state);

  CategoryInfo? category(String name) {
    for (final c in categories) {
      if (c.name == name) return c;
    }
    return null;
  }

  /// The file's counts are as of its data date; lists count from [today]. Takes out
  /// the notices that have closed since, so a category's count, its state tiles and
  /// its list agree. Exact for an all-states file, which holds every notice it counts.
  /// A state edition holds only its own notices, so there only the home state's counts
  /// move; other states' tiles and the nationwide count stay as of the data date.
  Snapshot recountAsOf(DateTime today) {
    final d = dataDate;
    if (d == null || !today.isAfter(d)) return this;
    final closed = <String, int>{};
    final closedIn = <String, Map<String, int>>{};
    var total = 0;
    for (final n in notices) {
      if ((n.daysLeft(today) ?? 0) >= 0) continue;
      total++;
      closed[n.category] = (closed[n.category] ?? 0) + 1;
      final byState = closedIn.putIfAbsent(n.category, () => {});
      byState[n.state] = (byState[n.state] ?? 0) + 1;
    }
    if (total == 0) return this;
    int less(int a, int b) => a - b < 0 ? 0 : a - b;
    final cats = [
      for (final c in categories)
        CategoryInfo(
          name: c.name,
          group: c.group,
          open: less(c.open, closed[c.name] ?? 0),
          weekAgo: c.weekAgo,
          naics: c.naics,
          oneLiner: c.oneLiner,
          themes: c.themes,
          national: c.national == null ? null : less(c.national!, closed[c.name] ?? 0),
          openAtData: c.openAtData ?? c.open,
          states: {
            for (final e in c.states.entries)
              if (less(e.value, closedIn[c.name]?[e.key] ?? 0) > 0) e.key: less(e.value, closedIn[c.name]?[e.key] ?? 0),
          },
        ),
    ];
    return Snapshot(
      notices: notices,
      categories: cats,
      dataDate: dataDate,
      generatedAt: generatedAt,
      editionState: editionState,
      editionName: editionName,
      source: source,
      costUsd: costUsd,
      readCount: readCount,
      nationalTotal: nationalTotal == null ? null : less(nationalTotal!, total),
      nationalPlaced: nationalPlaced == null ? null : cats.fold<int>(0, (a, c) => a + c.states.values.fold<int>(0, (x, y) => x + y)),
      demo: demo,
      awards: awards,
      allStates: allStates,
    );
  }

  Snapshot shiftedBy(Duration d) => Snapshot(
        notices: [for (final n in notices) n.shiftedBy(d)],
        categories: categories,
        dataDate: dataDate?.add(d),
        generatedAt: generatedAt?.add(d),
        editionState: editionState,
        editionName: editionName,
        source: source,
        costUsd: costUsd,
        readCount: readCount,
        nationalTotal: nationalTotal,
        nationalPlaced: nationalPlaced,
        demo: demo,
        awards: awards?.shiftedBy(d),
        allStates: allStates,
      );
}

/// [parseSnapshot] from the file's bytes (UTF-8), so the text is decoded in the parsing isolate.
Snapshot parseSnapshotBytes(Uint8List bytes) => parseSnapshot(utf8.decode(bytes, allowMalformed: true));

/// Reads the pipeline's output (`{"notices": [...], ...}`) or a bare list.
/// Top-level so it can run in a background isolate with `compute`.
Snapshot parseSnapshot(String raw) {
  final decoded = jsonDecode(raw);
  final list = decoded is Map ? decoded['notices'] : decoded;
  if (list is! List) {
    throw const FormatException('Expected a "notices" list');
  }
  final meta = decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
  final seen = <String>{};
  final notices = <Notice>[];
  final incumbents = <String, PastAward>{};
  for (final e in list.whereType<Map>()) {
    try {
      final n = Notice.fromJson(Map<String, dynamic>.from(e));
      // Skip rows with no id or a repeated id rather than failing the whole file.
      if (n.id.isNotEmpty && seen.add(n.id)) {
        notices.add(n);
        final inc = e['incumbent'];
        if (inc is Map && (inc['who'] ?? '').toString().trim().isNotEmpty) incumbents[n.id] = PastAward.fromJson(Map<String, dynamic>.from(inc));
      }
    } catch (_) {
      // One malformed row shouldn't hide every other notice.
    }
  }
  final cats = <CategoryInfo>[
    for (final c in (meta['categories'] is List ? meta['categories'] as List : const []).whereType<Map>())
      CategoryInfo.fromJson(Map<String, dynamic>.from(c)),
  ];
  final edition = meta['edition'] is Map ? meta['edition'] as Map : const {};
  final national = meta['national'] is Map ? meta['national'] as Map : null;
  final counts = meta['counts'] is Map ? meta['counts'] as Map : const {};
  final demo = notices.isNotEmpty && notices.every((n) => n.demo);
  return Snapshot(
    notices: notices,
    categories: cats.isEmpty ? _categoriesFrom(notices) : cats,
    dataDate: _day(meta['data_date']) ?? _day(meta['generated_at']),
    generatedAt: DateTime.tryParse((meta['generated_at'] ?? '').toString()),
    editionState: (edition['state'] ?? '').toString(),
    editionName: (edition['name'] ?? '').toString(),
    allStates: edition.containsKey('state') && (edition['state'] ?? '').toString().trim().isEmpty,
    source: (meta['source'] ?? '').toString(),
    costUsd: meta['cost_usd'] is num ? (meta['cost_usd'] as num).toDouble() : 0,
    readCount: counts['open'] is num ? (counts['open'] as num).toInt() : notices.length,
    nationalTotal: national?['total'] is num ? (national!['total'] as num).toInt() : null,
    nationalPlaced: national?['place_stated'] is num ? (national!['place_stated'] as num).toInt() : null,
    demo: demo,
    awards: _awards(meta['awards'], incumbents),
  );
}

/// A broken awards block only loses the awards, never the notices.
AwardsIndex? _awards(Object? raw, Map<String, PastAward> incumbents) {
  try {
    return AwardsIndex.fromJson(raw, incumbents);
  } catch (_) {
    return null;
  }
}

/// An older file without categories[]: count them from the notices.
List<CategoryInfo> _categoriesFrom(List<Notice> notices) {
  final counts = <String, int>{};
  for (final n in notices) {
    counts[n.category] = (counts[n.category] ?? 0) + 1;
  }
  return [for (final e in counts.entries) CategoryInfo(name: e.key, open: e.value)];
}

/// Kept for callers that only need the list.
List<Notice> parseNoticesFile(String raw) => parseSnapshot(raw).notices;
