import 'dart:math' as math;
import 'dart:typed_data';

import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/brief.dart';
import '../models/notice.dart';
import '../services/brief_pdf.dart';
import '../services/attachments.dart';
import '../services/brief_service.dart';
import '../services/ember_client.dart';
import '../services/insights.dart';
import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/format.dart';
import '../widgets/past_awards.dart' show monthYear, niceName;
import '../widgets/pencil.dart';
import '../widgets/shell.dart';
import '../widgets/skin_widgets.dart';
import 'ask_sheet.dart';

class BriefScreen extends StatefulWidget {
  const BriefScreen({super.key, required this.notice});
  final Notice notice;

  @override
  State<BriefScreen> createState() => _BriefScreenState();
}

class _BriefScreenState extends State<BriefScreen> {
  Brief? _brief;
  String? _error;
  bool _authError = false;
  String _progress = '';
  EmberCancel? _cancel;
  bool _fresh = false;
  bool _started = false;

  Notice get n => widget.notice;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  /// Cached brief, else a fresh Ember read (with a key), else a saved one, else fields only.
  bool get _running => _cancel != null;

  Future<void> _load({bool force = false}) async {
    if (_running) return; // one paid call at a time
    final s = AppScope.read(context);
    if (!force) {
      final cached = s.cachedBrief(n);
      if (cached != null) {
        setState(() => _brief = cached);
        return;
      }
      if (!s.hasEmberKey) {
        setState(() => _brief = s.savedBrief(n.id) ?? fieldsBrief(n, s.today));
        return;
      }
    }
    final ember = s.ember('Brief: ${n.summary.length > 40 ? '${n.summary.substring(0, 40)}…' : n.summary}');
    if (ember == null) {
      setState(() => _brief = s.savedBrief(n.id) ?? fieldsBrief(n, s.today));
      return;
    }
    final cancel = EmberCancel();
    setState(() {
      _cancel = cancel;
      _error = null;
      _authError = false;
      _progress = 'Reading the notice · ${_price()}';
    });
    try {
      void progress(String p) {
        if (mounted) setState(() => _progress = '$p · ${_price()}');
      }

      // Shared with Ask: one download per notice per session.
      final attachments = await untilCanceled(s.attachmentsFor(n, progress: progress), cancel);
      if (attachments == null || cancel.isCanceled) throw EmberException('Canceled', canceled: true);
      final b = await BriefService(ember: ember, sam: s.sam, samPublic: s.samPublic).run(
        n,
        profile: s.profile.toPromptText(milesToWork: distanceTo(n, s.profile)),
        today: s.today,
        cancel: cancel,
        progress: progress,
        attachments: attachments,
      );
      if (!mounted) return;
      s.cacheBrief(n, b);
      setState(() {
        _brief = b;
        _fresh = true;
      });
    } on EmberException catch (e) {
      if (!mounted) return;
      if (e.canceled) {
        setState(() => _cancel = null);
        if (_brief == null) Navigator.of(context).maybePop();
        return;
      }
      setState(() {
        _error = e.friendly;
        _authError = e.isAuth;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Ember couldn\'t answer. Try again.');
    } finally {
      if (mounted) setState(() => _cancel = null);
    }
  }

  Future<void> _pdf() async {
    final s = AppScope.read(context);
    final b = _brief;
    if (b == null) return;
    try {
      final bytes = await briefPdf(b, n, s.profile, s.today);
      await Printing.sharePdf(bytes: Uint8List.fromList(bytes), filename: 'bid-brief-${n.solNumber.isEmpty ? n.id : n.solNumber}.pdf');
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t make the PDF on this device.')));
    }
  }

  Future<void> _share() async {
    final s = AppScope.read(context);
    final b = _brief;
    if (b == null) return;
    try {
      await SharePlus.instance.share(ShareParams(text: briefText(b, n, s.today), subject: 'Bid brief: ${b.headline}'));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sharing isn\'t available here.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    final b = _brief;
    final header = ScreenHeader(
      title: t.isPro ? 'Bid brief' : 'Your brief',
      trailing: b == null
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              if (t.isPro) ...[SquareIconButton(icon: Icons.download, label: 'Save as PDF', onTap: _pdf), const SizedBox(width: 10)],
              SquareIconButton(icon: Icons.ios_share, label: 'Share', onTap: t.isPro ? _share : _pdf),
            ]),
    );
    Widget body;
    if (_running || (b == null && _error == null)) {
      body = _loading();
    } else if (b == null) {
      body = _errorView();
    } else {
      final view = t.isPro ? _pro(s, b) : _fun(s, b);
      // A failed re-run keeps the brief on screen, with the reason above it.
      body = _error == null
          ? view
          : Column(children: [Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: AmberNote(_error!)), Expanded(child: view)]);
    }
    return Scaffold(
      backgroundColor: t.bg,
      body: Column(children: [
        header,
        if (t.isPro) Container(height: 1, color: t.line),
        Expanded(child: body),
      ]),
    );
  }

  Widget _loading() {
    final t = context.t;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Semantics(
          liveRegion: true,
          label: _progress,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 220, child: LinearProgressIndicator(color: t.isPro ? t.primary : t.coral, backgroundColor: t.isPro ? t.primaryTint : t.surface)),
            const SizedBox(height: 16),
            Text(_progress.isEmpty ? 'Opening the brief' : _progress, textAlign: TextAlign.center, style: t.body(16, color: t.muted)),
            const SizedBox(height: 6),
            Text('Briefs take 5 to 20 seconds.', style: t.body(13, color: t.muted)),
            const SizedBox(height: 14),
            if (_cancel != null) SkinButton(label: 'Cancel', kind: ButtonKind.secondary, trailing: null, onPressed: () => _cancel?.cancel()),
          ]),
        ),
      ),
    );
  }

  Widget _errorView() {
    final t = context.t;
    final s = AppScope.read(context);
    return ListView(padding: const EdgeInsets.all(20), children: [
      MaxWidth(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AmberNote(
            _error!,
            action: _authError ? 'Settings' : null,
            onAction: _authError
                ? () {
                    Navigator.of(context).pop();
                    ShellController.maybeOf(context)?.goTo(AppTab.settings);
                  }
                : null,
          ),
          const SizedBox(height: 14),
          Text('Nothing was added to your spend unless Ember reported using tokens.', style: t.body(14, color: t.muted)),
          const SizedBox(height: 16),
          Wrap(spacing: 12, runSpacing: 10, children: [
            SkinButton(label: 'Try again', trailing: null, onPressed: () => _load(force: true)),
            SkinButton(
              label: 'Quick brief from saved fields',
              kind: ButtonKind.secondary,
              trailing: null,
              onPressed: () => setState(() {
                _brief = s.savedBrief(n.id) ?? fieldsBrief(n, s.today);
                _error = null;
              }),
            ),
          ]),
        ]),
      ),
    ]);
  }

  // ---------------------------------------------------------------- Pro memo

  Widget _pro(AppState s, Brief b) {
    final t = context.t;
    final p = s.profile;
    final to = p.name.isEmpty ? (p.business.isEmpty ? 'Owner' : '${p.business}, owner') : '${p.name}, owner${p.business.isEmpty ? '' : ' · ${p.business}'}';
    final risks = _risks(s, b);
    return ListView(padding: EdgeInsets.fromLTRB(20, 18, 20, 32 + MediaQuery.paddingOf(context).bottom), children: [
      MaxWidth(
        child: SeparateStops(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(2), border: Border.all(color: t.line), boxShadow: t.shadow()),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              MergeSemantics(
                child: Row(children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text.rich(TextSpan(style: t.display(17).copyWith(letterSpacing: 3.5), children: [
                        const TextSpan(text: 'PUBLIC PURSE '),
                        TextSpan(text: 'MEMO', style: TextStyle(color: t.accentDark)),
                      ])),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('${dateShort(b.createdAt ?? s.today)}, ${(b.createdAt ?? s.today).year}', style: t.mono(12, color: t.muted)),
                ]),
              ),
              const SizedBox(height: 10),
              Container(height: 5, decoration: BoxDecoration(border: Border(top: BorderSide(color: t.primary, width: 2), bottom: BorderSide(color: t.primary)))),
              const SizedBox(height: 12),
              _memoLine('TO', Text(to, style: t.body(16))),
              _memoLine('FROM', Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [Text('Ember, bid analyst (AI)', style: t.body(16)), const HandNote('Em', size: 26, angle: -4, semanticsPrefix: 'initialed ')])),
              _memoLine('RE', WholeWords(b.headline.isEmpty ? n.summary : b.headline, style: t.body(16))),
              const SizedBox(height: 8),
              Container(height: 1, color: t.line),
              const SizedBox(height: 14),
              // The note sits beside the stamp when there's room, else below it.
              Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                _Stamp(verdict: b.verdict, date: b.createdAt ?? s.today, animate: _fresh),
                if (b.note.isNotEmpty) ConstrainedBox(constraints: const BoxConstraints(maxWidth: 210), child: HandNote(b.note, size: 22, angle: -3)),
              ]),
              if (b.saved || b.fromFields) ...[
                const SizedBox(height: 10),
                Tag(b.saved ? 'Saved answer' : 'From saved fields, no Ember call', tone: TagTone.navy, mono: true),
              ],
              if (risks.isNotEmpty) ...[
                const SizedBox(height: 14),
                for (final r in risks)
                  Semantics(
                    container: true,
                    label: _riskLabel(r),
                    excludeSemantics: true,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(children: [
                        _riskTag(r.level),
                        const SizedBox(width: 10),
                        Expanded(child: Text(r.text, style: t.body(15))),
                      ]),
                    ),
                  ),
              ],
            ]),
          ),
          const SizedBox(height: 26),
          Semantics(header: true, child: Text('Findings', style: t.display(24))),
          const SizedBox(height: 10),
          if (b.findings.isEmpty) Text('Ember didn\'t list findings for this notice.', style: t.body(15, color: t.muted)),
          for (final (i, f) in b.findings.indexed) ...[
            if (i > 0) Container(height: 1, color: t.line),
            // One stop per finding: its number, what Ember found, the quote, any "check this".
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 30, child: Text('${i + 1}', style: t.mono(15, weight: FontWeight.w600, color: t.accentDark))),
                  Expanded(child: _finding(f)),
                ]),
              ),
            ),
          ],
          const SizedBox(height: 22),
          _actions(s, b),
          const SizedBox(height: 18),
          _footer(s, b),
        ])),
      ),
    ]);
  }

  /// "TO  Maria, owner": one stop, the field and its value.
  Widget _memoLine(String k, Widget v) {
    final t = context.t;
    final key = Text(k, style: t.mono(13, color: t.muted));
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        // Large text: the key above its line, which gets the full width (beside a 64 px key,
        // a long word in the title broke in the middle).
        child: largeText(context)
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [key, v])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 64, child: Padding(padding: const EdgeInsets.only(top: 3), child: key)),
                Expanded(child: v),
              ]),
      ),
    );
  }

  /// "High risk: Site visit is in 8 days", for screen readers (the tag shows the level).
  static String _riskLabel(Risk r) => '${r.level.name[0].toUpperCase()}${r.level.name.substring(1)} risk: ${r.text}';

  Widget _riskTag(RiskLevel l) {
    final t = context.t;
    final color = switch (l) { RiskLevel.high => t.warn, RiskLevel.medium => t.primary, RiskLevel.low => t.muted };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: l == RiskLevel.high ? t.warnTint : null,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color, width: 1.2),
      ),
      child: Text(l.name.toUpperCase(), style: t.mono(12, weight: FontWeight.w600, color: color).copyWith(letterSpacing: 1)),
    );
  }

  /// The price for this notice now: an estimate once its files are known, else the most it could be.
  String _price() {
    final s = AppScope.read(context);
    return briefPriceLabel(n, knownTokens: s.attachmentsKnown(n.id)?.pdfTokens, canFetch: s.samPublic != null || s.sam != null);
  }

  /// Ember's risks plus ones code computes from the dates and past awards.
  List<Risk> _risks(AppState s, Brief b) {
    final out = <Risk>[];
    final inc = s.snapshot.awardsFor(n)?.incumbent;
    if (inc != null) {
      final ended = inc.end != null && inc.end!.isBefore(s.today);
      out.add(Risk(
          RiskLevel.medium,
          ended
              ? 'Possible re-bid: ${niceName(inc.who)}\'s similar contract nearby ended ${monthYear(inc.end)} (public award records)'
              : 'Possible incumbent: ${niceName(inc.who)} has similar work nearby through ${monthYear(inc.end)} (public award records)'));
    }
    final sv = n.siteVisit;
    if (sv != null && !sv.isBefore(s.today)) out.add(Risk(daysBetween(s.today, sv) <= 10 ? RiskLevel.high : RiskLevel.medium, 'Site visit is in ${daysLeftText(daysBetween(s.today, sv))}'));
    final d = n.daysLeft(s.today);
    if (d != null && d < kMinDaysToPrep) out.add(Risk(RiskLevel.high, 'Due in ${daysLeftText(d)}: tight to prepare'));
    for (final r in b.risks) {
      if (out.length >= 4) break;
      if (!out.any((x) => x.text.toLowerCase().contains('site visit') && r.text.toLowerCase().contains('site visit'))) out.add(r);
    }
    return out;
  }

  Widget _finding(Finding f) {
    final t = context.t;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(f.text, style: t.isPro ? t.body(17, weight: FontWeight.w500) : t.display(17, weight: FontWeight.w700)),
      if (f.quote != null && (f.verified || f.fromAttachment)) ...[
        const SizedBox(height: 4),
        Text('“${f.quote}”',
            semanticsLabel: 'The notice says: ${f.quote}',
            style: t.isPro ? t.display(16, weight: FontWeight.w400, style: FontStyle.italic, color: t.muted) : t.body(15).copyWith(backgroundColor: t.lemon)),
      ],
      if (f.fromAttachment)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('From the attachment; check it', style: t.body(13, weight: FontWeight.w600, color: t.warn))),
      if (!f.verified && !f.fromAttachment)
        const Padding(padding: EdgeInsets.only(top: 6), child: Tag('Check this: quote not found in the notice', tone: TagTone.amber)),
    ]);
  }

  Widget _actions(AppState s, Brief b) {
    final t = context.t;
    final done = s.checklist(n.id);
    final count = b.actions.where((a) => done.contains(a.text)).length;
    final rows = <Widget>[
      for (final a in b.actions)
        _CheckRow(
          item: a,
          done: done.contains(a.text),
          today: s.today,
          onChanged: (v) => s.setChecked(n.id, a.text, v),
        ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        header: true,
        container: true,
        child: Row(children: [
          Expanded(child: Text(t.isPro ? 'Action items' : 'Your ${b.actions.length} moves', style: t.display(24))),
          Text('$count of ${b.actions.length}', semanticsLabel: '$count of ${b.actions.length} done', style: t.isPro ? t.mono(14, color: t.muted) : t.display(16)),
        ]),
      ),
      if (t.isFun) ...[
        const SizedBox(height: 12),
        Container(
          height: 22,
          decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(99), border: Border.all(color: t.ink, width: t.borderWidth)),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(widthFactor: b.actions.isEmpty ? 0 : count / b.actions.length, child: Container(color: t.mint)),
        ),
      ],
      const SizedBox(height: 12),
      if (t.isPro)
        SkinCard(padding: EdgeInsets.zero, clip: true, child: Column(children: [for (var i = 0; i < rows.length; i++) ...[if (i > 0) Container(height: 1, color: t.line), rows[i]]]))
      else
        Column(children: [for (final r in rows) Padding(padding: const EdgeInsets.only(bottom: 14), child: SkinCard(padding: EdgeInsets.zero, clip: true, child: r))]),
    ]);
  }

  Widget _footer(AppState s, Brief b) {
    final t = context.t;
    final cost = b.saved
        ? 'This is a saved answer, so it cost nothing now.'
        : b.fromFields
            ? 'Made from saved fields: no Ember call, no cost.'
            : 'This read cost ${centsBig(b.costUsd).replaceFirst('<', 'under ')}.';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final note in b.notes) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(note, style: t.body(13, color: t.muted))),
      Text('$cost You decide, price and submit.', style: t.body(14, color: t.muted)),
      const SizedBox(height: 16),
      Wrap(spacing: 12, runSpacing: 10, children: [
        SkinButton(label: 'Ask Ember', icon: Icons.chat_outlined, trailing: null, kind: ButtonKind.secondary, onPressed: () => showAsk(context, n)),
        if (s.hasEmberKey && (b.saved || b.fromFields))
          SkinButton(label: 'Full read · ${_price()}', trailing: null, onPressed: () => _load(force: true)),
        if (t.isFun) SkinButton(label: 'Share', icon: Icons.ios_share, trailing: null, kind: ButtonKind.secondary, onPressed: _share),
      ]),
    ]);
  }

  // ---------------------------------------------------------------- Fun

  Widget _fun(AppState s, Brief b) {
    final t = context.t;
    final risks = _risks(s, b);
    final sub = [n.summary.split(' ').take(2).join(' '), if (n.city.isNotEmpty) n.city, if (n.due != null) 'due ${dateShort(n.due)}'].join(' · ');
    final verdictColor = switch (b.verdict) { Verdict.bid => t.mint, Verdict.maybe => t.lemon, Verdict.pass => t.surface };
    return ListView(padding: EdgeInsets.fromLTRB(20, 8, 20, 32 + MediaQuery.paddingOf(context).bottom), children: [
      MaxWidth(
        child: SeparateStops(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SkinCard(
            color: b.verdict == Verdict.maybe ? t.pink : t.lemon,
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
            shadow: 6,
            semanticLabel: 'Ember says ${b.verdict.label(fun: true)}. ${b.why}. $sub',
            child: ExcludeSemantics(
              child: Stack(children: [
                ..._confetti(),
                Column(children: [
                  _Stamp(verdict: b.verdict, date: b.createdAt ?? s.today, animate: _fresh, funColor: verdictColor),
                  const SizedBox(height: 16),
                  WholeWords(b.why.isEmpty ? b.headline : b.why, textAlign: TextAlign.center, style: t.display(22, height: 1.15)),
                  const SizedBox(height: 10),
                  Text(sub, textAlign: TextAlign.center, style: t.body(15, weight: FontWeight.w500)),
                  if (b.saved || b.fromFields) ...[const SizedBox(height: 10), Sticker(b.saved ? 'Saved answer' : 'From saved fields', color: t.surface, angle: 2, size: 11)],
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 26),
          _actions(s, b),
          const SizedBox(height: 6),
          Wrap(spacing: 10, runSpacing: 12, children: [
            for (final (i, r) in risks.indexed)
              Semantics(
                container: true,
                label: _riskLabel(r),
                excludeSemantics: true,
                child: Sticker(r.text, color: [t.coral, t.pink, t.lemon, t.violet][i % 4], angle: i.isEven ? -3 : 2, size: 12),
              ),
          ]),
          const SizedBox(height: 22),
          Semantics(header: true, child: Text('What Ember found', style: t.display(22))),
          const SizedBox(height: 10),
          for (final f in b.findings)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: MergeSemantics(child: SkinCard(padding: const EdgeInsets.all(14), child: _finding(f)))),
          const SizedBox(height: 8),
          _footer(s, b),
        ])),
      ),
    ]);
  }

  List<Widget> _confetti() {
    final t = context.t;
    Widget dot(double l, double tp, Color c, {bool square = false, double size = 20, double angle = 0}) => Positioned(
          left: l,
          top: tp,
          child: Transform.rotate(
            angle: angle,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(color: c, shape: square ? BoxShape.rectangle : BoxShape.circle, borderRadius: square ? BorderRadius.circular(3) : null, border: Border.all(color: t.ink, width: 2)),
            ),
          ),
        );
    return [
      dot(10, 0, t.coral),
      dot(290, 6, t.blue, square: true, angle: 0.3),
      dot(60, 110, t.pink, square: true, size: 16, angle: -0.3),
      dot(270, 120, t.violet, size: 22),
    ];
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.item, required this.done, required this.today, required this.onChanged});
  final ActionItem item;
  final bool done;
  final DateTime today;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final by = item.by;
    final isToday = by != null && !by.isAfter(today);
    final when = by == null ? '' : 'by ${dateShort(by)}';
    return Semantics(
      checked: done,
      label: '${item.text}${by == null ? '' : ', ${isToday ? 'today' : when}'}${item.detail.isEmpty ? '' : '. ${item.detail}'}',
      container: true,
      onTap: () => onChanged(!done),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => onChanged(!done),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(children: [
            Container(
              width: t.isFun ? 30 : 24,
              height: t.isFun ? 30 : 24,
              decoration: BoxDecoration(
                color: done ? (t.isFun ? t.mint : t.primary) : t.surface,
                borderRadius: BorderRadius.circular(t.isFun ? 8 : 3),
                border: Border.all(color: t.isFun ? t.ink : t.primary, width: t.isFun ? t.borderWidth : 2),
              ),
              child: done ? Icon(Icons.check, size: 18, color: t.isFun ? t.ink : t.onPrimary) : null,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.text,
                    style: (t.isPro ? t.body(16) : t.display(17, weight: FontWeight.w700)).copyWith(decoration: done ? TextDecoration.lineThrough : null)),
                if (t.isFun && (item.detail.isNotEmpty || by != null))
                  Text([if (by != null) (isToday ? 'Today' : dateShort(by)), if (item.detail.isNotEmpty) item.detail].join(' · '), style: t.body(14, color: t.muted)),
              ]),
            ),
            if (t.isPro && by != null) ...[
              const SizedBox(width: 10),
              isToday && !done ? const HandNote('today!', size: 22, angle: -4) : Text(when, style: t.mono(13, color: t.muted)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// The rubber stamp: green BID, amber MAYBE, muted gray PASS (never red).
/// Lands once (scale 1.15 -> 1, slight rotate) when a fresh brief arrives.
class _Stamp extends StatefulWidget {
  const _Stamp({required this.verdict, required this.date, required this.animate, this.funColor});
  final Verdict verdict;
  final DateTime date;
  final bool animate;
  final Color? funColor;

  @override
  State<_Stamp> createState() => _StampState();
}

class _StampState extends State<_Stamp> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.animate || reduceMotion(context)) {
      _c.value = 1;
    } else if (_c.value == 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final label = widget.verdict.label(fun: t.isFun);
    Widget stamp;
    if (t.isFun) {
      stamp = Container(
        width: 150,
        height: 150,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: widget.funColor ?? t.mint,
          shape: BoxShape.circle,
          border: Border.all(color: t.ink, width: 3),
          boxShadow: [BoxShadow(color: t.ink, offset: const Offset(5, 5))],
        ),
        child: FittedBox(child: Padding(padding: const EdgeInsets.all(18), child: Text(label, style: t.display(56)))),
      );
    } else {
      final color = switch (widget.verdict) {
        Verdict.bid => t.good,
        Verdict.maybe => t.warn,
        Verdict.pass => const Color(0xFF6B7684),
      };
      stamp = Transform.rotate(
        angle: -6 * math.pi / 180,
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(border: Border.all(color: color, width: 3), borderRadius: BorderRadius.circular(6)),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            decoration: BoxDecoration(border: Border.all(color: color, width: 1.5), borderRadius: BorderRadius.circular(3)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('EMBER RECOMMENDS', style: t.body(10, weight: FontWeight.w700, color: color).copyWith(letterSpacing: 2)),
              Text(label, style: TextStyle(fontFamily: t.bodyFont, fontSize: 46, fontWeight: FontWeight.w700, color: color, height: 1.05, letterSpacing: 3)),
              Text('${const ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'][widget.date.month - 1]} ${widget.date.day} ${widget.date.year}',
                  style: t.mono(11, weight: FontWeight.w600, color: color).copyWith(letterSpacing: 1.5)),
            ]),
          ),
        ),
      );
    }
    return Semantics(
      label: 'Ember recommends $label',
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final v = Curves.easeOutBack.transform(_c.value);
          return Opacity(
            opacity: _c.value.clamp(0, 1),
            child: Transform.rotate(angle: (1 - v) * 0.12, child: Transform.scale(scale: 1.15 - 0.15 * v, child: child)),
          );
        },
        // The stamp is a picture: at large text it scales down to fit rather than break "MAYB|E".
        child: t.isFun ? stamp : FittedBox(fit: BoxFit.scaleDown, child: stamp),
      ),
    );
  }
}
