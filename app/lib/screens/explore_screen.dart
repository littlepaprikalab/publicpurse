import 'package:flutter/material.dart';

import '../models/filters.dart';
import '../models/notice.dart';
import '../state/app_state.dart';
import '../widgets/notice_card.dart';
import 'notice_screen.dart';

/// Shelves that answer "what's available?" without a search.
class Shelf {
  const Shelf(this.title, this.subtitle, this.filters, this.icon);

  final String title;
  final String subtitle;
  final Filters filters;
  final IconData icon;
}

const shelves = [
  Shelf('Easy wins', 'Newcomer-friendly, no clearance', Filters(newcomerMin: 4, noClearance: true), Icons.emoji_events_outlined),
  Shelf('Closing soon', 'Due within 14 days', Filters(dueWithinDays: 14), Icons.timer_outlined),
  Shelf('Get on the radar', 'Sources sought: a short reply comes first', Filters(stage: 'Sources sought'), Icons.campaign_outlined),
];

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key, required this.state});

  final AppState state;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final _ctrl = TextEditingController();

  static const _examples = [
    'cleaning near San Antonio, no clearance',
    'easy wins in Texas',
    'HVAC in Oklahoma',
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _ask([String? text]) {
    final t = (text ?? _ctrl.text).trim();
    if (t.isEmpty) return;
    _ctrl.text = t;
    FocusScope.of(context).unfocus();
    widget.state.ask(t);
  }

  void _open(Notice n) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => NoticeScreen(state: widget.state, notice: n)));
  }

  void _clear() {
    _ctrl.clear();
    widget.state.clearAll();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Public Purse'),
            leading: s.browsing
                ? null
                : IconButton(icon: const Icon(Icons.arrow_back), tooltip: 'Back to browse', onPressed: _clear),
            actions: [
              if (s.usingDemoData)
                const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: Chip(label: Text('Demo data'), visualDensity: VisualDensity.compact),
                ),
            ],
          ),
          body: s.loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: s.loadNotices,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: [
                      _searchField(s),
                      if (s.error != null) ...[
                        const SizedBox(height: 8),
                        Text(s.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ],
                      const SizedBox(height: 8),
                      if (s.browsing) ..._browse(context, s) else ..._results(context, s),
                    ],
                  ),
                ),
        );
      },
    );
  }

  Widget _searchField(AppState s) {
    return TextField(
      controller: _ctrl,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => _ask(),
      decoration: InputDecoration(
        hintText: 'Search in plain English (optional)',
        prefixIcon: const Icon(Icons.search),
        border: const OutlineInputBorder(),
        suffixIcon: s.parsing
            ? const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            : IconButton(icon: const Icon(Icons.arrow_forward), tooltip: 'Search', onPressed: () => _ask()),
      ),
    );
  }

  // ---------- Browse: no search term needed ----------

  List<Widget> _browse(BuildContext context, AppState s) {
    final theme = Theme.of(context);
    return [
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [for (final e in _examples) ActionChip(label: Text(e), onPressed: () => _ask(e))],
      ),
      const SizedBox(height: 12),
      Text('${s.notices.length} open notices', style: theme.textTheme.bodySmall),
      for (final shelf in shelves) _shelf(context, s, shelf),
      const SizedBox(height: 16),
      Text('Browse by type of work', style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 2.4,
        children: [
          for (final c in s.categories)
            _CategoryTile(
              name: c,
              count: s.count(Filters(category: c)),
              onTap: () => s.setFilters(Filters(category: c)),
            ),
        ],
      ),
    ];
  }

  Widget _shelf(BuildContext context, AppState s, Shelf shelf) {
    final items = s.shelf(shelf.filters);
    final total = s.count(shelf.filters);
    if (items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(shelf.icon, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(shelf.title, style: theme.textTheme.titleMedium),
                    Text(shelf.subtitle, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              TextButton(onPressed: () => s.setFilters(shelf.filters), child: Text('See all $total')),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 150,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) => SizedBox(
                width: 240,
                child: NoticeCard(notice: items[i], compact: true, onTap: () => _open(items[i])),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- Results: after a search, tile, shelf or heatmap tap ----------

  List<Widget> _results(BuildContext context, AppState s) {
    final theme = Theme.of(context);
    final results = s.results;
    final f = s.filters;

    final chips = <Widget>[
      if (f.category != null) _chip('Work: ${f.category}', () => s.setFilters(f.copyWith(category: null), keepQuery: true)),
      if (f.state != null) _chip('State: ${f.state}', () => s.setFilters(f.copyWith(state: null), keepQuery: true)),
      if ((f.near ?? '').isNotEmpty) _chip('Near ${f.near}', () => s.setFilters(f.copyWith(near: null), keepQuery: true)),
      if (f.stage != null) _chip(f.stage!, () => s.setFilters(f.copyWith(stage: null), keepQuery: true)),
      if (f.noClearance) _chip('No clearance', () => s.setFilters(f.copyWith(noClearance: false), keepQuery: true)),
      if (f.newcomerMin > 0) _chip('Newcomer ${f.newcomerMin}+', () => s.setFilters(f.copyWith(newcomerMin: 0), keepQuery: true)),
      if (f.dueWithinDays > 0) _chip('Due within ${f.dueWithinDays} days', () => s.setFilters(f.copyWith(dueWithinDays: 0), keepQuery: true)),
    ];

    final source = s.querySource;
    String? sourceLine;
    if (s.lastQuery != null && source != null) {
      sourceLine = source == 'Ember'
          ? 'Ember turned "${s.lastQuery}" into these filters:'
          : 'Matched "${s.lastQuery}" by $source. Add an Ember key in Settings for smarter search.';
    }

    return [
      if (sourceLine != null) Text(sourceLine, style: theme.textTheme.bodySmall),
      if (chips.isNotEmpty) Wrap(spacing: 6, runSpacing: 4, children: chips),
      if (f.category != null && f.state == null) _stateChips(context, s),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(child: Text('${results.length} of ${s.notices.length} notices', style: theme.textTheme.bodySmall)),
          PopupMenuButton<SortMode>(
            initialValue: s.sortMode,
            onSelected: s.setSort,
            itemBuilder: (_) => [for (final m in SortMode.values) PopupMenuItem(value: m, child: Text(m.label))],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [const Icon(Icons.sort, size: 18), const SizedBox(width: 4), Text(s.sortMode.label)],
              ),
            ),
          ),
        ],
      ),
      if (results.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Center(child: Text('No matches. Remove a filter above.', style: theme.textTheme.bodyMedium)),
        ),
      for (final n in results) NoticeCard(notice: n, onTap: () => _open(n)),
    ];
  }

  Widget _chip(String label, VoidCallback onDeleted) =>
      InputChip(label: Text(label), onDeleted: onDeleted, visualDensity: VisualDensity.compact);

  /// After picking a type of work, show where it is: TX 9 · OK 3.
  Widget _stateChips(BuildContext context, AppState s) {
    final f = s.filters;
    final counts = <String, int>{};
    for (final n in s.notices) {
      if (n.state.isNotEmpty && f.copyWith(state: null).matches(n)) {
        counts[n.state] = (counts[n.state] ?? 0) + 1;
      }
    }
    final states = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    if (states.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final st in states)
            ActionChip(
              avatar: const Icon(Icons.place_outlined, size: 16),
              label: Text('$st ${counts[st]}'),
              onPressed: () => s.setFilters(f.copyWith(state: st), keepQuery: true),
            ),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.name, required this.count, required this.onTap});

  final String name;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text(name, style: theme.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis)),
              Text('$count', style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.primary)),
            ],
          ),
        ),
      ),
    );
  }
}
