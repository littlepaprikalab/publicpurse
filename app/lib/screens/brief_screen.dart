import 'package:flutter/material.dart';

import '../models/brief.dart';
import '../models/notice.dart';
import '../state/app_state.dart';

class BriefScreen extends StatefulWidget {
  const BriefScreen({super.key, required this.state, required this.notice});

  final AppState state;
  final Notice notice;

  @override
  State<BriefScreen> createState() => _BriefScreenState();
}

class _BriefScreenState extends State<BriefScreen> {
  late Future<Brief> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.state.brief(widget.notice);
  }

  void _retry() => setState(() => _future = widget.state.brief(widget.notice));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Go / no-go brief')),
      body: FutureBuilder<Brief>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(widget.state.hasEmberKey
                      ? 'Ember is reading the notice and its attachments…'
                      : 'Building a demo brief…'),
                ],
              ),
            );
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Could not write the brief.\n${snap.error}', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _retry, child: const Text('Try again')),
                  ],
                ),
              ),
            );
          }
          return _BriefView(brief: snap.data!);
        },
      ),
    );
  }
}

class _BriefView extends StatelessWidget {
  const _BriefView({required this.brief});

  final Brief brief;

  Color _verdictColor(ColorScheme cs) => switch (brief.verdict) {
        'GO' => Colors.green.shade700,
        'NO-GO' => cs.error,
        _ => Colors.orange.shade800,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final b = brief;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: cs.tertiaryContainer,
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: _verdictColor(cs), borderRadius: BorderRadius.circular(6)),
                  child: Text(b.verdict, style: theme.textTheme.labelLarge?.copyWith(color: Colors.white)),
                ),
                const SizedBox(height: 10),
                Text(b.headline, style: theme.textTheme.titleLarge?.copyWith(color: cs.onTertiaryContainer)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final it in b.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.label, style: theme.textTheme.labelLarge),
                Text(it.value, style: theme.textTheme.bodyLarge),
                if (it.quote != null)
                  Text('“${it.quote}”',
                      style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic, color: cs.onSurfaceVariant)),
                if (!it.verified && !b.demo)
                  Row(
                    children: [
                      Icon(Icons.help_outline, size: 14, color: cs.error),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text('Check this: the quote was not found in the text the app could read.',
                            style: theme.textTheme.bodySmall?.copyWith(color: cs.error)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        if (b.risks.isNotEmpty) ...[
          Text('Risks', style: theme.textTheme.titleMedium),
          for (final r in b.risks) _bullet(context, r),
          const SizedBox(height: 12),
        ],
        if (b.nextSteps.isNotEmpty) ...[
          Text('Next steps', style: theme.textTheme.titleMedium),
          for (final r in b.nextSteps) _bullet(context, r),
          const SizedBox(height: 12),
        ],
        const Divider(),
        for (final note in b.notes)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(note, style: theme.textTheme.bodySmall),
          ),
        Text(
          b.demo ? 'Cost: \$0 (demo)' : 'Cost of this read: \$${b.costUsd.toStringAsFixed(4)}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Text('You decide, price and submit. Always confirm details in the official notice.',
            style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
      ],
    );
  }

  Widget _bullet(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [const Text('•  '), Expanded(child: Text(text))],
        ),
      );
}
