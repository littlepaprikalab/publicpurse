import 'dart:math' as math;

import '../models/notice.dart';
import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/format.dart';
import '../widgets/notice_tiles.dart';
import '../widgets/pencil.dart';
import '../widgets/shell.dart';
import '../widgets/skin_widgets.dart';
import 'routes.dart';

/// Ember's one-liner (no numbers) plus a count code computed: "Mostly nightly office cleaning; 14 close this week".
/// [closing] is [AppState.closingThisWeek] for the category.
String categoryLine(CategoryInfo c, int closing) {
  final base = c.oneLiner.isNotEmpty ? c.oneLiner : (c.themes.isNotEmpty ? c.themes.map((x) => x.$1).take(2).join(' and ') : '');
  final count = closing > 0 ? '$closing close this week' : '';
  if (base.isEmpty) return count;
  return count.isEmpty ? base : '$base; $count';
}

class BrowseAllScreen extends StatefulWidget {
  const BrowseAllScreen({super.key});

  @override
  State<BrowseAllScreen> createState() => _BrowseAllScreenState();
}

class _BrowseAllScreenState extends State<BrowseAllScreen> {
  bool _national = false;
  String? _open;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    final snap = s.snapshot;
    final national = _national && snap.hasNational;
    int count(CategoryInfo c) => national ? (c.national ?? 0) : c.open;

    final groups = <String, List<CategoryInfo>>{};
    for (final c in snap.categories) {
      if (c.name == 'Unclear' || count(c) == 0) continue;
      groups.putIfAbsent(c.group, () => []).add(c);
    }
    for (final g in groups.values) {
      g.sort((a, b) => count(b) - count(a));
    }
    final order = groups.keys.toList()..sort((a, b) => _total(groups[b]!, count) - _total(groups[a]!, count));
    // Your lines' group opens first.
    _open ??= order.firstWhere((g) => groups[g]!.any((c) => s.profile.lines.contains(c.name)), orElse: () => order.isEmpty ? '' : order.first);
    // Open today: the recounted totals, the same numbers the rows below add up to.
    final total = national ? (snap.nationalTotal ?? 0) : snap.categories.fold<int>(0, (a, c) => a + c.open);
    final edition = snap.editionPlace;

