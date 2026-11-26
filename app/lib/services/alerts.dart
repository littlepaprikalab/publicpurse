import '../models/memory.dart';
import '../models/notice.dart';
import '../models/profile.dart';
import 'insights.dart';

/// Alerts are computed on the device by diffing two snapshots (no server push):
/// - amended: same id, later version date, and it's saved or in your lines;
/// - new match: a good fit that wasn't in the last snapshot.
///
/// On the very first look there's no earlier snapshot, so "since yesterday"
/// is read from the file itself: versions and first postings in the last 2 days.
List<AlertItem> diffSnapshots({
  required Snapshot now,
  required SeenSnapshot? seen,
  required Profile profile,
  required Set<String> savedIds,
  required DateTime today,
  required String source,
}) {
  final date = now.dataDate ?? dayOf(today);
  if (seen != null && seen.source == source && dayOf(seen.dataDate) == dayOf(date)) return const [];
  final firstLook = seen == null || seen.source != source;
  bool cares(Notice n) => savedIds.contains(n.id) || profile.lines.contains(n.category);
  bool recent(DateTime? d) => d != null && dayOf(date).difference(d).inDays <= 1;

  final out = <AlertItem>[];
  for (final n in now.notices) {
    if ((n.daysLeft(today) ?? 0) < 0) continue;
    final was = firstLook ? null : seen.posted[n.id]?.split('|');
    final wasPosted = was == null ? null : DateTime.tryParse(was[0]);
    final wasDue = was == null || was.length < 2 ? null : DateTime.tryParse(was[1]);
    final amended = firstLook
        ? n.amended && recent(n.posted)
        : wasPosted != null && n.posted != null && n.posted!.isAfter(wasPosted);
    if (amended && cares(n)) {
      final moved = wasDue != null && n.due != null && dayOf(wasDue) != n.due;
      out.add(AlertItem(
        kind: AlertKind.amended,
        id: n.id,
        summary: n.summary,
        dataDate: date,
        detail: moved ? 'Due date moved to ${_md(n.due!)}' : 'Amended ${_md(n.posted ?? date)}',
      ));
      continue;
    }
    final isNew = firstLook ? recent(n.firstPosted) : !seen.posted.containsKey(n.id);
    if (isNew && checkFit(n, profile, today).ok) {
      out.add(AlertItem(kind: AlertKind.newMatch, id: n.id, summary: n.summary, dataDate: date));
    }
  }
  return out;
}

SeenSnapshot remember(Snapshot s, DateTime today, String source) => SeenSnapshot(
      s.dataDate ?? dayOf(today),
      {
        for (final n in s.notices)
          n.id: '${_iso(n.posted ?? s.dataDate ?? today)}|${n.due == null ? '' : _iso(n.due!)}',
      },
      source,
    );

String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _md(DateTime d) => '${_months[d.month - 1]} ${d.day}';

/// Keeps unread alerts first, newest data first, and at most [max].
List<AlertItem> mergeAlerts(List<AlertItem> old, List<AlertItem> fresh, {int max = 50}) {
  final byKey = {for (final a in old) a.key: a};
  for (final a in fresh) {
    byKey.putIfAbsent(a.key, () => a);
  }
  final all = byKey.values.toList()
    ..sort((a, b) {
      if (a.read != b.read) return a.read ? 1 : -1;
      return b.dataDate.compareTo(a.dataDate);
    });
  return all.take(max).toList();
}
