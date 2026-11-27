import 'dart:math' as math;

import 'package:url_launcher/url_launcher.dart';

import '../models/notice.dart';
import '../models/profile.dart';
import '../services/brief_service.dart';
import '../services/excerpts.dart';
import '../services/glossary.dart';
import '../services/insights.dart';
import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/format.dart';
import '../widgets/marked_text.dart';
import '../widgets/notice_files.dart';
import '../widgets/past_awards.dart';
import '../widgets/pencil.dart';
import '../widgets/skin_widgets.dart';
import 'ask_sheet.dart';
import 'brief_screen.dart';

/// Opens a notice full-screen (above the tab bar, as in the mocks).
void showNotice(BuildContext context, Notice n) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => NoticeScreen(notice: n)));

/// How Ember marks a verified quote: hurdles, clearance and the site visit get
/// circles ("the catch"); sizes, values, dates and places get underlines.
Mark markFor(QuoteSpan s) => Mark(s.start, s.end, isCatchField(s.field) ? MarkKind.circle : MarkKind.underline);

/// The marks Ember draws on the whole description: verified evidence only.
List<Mark> evidenceMarks(Notice n, String text) => [for (final s in quoteSpans(text, n.evidence)) markFor(s)];

/// Ember's margin note, from the barriers and dates the pipeline verified.
String? catchNote(Notice n, DateTime today) {
  final hasCatch = n.evidence.any((e) => e.field == 'barriers' || e.field == 'needs_clearance');
  if (!hasCatch) return null;
  final sv = n.siteVisit;
  if (sv != null && !sv.isBefore(today)) {
    final d = daysBetween(today, sv);
    return d <= 14 ? 'This is the catch.\nBook ${dateShort(sv)} today.' : 'This is the catch.\nVisit is ${dateShort(sv)}.';
  }
  if (n.needsClearance) return 'This is the catch:\nclearance first.';
  return 'This is the catch.';
}

class NoticeScreen extends StatefulWidget {
  const NoticeScreen({super.key, required this.notice, this.openBrief = false, this.openAsk = ''});
  final Notice notice;
  final bool openBrief;

  /// Debug links: "ask" opens the Ask sheet, "askofficer" opens it on a not-stated answer.
  final String openAsk;

  @override
  State<NoticeScreen> createState() => _NoticeScreenState();
}

class _NoticeScreenState extends State<NoticeScreen> {
  bool _expanded = false;
  _MarkedView? _view;

