import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/notice.dart';
import '../state/app_state.dart';
import '../widgets/notice_card.dart';
import 'brief_screen.dart';

/// Everything Ember pulled out of one notice, with the quotes behind it.
class NoticeScreen extends StatelessWidget {
  const NoticeScreen({super.key, required this.state, required this.notice});

  final AppState state;
  final Notice notice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = notice;
    final place = [n.city, n.state].where((e) => e.isNotEmpty).join(', ');
    final rows = <(String, String)>[
      ('Type of work', n.category),
      if (n.agency.isNotEmpty) ('Agency', n.agency),
      if (place.isNotEmpty) ('Place', place),
      if (n.noticeType.isNotEmpty) ('Stage', n.noticeType),
      if (n.setAside.isNotEmpty) ('Who can bid', n.setAside),
      if (n.naics.isNotEmpty) ('Industry code', n.naics),
      ('Due', n.due == null ? 'Not listed' : '${formatDate(n.due, withYear: true)} (${dueLabel(n.due)})'),
      if (n.scale.isNotEmpty) ('Size', n.scale),
      ('Security clearance', n.needsClearance ? 'Required' : 'None found'),
      ('Barriers', n.barriers.isEmpty ? 'None found' : n.barriers.join(', ')),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Notice')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          if (n.demo)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Made-up demo notice', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.error)),
            ),
          Text(n.summary, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 6),
          Text('As posted: ${n.title}',
              style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace', color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          if (n.scored)
            Row(children: [
              NewcomerDots(score: n.newcomerFriendly, size: 14),
              const SizedBox(width: 8),
              Text('Newcomer-friendly ${n.newcomerFriendly} of 5', style: theme.textTheme.bodyMedium),
            ]),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final (label, value) in rows)
                    ListTile(
                      dense: true,
                      title: Text(label, style: theme.textTheme.labelMedium),
                      subtitle: Text(value, style: theme.textTheme.bodyMedium),
                    ),
                ],
              ),
            ),
          ),
          if (n.evidence.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('What Ember quoted', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text('The exact words behind each field, checked against the notice.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            for (final e in n.evidence)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.field.replaceAll('_', ' '),
                        style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onTertiaryContainer)),
                    const SizedBox(height: 2),
                    Text('“${e.quote}”',
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontStyle: FontStyle.italic, color: theme.colorScheme.onTertiaryContainer)),
                  ],
                ),
              ),
          ],
          if (n.samUrl.isNotEmpty) ...[
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link),
              title: const Text('Official notice on SAM.gov'),
              subtitle: Text(n.samUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                icon: const Icon(Icons.copy),
                tooltip: 'Copy link',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: n.samUrl));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
                },
              ),
            ),
          ],
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.description_outlined),
        label: Text(state.hasEmberKey ? 'Brief me · full read' : 'Brief me (demo)'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => BriefScreen(state: state, notice: n)),
        ),
      ),
    );
  }
}
