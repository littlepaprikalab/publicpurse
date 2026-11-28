import 'dart:math' as math;

import '../models/filters.dart';
import '../models/notice.dart';
import '../models/profile.dart';
import '../services/insights.dart';
import '../services/query_service.dart';
import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/format.dart';
import '../widgets/notice_tiles.dart';
import '../widgets/pencil.dart';
import '../widgets/shell.dart';
import '../widgets/skin_widgets.dart';
import '../widgets/where_picker.dart';
import 'routes.dart';

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _runSearch([String? text]) {
    final q = (text ?? _search.text).trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(page(SearchResultsScreen(query: q)));
  }

  /// Good fits are "within your radius", so this changes the business's area
  /// (the same as Set up); search and Near you can look elsewhere without saving.
  Widget _area(AppState s, {Color? color}) {
    final p = s.profile;
    final home = homeWhere(p.city, p.state, p.lat, p.lon);
    return WhereLine(
      label: home == null ? 'Add your city to find work near you' : 'Within ${p.radiusMi} mi of ${home.name}',
      color: color,
      onTap: () async {
        final got = await showWherePicker(
          context,
          current: home,
          radiusMi: kRadii.contains(p.radiusMi) ? p.radiusMi : 50,
          note: 'Saved as your business\'s area: good fits use it. You can also change it in Settings.',
        );
        final w = got?.$1;
        if (got == null || w == null || !mounted) return;
        await s.setProfile(s.profile.copyWith(city: w.city, state: w.state, lat: w.lat, lon: w.lon, radiusMi: got.$2 ?? p.radiusMi));
      },
    );
  }

  void _list(String title, List<Notice> notices, {String? note}) => openNoticeList(context, title, notices, note: note);

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    if (s.loading && s.notices.isEmpty) return Scaffold(backgroundColor: t.isPro ? t.surface : t.bg, body: const SafeArea(child: Skeleton()));
    final today = s.today;
    final fits = s.fits;
    final sh = s.shelves;
    return Scaffold(
      backgroundColor: t.isPro ? t.surface : t.bg,
      body: RefreshIndicator(
        onRefresh: s.refresh,
        child: ListView(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top, bottom: listBottom(context)),
          children: [
            MaxWidth(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                // Without this every line above the search field became the field's name.
                child: SeparateStops(child: t.isPro ? _pro(s, fits, sh, today) : _fun(s, fits, sh, today)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Pro

  Widget _pro(AppState s, List<Notice> fits, Shelves sh, DateTime today) {
    final t = context.t;
    final shell = ShellController.maybeOf(context);
    final snap = s.snapshot;
    final edition = (snap.allStates ? 'National' : snap.editionPlace).toUpperCase();
    // The masthead reads as one line after the "Public Purse" heading, carried by the edition row
    // (a zero-size node is dropped by Flutter, so it can't sit on an empty box).
    final masthead =
        'The Morning Bulletin. ${snap.allStates ? 'National' : snap.editionPlace} edition, data from ${dateLong(snap.dataDate)}${s.usingDemo ? ', made-up demo data' : ''}.';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 12),
      Row(children: [
        Icon(Icons.shopping_basket_outlined, size: 16, color: t.accentDark),
        const SizedBox(width: 8),
        Expanded(child: ExcludeSemantics(child: Text('THE MORNING BULLETIN', style: t.label(color: t.primary).copyWith(letterSpacing: 1.8)))),
        SquareIconButton(icon: Icons.notifications_none, label: 'Alerts', badge: s.unreadAlerts, onTap: () => shell?.goTo(AppTab.saved)),
      ]),
      const SizedBox(height: 4),
      Semantics(header: true, child: Text('Public Purse', textAlign: TextAlign.center, style: t.display(44, height: 1.05))),
      const SizedBox(height: 8),
      Container(height: 4, decoration: BoxDecoration(border: Border(top: BorderSide(color: t.primary, width: 2), bottom: BorderSide(color: t.primary)))),
      const SizedBox(height: 6),
      Semantics(
        container: true,
        label: masthead,
        excludeSemantics: true,
        // One line when it fits (edition left, tag and date right); stacked when it doesn't,
        // on a narrow phone or with larger text.
        child: OverflowBar(alignment: MainAxisAlignment.spaceBetween, overflowSpacing: 4, children: [
          Text('$edition EDITION', style: t.label(size: 11).copyWith(letterSpacing: 1.4)),
          OverflowBar(spacing: 8, overflowSpacing: 4, children: [
            if (s.usingDemo) const Tag('Demo data', mono: true),
            Text(dateLong(snap.dataDate).toUpperCase(), style: t.label(size: 11).copyWith(letterSpacing: 1.4)),
          ]),
        ]),
      ),
      const SizedBox(height: 6),
      Container(height: 1, color: t.primary),
      if (s.usingDemo) _realDataLink(s),
      if (s.dataAgeDays > 2) ...[
        const SizedBox(height: 10),
        AmberNote('This data is from ${dateShort(snap.dataDate)}, ${s.dataAgeDays} days ago. Deadlines may have moved; check SAM.gov before you act.'),
      ],
      if (s.loadError != null) ...[const SizedBox(height: 10), AmberNote(s.loadError!)],
      const SizedBox(height: 18),
      Semantics(header: true, child: Text("TODAY'S LEAD", semanticsLabel: "Today's lead", style: t.label(color: t.accentDark))),
      _area(s),
      const SizedBox(height: 4),
      // Sections are separate nodes, so a screen reader can move between them.
      Semantics(
        container: true,
        child: fits.isEmpty ? _nothingFits(s, today) : Column(crossAxisAlignment: CrossAxisAlignment.start, children: _lead(s, fits, today)),
      ),
      const SizedBox(height: 22),
      Semantics(header: true, child: Text('BY THE NUMBERS', semanticsLabel: 'By the numbers', style: t.label())),
      const SizedBox(height: 6),
      Builder(builder: (context) {
        final cells = [
          _number(sh.newcomer.length, 'Newcomer-friendly', () => _list('Newcomer-friendly', sh.newcomer, note: 'Newcomer score 4 or 5 and no clearance needed.')),
          _number(sh.dueSoon.length, 'Due within 14 days', () => _list('Due within 14 days', sh.dueSoon)),
          _number(sh.sourcesSought.length, 'Sources sought: reply, no bid', () => _list('Sources sought', sh.sourcesSought, note: 'Sources sought: the agency is asking who could do the work. You reply; there is no bid yet.')),
        ];
        final big = largeText(context);
        return Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: t.primary, width: 2), bottom: BorderSide(color: t.line))),
          // Large text: one under another (side by side, "Newcomer-friendly" broke mid-word).
          child: big
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final (i, c) in cells.indexed) ...[if (i > 0) Container(height: 1, color: t.line), c],
                ])
              : IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final (i, c) in cells.indexed) ...[if (i > 0) Container(width: 1, color: t.line), Expanded(child: c)],
                  ]),
                ),
        );
      }),
      const SizedBox(height: 20),
      _searchField(),
      const SizedBox(height: 22),
      SeparateStops(child: _linesTable(s)),
    ]);
  }

  List<Widget> _lead(AppState s, List<Notice> fits, DateTime today) {
    final t = context.t;
    final first = fits.first;
    final count = PencilCircle(child: Text('${fits.length}', style: t.display(fits.length > 99 ? 64 : 96, height: 0.9)));
    final headline = Text(fits.length == 1 ? 'notice worth your evening' : 'notices worth your evening', style: t.display(28, height: 1.08));
    return [
      // Large text: the circled number above the headline (beside it, the words broke mid-word).
      if (largeText(context))
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(left: 10, top: 6, bottom: 8),
            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: count),
          ),
          headline,
        ])
      else
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Padding(padding: const EdgeInsets.only(left: 10, right: 22, top: 6, bottom: 4), child: count),
          Expanded(child: headline),
        ]),
      const SizedBox(height: 10),
      Text.rich(TextSpan(children: [
        TextSpan(text: 'BY EMBER', style: t.body(12, weight: FontWeight.w700).copyWith(letterSpacing: 1)),
        TextSpan(text: ' · overnight desk · read ${commas(s.snapshot.readCount)} notices', style: t.body(12, color: t.muted)),
      ])),
      const SizedBox(height: 8),
      HandNote(leadNote(first, today)),
      const SizedBox(height: 14),
      Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SkinButton(label: 'Review the ${fits.length}', onPressed: () => _list(fits.length == 1 ? 'Your good fit' : 'Your ${fits.length} good fits', fits, note: matchingRulesShort(s.profile))),
        SkinButton(label: 'How matching works', kind: ButtonKind.quiet, onPressed: () => showMatchingRules(context)),
      ]),
    ];
  }

  /// Demo mode is labeled where it matters, with a way out to the real data.
  Widget _realDataLink(AppState s) {
    final t = context.t;
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(kTap, kTap), alignment: Alignment.centerLeft),
        onPressed: () => s.setSource(DataSource.live),
        child: Text.rich(TextSpan(style: t.body(13, color: t.muted), children: [
          const TextSpan(text: 'These notices are made up for the demo. '),
          TextSpan(text: 'Use the real SAM.gov snapshot →', style: t.body(13, weight: FontWeight.w700, color: t.isPro ? t.primary : t.ink).copyWith(decoration: TextDecoration.underline)),
        ])),
      ),
    );
  }

  Widget _nothingFits(AppState s, DateTime today) {
    final t = context.t;
    final hint = s.bestChange;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Nothing fits today', style: t.isPro ? t.display(30) : t.display(34)),
      const SizedBox(height: 8),
      Text(
        hint == null
            ? 'No open notice matches your lines of work, your radius and your certifications right now. Browse all lines below.'
            : 'The change that would help most: ${hint.$1}.',
        style: t.body(16, color: t.muted),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 12, runSpacing: 8, children: [
        SkinButton(label: 'Edit what you do', onPressed: () => ShellController.maybeOf(context)?.goTo(AppTab.settings)),
        SkinButton(label: 'How matching works', kind: ButtonKind.quiet, onPressed: () => showMatchingRules(context)),
      ]),
    ]);
  }

  Widget _number(int n, String label, VoidCallback onTap) {
    final t = context.t;
    return Semantics(
        button: true,
        label: '$n $label',
        container: true,
        onTap: onTap,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 8, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // A count is one word: in a third of the row it shrinks to fit ("10,257" across
              // all states) rather than break across lines.
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(commas(n), style: t.display(30))),
              const SizedBox(height: 2),
              Text(label, style: t.body(12, color: t.muted, height: 1.3)),
            ]),
          ),
        ),
    );
  }

  Widget _searchField() {
    final t = context.t;
    // Named on the field itself: the placeholder disappears once you type.
    return Semantics(
      label: 'Search notices',
      child: TextField(
        controller: _search,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _runSearch(),
        style: t.body(16),
        decoration: InputDecoration(
          hintText: t.isPro ? 'Search in plain English: cleaning, no clearance' : 'Ask: easy cleaning, no clearance',
          prefixIcon: Icon(Icons.search, color: t.isPro ? t.muted : t.ink),
          suffixIcon: IconButton(icon: Icon(Icons.arrow_forward, color: t.isPro ? t.primary : t.ink), tooltip: 'Search', onPressed: _runSearch),
        ),
      ),
    );
  }

  /// Your lines first, then the busiest others; up to 6 rows.
  List<CategoryInfo> _lines(AppState s) {
    final cats = s.snapshot.categories.where((c) => c.name != 'Unclear').toList();
    final mine = cats.where((c) => s.profile.lines.contains(c.name)).toList()..sort((a, b) => b.open - a.open);
    final rest = cats.where((c) => !s.profile.lines.contains(c.name) && c.open > 0).toList()..sort((a, b) => b.open - a.open);
    return [...mine, ...rest].take(math.max(6, mine.length)).toList();
  }

  Widget _linesTable(AppState s) {
    final t = context.t;
    final lines = _lines(s);
    final total = s.snapshot.categories.where((c) => c.name != 'Unclear').length;
    // Ember's pencil marks the line heating up most: +20% or more, computed.
    CategoryInfo? hot;
    for (final c in lines) {
      final p = c.weekChangePct;
      if (p != null && p >= 20 && c.open >= 3 && (hot == null || p > hot.weekChangePct!)) hot = c;
    }
    final header = t.label(size: 11);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Expanded(child: Semantics(header: true, child: Text('Your lines of work', style: t.display(20)))),
        TextButton(onPressed: () => openBrowseAll(context), child: Text('All $total lines', style: t.body(15, weight: FontWeight.w600, color: t.primary))),
      ]),
      // Column titles are for the eye; each row reads "Custodial: 39 open, down 22% this week".
      // Large text: no columns (they broke "OPEN" mid-word); each row is two lines instead.
      if (!largeText(context))
        ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.primary))),
            child: Row(children: [
              SizedBox(width: 64, child: Text('NAICS', style: header)),
              Expanded(child: Text('LINE OF WORK', style: header)),
              SizedBox(width: 44, child: Text('OPEN', style: header, textAlign: TextAlign.right)),
              SizedBox(width: 72, child: Text('WEEK', style: header, textAlign: TextAlign.right)),
            ]),
          ),
        ),
      for (final c in lines)
        Semantics(
          button: true,
          label: '${c.name}: ${c.open} open${c.weekChangePct == null ? '' : ', ${pctLabel(c.weekChangePct).replaceAll('▲', 'up').replaceAll('▼', 'down')} this week'}',
          container: true,
          onTap: () => openCategory(context, c.name),
          excludeSemantics: true,
          child: InkWell(
            onTap: () => openCategory(context, c.name),
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.line))),
              child: largeText(context)
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                          Text(c.name, style: t.body(15, weight: FontWeight.w600)),
                          if (c == hot) const HandNote('heating up', size: 18, angle: -3),
                        ]),
                        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 2, children: [
                          Text('${commas(c.open)} open', style: t.mono(14, weight: FontWeight.w600)),
                          _pct(c.weekChangePct),
                          Text('NAICS ${c.naics}', style: t.mono(12, color: t.muted)),
                        ]),
                      ]),
                    )
                  : Row(children: [
                      SizedBox(width: 64, child: Text(c.naics, style: t.mono(12, color: t.muted))),
                      Expanded(
                        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                          Text(c.name, style: t.body(15, weight: FontWeight.w600)),
                          if (c == hot) const HandNote('heating up', size: 18, angle: -3),
                        ]),
                      ),
                      SizedBox(width: 52, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text(commas(c.open), textAlign: TextAlign.right, style: t.mono(14, weight: FontWeight.w600)))),
                      SizedBox(
                        width: 72,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: c == hot
                              ? PencilCircle(padX: 6, padY: 6, child: _pct(c.weekChangePct))
                              : _pct(c.weekChangePct),
                        ),
                      ),
                    ]),
            ),
          ),
        ),
    ]);
  }

  Widget _pct(double? p) {
    final t = context.t;
    final color = p == null ? t.muted : (p >= 0 ? t.good : t.warn);
    return Text(pctLabel(p), style: t.mono(12, weight: FontWeight.w500, color: color));
  }

  // ---------------------------------------------------------------- Fun

  Widget _fun(AppState s, List<Notice> fits, Shelves sh, DateTime today) {
    final t = context.t;
    final p = s.profile;
    final shell = ShellController.maybeOf(context);
    final name = p.name.isEmpty ? 'there' : p.name;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 14),
      Builder(builder: (context) {
        final greeting = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.shopping_basket_outlined, size: 15, color: t.muted),
            const SizedBox(width: 4),
            Flexible(child: Text('Public Purse · ${dateShort(s.snapshot.dataDate)}', style: t.body(13, color: t.muted))),
          ]),
          Semantics(header: true, child: Text('Morning, $name', style: t.display(30, height: 1.05))),
        ]);
        // The streak pill or the alerts button. Its text may wrap only where its width is bounded
        // (the large-text layout); beside the greeting it keeps its natural width.
        Widget corner({bool bounded = false}) {
          if (s.streak < 2) return SquareIconButton(icon: Icons.notifications_none, label: 'Alerts', badge: s.unreadAlerts, onTap: () => shell?.goTo(AppTab.saved));
          final text = Text('${s.streak}-day streak', style: t.body(13, weight: FontWeight.w700));
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(999), border: Border.all(color: t.ink, width: t.borderWidth)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.local_fire_department_outlined, size: 18, color: t.coral),
              const SizedBox(width: 4),
              bounded ? Flexible(child: text) : text,
            ]),
          );
        }

        final avatar = Avatar(letter: name.characters.first, size: 52);
        // Large text: avatar and alerts on a row of their own, the greeting under them at full width
        // (squeezed between them, "Morning, Maria" broke before its comma).
        if (largeText(context)) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [avatar, const SizedBox(width: 14), Expanded(child: Align(alignment: Alignment.centerRight, child: corner(bounded: true)))]),
            const SizedBox(height: 10),
            greeting,
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          avatar,
          const SizedBox(width: 14),
          Expanded(child: greeting),
          corner(),
        ]);
      }),
      if (s.usingDemo || s.dataAgeDays > 2 || s.loadError != null) ...[
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (s.usingDemo) Sticker('Demo data', color: t.pink, angle: -2, size: 11),
          if (s.dataAgeDays > 2) Sticker('Data ${s.dataAgeDays} days old', color: t.lemon, angle: 2, size: 11),
        ]),
        if (s.usingDemo) _realDataLink(s),
        if (s.loadError != null) ...[const SizedBox(height: 8), AmberNote(s.loadError!)],
      ],
      const SizedBox(height: 18),
      Stack(clipBehavior: Clip.none, children: [
        SkinCard(
          color: t.lemon,
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          shadow: 6,
          child: fits.isEmpty
              ? _funNothing(s, today)
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  MergeSemantics(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Overnight, Ember read ${commas(s.snapshot.readCount)} notices.', style: t.body(15, weight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      LayoutBuilder(builder: (context, box) {
                        final countStyle = t.display(fits.length > 99 ? 72 : 100, height: 1);
                        final caption = fits.length == 1 ? 'looks winnable for you' : 'look winnable for you';
                        final captionStyle = t.display(26, height: 1.1);
                        // The number above its caption (scaled to fit the card) with large text, or
                        // whenever a word of the caption can't fit beside the number.
                        final stack = largeText(context) ||
                            longestWordWidth(context, caption, captionStyle) > box.maxWidth - longestWordWidth(context, '${fits.length}', countStyle) - 12;
                        if (stack) {
                          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('${fits.length}', style: countStyle)),
                            Text(caption, style: captionStyle),
                          ]);
                        }
                        return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                          Text('${fits.length}', style: countStyle),
                          const SizedBox(width: 12),
                          Expanded(child: Text(caption, style: captionStyle)),
                        ]);
                      }),
                      const SizedBox(height: 8),
                      Text(leadNote(fits.first, today), style: t.body(15, weight: FontWeight.w500)),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    SkinButton(label: 'See my ${fits.length}', onPressed: () => _list('Your ${fits.length} good fits', fits, note: matchingRulesShort(p))),
                    SkinButton(label: 'How matching works', kind: ButtonKind.quiet, onPressed: () => showMatchingRules(context)),
                  ]),
                  const SizedBox(height: 6),
                  _area(s, color: t.ink),
                ]),
        ),
        Positioned(top: -14, right: 18, child: Sticker('Fresh today', color: t.coral, angle: 5, size: 13)),
      ]),
      const SizedBox(height: 22),
      _searchField(),
      const SizedBox(height: 24),
      Semantics(header: true, child: Text('Quick picks', style: t.display(24))),
      const SizedBox(height: 12),
      SizedBox(
        height: 196,
        child: ListView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, children: [
          _funPick(Icons.emoji_events_outlined, sh.newcomer.length, 'Easy wins', 'Newcomer-friendly', t.mint, () => _list('Easy wins', sh.newcomer)),
          _funPick(Icons.schedule, sh.dueSoon.length, 'Closing soon', 'Due in 14 days', t.coral, () => _list('Closing soon', sh.dueSoon)),
          _funPick(Icons.campaign_outlined, sh.sourcesSought.length, 'Sources sought', 'Reply, no bid', t.violet, () => _list('Sources sought', sh.sourcesSought)),
        ]),
      ),
      const SizedBox(height: 24),
      Row(children: [
        Expanded(child: Semantics(header: true, child: Text('Pick your lane', style: t.display(24)))),
        TextButton(
          onPressed: () => openBrowseAll(context),
          child: Text('Browse all ${s.snapshot.categories.where((c) => c.name != 'Unclear').length}',
              style: t.body(15, weight: FontWeight.w700).copyWith(decoration: TextDecoration.underline)),
        ),
      ]),
      const SizedBox(height: 10),
      _laneGrid(s),
    ]);
  }

  Widget _funNothing(AppState s, DateTime today) {
    final t = context.t;
    final hint = s.bestChange;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Nothing fits today', style: t.display(30)),
      const SizedBox(height: 6),
      Text(hint == null ? 'Try another lane below.' : 'Quick fix: ${hint.$1}.', style: t.body(16, weight: FontWeight.w500)),
      const SizedBox(height: 12),
      SkinButton(label: 'Change what I do', onPressed: () => ShellController.maybeOf(context)?.goTo(AppTab.settings)),
      const SizedBox(height: 6),
      _area(s, color: t.ink),
    ]);
  }

  Widget _funPick(IconData icon, int n, String title, String sub, Color color, VoidCallback onTap) {
    final t = context.t;
    return Padding(
      padding: const EdgeInsets.only(right: 16, bottom: 6),
      child: SizedBox(
        width: 172,
        child: SkinCard(
          color: color,
          onTap: onTap,
          semanticLabel: '$n $title, $sub',
          child: ExcludeSemantics(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: t.surface, shape: BoxShape.circle, border: Border.all(color: t.ink, width: 2)),
                child: Icon(icon, size: 20, color: t.ink),
              ),
              const SizedBox(height: 14),
              Text(commas(n), style: t.display(34, color: t.onColor(color)), maxLines: 1),
              Text(title, style: t.display(16, weight: FontWeight.w700, color: t.onColor(color)), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(sub, style: t.body(13, color: t.onColor(color)), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _laneGrid(AppState s) {
    final t = context.t;
    final lines = _lines(s);
    final colors = funColors(t);
    final tiles = <Widget>[
      for (var i = 0; i < lines.length; i++)
        SkinCard(
          color: colors[i % colors.length],
          onTap: () => openCategory(context, lines[i].name),
          semanticLabel: '${lines[i].name}: ${lines[i].open} open',
          padding: const EdgeInsets.all(16),
          child: ExcludeSemantics(
            child: SizedBox(
              height: 96,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(categoryIcon(lines[i].name), color: t.onColor(colors[i % colors.length]), size: 26),
                  const SizedBox(width: 8),
                  // National counts run to 4-5 digits: scale down rather than overflow.
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(commas(lines[i].open), style: t.display(30, color: t.onColor(colors[i % colors.length]))),
                    ),
                  ),
                ]),
                const Spacer(),
                Text(lines[i].name, style: t.display(17, weight: FontWeight.w700, color: t.onColor(colors[i % colors.length])), maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ),
        ),
    ];
    // Large text: one tile per row (two across, "Custodial" broke mid-word).
    if (largeText(context)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final tile in tiles) Padding(padding: const EdgeInsets.only(bottom: 16), child: tile),
      ]);
    }
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: tiles[i]),
          const SizedBox(width: 16),
          Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox()),
        ]),
      ));
    }
    return Column(children: rows);
  }
}

