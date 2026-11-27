import '../models/notice.dart';
import '../services/insights.dart';
import '../state/app_scope.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/charts.dart';
import '../widgets/format.dart';
import '../widgets/notice_tiles.dart';
import '../widgets/shell.dart';
import '../widgets/skin_widgets.dart';
import 'category_screen.dart';
import 'routes.dart';

/// Nationwide tile map for one line of work, or the map near the business.
class WhereScreen extends StatefulWidget {
  const WhereScreen({super.key});

  @override
  State<WhereScreen> createState() => _WhereScreenState();
}

class _WhereScreenState extends State<WhereScreen> {
  String? _cat;
  bool _near = false;
  bool _allStates = false;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    final snap = s.snapshot;
    final mine = snap.categories.where((c) => s.profile.lines.contains(c.name)).map((c) => c.name).toList();
    final others = (snap.categories.where((c) => !s.profile.lines.contains(c.name) && c.name != 'Unclear' && (c.national ?? c.open) > 0).toList()
          ..sort((a, b) => (b.national ?? b.open) - (a.national ?? a.open)))
        .map((c) => c.name);
    final cats = [...mine, ...others];
    final cat = _cat != null && cats.contains(_cat) ? _cat! : (cats.isEmpty ? '' : cats.first);
    final info = snap.category(cat) ?? CategoryInfo(name: cat);
    final home = snap.homeState(s.profile.state);
    final notices = openNotices(s.notices.where((n) => n.category == cat), s.today);
    final counts = stateCounts(info.states, notices, snap);
    final rows = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final shown = _allStates ? rows : topStates(rows, home);
    void open(String st) => openStateNotices(context, category: cat, state: st, notices: notices, count: counts[st] ?? 0);

    return Scaffold(
      backgroundColor: t.bg,
      body: ListView(
        padding: EdgeInsets.only(bottom: listBottom(context)),
        children: [
          Container(
            decoration: BoxDecoration(color: t.isPro ? t.surface : t.bg, border: t.isPro ? Border(bottom: BorderSide(color: t.line)) : null),
            padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 14, 20, 14),
            child: MaxWidth(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (t.isPro) Text('ACROSS THE US', style: t.mono(11, color: t.muted).copyWith(letterSpacing: 1.2)),
                Semantics(header: true, child: Text('Where the work is', style: t.display(t.isPro ? 30 : 36))),
              ]),
            ),
          ),
          MaxWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Segmented<bool>(
                    options: const [(false, 'All states'), (true, 'Near me')],
                    value: _near,
                    onChanged: (v) => setState(() => _near = v),
                  ),
                  Text(
                    snap.demo ? 'sample counts' : '${commas(snap.nationalPlaced ?? 0)} of ${commas(snap.nationalTotal ?? 0)} have a state',
                    style: t.body(13, color: t.muted),
                  ),
                ]),
                const SizedBox(height: 14),
                SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    children: [
                      for (final c in cats.take(14))
                        Padding(
                          padding: const EdgeInsets.only(right: 10, bottom: 4),
                          child: SkinChip(label: c, selected: c == cat, funColor: t.blue, onTap: () => setState(() => _cat = c)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (cat.isEmpty)
                  const AmberNote('No data loaded yet.')
                else if (_near)
                  ..._nearView(context, notices)
                else if (!snap.hasNational || info.states.isEmpty)
                  const AmberNote('This data has no nationwide counts.')
                else ...[
                  SkinCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                        Expanded(child: Text(cat, style: t.display(t.isPro ? 22 : 24))),
                        Text('${commas(info.national ?? 0)} open', style: t.mono(13, color: t.muted)),
                      ]),
                      const SizedBox(height: 14),
                      TileMap(counts: counts, home: home, title: cat, onTapState: open),
                    ]),
                  ),
                  const SizedBox(height: 24),
                  Builder(builder: (context) {
                    final title = Text('Most open notices', style: t.display(t.isPro ? 22 : 24));
                    final link = TextButton(
                      onPressed: () => ShellController.maybeOf(context)?.goTo(AppTab.explore, push: page(CategoryScreen(category: cat))),
                      child: Text('$cat in ${snap.editionPlace}', style: t.body(14, weight: FontWeight.w600, color: t.isPro ? t.primary : t.ink)),
                    );
                    // Large text: the link goes under the title instead of past the screen edge.
                    return largeText(context)
                        ? Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [title, link])
                        : Row(children: [Expanded(child: title), link]);
                  }),
                  Text(stateTapHint(snap), style: t.body(13, color: t.muted)),
                  const SizedBox(height: 10),
                  BarRows(
                    rows: [for (final e in shown) (kStateNames[e.key] ?? e.key, e.value)],
                    semanticsTitle: 'Most open $cat notices by state',
                    onTapRow: (i) => open(shown[i].key),
                    tapHint: (i) => listsState(snap, shown[i].key) ? 'Opens the list.' : 'Count only in this data.',
                  ),
                  if (rows.length > topStates(rows, home).length) ...[
                    const SizedBox(height: 4),
                    SeeAll(
                      label: _allStates ? 'Show fewer' : 'Show all ${rows.length} states',
                      icon: _allStates ? Icons.expand_less : Icons.expand_more,
                      onTap: () => setState(() => _allStates = !_allStates),
                    ),
                  ],
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _nearView(BuildContext context, List<Notice> notices) {
    final t = context.t;
    final s = AppScope.of(context);
    final p = s.profile;
    final within = notices.where((n) => (distanceTo(n, p) ?? 1e9) <= p.radiusMi).toList()
      ..sort((a, b) => distanceTo(a, p)!.compareTo(distanceTo(b, p)!));
    return [
      Text('${within.length} within ${p.radiusMi} mi of ${p.city.isEmpty ? 'you' : p.city}', style: t.body(16, weight: FontWeight.w600)),
      const SizedBox(height: 12),
      SkinCard(padding: const EdgeInsets.all(12), child: NearMap(notices: notices, profile: p, radiusMi: p.radiusMi)),
      const SizedBox(height: 16),
      if (within.isEmpty)
        Text('Nothing in your radius for this line of work.', style: t.body(15, color: t.muted))
      else
        RowGroup(children: [
          for (final n in within.take(10)) NoticeRow(notice: n, today: s.today, profile: p, onTap: () => openNotice(context, n)),
        ]),
      if (within.length > 10) ...[
        const SizedBox(height: 4),
        SeeAll(
          label: 'See all ${within.length} within ${p.radiusMi} mi',
          onTap: () => openNoticeList(context, 'Within ${p.radiusMi} mi', within, note: 'Closest first.'),
        ),
      ],
    ];
  }
}