  /// Worked out once per notice, not on every rebuild (saving or unfolding
  /// rebuilds the screen, and a 6,000-character notice takes milliseconds).
  _MarkedView _marked(Notice n) {
    final v = _view;
    if (v != null && v.text == n.description && identical(v.evidence, n.evidence)) return v;
    return _view = _MarkedView(n.description, n.evidence);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.openBrief) _brief();
      if (widget.openAsk.isNotEmpty) showAsk(context, widget.notice, demoState: widget.openAsk);
    });
  }

  void _brief() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BriefScreen(notice: widget.notice)));

  Future<void> _openSam() async {
    final u = Uri.tryParse(widget.notice.samUrl);
    if (u == null || widget.notice.samUrl.isEmpty) return;
    final ok = await launchUrl(u, mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t open the link.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    final n = s.byId(widget.notice.id) ?? widget.notice;
    final today = s.today;
    return Scaffold(
      backgroundColor: t.bg,
      body: ListView(
        padding: EdgeInsets.only(bottom: 120 + MediaQuery.paddingOf(context).bottom),
        // Each part is its own screen-reader stop; without this Flutter merges every line of the
        // header, then of the body, into two long stops that read as headings.
        children: [
          SeparateStops(child: t.isPro ? _proHeader(s, n) : _funHeader(s, n)),
          SeparateStops(child: MaxWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (t.isPro) ..._proGlance(s, n, today) else ..._funGlance(s, n, today),
                const SizedBox(height: 26),
                ..._whatEmberMarked(n, today),
                if (s.snapshot.awardsFor(n) case final awards?) ...[
                  const SizedBox(height: 26),
                  PastAwardsSection(view: awards, today: today, officeState: n.placeNote == 'office'),
                ],
                const SizedBox(height: 22),
                ..._more(s, n),
                const SizedBox(height: 26),
                NoticeFiles(notice: n),
              ]),
            ),
          )),
        ],
      ),
      // The price changes when the files are listed (see AppState.fileListings).
      bottomNavigationBar: ListenableBuilder(listenable: s.fileListings, builder: (context, _) => _actions(s, n)),
    );
  }

  // ---------------------------------------------------------------- headers

  Widget _proHeader(AppState s, Notice n) {
    final t = context.t;
    final top = MediaQuery.paddingOf(context).top;
    final saved = s.isSaved(n.id);
    final caseNo = (n.solNumber.isNotEmpty ? n.solNumber : n.id).toUpperCase();
    final kicker = [n.stageLabel, if (n.setAside.isNotEmpty) setAsideShort(n.setAside)].join(' · ').toUpperCase();
    final summarySpan = _scaleInSummary(n);
    // Only the save button is a toggle; any value for `toggled` (even false) makes a switch.
    Widget navBtn(IconData icon, String label, VoidCallback onTap, {bool? on}) => Semantics(
          button: on == null,
          label: label,
          toggled: on,
          container: true,
          onTap: onTap,
          excludeSemantics: true,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: t.onNavy.withValues(alpha: 0.6))),
              child: Icon(icon, color: t.onPrimary, size: 22),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        color: t.primary,
        padding: EdgeInsets.fromLTRB(20, top + 12, 20, 0),
        child: MaxWidth(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              navBtn(Icons.chevron_left, 'Back', () => Navigator.of(context).maybePop()),
              const Spacer(),
              navBtn(saved ? Icons.bookmark : Icons.bookmark_border, saved ? 'Saved. Tap to remove' : 'Save', () => s.toggleSave(n), on: saved),
              if (n.samUrl.isNotEmpty) ...[const SizedBox(width: 10), navBtn(Icons.open_in_new, 'Open on SAM.gov', _openSam)],
            ]),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 9, 14, 7),
              decoration: BoxDecoration(color: t.manila, borderRadius: const BorderRadius.vertical(top: Radius.circular(8))),
              child: Text('CASE FILE · $caseNo', style: t.mono(12, weight: FontWeight.w500, color: t.manilaInk).copyWith(letterSpacing: 1.4)),
            ),
          ]),
        ),
      ),
      Container(
        color: t.manila,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
        child: MaxWidth(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(kicker, style: t.label(color: t.manilaInk, size: 11).copyWith(letterSpacing: 1.3)),
              if (n.demo) const Tag('Made-up demo notice', tone: TagTone.navy, mono: true),
            ]),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: MarkedText(
                text: n.summary,
                style: t.display(28, height: 1.15),
                marks: summarySpan == null ? const [] : [Mark(summarySpan.$1, summarySpan.$2, MarkKind.underline)],
              ),
            ),
            const SizedBox(height: 4),
            Text('As posted: ${n.title}', style: t.mono(12, color: t.manilaInk)),
          ]),
        ),
      ),
    ]);
  }

  /// The size number in the summary ("42,000 sq ft"), when the scale backs it.
  (int, int)? _scaleInSummary(Notice n) {
    if (n.scale.isEmpty || n.quoteFor('scale') == null) return null;
    final m = RegExp(r'\d[\d,]*(\.\d+)?\s*(sq\.? ?ft|square feet|acres|sites|units|buildings)?', caseSensitive: false).firstMatch(n.summary);
    if (m == null || !n.scale.replaceAll(',', '').contains(m.group(0)!.split(RegExp(r'\s')).first.replaceAll(',', ''))) return null;
    return (m.start, m.end);
  }

  Widget _funHeader(AppState s, Notice n) {
    final t = context.t;
    final top = MediaQuery.paddingOf(context).top;
    final saved = s.isSaved(n.id);
    return Container(
      decoration: BoxDecoration(
        color: t.blue,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        border: Border(bottom: BorderSide(color: t.ink, width: t.borderWidth)),
      ),
      padding: EdgeInsets.fromLTRB(20, top + 14, 20, 22),
      child: MaxWidth(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SquareIconButton(icon: Icons.chevron_left, label: 'Back', onTap: () => Navigator.of(context).maybePop()),
            const Spacer(),
            if (n.samUrl.isNotEmpty) ...[SquareIconButton(icon: Icons.open_in_new, label: 'Open on SAM.gov', onTap: _openSam), const SizedBox(width: 10)],
            SquareIconButton(icon: saved ? Icons.bookmark : Icons.bookmark_border, label: saved ? 'Saved. Tap to remove' : 'Save', onTap: () => s.toggleSave(n)),
          ]),
          const SizedBox(height: 16),
          Wrap(spacing: 10, runSpacing: 10, children: [
            if (n.scored) Sticker(n.newcomerFriendly >= 4 ? 'Easy win ${n.newcomerFriendly}/5' : 'Newcomer ${n.newcomerFriendly}/5', color: t.mint, angle: -3, size: 12),
            if (n.setAside.isNotEmpty) Sticker(setAsideShort(n.setAside), color: t.lemon, angle: 2, size: 12),
            if (n.amended) Sticker('Amended', color: t.coral, angle: -2, size: 12),
            if (n.demo) Sticker('Made-up demo', color: t.pink, angle: 3, size: 12),
          ]),
          const SizedBox(height: 14),
          Semantics(header: true, child: WholeWords(n.summary, style: t.display(32, color: t.surface, height: 1.1))),
          const SizedBox(height: 10),
          Text('As posted: ${n.title}', style: t.mono(13, color: t.surface).copyWith(fontFamily: 'IBM Plex Mono')),
        ]),
      ),
    );
  }

  // ---------------------------------------------------------------- at a glance

  List<Widget> _proGlance(AppState s, Notice n, DateTime today) {
    final t = context.t;
    final d = n.daysLeft(today);
    final can = canBid(n.setAside, s.profile.certs);
    final due = (n.due == null ? 'Not listed' : '${dateShort(n.due)}, ${n.due!.year}', t.mono(17, color: t.ink));
    final size = (n.scale.isEmpty ? 'Not stated' : scaleShort(n.scale), t.mono(16, color: n.scale.isEmpty ? t.muted : t.ink));
    final place = (n.place.isEmpty ? 'Not stated' : n.place + (n.placeNote == 'office' ? '\n(office)' : ''), t.mono(16, color: t.ink));
    final who = (whoCanBid(n.setAside), t.mono(15, color: t.ink));
    final grid = LayoutBuilder(builder: (context, box) {
      // Two cells per row. One per row, at full width, at large text or when a real value has
      // a word wider than half a row ("Mechanicsburg,", "30,461-31,984"): it would break.
      final half = (box.maxWidth - 3) / 2 - 22;
      final one = largeText(context) || ![due, size, place, who].every((v) => wordsFit(context, v.$1, v.$2, half));
      Widget words((String, TextStyle) v) => one ? WholeWords(v.$1, style: v.$2) : Text(v.$1, style: v.$2);
      final cells = <(String, Widget, String)>[
        ('Response due', words(due), 'Response due ${dateLong(n.due)}'),
        (
          'Time left',
          d != null && d >= 0 && d <= 30
              ? Align(alignment: Alignment.centerLeft, child: PencilCircle(padX: 8, padY: 6, child: Text(daysLeftText(d), style: t.mono(17, color: t.pencil))))
              : Text(daysLeftText(d), style: t.mono(17, color: d != null && d < kMinDaysToPrep ? t.warn : t.ink)),
          'Time left ${daysLeftText(d)}'
        ),
        ('Size', words(size), 'Size ${n.scale.isEmpty ? 'not stated' : n.scale}'),
        ('Place', words(place), n.place.isEmpty ? 'Place not stated' : 'Place ${n.placeShown}'),
        (
          'Who can bid',
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            words(who),
            if (!can) Padding(padding: const EdgeInsets.only(top: 4), child: Text('not one you hold', style: t.body(12, weight: FontWeight.w700, color: t.warn))),
          ]),
          'Who can bid: ${n.setAside.isEmpty ? 'anyone' : n.setAside}${can ? '' : ', not a set-aside you hold'}'
        ),
        (
          'Clearance',
          n.needsClearance
              ? Text('Required', style: t.mono(16, weight: FontWeight.w600, color: t.warn))
              // Wrap, not Row: at large text sizes on a small phone the check moves under "None".
              : Wrap(spacing: 14, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('None', style: t.mono(16, color: t.ink)),
                  if (n.enriched) const _PencilCheck(),
                ]),
          'Clearance: ${n.needsClearance ? 'required' : 'none found'}'
        ),
      ];
      Widget cell(int i) {
        final (label, value, sem) = cells[i];
        return Semantics(
          label: sem,
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: '${i + 1}  ', style: t.mono(12, color: t.accentDark)),
                TextSpan(text: label.toUpperCase(), style: t.label(size: 11)),
              ])),
              const SizedBox(height: 8),
              value,
            ]),
          ),
        );
      }

      return Container(
        decoration: BoxDecoration(color: t.surface, border: Border.all(color: t.formLine)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (one)
            for (var i = 0; i < cells.length; i++) ...[
              if (i > 0) Container(height: 1, color: t.formLine),
              cell(i),
            ]
          else
            for (var r = 0; r < 3; r++) ...[
              if (r > 0) Container(height: 1, color: t.formLine),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: cell(r * 2)),
                  Container(width: 1, color: t.formLine),
                  Expanded(child: cell(r * 2 + 1)),
                ]),
              ),
            ],
        ]),
      );
    });
    return [
      Semantics(header: true, child: Text('At a glance', style: t.display(22))),
      const SizedBox(height: 12),
      grid,
    ];
  }

  List<Widget> _funGlance(AppState s, Notice n, DateTime today) {
    final t = context.t;
    final d = n.daysLeft(today);
    final sv = n.siteVisit;
    final can = canBid(n.setAside, s.profile.certs);
    final values = [
      n.scale.isEmpty ? 'Not stated' : scaleShort(n.scale),
      n.city.isEmpty ? 'Not stated' : n.city + (n.placeNote == 'office' ? ' (office)' : ''),
      whoCanBid(n.setAside).replaceFirst(' small business', '') + (can ? '' : ' (not you)'),
      n.needsClearance ? 'Required' : 'None needed',
    ];
    final valueStyle = t.display(19);
    // Two tiles per row. One per row, at full width, at large text or when a real value has
    // a word wider than half a row ("Mechanicsburg (office)"): it would break in the middle.
    Widget tiles(bool large) {
      Widget tile(IconData icon, String label, String value, Color color) => _maybeExpanded(
            !large,
            SkinCard(
              color: color,
              padding: const EdgeInsets.all(14),
              semanticLabel: '$label: $value',
              child: ExcludeSemantics(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(icon, color: t.onColor(color)),
                  const SizedBox(height: 10),
                  Text(label, style: t.body(14, weight: FontWeight.w500, color: t.onColor(color))),
                  large
                      ? WholeWords(value, style: t.display(19, color: t.onColor(color)), maxLines: 2, overflow: TextOverflow.ellipsis)
                      : Text(value, style: t.display(19, color: t.onColor(color)), maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ),
          );
      Widget pair(Widget a, Widget b) => large
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 14), b])
          : IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(width: 14), b]));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        pair(
          tile(Icons.grid_view, 'Size', values[0], t.lemon),
          tile(Icons.place_outlined, 'Place', values[1], t.mint),
        ),
        const SizedBox(height: 14),
        pair(
          tile(Icons.star_border, 'Who can bid', values[2], t.pink),
          tile(n.needsClearance ? Icons.lock_outline : Icons.check, 'Clearance', values[3], t.violet),
        ),
      ]);
    }

    return [
      SkinCard(
        semanticLabel: d != null && d < 0
            ? 'Closed. It was due ${dateShort(n.due)}.'
            : '${daysLeftText(d)} to bid. Due ${dateShort(n.due)}.${sv != null ? ' Site visit ${dateShort(sv)}.' : ''}',
        child: ExcludeSemantics(
          child: Row(children: [
            SizedBox(
              width: 92,
              height: 92,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox(
                  width: 92,
                  height: 92,
                  child: CircularProgressIndicator(
                    value: d == null ? 0 : math.max(0.05, 1 - (d.clamp(0, 45) / 45)),
                    strokeWidth: 12,
                    color: t.coral,
                    backgroundColor: const Color(0xFFEDE3D2),
                  ),
                ),
                Text(d == null || d < 0 ? '—' : '$d', style: t.display(34)),
              ]),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d == null ? 'no deadline yet' : (d < 0 ? 'Closed' : 'days to bid'), style: t.display(22)),
                Text.rich(TextSpan(style: t.body(15), children: [
                  TextSpan(text: d != null && d < 0 ? 'Was due ' : 'Due '),
                  TextSpan(text: dateShort(n.due), style: t.body(15, weight: FontWeight.w700)),
                ])),
                if (sv != null && !sv.isBefore(today)) ...[
                  const SizedBox(height: 10),
                  Sticker('Site visit ${dateShort(sv)} · must go', color: t.coral, angle: -2, size: 11),
                ],
              ]),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 18),
      LayoutBuilder(builder: (context, box) {
        // A tile's text is its half of the row less its padding and border.
        final half = (box.maxWidth - 14) / 2 - 28 - 2 * t.borderWidth;
        return tiles(largeText(context) || !values.every((v) => wordsFit(context, v, valueStyle, half)));
      }),
    ];
  }

  // ---------------------------------------------------------------- What Ember marked

  /// A notice this short is shown whole when Ember marked nothing in it.
  static const _shortNotice = 600;

  /// What Ember marked, as short passages in the notice's own words (hurdles
  /// first), each with a plain-words note for its jargon. The whole notice is
  /// folded away below; real notices run to thousands of words of boilerplate.
  List<Widget> _whatEmberMarked(Notice n, DateTime today) {
    final t = context.t;
    // Each part is its own stop for a screen reader: the heading, each passage, the whole text.
    final head = Semantics(
      container: true,
      header: true,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 12,
        children: [
          Text(t.isPro ? 'What Ember marked' : 'Receipts from Ember', style: t.display(t.isPro ? 22 : 24)),
          Padding(padding: const EdgeInsets.only(bottom: 2), child: Text('in the notice\'s own words', style: t.body(14, color: t.muted))),
        ],
      ),
    );
    if (n.description.isEmpty) {
      return [
        head,
        const SizedBox(height: 8),
        Text('This notice had no description to read. Open it on SAM.gov, or get a bid brief with a SAM.gov key.', style: t.body(15, color: t.muted)),
      ];
    }
    final view = _marked(n);
    final ex = view.excerpts;
    final note = catchNote(n, today);
    final noteAt = note == null || t.isFun ? -1 : ex.indexWhere((e) => e.hasCatch);
    final showWhole = ex.isEmpty && n.description.length <= _shortNotice;
    return [
      head,
      const SizedBox(height: 12),
      if (ex.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Semantics(
            container: true,
            child: Text(
              showWhole
                  ? 'Ember didn\'t mark anything in this notice. Here it is in full.'
                  : 'Ember didn\'t mark anything in this notice. Ask Ember about it, get a bid brief, or read it below.',
              style: t.body(15, color: t.muted),
            ),
          ),
        )
      else if (t.isPro)
        SkinCard(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, e) in ex.indexed) ...[
              if (i > 0) Container(height: 1, color: t.line),
              Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: _excerpt(e, i == noteAt ? note : null)),
            ],
          ]),
        )
      else
        for (final e in ex) Padding(padding: const EdgeInsets.only(bottom: 14), child: SkinCard(child: _excerpt(e, null))),
      if (n.unverified.isNotEmpty) ...[
        const SizedBox(height: 10),
        AmberNote('Check this: Ember\'s reading of ${n.unverified.join(', ').replaceAll('_', ' ')} couldn\'t be matched to the notice text, so it isn\'t marked.'),
      ],
      const SizedBox(height: 6),
      _fullText(view, showWhole),
    ];
  }

  /// One passage: what it is ("Watch out"), the notice's words with Ember's
  /// marks, Ember's margin note (once, Pro), and the plain-words notes.
  Widget _excerpt(Excerpt e, String? note) {
    final t = context.t;
    final labelColor = e.hasCatch ? t.warn : t.muted;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // One stop: what it is, the notice's words, what Ember marked, Ember's note.
      Semantics(
        container: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            t.isPro ? e.label.toUpperCase() : e.label,
            style: t.isPro ? t.label(size: 11, color: labelColor) : t.body(14, weight: FontWeight.w700, color: labelColor),
          ),
          const SizedBox(height: 6),
          MarkedText(
            text: e.text,
            style: t.isPro ? t.display(17, weight: FontWeight.w400, height: 1.55, color: t.ink) : t.body(17, weight: FontWeight.w500, height: 1.45),
            marks: [for (final s in e.spans) markFor(s)],
            semanticsNote: spokenMarks(e.spans.map((s) => s.quote)),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 2, left: 24),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const PencilArrow(size: Size(30, 26)),
                const SizedBox(width: 10),
                Expanded(child: HandNote(note, size: 22, angle: -2)),
              ]),
            ),
        ]),
      ),
      // Each plain-words note is its own stop, as it is its own box.
      for (final g in e.glosses) Padding(padding: const EdgeInsets.only(top: 10), child: Semantics(container: true, child: _GlossNote(g))),
    ]);
  }

  /// The notice text with every mark, folded away unless it's short and unmarked.
  /// When the pipeline kept only the start of a long notice, it says so.
  Widget _fullText(_MarkedView v, bool alwaysOpen) {
    final t = context.t;
    final open = _expanded || alwaysOpen;
    final words = v.words;
    final spans = v.spans;
    final cut = descriptionWasCut(v.text);
    final color = t.isPro ? t.primary : t.ink;
    final count = '${commas(words)} ${words == 1 ? 'word' : 'words'}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!alwaysOpen)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _expanded = !_expanded),
            style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: color, padding: const EdgeInsets.symmetric(horizontal: 4)),
            icon: Icon(open ? Icons.expand_less : Icons.expand_more, size: 20),
            label: Text(
              open
                  ? (cut ? 'Hide the notice text' : 'Hide the whole notice')
                  : (cut ? 'Read the notice text (first $count)' : 'Read the whole notice ($count)'),
              style: t.body(14, weight: FontWeight.w600, color: color),
            ),
          ),
        ),
      if (open)
        Semantics(
          container: true,
          child: SkinCard(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              MarkedText(
                text: cut ? '${v.text}…' : v.text,
                style: t.isPro ? t.display(17, weight: FontWeight.w400, height: 1.62, color: t.ink) : t.body(16, height: 1.55),
                marks: [for (final s in spans) markFor(s)],
                semanticsNote: spokenMarks(spans.map((s) => s.quote), max: 6),
              ),
              if (cut)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('The notice goes on. Public Purse keeps the first ${commas(kDescriptionLimit)} characters; the rest is on SAM.gov.',
                      style: t.body(14, color: t.muted)),
                ),
            ]),
          ),
        ),
    ]);
  }

  // ---------------------------------------------------------------- more details

  List<Widget> _more(AppState s, Notice n) {
    final t = context.t;
    final rows = <(String, String)>[
      if (n.barriers.isNotEmpty) ('Hurdles Ember found', n.barriers.join(' · ')),
      if (n.value.isNotEmpty) ('Value stated', n.value),
      if (n.questionsDue != null) ('Questions due', dateLong(n.questionsDue)),
      if (n.siteVisit != null) ('Site visit', dateLong(n.siteVisit)),
      if (n.agency.isNotEmpty) ('Agency', n.agency),
      if (n.naics.isNotEmpty) ('Industry code (NAICS)', n.naics),
      if (n.contactName.isNotEmpty || n.contactEmail.isNotEmpty) ('Contracting officer', [n.contactName, n.contactEmail].where((x) => x.isNotEmpty).join(' · ')),
      if (n.amended && n.firstPosted != null) ('Posted', '${dateShort(n.firstPosted)}, amended ${dateShort(n.posted)}') else if (n.posted != null) ('Posted', dateShort(n.posted)),
    ];
    if (rows.isEmpty) return const [];
    return [
      Semantics(header: true, child: Text(t.isPro ? 'Also in the file' : 'More details', style: t.display(t.isPro ? 20 : 22))),
      const SizedBox(height: 10),
      // Selectable (to copy an email) as plain text: SelectableText reads as an empty edit box on the web.
      SkinCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: SelectionArea(child: Column(children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) Container(height: 1, color: t.isPro ? t.line : t.ink.withValues(alpha: 0.15)),
            // One stop per row: "Agency", then its value.
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                // The name above its value (which then gets the full width) at large text, or
                // when a word of the value is wider than its column: an agency in capitals,
                // "TELECOMMUNICATIONS", broke in the middle on a small phone.
                child: LayoutBuilder(builder: (context, box) {
                  final name = Text(r.$1, style: t.body(13, weight: FontWeight.w600, color: t.muted));
                  final value = Text(r.$2, style: t.body(14));
                  return largeText(context) || !wordsFit(context, r.$2, t.body(14), box.maxWidth - 130)
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, value])
                      : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 130, child: name), Expanded(child: value)]);
                }),
              ),
            ),
          ],
        ])),
      ),
    ];
  }

  // ---------------------------------------------------------------- bottom bar

  Widget _actions(AppState s, Notice n) {
    final t = context.t;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final canFetch = s.canFetchFiles;
    final known = s.attachmentTokens(n.id);
    final cost = s.hasEmberKey
        ? briefPriceLabel(n, knownTokens: known, canFetch: canFetch)
        : s.hasSavedBrief(n.id)
            ? 'saved'
            : 'free';
    final label = t.isPro ? 'Get bid brief · $cost' : 'Brief me · ${s.hasEmberKey ? briefPriceLabel(n, knownTokens: known, canFetch: canFetch, short: true) : cost}';
    return Container(
      decoration: t.isPro ? BoxDecoration(color: t.surface, border: Border(top: BorderSide(color: t.line))) : null,
      padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + bottom),
      child: MaxWidth(
        child: Row(children: [
          Expanded(child: SkinButton(label: label, icon: t.isPro ? Icons.description_outlined : Icons.bolt, trailing: null, onPressed: _brief, height: t.isPro ? 54 : 60)),
          const SizedBox(width: 12),
          SkinButton(label: 'Ask', icon: Icons.chat_outlined, kind: ButtonKind.secondary, trailing: null, onPressed: () => showAsk(context, n), height: t.isPro ? 54 : 60),
        ]),
      ),
    );
  }
}

