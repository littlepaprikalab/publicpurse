import '../models/notice.dart';
import '../models/profile.dart';
import '../models/states.dart';
import '../services/insights.dart';
import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/charts.dart';
import '../widgets/format.dart';
import '../widgets/marked_text.dart';
import '../widgets/notice_tiles.dart';
import '../widgets/shell.dart';
import '../widgets/skin_widgets.dart';
import '../widgets/where_picker.dart';
import 'routes.dart';

enum CategoryView { best, near, due, us }

extension CategoryViewLabel on CategoryView {
  String get label => switch (this) {
        CategoryView.best => 'Best bets',
        CategoryView.near => 'Near you',
        CategoryView.due => 'Due when',
        CategoryView.us => 'Across US',
      };
}

class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key, required this.category, this.initial = CategoryView.best});
  final String category;
  final CategoryView initial;

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  late CategoryView _view = widget.initial;
  int? _radius;

  /// Another city to look around (this screen only; the profile keeps the business's).
  Where? _center;
  bool _valueMode = false;
  bool _allStates = false;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    final today = s.today;
    final info = s.snapshot.category(widget.category) ?? CategoryInfo(name: widget.category);
    final notices = openNotices(s.notices.where((n) => n.category == widget.category), today);
    final st = s.snapshot.allStates ? 'US' : s.snapshot.editionState;

    final tabs = t.isPro
        ? Container(
            decoration: BoxDecoration(color: t.surface, border: Border(bottom: BorderSide(color: t.line))),
            child: Row(children: [
              for (final v in CategoryView.values)
                Expanded(
                  child: Semantics(
                    button: true,
                    container: true,
                    selected: v == _view,
                    child: InkWell(
                      onTap: () => setState(() => _view = v),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: v == _view ? t.primary : Colors.transparent, width: 3))),
                        child: Text(v.label, style: t.body(15, weight: v == _view ? FontWeight.w700 : FontWeight.w500, color: v == _view ? t.primary : t.muted)),
                      ),
                    ),
                  ),
                ),
            ]),
          )
        : Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
            child: MaxWidth(
              child: Segmented<CategoryView>(
                expand: true,
                compact: true,
                options: [for (final v in CategoryView.values) (v, v.label)],
                value: _view,
                onChanged: (v) => setState(() => _view = v),
              ),
            ),
          );

    final body = switch (_view) {
      CategoryView.best => _best(s, info, notices, today),
      CategoryView.near => _near(s, notices),
      CategoryView.due => _due(s, notices, today),
      CategoryView.us => _us(s, info, notices, s.snapshot.homeState(s.profile.state)),
    };

    return Scaffold(
      backgroundColor: t.bg,
      body: Column(children: [
        ScreenHeader(
          title: widget.category,
          kicker: [if (info.naics.isNotEmpty) 'NAICS ${info.naics}', s.snapshot.allStates ? 'All states' : s.snapshot.editionPlace].join(' · '),
          trailing: t.isPro
              ? Semantics(
                  label: '${notices.length} open',
                  excludeSemantics: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('${notices.length}', style: t.display(30)),
                    Text('open', style: t.body(13, color: t.muted)),
                  ]),
                )
              : Sticker('${notices.length} in $st', angle: -3, size: 12),
        ),
        tabs,
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 18, 20, listBottom(context)),
            children: [MaxWidth(child: SeparateStops(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body)))],
          ),
        ),
      ]),
    );
  }

  // ---------------------------------------------------------------- best bets

  List<Widget> _best(AppState s, CategoryInfo info, List<Notice> notices, DateTime today) {
    final t = context.t;
    final spot = sweetSpot(notices, s.profile, today);
    final closing = notices.where((n) => (n.daysLeft(today) ?? 99) <= 6).length;
    final sought = notices.where((n) => n.isSourcesSought).length;
    final read = info.oneLiner.isEmpty ? '' : '${info.oneLiner}.';
    final closingText = '$closing close this week';
    final soughtText = sought == 0 ? '.' : '; $sought ${sought == 1 ? 'is a sources sought' : 'are sources sought'} you can answer without bidding.';

    final emberRead = t.isPro
        ? MergeSemantics(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text("EMBER'S READ", semanticsLabel: "Ember's read", style: t.label(color: t.accentDark)),
            const SizedBox(height: 8),
            Builder(builder: (context) {
              final lead = read.isEmpty ? '' : '$read\n';
              final text = '$lead$closingText$soughtText';
              return MarkedText(
                text: text,
                style: t.display(21, weight: FontWeight.w400, height: 1.4, color: t.ink),
                marks: closing > 0 ? [Mark(lead.length, lead.length + closingText.length, MarkKind.underline)] : const [],
              );
            }),
          ]),
          )
        : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: t.coral, shape: BoxShape.circle, border: Border.all(color: t.ink, width: t.borderWidth)),
              child: Icon(Icons.bolt, color: t.ink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SkinCard(
                padding: const EdgeInsets.all(14),
                child: Text.rich(TextSpan(style: t.body(16, height: 1.45), children: [
                  TextSpan(text: 'Ember: ', style: t.body(16, weight: FontWeight.w700)),
                  if (read.isNotEmpty) TextSpan(text: '${read[0].toLowerCase()}${read.substring(1)} '),
                  TextSpan(text: closingText, style: TextStyle(backgroundColor: t.lemon)),
                  TextSpan(text: soughtText),
                ])),
              ),
            ),
          ]);

    return [
      emberRead,
      const SizedBox(height: 20),
      SkinCard(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // A heading with its count: "Best bets, 11 in the sweet spot".
          Semantics(
            header: true,
            container: true,
            child: Builder(builder: (context) {
              final title = Text('Best bets', style: t.display(t.isPro ? 22 : 24));
              final pill = Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: t.isPro ? t.accentTint : t.mint,
                  borderRadius: BorderRadius.circular(999),
                  border: t.isFun ? Border.all(color: t.ink, width: 2) : null,
                ),
                child: Text(t.isPro ? '${spot.inSpot} in the sweet spot' : '${spot.inSpot} IN THE SWEET SPOT',
                    semanticsLabel: '${spot.inSpot} in the sweet spot', style: t.body(13, weight: FontWeight.w700, color: t.isPro ? t.accentDark : t.ink)),
              );
              // One line when it fits; the count goes under the title when it doesn't.
              return OverflowBar(alignment: MainAxisAlignment.spaceBetween, overflowSpacing: 8, children: [title, pill]);
            }),
          ),
          const SizedBox(height: 14),
          if (spot.points.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 30), child: Text('No dated, scored notices in this line right now.', style: t.body(15, color: t.muted)))
          else
            SweetSpotChart(spot: spot, onTap: (n) => openNotice(context, n)),
          const SizedBox(height: 10),
          Text(t.isPro ? 'Higher = easier to win · right = more time · larger dot = larger job' : 'Up = easier to win · right = more time · bigger dot = bigger job',
              style: t.body(13, color: t.muted)),
        ]),
      ),
      const SizedBox(height: 24),
      Semantics(header: true, child: Text('Top 3 picks', style: t.display(t.isPro ? 22 : 24))),
      const SizedBox(height: 12),
      if (spot.top3.isEmpty)
        Text(
          'Nothing in the sweet spot you can bid on. Try Due when for sooner deadlines, or Near you.',
          style: t.body(15, color: t.muted),
        )
      else
        RowGroup(children: [
          for (final (i, n) in spot.top3.indexed)
            PickRow(rank: i + 1, notice: n, today: today, markDays: i == 0, onTap: () => openNotice(context, n)),
        ]),
      if (spot.ranked.length > spot.top3.length) ...[
        const SizedBox(height: 4),
        SeeAll(
          label: 'See all ${spot.ranked.length} in the sweet spot',
          onTap: () => openNoticeList(
            context,
            'In the sweet spot',
            spot.ranked,
            kicker: widget.category,
            note: 'At least $kSweetSpotDays days left, newcomer fit $kNewcomerMin or 5, no clearance. '
                'Ones you can bid on first, easiest to win first, then closest.',
          ),
        ),
      ],
    ];
  }

  // ---------------------------------------------------------------- near you

  List<Widget> _near(AppState s, List<Notice> notices) {
    final t = context.t;
    final home = homeWhere(s.profile.city, s.profile.state, s.profile.lat, s.profile.lon);
    final center = _center ?? home;
    // Everything below measures from [p]: the business's place, or the city picked here.
    final p = center == null || center == home ? s.profile : s.profile.copyWith(city: center.city, state: center.state, lat: center.lat, lon: center.lon);
    final radius = _radius ?? p.radiusMi.clamp(25, 100);
    Future<void> pick() async {
      final got = await showWherePicker(context, current: center, radiusMi: radius, home: home);
      if (got == null || !mounted) return;
      setState(() {
        _center = got.$1;
        _radius = got.$2 ?? radius;
      });
    }

    final within = notices.where((n) {
      final d = distanceTo(n, p);
      return d != null && d <= radius;
    }).toList()
      ..sort((a, b) => distanceTo(a, p)!.compareTo(distanceTo(b, p)!));
    final nearest = nearestOutside(notices, p.copyWith(radiusMi: radius));
    final unplaced = notices.where((n) => !knownPlace(n)).toList()..sort((a, b) => compareBestFirst(a, b, p, s.today));

    // Bands: in your city, under ~60% of the radius, up to the radius, outside.
    final mid = ((radius * 0.6) / 5).round() * 5;
    final bands = <(String, List<(Notice, double)>)>[
      ('In ${p.city.isEmpty ? 'your city' : p.city}', []),
      ('Under $mid mi', []),
      ('$mid–$radius mi', []),
      ('Outside $radius mi', []),
    ];
    for (final n in notices) {
      final d = distanceTo(n, p);
      if (d == null) continue;
      final i = d < 5 ? 0 : d < mid ? 1 : d <= radius ? 2 : 3;
      bands[i].$2.add((n, d));
    }
    for (final (_, list) in bands) {
      list.sort((a, b) => a.$2.compareTo(b.$2));
    }
    final from = center?.name ?? 'you';
    void openBand(String label, List<(Notice, double)> list) => openNoticeList(
          context,
          label,
          [for (final (n, _) in list) n],
          kicker: widget.category,
          profile: p,
          note: 'Closest to $from first.',
        );

    String towns(List<(Notice, double)> l) {
      final seen = <String, double>{};
      for (final (n, d) in l) {
        seen.putIfAbsent(n.city.isEmpty ? 'unnamed place' : n.city, () => d);
      }
      final sorted = seen.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
      return sorted.take(4).map((e) => e.value < 5 ? e.key : '${e.key} ${e.value.round()} mi').join(', ');
    }

    return [
      Wrap(spacing: 12, runSpacing: 10, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: '${within.length}', style: t.display(36)),
          TextSpan(text: ' within $radius mi', style: t.body(17)),
        ])),
        Segmented<int>(
          options: const [(25, '25'), (50, '50'), (100, '100 mi')],
          value: radius,
          onChanged: (v) => setState(() => _radius = v),
        ),
      ]),
      const SizedBox(height: 4),
      WhereLine(label: center == null ? 'Pick a city to measure from' : 'Around ${center.name}', onTap: pick),
      if (_center != null && home != null && _center != home)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), padding: EdgeInsets.zero),
            onPressed: () => setState(() => _center = null),
            child: Text('Back to ${home.name}', style: t.body(14, weight: FontWeight.w600, color: t.isPro ? t.primary : t.ink)),
          ),
        ),
      const SizedBox(height: 12),
      SkinCard(padding: const EdgeInsets.all(12), child: NearMap(notices: notices, profile: p, radiusMi: radius)),
      if (within.isEmpty && nearest.isNotEmpty) ...[
        const SizedBox(height: 14),
        AmberNote('Nothing within $radius mi. Nearest: ${nearest.map((x) => '${x.$1.city.isEmpty ? 'unnamed' : x.$1.city} ${x.$2.round()} mi').join(', ')}.'),
      ],
      const SizedBox(height: 24),
      Text('By distance', style: t.display(t.isPro ? 22 : 24)),
      if (bands.any((b) => b.$2.isNotEmpty)) ...[
        const SizedBox(height: 4),
        Text('Tap a row to list its notices.', style: t.body(13, color: t.muted)),
      ],
      const SizedBox(height: 12),
      RowGroup(children: [
        for (final (label, list) in bands)
          if (list.isNotEmpty)
            Semantics(
              button: true,
              label: '$label: ${list.length}. ${towns(list)}. Opens the list.',
              excludeSemantics: true,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => openBand(label, list),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(label, style: t.isPro ? t.body(17, weight: FontWeight.w600) : t.display(17, weight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(towns(list), style: t.body(14, color: t.muted)),
                        ]),
                      ),
                      Text('${list.length}', style: t.isPro ? t.body(17, weight: FontWeight.w700) : t.display(18)),
                    ]),
                  ),
                ),
              ),
            ),
      ]),
      if (unplaced.isNotEmpty) ...[
        const SizedBox(height: 6),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(
            '${unplaced.length} ${unplaced.length == 1 ? 'notice names' : 'notices name'} no place of work (some list only the contracting office), '
            'so ${unplaced.length == 1 ? 'it isn\'t' : 'they aren\'t'} on the map.',
            style: t.body(13, color: t.muted),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), padding: const EdgeInsets.symmetric(horizontal: 6)),
            onPressed: () => openNoticeList(
              context,
              'No place of work',
              unplaced,
              kicker: widget.category,
              note: 'These name no place of work, so they aren\'t on the map. Easiest to win first.',
            ),
            child: Text(unplaced.length == 1 ? 'See it' : 'See them',
                style: t.body(13, weight: FontWeight.w700, color: t.isPro ? t.primary : t.ink).copyWith(decoration: TextDecoration.underline)),
          ),
        ]),
      ],
      const SizedBox(height: 20),
      if (within.isNotEmpty) ...[
        Text('Within $radius mi', style: t.display(t.isPro ? 20 : 22)),
        const SizedBox(height: 10),
        RowGroup(children: [
          for (final n in within.take(8)) NoticeRow(notice: n, today: s.today, profile: p, onTap: () => openNotice(context, n)),
        ]),
        if (within.length > 8) ...[
          const SizedBox(height: 4),
          SeeAll(
            label: 'See all ${within.length} within $radius mi',
            onTap: () => openNoticeList(
              context,
              'Within $radius mi',
              within,
              kicker: widget.category,
              profile: p,
              note: 'Closest to ${center?.name ?? 'you'} first.',
            ),
          ),
        ],
      ],
    ];
  }

  // ---------------------------------------------------------------- due when

  List<Widget> _due(AppState s, List<Notice> notices, DateTime today) {
    final t = context.t;
    final bins = weekBins(notices, today);
    final tooSoon = bins.first.count, next = bins[1].count;
    final quiet = bins.sublist(2, 5).reduce((a, b) => b.count < a.count ? b : a);
    final note = [
      if (tooSoon > 0) '$tooSoon close before you could reasonably prepare.',
      if (next > 0) 'Next week\'s $next ${next == 1 ? 'is the one' : 'are the ones'} to start on now.',
      if (quiet.count == 0 || quiet.count * 3 < bins.sublist(2, 5).fold<int>(0, (a, b) => a + b.count)) 'The week of ${dateShort(addDays(today, quiet.from))} is quiet.',
    ].join(' ');
    final undated = notices.where((n) => n.due == null).toList();
    final soonest = notices.where((n) => (n.daysLeft(today) ?? -1) >= kMinDaysToPrep).toList()
      ..sort((a, b) => a.due!.compareTo(b.due!));
    void openWeek(WeekBin b) => openNoticeList(
          context,
          'Due ${weekName(b, today)}',
          b.notices,
          kicker: widget.category,
          note: b.tooSoon
              ? 'These close in under a week, too soon to prepare a bid for most firms. Soonest first.'
              : 'Soonest deadline first.',
        );
    return [
      SkinCard(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 10, runSpacing: 4, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Deadlines by week', style: t.display(t.isPro ? 22 : 24)),
            Text(t.isPro ? 'gray = too soon to prep' : 'beige = too soon', style: t.body(13, color: t.muted)),
          ]),
          const SizedBox(height: 12),
          WeekBarsChart(bins: bins, today: today, onTapBin: openWeek),
          const SizedBox(height: 12),
          if (note.isNotEmpty) Text(note, style: t.body(15, color: t.muted)),
          if (bins.any((b) => b.count > 0)) ...[
            const SizedBox(height: 6),
            Text('Tap a bar to list that week\'s notices.', style: t.body(13, color: t.muted)),
          ],
          if (undated.isNotEmpty)
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${undated.length} more ${undated.length == 1 ? 'has' : 'have'} no deadline yet.', style: t.body(13, color: t.muted)),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), padding: const EdgeInsets.symmetric(horizontal: 6)),
                onPressed: () => openNoticeList(context, 'No deadline yet', undated, kicker: widget.category),
                child: Text(undated.length == 1 ? 'See it' : 'See them',
                    style: t.body(13, weight: FontWeight.w700, color: t.isPro ? t.primary : t.ink).copyWith(decoration: TextDecoration.underline)),
              ),
            ]),
        ]),
      ),
      const SizedBox(height: 24),
      Text('Soonest you can still make', style: t.display(t.isPro ? 22 : 24)),
      const SizedBox(height: 12),
      if (soonest.isEmpty)
        Text('Nothing with at least $kMinDaysToPrep days left.', style: t.body(15, color: t.muted))
      else
        RowGroup(children: [
          for (final n in soonest.take(6)) NoticeRow(notice: n, today: today, profile: s.profile, onTap: () => openNotice(context, n)),
        ]),
      if (soonest.length > 6) ...[
        const SizedBox(height: 4),
        SeeAll(
          label: 'See all ${soonest.length} you can still make',
          onTap: () => openNoticeList(
            context,
            'You can still make',
            soonest,
            kicker: widget.category,
            note: 'At least $kMinDaysToPrep days left. Soonest deadline first.',
          ),
        ),
      ],
    ];
  }

  // ---------------------------------------------------------------- across US

  List<Widget> _us(AppState s, CategoryInfo info, List<Notice> notices, String home) {
    final t = context.t;
    final snap = s.snapshot;
    if (!snap.hasNational || info.states.isEmpty) {
      return [
        const AmberNote('This data has no nationwide counts. The pipeline adds them with --national.'),
      ];
    }
    final counts = stateCounts(info.states, notices, snap);
    final rows = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final shown = _allStates ? rows : topStates(rows, home);
    final valued = notices.where((n) => n.valueUsd != null).toList()..sort((a, b) => b.valueUsd!.compareTo(a.valueUsd!));
    final placed = counts.values.fold<int>(0, (a, b) => a + b);
    void open(String st) => openStateNotices(context, category: widget.category, state: st, notices: notices, count: counts[st] ?? 0);
    Widget valueOf(Notice n) => Text(usdShort(n.valueUsd!), style: t.isPro ? t.mono(15, weight: FontWeight.w600, color: t.primary) : t.display(16));
    return [
      Wrap(spacing: 14, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Segmented<bool>(options: const [(false, 'Notices'), (true, 'Est. value')], value: _valueMode, onChanged: (v) => setState(() => _valueMode = v)),
        Text('value only where stated', style: t.body(14, color: t.muted)),
      ]),
      const SizedBox(height: 16),
      if (!_valueMode) ...[
        SkinCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Large text: the count under the heading, which gets the full width (beside the
            // count, "Engineering and architecture" broke in the middle).
            if (largeText(context)) ...[
              WholeWords('${widget.category} across the US', style: t.display(t.isPro ? 21 : 22)),
              Text('${commas(info.national ?? placed)} open', style: t.mono(13, color: t.muted)),
            ] else
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Expanded(child: Text('${widget.category} across the US', style: t.display(t.isPro ? 21 : 22))),
                const SizedBox(width: 10),
                Text('${commas(info.national ?? placed)} open', style: t.mono(13, color: t.muted)),
              ]),
            const SizedBox(height: 14),
            TileMap(counts: counts, home: home, title: widget.category, onTapState: open),
            const SizedBox(height: 8),
            Text('${commas(placed)} of ${commas(info.national ?? placed)} have a state (the office\'s when the notice gives no place); the rest have none.', style: t.body(13, color: t.muted)),
          ]),
        ),
        const SizedBox(height: 24),
        Text('Most open notices', style: t.display(t.isPro ? 22 : 24)),
        const SizedBox(height: 4),
        Text(stateTapHint(snap), style: t.body(13, color: t.muted)),
        const SizedBox(height: 10),
        BarRows(
          rows: [for (final e in shown) (kStateNames[e.key] ?? e.key, e.value)],
          semanticsTitle: 'Most open notices by state',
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
      ] else ...[
        if (valued.isEmpty)
          AmberNote('None of the ${notices.length} ${widget.category} notices in ${snap.editionPlace} state a dollar value.')
        else ...[
          Text('Stated values in ${snap.editionPlace}', style: t.display(t.isPro ? 21 : 22)),
          const SizedBox(height: 6),
          Text('${valued.length} of ${notices.length} notices state a value, together ${usdShort(valued.fold<double>(0, (a, n) => a + n.valueUsd!))}. Other states\' values aren\'t in this data.',
              style: t.body(14, color: t.muted)),
          const SizedBox(height: 12),
          RowGroup(children: [
            for (final n in valued.take(6))
              NoticeRow(notice: n, today: s.today, profile: s.profile, onTap: () => openNotice(context, n), trailing: valueOf(n)),
          ]),
          if (valued.length > 6) ...[
            const SizedBox(height: 4),
            SeeAll(
              label: 'See all ${valued.length} with a stated value',
              onTap: () => openNoticeList(
                context,
                'Stated values in ${snap.editionPlace}',
                valued,
                kicker: widget.category,
                note: 'Largest stated value first. A value is what the notice says, not a price to bid.',
                trailing: valueOf,
              ),
            ),
          ],
        ],
      ],
    ];
  }
}

