import 'dart:math' as math;

import '../models/memory.dart';
import '../models/notice.dart';
import '../services/insights.dart';
import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/format.dart';
import '../widgets/shell.dart';
import '../widgets/skin_widgets.dart';
import 'explore_screen.dart';
import 'routes.dart';

/// Overnight alerts (amended, new matches) and the watchlist with days left.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    // Alerts for notices in the data on screen (another data set's alerts wait for it).
    final amended = s.alerts.where((a) => a.kind == AlertKind.amended && s.byId(a.id) != null).toList();
    final fresh = s.alerts.where((a) => a.kind == AlertKind.newMatch && s.byId(a.id) != null).toList();
    final unread = [...amended, ...fresh].where((a) => !a.read).length;
    final saved = s.saved.values.toList()..sort((a, b) => (a.due ?? DateTime(2100)).compareTo(b.due ?? DateTime(2100)));

    return Scaffold(
      backgroundColor: t.bg,
      body: ListView(
        padding: EdgeInsets.only(bottom: listBottom(context)),
        children: [
          Container(
            decoration: BoxDecoration(color: t.isPro ? t.surface : t.bg, border: t.isPro ? Border(bottom: BorderSide(color: t.line)) : null),
            padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 14, 20, 14),
            child: MaxWidth(
              child: Builder(builder: (context) {
                final titleBlock = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (t.isPro) Text('ALERTS AND WATCHLIST', semanticsLabel: 'Alerts and watchlist', style: t.mono(11, color: t.muted).copyWith(letterSpacing: 1.2)),
                  Text('Saved', style: t.display(t.isPro ? 32 : 40)),
                ]);
                // Part of the heading ("Saved, 2 new"), so it isn't read before it.
                final sticker = t.isFun && unread > 0 ? Sticker('$unread new', color: t.mint, angle: -3) : null;
                final markRead = unread > 0
                    ? TextButton(onPressed: s.markAlertsRead, child: Text('Mark read', style: t.body(14, weight: FontWeight.w600, color: t.isPro ? t.primary : t.ink)))
                    : null;
                // The heading is the title block only: "Mark read" beside it stays its own button
                // (a button inside a heading makes the web build drop the heading).
                Widget heading(Widget child) => Semantics(header: true, container: true, child: child);
                // Large text or a narrow phone: "Mark read" stays beside the heading when both fit on
                // one line, and goes under it when they don't (instead of squeezing "Saved" mid-word).
                if (tightRow(context)) {
                  return OverflowBar(alignment: MainAxisAlignment.spaceBetween, overflowSpacing: 4, children: [
                    heading(Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [titleBlock, ?sticker])),
                    ?markRead,
                  ]);
                }
                return Row(children: [
                  Expanded(child: heading(Row(children: [Expanded(child: titleBlock), ?sticker]))),
                  ?markRead,
                ]);
              }),
            ),
          ),
          MaxWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: SeparateStops(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (amended.isNotEmpty || fresh.isNotEmpty) ...[
                  if (t.isPro) ...[const NumberedHeading(1, 'Overnight'), const SizedBox(height: 12)],
                  _alerts(s, amended, fresh),
                  const SizedBox(height: 28),
                ],
                if (t.isPro)
                  NumberedHeading(amended.isEmpty && fresh.isEmpty ? 1 : 2, 'Your watchlist', trailing: Text('${saved.length} saved', style: t.mono(13, color: t.muted)))
                else
                  // A heading with its count: "Saved, 2 notices".
                  Semantics(
                    header: true,
                    container: true,
                    child: Row(children: [
                      Expanded(child: Text('Saved', style: t.display(24))),
                      if (saved.isNotEmpty)
                        Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: t.lemon, borderRadius: BorderRadius.circular(10), border: Border.all(color: t.ink, width: t.borderWidth)),
                          child: Text('${saved.length}', semanticsLabel: '${saved.length} ${saved.length == 1 ? 'notice' : 'notices'}', style: t.display(16)),
                        ),
                    ]),
                  ),
                const SizedBox(height: 12),
                if (saved.isEmpty) _empty(context) else _watchlist(s, saved),
              ])),
            ),
          ),
        ],
      ),
    );
  }

  Widget _alerts(AppState s, List<AlertItem> amended, List<AlertItem> fresh) {
    final t = context.t;
    final cards = <Widget>[
      for (final a in amended.take(5)) _amendedCard(s, a),
      if (fresh.isNotEmpty) _newCard(s, fresh),
    ];
    if (t.isFun) {
      return Column(children: [for (final c in cards) Padding(padding: const EdgeInsets.only(bottom: 18), child: c)]);
    }
    return SkinCard(
      padding: EdgeInsets.zero,
      clip: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < cards.length; i++) ...[if (i > 0) Container(height: 1, color: t.line), cards[i]],
      ]),
    );
  }

  Widget _amendedCard(AppState s, AlertItem a) {
    final t = context.t;
    final n = s.byId(a.id);
    final title = a.detail.isEmpty ? 'Notice amended' : a.detail;
    final sub = [a.summary, if (n != null && n.place.isNotEmpty) n.placeShown].join(', ');
    void open() {
      if (n != null) openNotice(context, n);
    }

    if (t.isFun) {
      return Stack(clipBehavior: Clip.none, children: [
        Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(t.cardRadius), boxShadow: [BoxShadow(color: t.coral, offset: const Offset(6, 6))]),
          child: SkinCard(
            onTap: open,
            shadow: 0,
            padding: const EdgeInsets.fromLTRB(18, 28, 18, 16),
            semanticLabel: 'Amended: $title. $sub',
            child: ExcludeSemantics(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: t.display(22)),
                const SizedBox(height: 4),
                Text('$sub. Check what changed before you price it.', style: t.body(15)),
              ]),
            ),
          ),
        ),
        // The card itself reads "Amended: ...".
        Positioned(top: -14, left: 18, child: ExcludeSemantics(child: Sticker('Amended', color: t.coral, angle: -3, size: 12))),
      ]);
    }
    return Semantics(
      button: true,
      label: 'Amended: $title. $sub',
      container: true,
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              // Tag and date wrap onto two lines when they don't fit beside the dismiss button.
              Expanded(
                child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  const Tag('Amended', tone: TagTone.amber, mono: true),
                  Text(dateShort(a.dataDate) == dateShort(s.today) ? 'today' : 'data of ${dateShort(a.dataDate)}', style: t.mono(13, color: t.muted)),
                ]),
              ),
              IconButton(
                tooltip: 'Dismiss',
                onPressed: () => s.dismissAlert(a),
                icon: Icon(Icons.close, size: 18, color: t.muted),
              ),
            ]),
            Text(title, style: t.display(20)),
            const SizedBox(height: 4),
            Text('$sub. Check what changed before you price it.', style: t.body(15, color: t.muted)),
          ]),
        ),
      ),
    );
  }

  Widget _newCard(AppState s, List<AlertItem> fresh) {
    final t = context.t;
    final notices = [for (final a in fresh) s.byId(a.id)].whereType<Notice>().toList();
    final n = notices.length;
    void open() => Navigator.of(context).push(page(NoticeListScreen(title: '$n new ${n == 1 ? 'fit' : 'fits'}', notices: notices, note: 'Posted since the last data you saw, and they fit your profile.')));
    if (t.isFun) {
      return SkinCard(
        color: t.mint,
        onTap: open,
        semanticLabel: '$n new notices fit you, posted since yesterday',
        child: ExcludeSemantics(
          child: Row(children: [
            Text('$n', style: t.display(50)),
            const SizedBox(width: 14),
            Expanded(child: Text('new ${n == 1 ? 'notice fits' : 'notices fit'} you, posted since yesterday', style: t.display(17, weight: FontWeight.w700))),
            Icon(Icons.arrow_forward, color: t.ink),
          ]),
        ),
      );
    }
    return Semantics(
      button: true,
      label: '$n new notices fit your profile, posted since yesterday',
      container: true,
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Tag('New', tone: TagTone.green, mono: true),
                const SizedBox(height: 8),
                Text('$n new ${n == 1 ? 'notice fits' : 'notices fit'} your profile', style: t.display(20)),
                const SizedBox(height: 4),
                Text('Posted since yesterday', style: t.body(15, color: t.muted)),
              ]),
            ),
            Icon(Icons.chevron_right, color: t.primary),
          ]),
        ),
      ),
    );
  }

  Widget _empty(BuildContext context) {
    final t = context.t;
    return SkinCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.bookmark_border, color: t.isPro ? t.primary : t.ink),
          const SizedBox(width: 8),
          Expanded(child: Text('Nothing saved yet', style: t.isPro ? t.display(19) : t.display(20))),
        ]),
        const SizedBox(height: 6),
        Text('Tap the bookmark on any notice to watch it here. You\'ll see days left and any amendments.', style: t.body(15, color: t.muted)),
        const SizedBox(height: 12),
        SkinButton(
          label: 'See best bets',
          onPressed: () {
            final s = AppScope.read(context);
            final line = s.profile.lines.isEmpty ? (s.snapshot.categories.isEmpty ? null : s.snapshot.categories.first.name) : s.profile.lines.first;
            if (line != null) ShellController.maybeOf(context)?.goTo(AppTab.explore, push: page(categoryFor(line)));
          },
        ),
      ]),
    );
  }

  Widget _watchlist(AppState s, List<SavedItem> saved) {
    final t = context.t;
    final rows = <Widget>[];
    for (final item in saved) {
      final n = s.byId(item.id);
      final due = n?.due ?? item.due;
      final d = due == null ? null : daysBetween(s.today, due);
      final listed = n != null;
      final drafted = s.hasOfficerDraft(item.id);
      final tags = <(String, TagTone)>[
        if (!listed) ('No longer listed', TagTone.amber),
        if (n?.amended ?? false) ('Amended', TagTone.amber),
        if (drafted) ('Question drafted', TagTone.green),
      ];
      final place = n?.placeShown ?? item.place;
      final sem = '${item.summary}. ${d == null ? 'No deadline' : '${daysLeftText(d)} left'}. ${tags.map((x) => x.$1).join(', ')}. $place';
      final row = Dismissible(
        key: ValueKey('saved-${item.id}'),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => s.unsave(item.id),
        background: Container(color: t.warnTint, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: Text('Remove', style: t.body(15, weight: FontWeight.w700, color: t.warn))),
        child: Semantics(
          button: true,
          container: true,
          label: sem,
          onTap: listed ? () => openNotice(context, n) : null,
          onLongPress: () => s.unsave(item.id),
          excludeSemantics: true,
          onLongPressHint: 'Remove from watchlist',
          child: InkWell(
            onTap: listed ? () => openNotice(context, n) : null,
            onLongPress: () => s.unsave(item.id),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: LayoutBuilder(builder: (context, box) {
                final titleStyle = t.isPro ? t.body(17, weight: FontWeight.w500, height: 1.25) : t.display(17, weight: FontWeight.w700);
                final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  WholeWords(item.summary, style: titleStyle, maxLines: 3, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    for (final (label, tone) in tags) Tag(label, tone: tone, mono: t.isPro),
                    Text(place, style: t.body(14, color: t.muted)),
                  ]),
                ]);
                final remove = IconButton(tooltip: 'Remove', onPressed: () => s.unsave(item.id), icon: Icon(Icons.close, color: t.muted));
                // The days on top, the title across the card, at large text or when a word of
                // the title is wider than the room beside the days ("Telecommunications").
                if (largeText(context) || !wordsFit(context, item.summary, titleStyle, box.maxWidth - 86 - (listed ? 0 : 48))) {
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [_days(d), const Spacer(), if (!listed) remove]),
                    const SizedBox(height: 8),
                    text,
                  ]);
                }
                return Row(children: [
                  SizedBox(width: 74, child: Center(child: _days(d))),
                  const SizedBox(width: 12),
                  Expanded(child: text),
                  if (!listed) remove,
                ]);
              }),
            ),
          ),
        ),
      );
      rows.add(t.isFun ? Padding(padding: const EdgeInsets.only(bottom: 14), child: SkinCard(padding: EdgeInsets.zero, clip: true, child: row)) : row);
    }
    if (t.isFun) return Column(children: rows);
    return SkinCard(
      padding: EdgeInsets.zero,
      clip: true,
      child: Column(children: [for (var i = 0; i < rows.length; i++) ...[if (i > 0) Container(height: 1, color: t.line), rows[i]]]),
    );
  }

  Widget _days(int? d) {
    final t = context.t;
    if (t.isPro) {
      return Column(children: [
        Text(d == null ? '—' : d < 0 ? '0' : '$d', style: t.display(32, color: d != null && d < kMinDaysToPrep ? t.warn : t.primary)),
        Text(d != null && d < 0 ? 'CLOSED' : 'DAYS', style: t.label(size: 11)),
      ]);
    }
    final share = d == null ? 0.0 : (d.clamp(0, 30) / 30);
    final color = d == null ? t.muted : d < 10 ? t.coral : d < 21 ? t.lemon : t.mint;
    return SizedBox(
      width: 56,
      height: 56,
      child: Stack(alignment: Alignment.center, children: [
        SizedBox(
          width: 56,
          height: 56,
          child: CircularProgressIndicator(value: math.max(0.04, share), strokeWidth: 7, color: color, backgroundColor: const Color(0xFFEDE3D2)),
        ),
        Text(d == null ? '—' : '${math.max(0, d)}', style: t.display(18)),
      ]),
    );
  }
}
