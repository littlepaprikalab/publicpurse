import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../models/ask.dart';
import '../models/notice.dart';
import '../services/ask_service.dart';
import '../services/attachments.dart';
import '../services/brief_service.dart' show centsShort, kMaxAttachmentTokens;
import '../services/ember_client.dart';
import '../services/insights.dart';
import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/format.dart';
import '../widgets/pencil.dart';
import '../widgets/shell.dart';
import '../widgets/skin_widgets.dart';

/// Opens Ask Ember over the current screen. [demoState] is for debug links.
Future<void> showAsk(BuildContext context, Notice n, {String demoState = ''}) {
  final still = reduceMotion(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    showDragHandle: false,
    sheetAnimationStyle: AnimationStyle(
      duration: still ? Duration.zero : const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      reverseDuration: still ? Duration.zero : const Duration(milliseconds: 200),
    ),
    builder: (_) => AskSheet(notice: n, demoState: demoState),
  );
}

class AskSheet extends StatefulWidget {
  const AskSheet({super.key, required this.notice, this.demoState = ''});
  final Notice notice;
  final String demoState;

  @override
  State<AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<AskSheet> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<AskTurn> _turns = [];
  final Set<int> _open = {};
  String? _pending;

  /// What's happening while a question runs ("Downloading 1 attachment…").
  String? _pendingNote;
  String? _error;
  bool _needsKey = false;
  EmberCancel? _cancel;
  bool _drafting = false;
  bool _init = false;

