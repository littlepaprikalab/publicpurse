// Everything the screens count, rank, bin or measure. Code, not Ember.
// Pure functions over the snapshot, the profile and "today", so each rule is
// testable and explainable ("How matching works" quotes these rules).

import '../models/geo.dart';
import '../models/notice.dart';
import '../models/profile.dart';
import '../models/states.dart';
export '../models/geo.dart' show milesBetween;

/// Miles from the business to the place of work, or null when either has no
/// place. A notice placed only by its contracting office has no known place of
/// work (the office may be far from the job), so it never counts as near.
double? distanceTo(Notice n, Profile p) =>
    (knownPlace(n) && p.hasPlace) ? milesBetween(p.lat!, p.lon!, n.lat!, n.lon!) : null;

/// The notice says where the work is (not just where the contracting office is).
bool knownPlace(Notice n) => n.hasPlace && n.placeNote != 'office';

/// The rules for "good fit", in the order "How matching works" lists them.
const kMinDaysToPrep = 7;
const kNewcomerMin = 4;
const kDueSoonDays = 14;
const kSweetSpotDays = 14;
const kChartMaxDays = 50;

class FitCheck {
  const FitCheck({required this.inLine, required this.near, required this.canBid, required this.time, this.miles});
  final bool inLine;
  final bool near;
  final bool canBid;
  final bool time;
  final double? miles;
  bool get ok => inLine && near && canBid && time;
}

/// Good fit = one of your lines AND within your radius AND a set-aside you can
/// bid on (or none) AND at least 7 days left (or no deadline yet).
FitCheck checkFit(Notice n, Profile p, DateTime today, {Set<String>? lines, int? radiusMi}) {
  final miles = distanceTo(n, p);
  final days = n.daysLeft(today);
  return FitCheck(
    inLine: (lines ?? p.lines).contains(n.category),
    near: miles != null && miles <= (radiusMi ?? p.radiusMi),
    canBid: canBid(n.setAside, p.certs),
    time: days == null || days >= kMinDaysToPrep,
    miles: miles,
  );
}

/// Best first: easier to win, then closer, then more time... but never past due.
int compareBestFirst(Notice a, Notice b, Profile p, DateTime today) {
  if (a.newcomerFriendly != b.newcomerFriendly) return b.newcomerFriendly - a.newcomerFriendly;
  final da = distanceTo(a, p), db = distanceTo(b, p);
  if (da != null && db != null && (da - db).abs() > 0.5) return da.compareTo(db);
  if (da != null && db == null) return -1;
  if (da == null && db != null) return 1;
  final ta = a.daysLeft(today) ?? 999, tb = b.daysLeft(today) ?? 999;
  if (ta != tb) return tb.compareTo(ta);
  return a.id.compareTo(b.id);
}

List<Notice> openNotices(Iterable<Notice> notices, DateTime today) =>
    notices.where((n) => (n.daysLeft(today) ?? 0) >= 0).toList();

List<Notice> goodFits(Iterable<Notice> notices, Profile p, DateTime today) {
  final out = notices.where((n) => (n.daysLeft(today) ?? 0) >= 0 && checkFit(n, p, today).ok).toList();
  out.sort((a, b) => compareBestFirst(a, b, p, today));
  return out;
}

bool isNewcomerFriendly(Notice n) => n.newcomerFriendly >= kNewcomerMin && !n.needsClearance;

bool isDueSoon(Notice n, DateTime today) {
  final d = n.daysLeft(today);
  return d != null && d >= 0 && d <= kDueSoonDays;
}

/// The three Explore numbers and shelves.
class Shelves {
  const Shelves(this.newcomer, this.dueSoon, this.sourcesSought);
  final List<Notice> newcomer;
  final List<Notice> dueSoon;
  final List<Notice> sourcesSought;
}