/// "42,000 sq ft, 1 site, 12 months" -> "42,000 sq ft" (commas inside numbers stay).
String scaleShort(String scale) => scale.split(RegExp(r',\s+')).first;

/// Who may bid, in plain words: "Women-owned small business", "Anyone".
String whoCanBid(String setAside) {
  final s = setAside.toLowerCase();
  if (s.isEmpty || s.contains('no set aside') || s.contains('no set-aside')) return 'Anyone';
  if (s.contains('edwosb') || s.contains('economically')) return 'Economically disadvantaged women-owned small business';
  if (s.contains('wosb') || s.contains('women')) return 'Women-owned small business';
  if (s.contains('sdvosb') || s.contains('service-disabled') || s.contains('service disabled')) return 'Service-disabled veteran-owned small business';
  if (s.contains('vosb') || s.contains('veteran')) return 'Veteran-owned small business';
  if (s.contains('8(a)')) return '8(a) small business';
  if (s.contains('hubzone')) return 'HUBZone small business';
  if (s.contains('partial')) return 'Anyone (part set aside for small business)';
  if (s.contains('small business')) return 'Small business';
  return setAside;
}

/// "Women-owned small business (WOSB)" -> "Women-owned set-aside".
String setAsideShort(String s) {
  final l = s.toLowerCase();
  if (l.contains('edwosb') || l.contains('economically')) return 'EDWOSB set-aside';
  if (l.contains('wosb') || l.contains('women')) return 'Women-owned set-aside';
  if (l.contains('sdvosb') || l.contains('service-disabled') || l.contains('service disabled')) return 'Service-disabled vet set-aside';
  if (l.contains('vosb') || l.contains('veteran')) return 'Veteran-owned set-aside';
  if (l.contains('8(a)')) return '8(a) set-aside';
  if (l.contains('hubzone')) return 'HUBZone set-aside';
  if (l.contains('partial')) return 'Partly small business';
  if (l.contains('small business')) return 'Small business set-aside';
  if (l.contains('no set aside') || l.contains('no set-aside')) return 'Open to all';
  return s;
}

