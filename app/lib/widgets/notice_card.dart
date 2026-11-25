import 'package:flutter/material.dart';

import '../models/notice.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String formatDate(DateTime? d, {bool withYear = false}) {
  if (d == null) return 'no date';
  final base = '${_months[d.month - 1]} ${d.day}';
  return withYear ? '$base, ${d.year}' : base;
}

/// "due in 5 days", "due today", "closed".
String dueLabel(DateTime? d) {
  if (d == null) return 'no deadline listed';
  final now = DateTime.now();
  final days = d.difference(DateTime(now.year, now.month, now.day)).inDays;
  if (days < 0) return 'closed';
  if (days == 0) return 'due today';
  if (days == 1) return 'due tomorrow';
  if (days <= 21) return 'due in $days days';
  return 'due ${formatDate(d)}';
}

class NewcomerDots extends StatelessWidget {
  const NewcomerDots({super.key, required this.score, this.size = 10});

  final int score;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Semantics(
      label: 'Newcomer-friendly $score of 5',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Icon(i < score ? Icons.circle : Icons.circle_outlined, size: size, color: color),
            ),
        ],
      ),
    );
  }
}

class NoticeCard extends StatelessWidget {
  const NoticeCard({super.key, required this.notice, required this.onTap, this.compact = false});

  final Notice notice;
  final VoidCallback onTap;

  /// Compact cards sit in the horizontal shelves.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final n = notice;
    final place = [n.city, n.state].where((e) => e.isNotEmpty).join(', ');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                n.summary,
                style: theme.textTheme.titleSmall,
                maxLines: compact ? 2 : 3,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                [place, if (!compact) n.agency].where((e) => e.isNotEmpty).join(' · '),
                style: muted,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                [if (n.noticeType.isNotEmpty) n.noticeType, dueLabel(n.due)].join(' · '),
                style: muted,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (n.scored) ...[
                    NewcomerDots(score: n.newcomerFriendly),
                    const SizedBox(width: 6),
                    Text('newcomer-friendly', style: muted),
                  ] else
                    Text('not scored yet', style: muted),
                ],
              ),
              if (!compact && (n.barriers.isNotEmpty || n.needsClearance)) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (n.needsClearance) _Tag('Clearance required', strong: true),
                    for (final b in n.barriers.where((b) => !b.toLowerCase().contains('clearance'))) _Tag(b),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.strong = false});

  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = strong ? cs.errorContainer : cs.secondaryContainer;
    final fg = strong ? cs.onErrorContainer : cs.onSecondaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg)),
    );
  }
}