Shelves shelves(Iterable<Notice> notices, Profile p, DateTime today) {
  final live = openNotices(notices, today);
  int byBest(Notice a, Notice b) => compareBestFirst(a, b, p, today);
  int byDue(Notice a, Notice b) => (a.daysLeft(today) ?? 999).compareTo(b.daysLeft(today) ?? 999);
  return Shelves(
    live.where(isNewcomerFriendly).toList()..sort(byBest),
    live.where((n) => isDueSoon(n, today)).toList()..sort(byDue),
    live.where((n) => n.isSourcesSought).toList()..sort(byBest),
  );
}

// ---------------------------------------------------------------- sweet spot

/// Job size from what the notice states: dollars, square feet, acres or sites.
/// 0 small, 1 medium, 2 large.
int sizeBucket(Notice n) {
  final v = n.valueUsd;
  if (v != null) return v < 150000 ? 0 : v < 1000000 ? 1 : 2;
  final s = n.scale.toLowerCase().replaceAll(',', '');
  final sqft = RegExp(r'(\d+(?:\.\d+)?)\s*(k\s*)?(sq\.? ?ft|square feet)').firstMatch(s);
  if (sqft != null) {
    final x = double.parse(sqft.group(1)!) * (sqft.group(2) != null ? 1000 : 1);
    return x < 20000 ? 0 : x < 60000 ? 1 : 2;
  }
  final sites = RegExp(r'(\d+)\s*sites').firstMatch(s);
  if (sites != null) return int.parse(sites.group(1)!) >= 3 ? 2 : 1;
  final acres = RegExp(r'(\d+)\s*acres').firstMatch(s);
  if (acres != null) return int.parse(acres.group(1)!) < 10 ? 0 : int.parse(acres.group(1)!) < 40 ? 1 : 2;
  return 1;
}

class SpotPoint {
  const SpotPoint(this.notice, this.days, this.score, this.size, this.inSpot);
  final Notice notice;

  /// Days left, capped at [kChartMaxDays] for the x axis.
  final int days;
  final int score;
  final int size;
  final bool inSpot;
}

class SweetSpot {
  const SweetSpot(this.points, this.top3, {this.inSpotCount, this.ranked = const []});
  final List<SpotPoint> points;
  final List<Notice> top3;
  final int? inSpotCount;

  /// Everything in the spot in the top 3's order: the ones you can bid on first,
  /// so its first rows are the top 3 ("See all" continues the short list).
  final List<Notice> ranked;
  int get inSpot => inSpotCount ?? points.where((p) => p.inSpot).length;
}

