import 'package:flutter/material.dart';

import '../state/app_state.dart';

/// Category × state heatmap of open notices. Tap a cell to explore it.
class WhereScreen extends StatelessWidget {
  const WhereScreen({super.key, required this.state, required this.onPick});

  final AppState state;

  /// Called after a cell sets the filters, to switch to the Explore tab.
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final theme = Theme.of(context);
        final cats = state.categories;
        final sts = state.states;
        // Keep the user's other filters (no clearance, newcomer, ...) but not place.
        final base = state.filters.copyWith(category: null, state: null, near: null);
        final counts = <String, int>{};
        var max = 0;
        for (final n in state.notices) {
          if (!base.matches(n)) continue;
          final k = '${n.category}|${n.state}';
          final v = (counts[k] ?? 0) + 1;
          counts[k] = v;
          if (v > max) max = v;
        }

        return Scaffold(
          appBar: AppBar(title: const Text('Where the work is')),
          body: state.notices.isEmpty
              ? const Center(child: Text('No notices loaded yet.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      'Open notices by type of work and state'
                      '${base.isEmpty ? '' : ', with your other filters applied'}. Tap a cell to see the list.',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Table(
                        defaultColumnWidth: const IntrinsicColumnWidth(),
                        border: TableBorder.all(color: theme.colorScheme.outlineVariant),
                        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                        children: [
                          TableRow(
                            decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest),
                            children: [
                              _pad(const Text('')),
                              for (final st in sts) _pad(Text(st, style: theme.textTheme.labelLarge), center: true),
                            ],
                          ),
                          for (final c in cats)
                            TableRow(
                              children: [
                                _pad(Text(c, style: theme.textTheme.bodyMedium)),
                                for (final st in sts)
                                  _HeatCell(
                                    count: counts['$c|$st'] ?? 0,
                                    max: max,
                                    onTap: () {
                                      state.setFilters(base.copyWith(category: c, state: st));
                                      onPick();
                                    },
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  static Widget _pad(Widget child, {bool center = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: center ? Center(child: child) : child,
      );
}

class _HeatCell extends StatelessWidget {
  const _HeatCell({required this.count, required this.max, required this.onTap});

  final int count;
  final int max;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final share = max == 0 ? 0.0 : count / max;
    final bg = count == 0 ? Colors.transparent : cs.primary.withAlpha((40 + 200 * share).round());
    final fg = share > 0.6 ? cs.onPrimary : cs.onSurface;
    return Material(
      color: bg,
      child: InkWell(
        onTap: count == 0 ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Center(child: Text(count == 0 ? '·' : '$count', style: TextStyle(color: fg))),
        ),
      ),
    );
  }
}