/// Ember's one-line take, written by code from the top fit's numbers.
String leadNote(Notice first, DateTime today) {
  final d = first.daysLeft(today);
  final where = first.city.isEmpty ? 'top' : first.city;
  final ease = first.newcomerFriendly >= 4 ? 'easy win' : 'worth a look';
  return d == null ? 'Start with the $where job: $ease.' : 'Start with the $where job: $ease, $d days.';
}

String matchingRulesShort(Profile p) =>
    'Your lines of work, within ${p.radiusMi} mi of ${p.city.isEmpty ? 'you' : p.city}, open to your certifications, '
    'and at least $kMinDaysToPrep days to prepare. Easiest first.';

Future<void> showMatchingRules(BuildContext context) {
  final t = context.t;
  final p = AppScope.read(context).profile;
  final rules = [
    ('Your lines of work', p.lines.isEmpty ? 'You haven\'t picked any yet.' : (p.lines.toList()..sort()).join(', ')),
    ('Within your radius', p.hasPlace ? 'Up to ${p.radiusMi} miles from ${p.place}, measured straight-line from the notice\'s place of work.' : 'Add your city to measure distance.'),
    ('A set-aside you can bid on', 'No set-aside, or one your certifications cover (${p.certs.isEmpty ? 'none listed' : p.certs.map((c) => c.short).join(', ')}).'),
    ('Time to prepare', 'At least $kMinDaysToPrep days before it\'s due, or no deadline yet.'),
    ('Easiest first', 'Sorted by Ember\'s newcomer score (from the notice text), then distance, then time left.'),
  ];
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        Text('How matching works', style: t.display(26)),
        const SizedBox(height: 6),
        Text('Code does the matching, from your profile and the notice data. Ember only read the notices.', style: t.body(15, color: t.muted)),
        const SizedBox(height: 16),
        for (final (i, r) in rules.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 30, child: Text('${i + 1}', style: t.isPro ? t.mono(15, color: t.accentDark) : t.display(18))),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.$1, style: t.body(16, weight: FontWeight.w700)),
                  Text(r.$2, style: t.body(15, color: t.muted)),
                ]),
              ),
            ]),
          ),
        SkinButton(label: 'Got it', trailing: null, expand: true, onPressed: () => Navigator.of(ctx).pop()),
      ],
    ),
  );
}