/// The section's passages, marks and word count for one notice.
class _MarkedView {
  _MarkedView(this.text, this.evidence)
      : excerpts = noticeExcerpts(text, evidence),
        spans = quoteSpans(text, evidence),
        words = RegExp(r'\S+').allMatches(text).length;
  final String text;
  final List<Evidence> evidence;
  final List<Excerpt> excerpts;
  final List<QuoteSpan> spans;
  final int words;
}

/// A fixed glossary definition under a passage. Ours, not Ember's, so it's
/// set apart from the notice's words and carries no pencil.
class _GlossNote extends StatelessWidget {
  const _GlossNote(this.gloss);
  final Gloss gloss;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 12, 9),
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(t.isPro ? 6 : 14)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.menu_book_outlined, size: 16, color: t.muted)),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(style: t.body(14, color: t.ink), children: [
              TextSpan(text: gloss.term, style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: ', in plain words: ', style: TextStyle(color: t.muted)),
              TextSpan(text: gloss.meaning),
            ]),
            semanticsLabel: '${gloss.term}, in plain words: ${gloss.meaning}',
          ),
        ),
      ]),
    );
  }
}

class _PencilCheck extends StatelessWidget {
  const _PencilCheck();

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return CustomPaint(
      size: const Size(24, 20),
      painter: _CheckPainter(t.pencil),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // From the mock: M2 9 C 4 11, 6 13, 8 15 C 12 9, 16 5, 21 1 (viewBox 22x18).
    final sx = size.width / 22, sy = size.height / 18;
    final p = Path()
      ..moveTo(2 * sx, 9 * sy)
      ..cubicTo(4 * sx, 11 * sy, 6 * sx, 13 * sy, 8 * sx, 15 * sy)
      ..cubicTo(12 * sx, 9 * sy, 16 * sx, 5 * sy, 21 * sx, 1 * sy);
    canvas.drawPath(
      p,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.color != color;
}

Widget _maybeExpanded(bool expand, Widget child) => expand ? Expanded(child: child) : child;