/// x = days left (cap 50), y = newcomer score, size = job size.
/// Sweet spot = at least 14 days and score 4+. Top 3 = in the spot, sorted by
/// score, then distance, then days left. Notices you can't bid on stay out of the top 3.
SweetSpot sweetSpot(Iterable<Notice> notices, Profile p, DateTime today) {
  final pts = <SpotPoint>[];
  for (final n in notices) {
    final d = n.daysLeft(today);
    if (d == null || d < 0 || !n.scored) continue;
    final inSpot = d >= kSweetSpotDays && n.newcomerFriendly >= kNewcomerMin && !n.needsClearance;
    pts.add(SpotPoint(n, d > kChartMaxDays ? kChartMaxDays : d, n.newcomerFriendly, sizeBucket(n), inSpot));
  }
  final eligible = pts.where((x) => x.inSpot && canBid(x.notice.setAside, p.certs)).map((x) => x.notice).toList();
  int byTop(Notice a, Notice b) {
    if (a.newcomerFriendly != b.newcomerFriendly) return b.newcomerFriendly - a.newcomerFriendly;
    final da = distanceTo(a, p) ?? 1e9, db = distanceTo(b, p) ?? 1e9;
    if ((da - db).abs() > 0.5) return da.compareTo(db);
    final c = (b.daysLeft(today) ?? 0).compareTo(a.daysLeft(today) ?? 0);
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  eligible.sort(byTop);
  final top = eligible.take(3).toList();
  final barred = pts.where((x) => x.inSpot && !canBid(x.notice.setAside, p.certs)).map((x) => x.notice).toList()..sort(byTop);
  final ranked = [...eligible, ...barred];
  // Past a few hundred dots the chart stops being readable (and costs frames):
  // keep everything in the spot, then an even sample of the rest. The badge still counts all.
  const cap = 400;
  if (pts.length > cap) {
    final inSpot = pts.where((p) => p.inSpot).toList();
    final rest = pts.where((p) => !p.inSpot).toList();
    final room = (cap - inSpot.length).clamp(0, rest.length);
    final step = rest.length / (room == 0 ? 1 : room);
    final sample = [for (var i = 0; i < room; i++) rest[(i * step).floor()]];
    return SweetSpot([...inSpot, ...sample], top, inSpotCount: inSpot.length, ranked: ranked);
  }
  return SweetSpot(pts, top, ranked: ranked);
}

// ---------------------------------------------------------------- due when

class WeekBin {
  const WeekBin(this.label, this.from, this.to, this.notices);
  final String label;
  final int from;

  /// Inclusive; -1 means no upper end.
  final int to;
  final List<Notice> notices;
  int get count => notices.length;
  bool get tooSoon => from == 0;
}

/// Six bins by days left: this week (too soon to prep), next week, weeks 3 to 5, later.
List<WeekBin> weekBins(Iterable<Notice> notices, DateTime today) {
  const spans = [(0, 6, 'This week'), (7, 13, 'Next week'), (14, 20, 'Week 3'), (21, 27, 'Week 4'), (28, 34, 'Week 5'), (35, -1, 'Later')];
  final bins = [for (final s in spans) WeekBin(s.$3, s.$1, s.$2, [])];
  for (final n in notices) {
    final d = n.daysLeft(today);
    if (d == null || d < 0) continue;
    for (final b in bins) {
      if (d >= b.from && (b.to < 0 || d <= b.to)) {
        b.notices.add(n);
        break;
      }
    }
  }
  for (final b in bins) {
    b.notices.sort((a, c) => (a.daysLeft(today) ?? 0).compareTo(c.daysLeft(today) ?? 0));
  }
  return bins;
}

// ---------------------------------------------------------------- near you

class DistanceBand {
  const DistanceBand(this.label, this.maxMi, this.notices);
  final String label;

  /// Upper edge in miles; null for "farther".
  final double? maxMi;
  final List<Notice> notices;
}

/// Counts by distance from the business: within 25, 25 to 50, 50 to 100, farther, and no place given.
({List<DistanceBand> bands, List<Notice> unplaced}) distanceBands(Iterable<Notice> notices, Profile p) {
  final bands = [
    DistanceBand('Within 25 mi', 25, []),
    DistanceBand('25 to 50 mi', 50, []),
    DistanceBand('50 to 100 mi', 100, []),
    DistanceBand('Farther', null, []),
  ];
  final unplaced = <Notice>[];
  for (final n in notices) {
    final d = distanceTo(n, p);
    if (d == null) {
      unplaced.add(n);
      continue;
    }
    bands.firstWhere((b) => b.maxMi == null || d <= b.maxMi!).notices.add(n);
  }
  for (final b in bands) {
    b.notices.sort((a, c) => distanceTo(a, p)!.compareTo(distanceTo(c, p)!));
  }
  return (bands: bands, unplaced: unplaced);
}

/// The nearest notices outside the radius, for "nothing in your radius".
List<(Notice, double)> nearestOutside(Iterable<Notice> notices, Profile p, {int take = 3}) {
  final out = <(Notice, double)>[];
  for (final n in notices) {
    final d = distanceTo(n, p);
    if (d != null && d > p.radiusMi) out.add((n, d));
  }
  out.sort((a, b) => a.$2.compareTo(b.$2));
  return out.take(take).toList();
}

// ---------------------------------------------------------------- maps

/// Whether this data holds every notice behind a state's count: any state in an
/// all-states file; in a state edition only its own state (the rest are counts).
bool listsState(Snapshot snap, String st) => st.isNotEmpty && (snap.allStates || st == snap.editionState);

/// One line of work's open notices in one state, easiest to win first, then closest.
List<Notice> noticesInState(Iterable<Notice> open, String st, Profile p, DateTime today) =>
    open.where((n) => n.state == st).toList()..sort((a, b) => compareBestFirst(a, b, p, today));

/// Open notices by state, for the tile map and the state bars. Where the data holds
/// a state's notices, the count is those notices, so a tile's number and the list it
/// opens always agree. Other states keep the file's count.
Map<String, int> stateCounts(Map<String, int> fileCounts, Iterable<Notice> open, Snapshot snap) {
  final held = <String, int>{};
  for (final n in open) {
    if (kStateNames.containsKey(n.state) && listsState(snap, n.state)) held[n.state] = (held[n.state] ?? 0) + 1;
  }
  return {
    for (final e in fileCounts.entries)
      if (!listsState(snap, e.key)) e.key: e.value,
    ...held,
  };
}

/// Upper edges of the five color bins. The design's fixed bins (under 10,
/// 10-24, 25-49, 50-79, 80+) apply when the busiest state has 80 or more;
/// smaller data gets proportionally smaller bins, so the map still shows
/// differences. The legend prints the actual ranges.
List<int> mapThresholds(int maxCount) {
  if (maxCount >= 80) return const [10, 25, 50, 80];
  if (maxCount <= 5) return const [1, 2, 3, 4];
  final step = (maxCount / 5).ceil();
  return [step, step * 2, step * 3, step * 4];
}

int mapBin(int count, List<int> thresholds) {
  for (var i = 0; i < thresholds.length; i++) {
    if (count < thresholds[i]) return i;
  }
  return thresholds.length;
}

List<String> mapLegend(List<int> th) => [
      'under ${th[0]}',
      for (var i = 0; i < th.length - 1; i++) th[i + 1] - 1 == th[i] ? '${th[i]}' : '${th[i]}–${th[i + 1] - 1}',
      '${th.last}+',
    ];

// ---------------------------------------------------------------- empty state

/// "Nothing fits today": the single change that would add the most fits.
/// Returns (label, extra count) or null when no change helps.
/// A line of work is suggested only from the same group as the business's lines
/// ([groupOf] maps a category to its group), so a cleaner isn't told to add consulting.
(String, int)? bestChange(Iterable<Notice> notices, Profile p, DateTime today, {Map<String, String> groupOf = const {}}) {
  final live = openNotices(notices, today);
  final base = live.where((n) => checkFit(n, p, today).ok).length;
  final options = <(String, int)>[];

  for (final r in [100, 200]) {
    if (r <= p.radiusMi) continue;
    final c = live.where((n) => checkFit(n, p, today, radiusMi: r).ok).length - base;
    if (c > 0) {
      options.add(('$c more within $r mi', c));
      break;
    }
  }
  final myGroups = {for (final l in p.lines) groupOf[l] ?? ''}..remove('');
  final counts = <String, int>{};
  for (final n in live) {
    if (p.lines.contains(n.category)) continue;
    if (groupOf.isNotEmpty && !myGroups.contains(groupOf[n.category])) continue;
    if (checkFit(n, p, today, lines: {...p.lines, n.category}).ok) counts[n.category] = (counts[n.category] ?? 0) + 1;
  }
  if (counts.isNotEmpty) {
    final best = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
    final openInLine = live.where((n) => n.category == best.key).length;
    options.add(('Add ${best.key}: $openInLine open', best.value));
  }
  if (options.isEmpty) return null;
  options.sort((a, b) => b.$2.compareTo(a.$2));
  return options.first;
}

// ---------------------------------------------------------------- misc

int newThisWeek(Iterable<Notice> notices, DateTime today) =>
    notices.where((n) => n.firstPosted != null && daysBetween(n.firstPosted!, today) <= 6).length;

/// Consecutive days (ending today) the app was opened.
int streak(Iterable<DateTime> openedDays, DateTime today) {
  final days = openedDays.map(dayOf).toSet();
  var d = dayOf(today);
  var n = 0;
  while (days.contains(d)) {
    n++;
    d = addDays(d, -1);
  }
  return n;
}

/// "▲ +12%", "▼ −4%", "—".
String pctLabel(double? pct) {
  if (pct == null) return '—';
  final r = pct.round();
  if (r == 0) return '0%';
  return r > 0 ? '▲ +$r%' : '▼ −${r.abs()}%';
}