/// A titled list of notices (shelves, "Review the 7").
class NoticeListScreen extends StatelessWidget {
  const NoticeListScreen({super.key, required this.title, required this.notices, this.note, this.header, this.kicker, this.profile, this.trailing});
  final String title;
  final List<Notice> notices;
  final String? note;
  final Widget? header;

  /// Above the title, before the count: "Custodial" reads "Custodial · 31 notices".
  final String? kicker;

  /// Miles are measured from this profile's place (default: the business's).
  final Profile? profile;

  /// Replaces each row's due date on the right (e.g. a stated value).
  final Widget Function(Notice n)? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    final count = '${notices.length} ${notices.length == 1 ? 'notice' : 'notices'}';
    return Scaffold(
      backgroundColor: t.bg,
      body: Column(children: [
        ScreenHeader(title: title, kicker: kicker == null ? count : '$kicker · $count', trailing: t.isFun ? Sticker('${notices.length}', angle: 3) : null),
        if (t.isPro) Container(height: 1, color: t.line),
        Expanded(
          // Built lazily: a search with no filters can list thousands of notices.
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(20, 16, 20, listBottom(context)),
            itemCount: notices.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return MaxWidth(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ?header,
                    if (note != null) ...[Text(note!, style: t.body(14, color: t.muted)), const SizedBox(height: 14)],
                    if (notices.isEmpty)
                      Padding(padding: const EdgeInsets.symmetric(vertical: 40), child: Text('Nothing here right now.', textAlign: TextAlign.center, style: t.body(16, color: t.muted))),
                  ]),
                );
              }
              final n = notices[i - 1];
              final row = NoticeRow(notice: n, today: s.today, profile: profile ?? s.profile, trailing: trailing?.call(n), onTap: () => openNotice(context, n));
              if (t.isFun) return MaxWidth(child: row);
              // Pro: rows read as one card, with hairlines between.
              final first = i == 1, last = i == notices.length;
              // (Rounded corners come from clipping: a border with mixed sides can't take a radius.)
              return MaxWidth(
                child: ClipRRect(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(first ? t.cardRadius : 0), bottom: Radius.circular(last ? t.cardRadius : 0)),
                  child: Container(
                    decoration: BoxDecoration(
                      color: t.surface,
                      border: Border(
                        left: BorderSide(color: t.line),
                        right: BorderSide(color: t.line),
                        top: first ? BorderSide(color: t.line) : BorderSide.none,
                        bottom: BorderSide(color: t.line),
                      ),
                    ),
                    child: row,
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// Search: Ember turns the words into filters (or keywords do, without a key).
class SearchResultsScreen extends StatefulWidget {
  const SearchResultsScreen({super.key, required this.query});
  final String query;

  @override
  State<SearchResultsScreen> createState() => _SearchResultsScreenState();
}

class _SearchResultsScreenState extends State<SearchResultsScreen> {
  Filters? _filters;
  String _source = '';
  double _cost = 0;

  /// Where and how far (null radius = any distance): only from the where control,
  /// a city with its state. Until the user picks, it's the business's own city (read
  /// fresh each build, so a city changed in Settings shows here too), any distance.
  bool _picked = false;
  Where? _where;
  int? _radius;
  bool _showUnplaced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_filters == null && _source.isEmpty) _run();
  }

  Future<void> _run() async {
    final s = AppScope.read(context);
    _source = 'working';
    final cats = s.snapshot.categories.map((c) => c.name).toList();
    final r = await QueryService(ember: s.ember('Search: ${widget.query}')).parse(widget.query, categories: cats);
    if (!mounted) return;
    setState(() {
      _filters = r.filters;
      _source = r.source;
      _cost = r.costUsd;
    });
  }

  Future<void> _pickWhere() async {
    final p = AppScope.read(context).profile;
    final home = homeWhere(p.city, p.state, p.lat, p.lon);
    final got = await showWherePicker(context, current: _picked ? _where : home, radiusMi: _picked ? _radius : null, home: home, allowAny: true);
    if (got == null || !mounted) return;
    setState(() {
      _picked = true;
      _where = got.$1;
      _radius = got.$2;
      _showUnplaced = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    final f = _filters;
    if (f == null) {
      return Scaffold(
        backgroundColor: t.bg,
        body: Column(children: [
          ScreenHeader(title: '"${widget.query}"', kicker: 'Search'),
          Padding(padding: const EdgeInsets.all(24), child: Text(s.hasEmberKey ? 'Ember is reading your search · under 1¢' : 'Matching your words…', style: t.body(16, color: t.muted))),
        ]),
      );
    }
    final today = s.today;
    // Words become filters about the work; where is only the bar (a city with its state).
    final base = f;
    final open = s.notices.where((n) => (n.daysLeft(today) ?? 0) >= 0 && base.matches(n, now: today)).toList();
    final w = _picked ? _where : homeWhere(s.profile.city, s.profile.state, s.profile.lat, s.profile.lon);
    final r = _picked ? _radius : null;
    var unplaced = 0, beyond = 0;
    List<Notice> results;
    if (w != null && r != null) {
      final within = <Notice>[], noPlace = <Notice>[];
      for (final n in open) {
        final d = w.milesTo(n);
        if (d == null) {
          noPlace.add(n);
        } else if (d <= r) {
          within.add(n);
        } else {
          beyond++;
        }
      }
      unplaced = noPlace.length;
      results = [...sortNotices(within, base, SortMode.bestFit), if (_showUnplaced) ...sortNotices(noPlace, base, SortMode.bestFit)];
    } else if (w != null) {
      results = sortNotices(open, base.copyWith(near: w.name, nearLat: w.lat, nearLon: w.lon), SortMode.bestFit);
    } else {
      results = sortNotices(open, base, SortMode.bestFit);
    }
    final chips = [
      if (f.category != null) 'Work: ${f.category}',
      if (f.stage != null) f.stage!,
      if (f.noClearance) 'No clearance',
      if (f.newcomerMin > 0) 'Newcomer ${f.newcomerMin}+',
      if (f.dueWithinDays > 0) 'Due within ${f.dueWithinDays} days',
    ];
    final home = homeWhere(s.profile.city, s.profile.state, s.profile.lat, s.profile.lon);
    Widget link(String text, VoidCallback onTap) => TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), padding: const EdgeInsets.symmetric(horizontal: 4)),
          onPressed: onTap,
          child: Text(text, style: t.body(14, weight: FontWeight.w700, color: t.isPro ? t.primary : t.ink).copyWith(decoration: TextDecoration.underline)),
        );
    final sourceLine = _source == 'Ember'
        ? 'Ember turned your words into these filters (${aboutCents(_cost)}).'
        : _source.startsWith('keywords (')
            ? 'Ember couldn\'t answer, so this matched your words by keywords.'
            : 'Matched by keywords. Add an Ember key in Settings for smarter search.';
    return NoticeListScreen(
      title: '"${widget.query}"',
      notices: results,
      header: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        WhereBar(where: w, radiusMi: r, onTap: _pickWhere),
        const SizedBox(height: 10),
        Text(sourceLine, style: t.body(14, color: _source.startsWith('keywords (') ? t.warn : t.muted)),
        const SizedBox(height: 8),
        if (chips.isEmpty)
          Text(w != null && r != null ? 'No other filters in those words.' : 'No filters found in those words, so this shows everything open.', style: t.body(14, color: t.muted))
        else
          Wrap(spacing: 8, runSpacing: 8, children: [for (final c in chips) Tag(c)]),
        if (w != null && r == null && results.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Closest to ${w.name} first.${home != null && home != w ? ' Miles on each notice are from your business.' : ''}', style: t.body(13, color: t.muted)),
        ],
        if (w != null && r != null && home != null && home != w) ...[
          const SizedBox(height: 8),
          Text('Miles on each notice are from your business.', style: t.body(13, color: t.muted)),
        ],
        if (beyond > 0)
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('$beyond more beyond $r mi.', style: t.body(14, color: t.muted)),
            link('Any distance', () => setState(() => _radius = null)),
          ]),
        if (unplaced > 0)
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(_showUnplaced ? '$unplaced that don\'t say where the work is are at the end.' : '$unplaced don\'t say where the work is.', style: t.body(14, color: t.muted)),
            link(_showUnplaced ? 'Hide them' : 'Show them too', () => setState(() => _showUnplaced = !_showUnplaced)),
          ]),
        const SizedBox(height: 14),
      ]),
    );
  }
}
