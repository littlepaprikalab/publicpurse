/// Past awards like a notice: who won similar work (same NAICS code), for how
/// much, and who may hold this job now. From USAspending.gov and SAM.gov award
/// notices, computed by the pipeline (code, not Ember). Facts, not a price.
library;

DateTime? _day(Object? v) {
  final d = DateTime.tryParse((v ?? '').toString().trim());
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

double? _num(Object? v) => v is num && v > 0 ? v.toDouble() : null;

/// One past contract award.
class PastAward {
  const PastAward({
    required this.who,
    this.amount,
    this.value,
    this.perYear,
    this.start,
    this.end,
    this.months,
    this.agency = '',
    this.what = '',
    this.url = '',
    this.source = 'usaspending',
    this.miles,
  });

  final String who;

  /// Paid (obligated) so far.
  final double? amount;

  /// Full value with options, when reported.
  final double? value;

  /// [value] or [amount] spread over the contract's length.
  final double? perYear;
  final DateTime? start;
  final DateTime? end;
  final int? months;
  final String agency;
  final String what;
  final String url;

  /// "usaspending" or "sam" (an award notice: newest, no end date).
  final String source;

  /// From the open notice's place (incumbents only).
  final int? miles;

  bool get fromSam => source == 'sam';
  String get sourceName => fromSam ? 'SAM.gov award notice' : 'USAspending.gov';

  factory PastAward.fromJson(Map<String, dynamic> j) => PastAward(
        who: (j['who'] ?? '').toString().trim(),
        amount: _num(j['amount']),
        value: _num(j['value']),
        perYear: _num(j['per_year']),
        start: _day(j['start']),
        end: _day(j['end']),
        months: j['months'] is num ? (j['months'] as num).toInt() : null,
        agency: (j['agency'] ?? '').toString(),
        what: (j['what'] ?? '').toString(),
        url: (j['url'] ?? '').toString(),
        source: (j['source'] ?? 'usaspending').toString(),
        miles: j['miles'] is num ? (j['miles'] as num).toInt() : null,
      );

  PastAward shiftedBy(Duration d) => PastAward(
        who: who,
        amount: amount,
        value: value,
        perYear: perYear,
        start: start?.add(d),
        end: end?.add(d),
        months: months,
        agency: agency,
        what: what,
        url: url,
        source: source,
        miles: miles,
      );
}

/// Awards for one trade in one place (a state, or nationwide).
class AwardSummary {
  const AwardSummary({required this.count, this.perYear, this.perYearN = 0, this.monthsMedian, this.recent = const [], this.partial = false});

  /// All matching contracts in the period.
  final int count;

  /// Middle half and median of a year's worth: [p25, median, p75], when 3+ awards have a value and dates.
  final List<double>? perYear;
  final int perYearN;
  final int? monthsMedian;
  final List<PastAward> recent;

  /// A lookup failed: the numbers may be incomplete.
  final bool partial;

  bool get hasRange => perYear != null && perYear!.length == 3;

  static AwardSummary? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = Map<String, dynamic>.from(raw);
    final py = j['per_year'];
    return AwardSummary(
      count: j['count'] is num ? (j['count'] as num).toInt() : 0,
      perYear: py is List && py.length == 3 && py.every((x) => x is num) ? [for (final x in py) (x as num).toDouble()] : null,
      perYearN: j['per_year_n'] is num ? (j['per_year_n'] as num).toInt() : 0,
      monthsMedian: j['months_median'] is num ? (j['months_median'] as num).toInt() : null,
      recent: [
        for (final r in (j['recent'] is List ? j['recent'] as List : const []).whereType<Map>())
          if ((r['who'] ?? '').toString().trim().isNotEmpty) PastAward.fromJson(Map<String, dynamic>.from(r)),
      ],
      partial: j['partial'] == true,
    );
  }

  AwardSummary shiftedBy(Duration d) => AwardSummary(
        count: count,
        perYear: perYear,
        perYearN: perYearN,
        monthsMedian: monthsMedian,
        recent: [for (final r in recent) r.shiftedBy(d)],
        partial: partial,
      );
}

/// What the Notice screen shows for one notice.
class AwardsView {
  const AwardsView({required this.naics, required this.state, this.here, this.nationwide, this.incumbent, required this.since, this.demo = false});
  final String naics;
  final String state;

  /// This trade in the notice's state.
  final AwardSummary? here;

  /// This trade across the US.
  final AwardSummary? nationwide;

  /// Someone holding similar work for the same department nearby, still running.
  final PastAward? incumbent;
  final DateTime? since;

  /// Made-up demo awards.
  final bool demo;

  /// The range to show: the state's when it has one, else nationwide's.
  (AwardSummary, bool nationwide)? get range {
    if (here?.hasRange == true) return (here!, false);
    if (nationwide?.hasRange == true) return (nationwide!, true);
    return null;
  }

  bool get isEmpty => (here == null || here!.count == 0) && (nationwide == null || nationwide!.count == 0) && incumbent == null;
}

/// The "awards" block of notices.json.
class AwardsIndex {
  const AwardsIndex({this.byState = const {}, this.national = const {}, this.incumbents = const {}, this.since, this.fetched, this.note = '', this.demo = false});

  /// "561720|TX" -> summary.
  final Map<String, AwardSummary> byState;

  /// "561720" -> summary (no recent list).
  final Map<String, AwardSummary> national;

  /// Notice id -> likely incumbent.
  final Map<String, PastAward> incumbents;
  final DateTime? since;
  final DateTime? fetched;
  final String note;
  final bool demo;

  bool get isEmpty => byState.isEmpty && national.isEmpty;

  /// Null when the file has no awards for this notice's trade.
  AwardsView? forNotice(String id, String naics, String state) {
    if (naics.isEmpty) return null;
    final v = AwardsView(
      naics: naics,
      state: state,
      here: byState['$naics|$state'],
      nationwide: national[naics],
      incumbent: incumbents[id],
      since: since,
      demo: demo,
    );
    return v.isEmpty ? null : v;
  }

  /// Reads the block; [incumbents] come from each notice's "incumbent".
  static AwardsIndex? fromJson(Object? raw, Map<String, PastAward> incumbents) {
    if (raw is! Map) return incumbents.isEmpty ? null : AwardsIndex(incumbents: incumbents);
    Map<String, AwardSummary> read(Object? m) {
      final out = <String, AwardSummary>{};
      if (m is Map) {
        m.forEach((k, v) {
          final s = AwardSummary.fromJson(v);
          if (s != null) out[k.toString()] = s;
        });
      }
      return out;
    }

    return AwardsIndex(
      byState: read(raw['by_state']),
      national: read(raw['national']),
      incumbents: incumbents,
      since: _day(raw['since']),
      fetched: _day(raw['fetched']),
      note: (raw['note'] ?? '').toString(),
      demo: raw['demo'] == true,
    );
  }

  AwardsIndex shiftedBy(Duration d) => AwardsIndex(
        byState: {for (final e in byState.entries) e.key: e.value.shiftedBy(d)},
        national: national,
        incumbents: {for (final e in incumbents.entries) e.key: e.value.shiftedBy(d)},
        since: since?.add(d),
        fetched: fetched?.add(d),
        note: note,
        demo: demo,
      );
}