  Notice get n => widget.notice;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final s = AppScope.read(context);
    _turns = s.askHistory(n.id);
    if (widget.demoState.isNotEmpty) {
      final saved = s.savedAnswers(n.id);
      final pick = widget.demoState == 'askofficer'
          ? saved.where((a) => a.status == AskStatus.notStated).firstOrNull
          : saved.where((a) => a.status != AskStatus.notStated).firstOrNull;
      if (pick != null) {
        final earlier = saved.where((a) => a != pick).take(widget.demoState == 'askofficer' ? 1 : 0);
        _turns = [...earlier, pick];
      }
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _persist() => AppScope.read(context).saveAskHistory(n.id, [for (final x in _turns) if (!x.saved) x]);

  void _scrollToEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });

  Future<void> _ask(String q) async {
    final question = q.trim();
    if (question.isEmpty || _pending != null) return;
    final s = AppScope.read(context);
    _input.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _needsKey = false;
    });

    // A saved answer first (demo mode), whether or not there's a key.
    final saved = s.savedAnswers(n.id).where((a) => _same(a.question, question)).firstOrNull;
    if (saved != null && !s.hasEmberKey) {
      setState(() => _turns = [..._turns, saved]);
      _scrollToEnd();
      return;
    }
    final ember = s.ember('Ask: ${_short(question)}');
    if (ember == null) {
      setState(() => _needsKey = true);
      return;
    }
    final cancel = EmberCancel();
    setState(() {
      _pending = question;
      _cancel = cancel;
      _pendingNote = 'Getting the notice\'s attachments';
    });
    _scrollToEnd();
    try {
      // The same files the brief uses: downloaded once per notice per session.
      final attachments = await untilCanceled(s.attachmentsFor(n, progress: (p) {
        if (mounted) setState(() => _pendingNote = p);
      }), cancel);
      if (attachments == null || cancel.isCanceled || !mounted) return;
      final cost = aboutCents(AskService.estimateUsd(n, attachments, first: !_askedLately()));
      final files = attachments.sendPdfs.length;
      setState(() => _pendingNote = files == 0
          ? 'Ember is reading the notice · $cost'
          : 'Ember is reading the notice and $files attachment${files == 1 ? '' : 's'} · $cost');
      final turn = await AskService(ember).ask(n, question, profile: s.profile.toPromptText(milesToWork: distanceTo(n, s.profile)), now: DateTime.now(), cancel: cancel, attachments: attachments);
      if (!mounted) return;
      setState(() => _turns = [..._turns, turn]);
      _persist();
      _scrollToEnd();
    } on EmberException catch (e) {
      if (mounted && !e.canceled) {
        setState(() {
          _error = e.friendly;
          _needsKey = e.isAuth;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _pending = null;
          _pendingNote = null;
          _cancel = null;
        });
      }
    }
  }

  Future<void> _draft(int i) async {
    final s = AppScope.read(context);
    final id = n.id;
    final turn = _turns[i];
    // Saves straight to state, so a draft that arrives after the sheet closes isn't lost.
    void save() => s.saveAskHistory(id, [for (final x in _turns) if (!x.saved) x]);
    final ember = s.ember('Officer question: ${_short(turn.question)}');
    if (ember == null) {
      setState(() => _turns[i] = turn.withDraft(templateDraft(n, turn.question, business: s.profile.business), template: true));
      _persist();
      return;
    }
    final cancel = EmberCancel();
    _cancel = cancel;
    setState(() => _drafting = true);
    try {
      final (draft, cost) = await AskService(ember).officerDraft(n, turn.question, business: s.profile.business, cancel: cancel);
      _turns[i] = turn.withDraft(draft, cost: cost);
    } on EmberException catch (e) {
      if (e.canceled) return;
      // Fall back to the plain template so the owner still has something to send.
      _turns[i] = turn.withDraft(templateDraft(n, turn.question, business: s.profile.business), template: true);
      if (mounted) setState(() => _error = '${e.friendly} Here\'s a plain draft instead.');
    } finally {
      if (identical(_cancel, cancel)) _cancel = null;
      save();
      if (mounted) setState(() => _drafting = false);
    }
  }

  Future<void> _edit(int i) async {
    final c = TextEditingController(text: _turns[i].officerDraft);
    final out = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit the question'),
        content: TextField(controller: c, maxLines: 8, minLines: 4),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Done')),
        ],
      ),
    );
    c.dispose();
    if (out != null && out.trim().isNotEmpty && mounted) {
      setState(() => _turns[i] = _turns[i].withDraft(out.trim(), template: _turns[i].templateDraft));
      _persist();
    }
  }

  static bool _same(String a, String b) => a.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '') == b.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  static String _short(String q) => q.length > 40 ? '${q.substring(0, 40)}…' : q;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    final suggested = suggestedQuestions(n);
    final lastFollow = _turns.isEmpty ? const <String>[] : _turns.last.followUps;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, sheetScroll) => Container(
        decoration: BoxDecoration(
          color: t.isPro ? t.bg : t.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(children: [
          _header(),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              children: [
                if (s.attachmentsKnown(n.id) case final a?) ...[
                  Text(_filesLine(a), style: t.body(13, color: t.muted)),
                  const SizedBox(height: 12),
                ],
                Text(t.isPro ? 'SUGGESTED · FROM THIS NOTICE FIRST' : 'Try asking', style: t.isPro ? t.label() : t.body(15, weight: FontWeight.w700)),
                const SizedBox(height: 10),
                // Every suggestion from the start, one per line.
                for (final (i, q) in suggested.indexed)
                  Padding(
                    padding: EdgeInsets.only(bottom: i == suggested.length - 1 ? 0 : 10),
                    child: Align(alignment: Alignment.centerLeft, child: _chip(q, first: i == 0, saved: s.savedAnswers(n.id).any((a) => _same(a.question, q)))),
                  ),
                const SizedBox(height: 18),
                for (final (i, turn) in _turns.indexed)
                  if (i < _turns.length - 1 && !_open.contains(i)) _collapsed(i, turn) else _turnView(i, turn),
                if (_pending != null) _pendingView(),
                if (_needsKey) ...[
                  const SizedBox(height: 10),
                  AmberNote(
                    'Add your Meta Model API key in Settings to ask your own questions. Saved answers stay available.',
                    action: 'Settings',
                    onAction: () {
                      Navigator.of(context).pop();
                      ShellController.maybeOf(context)?.goTo(AppTab.settings);
                    },
                  ),
                ],
                if (_error != null) ...[const SizedBox(height: 10), AmberNote(_error!)],
                if (_turns.isNotEmpty && _pending == null) ...[
                  const SizedBox(height: 16),
                  if (lastFollow.isNotEmpty) ...[
                    Text(t.isPro ? 'ASK NEXT' : 'Ask next', style: t.isPro ? t.label() : t.body(15, weight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Wrap(spacing: 10, runSpacing: 10, children: [for (final q in lastFollow) _chip(q)]),
                  ],
                ],
              ],
            ),
          ),
          _inputBar(bottom),
        ]),
      ),
    );
  }

  Widget _header() {
    final t = context.t;
    final close = SquareIconButton(icon: Icons.close, label: 'Close', onTap: () => Navigator.of(context).pop());
    if (t.isFun) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
        child: Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: t.coral, shape: BoxShape.circle, border: Border.all(color: t.ink, width: t.borderWidth)),
            child: Icon(Icons.bolt, color: t.ink),
          ),
          const SizedBox(width: 14),
          Expanded(child: Semantics(header: true, child: Text('Ask Ember', style: t.display(30)))),
          close,
        ]),
      );
    }
    return Container(
      decoration: BoxDecoration(color: t.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24)), border: Border(bottom: BorderSide(color: t.line))),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
      child: Column(children: [
        Container(width: 40, height: 4, decoration: BoxDecoration(color: t.line, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('ASK EMBER', style: t.label(color: t.accentDark)),
              Semantics(header: true, child: Text('About this notice', style: t.display(26))),
              Text(n.summary, style: t.body(14, color: t.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          close,
        ]),
      ]),
    );
  }

  Widget _chip(String q, {bool first = false, bool saved = false}) {
    final t = context.t;
    return Semantics(
      button: true,
      label: '$q${saved ? ', saved answer' : ''}',
      container: true,
      onTap: () => _ask(q),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => _ask(q),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: first ? (t.isPro ? t.primaryTint : t.lemon) : t.surface,
              borderRadius: BorderRadius.circular(t.isFun ? 999 : 6),
              border: Border.all(color: t.isFun ? t.ink : t.primary, width: t.isFun ? t.borderWidth : 1.2),
              boxShadow: t.isFun ? [BoxShadow(color: t.ink, offset: const Offset(3, 3))] : null,
            ),
            child: Text(q, style: t.isFun ? t.body(15, weight: FontWeight.w700) : t.body(15, weight: FontWeight.w500)),
          ),
        ),
      ),
    );
  }

  Widget _status(AskStatus s) {
    final t = context.t;
    final (label, tone, color) = switch (s) {
      AskStatus.answered => ('Answered', TagTone.green, t.mint),
      AskStatus.partly => ('Partly answered', TagTone.gold, t.lemon),
      AskStatus.notStated => ('Not in the notice', TagTone.amber, t.pink),
    };
    return t.isFun ? Sticker(label, color: color, angle: -2, size: 11) : Tag(label, tone: tone, mono: true);
  }

  Widget _collapsed(int i, AskTurn turn) {
    final t = context.t;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: true,
        label: 'Earlier: ${turn.question}. Tap to show the answer.',
        container: true,
        onTap: () => setState(() => _open.add(i)),
        excludeSemantics: true,
        child: InkWell(
          onTap: () => setState(() => _open.add(i)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(t.isFun ? 999 : 0),
              border: Border.all(color: t.isFun ? t.ink : t.formLine, width: t.isFun ? 2 : 1),
            ),
            child: Row(children: [
              if (t.isPro) Text('Q.  ', style: t.mono(14, color: t.accentDark)),
              Expanded(child: Text(t.isFun ? 'Earlier: ${turn.question}' : turn.question, style: t.body(15, weight: t.isFun ? FontWeight.w700 : FontWeight.w400), maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (t.isPro) _status(turn.status),
              const SizedBox(width: 6),
              Icon(Icons.expand_more, color: t.muted),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _question(String q) {
    final t = context.t;
    if (t.isFun) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(left: 40, bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: t.ink, borderRadius: const BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20), bottomLeft: Radius.circular(20), bottomRight: Radius.circular(4))),
          child: Text(q, style: t.body(16, weight: FontWeight.w700, color: t.surface)),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 6), child: Text('Q.  ', style: t.mono(15, color: t.accentDark))),
        Expanded(child: Text(q, style: t.display(22))),
      ]),
    );
  }

  Widget _turnView(int i, AskTurn turn) {
    final t = context.t;
    if (turn.filtered) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _question(turn.question),
        const AmberNote('Ember\'s safety filter declined this question about this notice, so there\'s no answer. Read the notice on SAM.gov, or ask the contracting officer.'),
        const SizedBox(height: 16),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _question(turn.question),
      SkinCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 10, runSpacing: 6, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _status(turn.status),
            Text(turn.saved ? 'saved answer' : centsBig(turn.costUsd), style: t.mono(13, color: t.muted)),
          ]),
          const SizedBox(height: 10),
          Text(turn.answer, style: t.body(17, height: 1.45)),
          if (turn.estimate.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: t.isPro ? t.primaryTint : t.accentTint, borderRadius: BorderRadius.circular(t.isFun ? 12 : 4)),
              child: Text('Estimate: ${turn.estimate.replaceFirst(RegExp(r'^estimate:?\s*', caseSensitive: false), '')}', style: t.body(14)),
            ),
          ],
          for (final q in turn.quotes) ...[
            const SizedBox(height: 10),
            Container(height: 1, color: t.isPro ? t.line : t.ink.withValues(alpha: 0.12)),
            const SizedBox(height: 10),
            Text('“${q.quote}”', style: t.isPro ? t.display(17, weight: FontWeight.w400, style: FontStyle.italic, color: t.ink, height: 1.35) : t.body(16).copyWith(backgroundColor: t.lemon)),
            const SizedBox(height: 4),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Icon(q.fromAttachment ? Icons.help_outline : Icons.check_circle_outline, size: 16, color: q.fromAttachment ? t.warn : t.good),
              const SizedBox(width: 6),
              Text(q.fromAttachment ? 'From the attachment; check it' : 'Found in notice', style: t.body(14, weight: FontWeight.w600, color: q.fromAttachment ? t.warn : t.good)),
              Text(' · ${q.source == 'description' ? 'Notice text' : q.source}', style: t.body(14, color: t.muted)),
            ]),
          ],
          if (turn.unsupported) ...[const SizedBox(height: 10), const AmberNote('Ember couldn\'t point to the notice for this; check it yourself.')],
          if (turn.note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(turn.note, style: t.body(13, color: t.muted)),
          ],
          if (turn.droppedQuotes > 0) ...[
            const SizedBox(height: 8),
            Text('${turn.droppedQuotes} quote${turn.droppedQuotes == 1 ? '' : 's'} Ember gave ${turn.droppedQuotes == 1 ? 'wasn\'t' : 'weren\'t'} in the notice, so ${turn.droppedQuotes == 1 ? 'it was' : 'they were'} dropped.',
                style: t.body(13, color: t.warn)),
          ],
          if (turn.status == AskStatus.notStated && t.isPro) ...[
            const SizedBox(height: 8),
            const Align(alignment: Alignment.centerRight, child: HandNote('Ask the officer →', size: 22, angle: -3)),
          ],
          const SizedBox(height: 10),
          Text(kNotAdvice, style: t.body(13, color: t.muted)),
        ]),
      ),
      if (turn.status == AskStatus.notStated) ...[const SizedBox(height: 16), _officer(i, turn)],
      const SizedBox(height: 16),
    ]);
  }

  Widget _officer(int i, AskTurn turn) {
    final t = context.t;
    final s = AppScope.read(context);
    if (turn.officerDraft.isEmpty) {
      return SkinButton(
        label: 'Draft a question for the contracting officer · ${s.hasEmberKey ? 'under 1¢' : 'free template'}',
        icon: Icons.edit_note,
        trailing: null,
        kind: ButtonKind.secondary,
        busy: _drafting,
        onPressed: () => _draft(i),
      );
    }
    final to = n.contactName.isEmpty ? 'The contracting officer listed on the notice' : '${n.contactName}${n.contactEmail.isEmpty ? '' : ' · ${n.contactEmail}'}';
    final buttons = Row(children: [
      Expanded(
        child: SkinButton(
          label: 'Copy it',
          icon: Icons.copy,
          trailing: null,
          onPressed: () {
            Clipboard.setData(ClipboardData(text: turn.officerDraft));
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Copied. Paste it into an email; the app never sends it.')));
          },
        ),
      ),
      const SizedBox(width: 12),
      SkinButton(label: 'Edit', icon: Icons.edit_outlined, trailing: null, kind: ButtonKind.secondary, onPressed: () => _edit(i)),
    ]);
    if (t.isFun) {
      return Stack(clipBehavior: Clip.none, children: [
        SkinCard(
          color: t.lemon,
          padding: const EdgeInsets.fromLTRB(16, 30, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('To: $to', style: t.body(15, weight: FontWeight.w700)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: t.ink, width: t.borderWidth)),
              // Selectable as plain text: SelectableText reads as an empty edit box on the web.
              child: SelectionArea(child: Text(turn.officerDraft, style: t.body(16, height: 1.45))),
            ),
            if (turn.templateDraft) Padding(padding: const EdgeInsets.only(top: 6), child: Text('A plain template, not written by Ember.', style: t.body(13))),
            const SizedBox(height: 12),
            buttons,
          ]),
        ),
        Positioned(top: -14, left: 18, child: Sticker('Ask the officer', color: t.coral, angle: -3, size: 12)),
      ]);
    }
    return SkinCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('DRAFT · QUESTION FOR THE CONTRACTING OFFICER', style: t.label(color: t.accentDark)),
        const SizedBox(height: 10),
        _memoLine('TO', to),
        _memoLine('RE', '${_short(turn.question)} ${n.solNumber.isEmpty ? '' : '· ${n.solNumber}'}'),
        const SizedBox(height: 8),
        Container(height: 1, color: t.line),
        const SizedBox(height: 10),
        SelectionArea(child: Text(turn.officerDraft, style: t.display(17, weight: FontWeight.w400, height: 1.5, color: t.ink))),
        if (turn.templateDraft) Padding(padding: const EdgeInsets.only(top: 6), child: Text('A plain template, not written by Ember.', style: t.body(13, color: t.muted))),
        const SizedBox(height: 14),
        buttons,
      ]),
    );
  }

  Widget _memoLine(String k, String v) {
    final t = context.t;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 44, child: Text(k, style: t.mono(13, color: t.muted))),
        Expanded(child: Text(v, style: t.body(15))),
      ]),
    );
  }

  Widget _pendingView() {
    final t = context.t;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _question(_pending!),
      SkinCard(
        semanticLabel: _pendingNote ?? 'Ember is reading the notice',
        child: Row(children: [
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.isPro ? t.primary : t.ink)),
          const SizedBox(width: 12),
          Expanded(child: Text(_pendingNote ?? 'Ember is reading the notice', style: t.body(15, color: t.muted))),
          TextButton(onPressed: () => _cancel?.cancel(), child: Text('Cancel', style: t.body(15, weight: FontWeight.w700, color: t.isPro ? t.primary : t.ink))),
        ]),
      ),
    ]);
  }

  String _costLine() {
    final t = context.t;
    final s = AppScope.read(context);
    final a = s.attachmentsKnown(n.id);
    final first = !_askedLately();
    final where = t.isPro ? 'Answers come only from this notice' : 'Only from this notice';
    if (a == null) {
      // Not downloaded yet: the first question pays for the files, so price them
      // from the listing, or say the most they could cost.
      if (n.demo || !s.canFetchFiles) return '$where · about 0.1¢ a question';
      final listed = s.attachmentTokens(n.id);
      if (listed == 0) return '$where · about 0.1¢ a question';
      final usd = AskService.estimateUsd(n, null, first: true, pdfTokens: listed ?? kMaxAttachmentTokens);
      return listed == null ? '$where and its attachments · up to ${centsShort(usd)} the first time' : '$where and its attachments · ${aboutCents(usd)} the first time, less after';
    }
    if (a.sendPdfs.isEmpty) return '$where · about 0.1¢ a question';
    final cost = aboutCents(AskService.estimateUsd(n, a, first: first));
    return '$where and its attachments · $cost${first ? ' the first time, less after' : ' a question'}';
  }

  /// Which files answers use: the ones Ember takes, or why only the text.
  String _filesLine(AttachmentBundle a) {
    final names = a.names;
    if (names.isNotEmpty) return 'Answers use the notice text and ${names.length} attachment${names.length == 1 ? '' : 's'}: ${names.join(', ')}';
    final why = a.refusalNote(const []) ?? (a.notes.isEmpty ? null : a.notes.first);
    return 'Answers use the notice text${why == null ? '' : '. $why'}';
  }

  /// A question asked here in the last few minutes: the files are likely still
  /// in Ember's cache, so the next one is cheap. One from yesterday doesn't count.
  bool _askedLately() {
    final now = DateTime.now();
    return _turns.any((x) => !x.saved && x.at != null && now.difference(x.at!) < AskService.kCacheFresh);
  }

  Widget _inputBar(double keyboard) {
    final t = context.t;
    final safe = MediaQuery.paddingOf(context).bottom;
    final send = Semantics(
      button: true,
      label: 'Ask',
      container: true,
      onTap: () => _ask(_input.text),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => _ask(_input.text),
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: t.isFun ? t.lemon : t.primary,
            shape: t.isFun ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: t.isFun ? null : BorderRadius.circular(8),
            border: t.isFun ? Border.all(color: t.ink, width: t.borderWidth) : null,
          ),
          child: Icon(Icons.arrow_forward, color: t.isFun ? t.ink : t.onPrimary),
        ),
      ),
    );
    return Container(
      decoration: t.isPro ? BoxDecoration(color: t.surface, border: Border(top: BorderSide(color: t.line))) : null,
      padding: EdgeInsets.fromLTRB(16, 10, 16, 8 + (keyboard > 0 ? keyboard : safe)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: _input,
              textInputAction: TextInputAction.send,
              onSubmitted: _ask,
              enabled: _pending == null,
              decoration: InputDecoration(hintText: t.isPro ? 'Ask about this notice…' : 'Ask anything about this notice…'),
            ),
          ),
          const SizedBox(width: 10),
          send,
        ]),
        const SizedBox(height: 6),
        // The price follows the notice's file list as it arrives.
        ValueListenableBuilder<int>(
          valueListenable: AppScope.read(context).fileListings,
          builder: (context, _, _) => Text(_costLine(), style: t.body(12, color: t.muted), textAlign: TextAlign.center),
        ),
      ]),
    );
  }
}

/// Used by the Saved screen ("question drafted").
bool hasDraft(AppState s, String id) => s.hasOfficerDraft(id);
