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

/// What the user (or Ember, from their words) wants to see: the work, never the
/// place. Where comes only from the where control (a city with its state).
class Filters {
  const Filters({
    this.category,
    this.stage,
    this.noClearance = false,
    this.newcomerMin = 0,
    this.dueWithinDays = 0,
    this.near,
    this.nearLat,
    this.nearLon,
  });

  final String? category;

  /// Notice type, e.g. "Sources sought".
  final String? stage;
  final bool noClearance;

  /// 0 means any score.
  final int newcomerMin;

  /// 0 means any deadline.
  final int dueWithinDays;

  /// The picked place to rank by distance from ("San Antonio, TX"). Set by code
  /// from the where control, never read from the search's words.
  final String? near;
  final double? nearLat;
  final double? nearLon;

  bool get nearPlaced => nearLat != null && nearLon != null;

  static const Filters none = Filters();

  bool get isEmpty => category == null && stage == null && !noClearance && newcomerMin == 0 && dueWithinDays == 0;

  Filters copyWith({
    Object? category = _keep,
    Object? stage = _keep,
    bool? noClearance,
    int? newcomerMin,
    int? dueWithinDays,
    Object? near = _keep,
    Object? nearLat = _keep,
    Object? nearLon = _keep,
  }) {
    return Filters(
      category: identical(category, _keep) ? this.category : category as String?,
      stage: identical(stage, _keep) ? this.stage : stage as String?,
      noClearance: noClearance ?? this.noClearance,
      newcomerMin: newcomerMin ?? this.newcomerMin,
      dueWithinDays: dueWithinDays ?? this.dueWithinDays,
      near: identical(near, _keep) ? this.near : near as String?,
      nearLat: identical(nearLat, _keep) ? this.nearLat : nearLat as double?,
      nearLon: identical(nearLon, _keep) ? this.nearLon : nearLon as double?,
    );
  }

  bool matches(Notice n, {DateTime? now}) {
    if (category != null && n.category != category) return false;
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

  /// Builds filters from Ember's JSON, keeping only values the data has. Any place
  /// or state Ember names is ignored: where is the where control's job.
  factory Filters.fromJson(Map<String, dynamic> j, {List<String> categories = const []}) {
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
    return Filters(
      category: pick(j['category'], categories),
      stage: pick(j['stage'], const []),
      noClearance: j['needs_clearance'] == false,
      newcomerMin: n(j['newcomer_min'], 5),
      dueWithinDays: n(j['due_within_days'], 365),
    );
  }

  Map<String, dynamic> toJson() => {
        if (category != null) 'category': category,
        if (stage != null) 'stage': stage,
        if (noClearance) 'needs_clearance': false,
        if (newcomerMin > 0) 'newcomer_min': newcomerMin,
        if (dueWithinDays > 0) 'due_within_days': dueWithinDays,
      };
}

/// Miles bands from the picked place: closest band first, then best fit inside it.
const kNearBands = [25, 50, 100, 200];

/// Sorts a copy of [list].
List<Notice> sortNotices(List<Notice> list, Filters f, SortMode mode) {
  final out = List<Notice>.of(list);
  // With a picked place, rank by distance band (the place of work only; an office's
  // city doesn't count). Notices that don't say where come last.
  int nearScore(Notice n) {
    if (!f.nearPlaced || n.lat == null || n.lon == null || n.placeNote == 'office') return 0;
    final mi = milesBetween(f.nearLat!, f.nearLon!, n.lat!, n.lon!);
    final band = kNearBands.indexWhere((b) => mi <= b);
    return band < 0 ? 1 : kNearBands.length + 1 - band;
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

  // Each notice's band once, not twice per comparison (10,000 notices: ~130,000 comparisons).
  final near = mode == SortMode.bestFit && f.nearPlaced ? {for (final n in out) n.id: nearScore(n)} : const <String, int>{};
  out.sort((a, b) {
    if (mode == SortMode.dueSoon) {
      final d = byDue(a, b);
      return d != 0 ? d : b.newcomerFriendly - a.newcomerFriendly;
    }
    if (mode == SortMode.newest) {
      final p = byPosted(a, b);
      return p != 0 ? p : byDue(a, b);
    }
    final na = near[a.id] ?? 0, nb = near[b.id] ?? 0;
    if (na != nb) return nb - na;
    if (a.newcomerFriendly != b.newcomerFriendly) {
      return b.newcomerFriendly - a.newcomerFriendly;
    }
    return byDue(a, b);
  });
  return out;
}