    return Scaffold(
      backgroundColor: t.bg,
      body: Column(children: [
        ScreenHeader(
          title: t.isPro ? 'All lines of work' : 'Browse all',
          kicker: 'Browse all',
          trailing: t.isFun ? Sticker('${commas(total)} in ${national || snap.allStates ? 'US' : snap.editionState}', angle: -3, size: 12) : null,
        ),
        if (t.isPro) Container(height: 1, color: t.line),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 16, 20, listBottom(context)),
            children: [
              MaxWidth(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    // An all-states file is already everything: no edition-vs-US switch.
                    if (!snap.allStates)
                      Segmented<bool>(
                        options: [(false, edition), (true, 'All states')],
                        value: national,
                        onChanged: (v) => setState(() => _national = v && snap.hasNational),
                      ),
                    if (t.isPro) Text('${commas(total)} open${snap.demo ? ' · sample' : ''}', style: t.body(14, color: t.muted)),
                  ]),
                  if (_national && !snap.hasNational) ...[const SizedBox(height: 10), const AmberNote('This data has no nationwide counts.')],
                  if (national && (snap.nationalPlaced ?? 0) > 0) ...[
                    const SizedBox(height: 8),
                    Text('Nationwide counts come from Ember sorting titles only.', style: t.body(13, color: t.muted)),
                  ],
                  const SizedBox(height: 16),
                  if (t.isPro) _proGroups(s, groups, order, count, national) else _funGroups(s, groups, order, count, national),
                ]),
              ),
            ],
          ),
        ),
      ]),
    );
  }

  int _total(List<CategoryInfo> l, int Function(CategoryInfo) count) => l.fold(0, (a, c) => a + count(c));

  Widget _proGroups(AppState s, Map<String, List<CategoryInfo>> groups, List<String> order, int Function(CategoryInfo) count, bool national) {
    final t = context.t;
    final max = order.isEmpty ? 1 : _total(groups[order.first]!, count);
    return SkinCard(
      padding: EdgeInsets.zero,
      clip: true,
      child: Column(children: [
        for (final (i, g) in order.indexed) ...[
          if (i > 0) Container(height: 1, color: t.line),
          Semantics(
            button: true,
            expanded: _open == g,
            label: '$g: ${_total(groups[g]!, count)} open',
            container: true,
            onTap: () => setState(() => _open = _open == g ? '' : g),
            excludeSemantics: true,
            child: InkWell(
              onTap: () => setState(() => _open = _open == g ? '' : g),
              child: Container(
                color: _open == g ? t.primaryTint : null,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text(g, style: t.display(19))),
                    Text(commas(_total(groups[g]!, count)), style: t.body(16, weight: FontWeight.w700)),
                    const SizedBox(width: 10),
                    Icon(_open == g ? Icons.expand_less : Icons.expand_more, color: t.primary),
                  ]),
                  const SizedBox(height: 8),
                  ClipRect(
                    child: Container(
                      height: 4,
                      color: t.primaryTint,
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(widthFactor: _total(groups[g]!, count) / max, child: Container(color: t.primary)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(groups[g]!.take(4).map((c) => c.name).join(' · '), style: t.body(14, color: t.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ),
          ),
          if (_open == g)
            for (final c in groups[g]!) ...[
              Container(height: 1, color: t.line),
              _proRow(s, c, count(c), national),
            ],
        ],
      ]),
    );
  }

  Widget _proRow(AppState s, CategoryInfo c, int n, bool national) {
    final t = context.t;
    final mine = s.profile.lines.contains(c.name);
    final line = categoryLine(c, s.closingThisWeek[c.name] ?? 0);
    return Semantics(
      button: true,
      label: '${c.name}${mine ? ', your line' : ''}: $n open. $line',
      container: true,
      onTap: () => openCategory(context, c.name),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => openCategory(context, c.name),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 12, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(c.name, style: t.body(17, weight: FontWeight.w600)),
                  if (mine) const HandNote('your line', size: 19, angle: -3),
                ]),
              ),
              Text(commas(n), style: t.body(16, weight: FontWeight.w700)),
            ]),
            if (line.isNotEmpty && !national) ...[
              const SizedBox(height: 2),
              Text(line, style: t.display(16, weight: FontWeight.w400, style: FontStyle.italic, color: t.muted)),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _funGroups(AppState s, Map<String, List<CategoryInfo>> groups, List<String> order, int Function(CategoryInfo) count, bool national) {
    final t = context.t;
    final colors = funColors(t);
    final open = order.contains(_open) ? _open! : (order.isEmpty ? null : order.first);
    final rest = order.where((g) => g != open).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (open != null)
        SkinCard(
          padding: EdgeInsets.zero,
          clip: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              color: t.blue,
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Row(children: [
                Icon(categoryIcon(groups[open]!.first.name), color: t.surface),
                const SizedBox(width: 12),
                Expanded(child: Text(open, style: t.display(22, color: t.surface))),
                Text(commas(_total(groups[open]!, count)), style: t.display(24, color: t.surface)),
              ]),
            ),
            for (final c in groups[open]!) ...[
              Container(height: t.borderWidth, color: t.ink),
              Semantics(
                button: true,
                label: '${c.name}: ${count(c)} open',
                container: true,
                onTap: () => openCategory(context, c.name),
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => openCategory(context, c.name),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c.name, style: t.display(18, weight: FontWeight.w700)),
                          if (!national && categoryLine(c, s.closingThisWeek[c.name] ?? 0).isNotEmpty)
                            Text(categoryLine(c, s.closingThisWeek[c.name] ?? 0), style: t.body(14, color: t.muted)),
                        ]),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: t.lemon, borderRadius: BorderRadius.circular(12), border: Border.all(color: t.ink, width: 2)),
                        child: Text(commas(count(c)), style: t.display(15)),
                      ),
                    ]),
                  ),
                ),
              ),
            ],
          ]),
        ),
      const SizedBox(height: 18),
      Wrap(spacing: 16, runSpacing: 16, children: [
        for (final (i, g) in rest.indexed)
          LayoutBuilder(builder: (context, c) {
            // Two per row; one at large text, where a real group name ("Professional
            // services") broke in the middle of a half-width card.
            final full = MediaQuery.sizeOf(context).width.clamp(0.0, 480.0) - 40;
            final w = math.max(0.0, largeText(context) ? full : (full - 16) / 2);
            final color = colors[(i + 1) % colors.length];
            return SizedBox(
              width: w,
              child: SkinCard(
                color: color,
                onTap: () => setState(() => _open = g),
                semanticLabel: '$g: ${_total(groups[g]!, count)} open. Tap to show its lines.',
                child: ExcludeSemantics(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(commas(_total(groups[g]!, count)), style: t.display(30, color: t.onColor(color))),
                    const SizedBox(height: 4),
                    WholeWords(g, style: t.display(16, weight: FontWeight.w700, color: t.onColor(color)), maxLines: 2),
                  ]),
                ),
              ),
            );
          }),
      ]),
    ]);
  }
}