/// The five busiest states, plus the business's own when it isn't among them.
List<MapEntry<String, int>> topStates(List<MapEntry<String, int>> rows, String home) {
  final top = rows.take(5).toList();
  if (home.isNotEmpty && !top.any((e) => e.key == home)) top.addAll(rows.where((e) => e.key == home));
  return top;
}

/// Under the state bars: what a tap does with this data.
String stateTapHint(Snapshot snap) => snap.allStates
    ? 'Tap a state to list its notices.'
    : 'Tap ${kStateNames[snap.editionState] ?? snap.editionPlace} to list its notices. This data has only counts for other states.';

/// A tapped state (bar or map tile): its notices for this line of work, or, where
/// this data has only the count, a note that says so (never an empty list).
void openStateNotices(BuildContext context, {required String category, required String state, required List<Notice> notices, required int count}) {
  if (count == 0) return;
  final s = AppScope.read(context);
  final snap = s.snapshot;
  final name = kStateNames[state] ?? state;
  if (!listsState(snap, state)) {
    final home = kStateNames[snap.editionState] ?? snap.editionPlace;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(s.usingDemo
            ? '$name: $count open. The demo lists $home notices only; the real snapshot (Settings, Data) lists every state.'
            : '$name: $count open. This $home edition lists $home notices only.'),
        action: s.usingDemo
            ? SnackBarAction(label: 'Settings', onPressed: () => ShellController.maybeOf(context)?.goTo(AppTab.settings))
            : null,
      ));
    return;
  }
  final list = noticesInState(notices, state, s.profile, s.today);
  final office = list.where((n) => n.placeNote == 'office').length;
  openNoticeList(
    context,
    '$category in $name',
    list,
    note: [
      'Easiest to win first, then closest to you.',
      if (office > 0) '$office ${office == 1 ? 'notice names' : 'notices name'} no place of work, so ${office == 1 ? 'it\'s' : 'they\'re'} listed by the contracting office\'s state.',
    ].join(' '),
  );
}
