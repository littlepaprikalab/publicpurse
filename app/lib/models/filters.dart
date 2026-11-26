import 'geo.dart';
import 'notice.dart';

const Object _keep = Object();

enum SortMode { bestFit, dueSoon, newest }

extension SortModeLabel on SortMode {
  String get label => switch (this) {
        SortMode.bestFit => 'Best fit',
        SortMode.dueSoon => 'Due soonest',
        SortMode.newest => 'Newest',
      };
}

/// What the user (or Ember, from their words) wants to see.
class Filters {
  const Filters({
    this.category,
    this.state,
    this.stage,
    this.noClearance = false,
    this.newcomerMin = 0,
    this.dueWithinDays = 0,
    this.near,
    this.nearLat,
    this.nearLon,
    this.nearMe = false,
  });

  final String? category;
  final String? state;

  /// Notice type, e.g. "Sources sought".
  final String? stage;
  final bool noClearance;

  /// 0 means any score.
  final int newcomerMin;

  /// 0 means any deadline.
  final int dueWithinDays;

  /// The place to rank by: "San Antonio, TX" when the city table found it
  /// ([nearLat]/[nearLon] set: closest first), else the words typed (text match).
  final String? near;
  final double? nearLat;
  final double? nearLon;

  /// "near me": the business's own city and radius.
  final bool nearMe;

  bool get nearPlaced => nearLat != null && nearLon != null;

  static const Filters none = Filters();

  bool get isEmpty =>
      category == null &&
      state == null &&
      stage == null &&
      !noClearance &&
      newcomerMin == 0 &&
      dueWithinDays == 0 &&
      (near ?? '').isEmpty;

  Filters copyWith({
    Object? category = _keep,
    Object? state = _keep,
    Object? stage = _keep,
    bool? noClearance,
    int? newcomerMin,
    int? dueWithinDays,
    Object? near = _keep,
    Object? nearLat = _keep,
    Object? nearLon = _keep,
    bool? nearMe,
  }) {
    return Filters(
      category: identical(category, _keep) ? this.category : category as String?,
      state: identical(state, _keep) ? this.state : state as String?,
      stage: identical(stage, _keep) ? this.stage : stage as String?,
      noClearance: noClearance ?? this.noClearance,
      newcomerMin: newcomerMin ?? this.newcomerMin,
      dueWithinDays: dueWithinDays ?? this.dueWithinDays,
      near: identical(near, _keep) ? this.near : near as String?,
      nearLat: identical(nearLat, _keep) ? this.nearLat : nearLat as double?,
      nearLon: identical(nearLon, _keep) ? this.nearLon : nearLon as double?,
      nearMe: nearMe ?? this.nearMe,
    );
  }

  /// [ignorePlace] skips category and state, for counting where work is.
  bool matches(Notice n, {bool ignorePlace = false, DateTime? now}) {
    if (!ignorePlace) {
      if (category != null && n.category != category) return false;
      if (state != null && n.state != state) return false;
    }
    if (stage != null && n.noticeType.toLowerCase() != stage!.toLowerCase()) return false;
    if (noClearance && n.needsClearance) return false;
    if (newcomerMin > 0 && n.newcomerFriendly < newcomerMin) return false;
    if (dueWithinDays > 0) {
      final due = n.due;
      if (due == null) return false;
      final today = now ?? DateTime.now();
      final days = daysBetween(today, due);
      if (days < 0 || days > dueWithinDays) return false;
    }
    return true;
  }

  /// Builds filters from Ember's JSON, keeping only values the data has.
  factory Filters.fromJson(
    Map<String, dynamic> j, {
    List<String> categories = const [],
    List<String> states = const [],
  }) {
    String? pick(Object? v, List<String> allowed) {
      if (v is! String || v.trim().isEmpty) return null;
      final t = v.trim();
      if (allowed.isEmpty) return t;
      for (final a in allowed) {
        if (a.toLowerCase() == t.toLowerCase()) return a;
      }
      return null;
    }

    int n(Object? v, int max) => v is num ? v.toInt().clamp(0, max).toInt() : 0;
    final near = j['near'];
    return Filters(
      category: pick(j['category'], categories),
      state: pick(j['state'], states),
      stage: pick(j['stage'], const []),
      noClearance: j['needs_clearance'] == false,
      newcomerMin: n(j['newcomer_min'], 5),
      dueWithinDays: n(j['due_within_days'], 365),
      near: near is String && near.trim().isNotEmpty && !_nearMe.contains(near.trim().toLowerCase()) ? near.trim().toLowerCase() : null,
      nearMe: near is String && _nearMe.contains(near.trim().toLowerCase()),
    );
  }

  Map<String, dynamic> toJson() => {
        if (category != null) 'category': category,
        if (state != null) 'state': state,
        if (stage != null) 'stage': stage,
        if ((near ?? '').isNotEmpty) 'near': near,
        if (noClearance) 'needs_clearance': false,
        if (newcomerMin > 0) 'newcomer_min': newcomerMin,
        if (dueWithinDays > 0) 'due_within_days': dueWithinDays,
      };
}

/// Words that mean "where I am" (kept here so the model doesn't import services).
const _nearMe = {'me', 'here', 'us', 'home', 'my area', 'my city', 'my location', 'my business', 'my town'};

/// Miles bands for "near" a placed city: closest band first, then best fit inside it.
const kNearBands = [25, 50, 100, 200];

/// Sorts a copy of [list].
List<Notice> sortNotices(List<Notice> list, Filters f, SortMode mode) {
  final out = List<Notice>.of(list);
  final near = (f.near ?? '').toLowerCase();
  // A placed city ranks by distance band (the place of work only; an office's city
  // doesn't count); an unplaced one by the city name in the notice.
  int nearScore(Notice n) {
    if (f.nearPlaced) {
      if (n.lat == null || n.lon == null || n.placeNote == 'office') return 0;
      final mi = milesBetween(f.nearLat!, f.nearLon!, n.lat!, n.lon!);
      final band = kNearBands.indexWhere((b) => mi <= b);
      return band < 0 ? 1 : kNearBands.length + 1 - band;
    }
    return near.isNotEmpty && n.city.toLowerCase().contains(near.split(',').first) ? 1 : 0;
  }

  int byDue(Notice a, Notice b) {
    final da = a.due, db = b.due;
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return da.compareTo(db);
  }

  int byPosted(Notice a, Notice b) {
    final pa = a.posted, pb = b.posted;
    if (pa == null && pb == null) return 0;
    if (pa == null) return 1;
    if (pb == null) return -1;
    return pb.compareTo(pa);
  }

  out.sort((a, b) {
    if (mode == SortMode.dueSoon) {
      final d = byDue(a, b);
      return d != 0 ? d : b.newcomerFriendly - a.newcomerFriendly;
    }
    if (mode == SortMode.newest) {
      final p = byPosted(a, b);
      return p != 0 ? p : byDue(a, b);
    }
    final na = nearScore(a), nb = nearScore(b);
    if (na != nb) return nb - na;
    if (a.newcomerFriendly != b.newcomerFriendly) {
      return b.newcomerFriendly - a.newcomerFriendly;
    }
    return byDue(a, b);
  });
  return out;
}
