import '../models/profile.dart';
import '../services/ember_client.dart';
import '../services/sam_client.dart' show SamPublic;
import '../services/settings_store.dart';
import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/format.dart';
import '../widgets/shell.dart';
import '../widgets/skin_widgets.dart';
import 'setup_screen.dart';

const kNotAffiliated = 'Public Purse is an independent tool, not affiliated with SAM.gov or any agency.';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _ember;
  late final TextEditingController _sam;
  late final TextEditingController _url;
  bool _show = false;
  bool _init = false;
  String? _keyNote;
  bool _testing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final s = AppScope.read(context);
    _ember = TextEditingController(text: s.keys.ember);
    _sam = TextEditingController(text: s.keys.sam);
    _url = TextEditingController(text: s.dataUrl);
  }

  @override
  void dispose() {
    _ember.dispose();
    _sam.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _saveKeys() async {
    final s = AppScope.read(context);
    final ok = await s.saveKeys(Keys(ember: _ember.text, sam: _sam.text));
    if (!mounted) return;
    setState(() => _keyNote = ok ? 'Saved on this device.' : 'Couldn\'t save to secure storage; the key works until the app closes.');
  }

  /// One tiny call (about $0.00003) to check the key.
  Future<void> _testKey() async {
    await _saveKeys();
    if (!mounted) return;
    final s = AppScope.read(context);
    final e = s.ember('Key check');
    if (e == null) {
      setState(() => _keyNote = 'Paste a key first.');
      return;
    }
    setState(() => _testing = true);
    try {
      await e.json(system: 'Reply with only JSON: {"ok": true}', user: 'ok?', maxTokens: 300, effort: EmberEffort.minimal, timeout: const Duration(seconds: 30));
      if (mounted) setState(() => _keyNote = 'Key works. That check cost about \$0.00003.');
    } on EmberException catch (err) {
      if (mounted) setState(() => _keyNote = err.friendly);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    var n = 0;
    Widget heading(String text, {Widget? trailing}) =>
        t.isPro ? NumberedHeading(++n, text, trailing: trailing) : Row(children: [Expanded(child: Text(text, style: t.display(24))), ?trailing]);

    return Scaffold(
      backgroundColor: t.bg,
      body: ListView(
        padding: EdgeInsets.only(bottom: listBottom(context)),
        children: [
          Container(
            decoration: BoxDecoration(color: t.isPro ? t.surface : t.bg, border: t.isPro ? Border(bottom: BorderSide(color: t.line)) : null),
            padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 18, 20, 16),
            child: MaxWidth(child: Align(alignment: Alignment.centerLeft, child: Semantics(header: true, child: Text('Settings', style: t.display(t.isPro ? 32 : 38))))),
          ),
          MaxWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: SeparateStops(child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (t.isPro) ...[
                    heading('Your business', trailing: TextButton.icon(onPressed: _edit, icon: Icon(Icons.edit_outlined, size: 18, color: t.primary), label: Text('Edit', style: t.body(15, weight: FontWeight.w600, color: t.primary)))),
                    const SizedBox(height: 12),
                  ],
                  _business(s),
                  const SizedBox(height: 28),
                  // Fun puts each section's title inside its card.
                  if (t.isPro) ...[heading('Look'), const SizedBox(height: 12)],
                  _look(s),
                  const SizedBox(height: 28),
                  if (t.isPro) ...[heading('Spend'), const SizedBox(height: 12)],
                  _spend(s),
                  const SizedBox(height: 28),
                  if (t.isPro) ...[heading('Keys'), const SizedBox(height: 12)],
                  _keys(s),
                  const SizedBox(height: 28),
                  if (t.isPro) ...[heading('Data'), const SizedBox(height: 12)],
                  _data(s),
                  const SizedBox(height: 28),
                  Text(kNotAffiliated, style: t.body(13, color: t.muted)),
                  const SizedBox(height: 6),
                  Text('Not legal or pricing advice. You decide, price and submit.', style: t.body(13, color: t.muted)),
                ],
              )),
            ),
          ),
        ],
      ),
    );
  }

  /// A text field that a screen reader names on the field itself ("Meta Model API key, text field"),
  /// not only through its placeholder. Not MergeSemantics: that would swallow the show-keys button.
  static Widget _named(String name, Widget field) => Semantics(label: name, child: field);

  void _edit() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SetupScreen(editing: true)));

  Widget _business(AppState s) {
    final t = context.t;
    final p = s.profile;
    final name = p.business.isEmpty ? 'Your business' : p.business;
    if (t.isPro) {
      return SkinCard(
        onTap: _edit,
        semanticLabel: 'Your business: $name, ${p.place}. ${p.summaryLine}. Tap to edit.',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([name, if (p.place.isNotEmpty) p.place].join(' · '), style: t.display(19)),
          const SizedBox(height: 6),
          Text(p.summaryLine, style: t.body(14, color: t.muted)),
        ]),
      );
    }
    return SkinCard(
      onTap: _edit,
      semanticLabel: 'Your business: $name. Tap to edit.',
      child: Row(children: [
        Avatar(letter: (p.name.isNotEmpty ? p.name : name).characters.first),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: t.display(20)),
            Text(
              [if (p.lines.isNotEmpty) p.lines.first, ...p.certs.where((c) => c != Cert.smallBusiness).map((c) => c.short), if (p.place.isNotEmpty) '${p.radiusMi} mi of ${p.city}'].join(' · '),
              style: t.body(14, color: t.muted),
            ),
          ]),
        ),
        SquareIconButton(icon: Icons.edit_outlined, label: 'Edit your business', onTap: _edit, size: 50),
      ]),
    );
  }

  Widget _look(AppState s) {
    final t = context.t;
    Widget option(Skin k, String desc) {
      final sel = s.skin == k;
      return Expanded(
        child: Semantics(
          button: true,
          selected: sel,
          label: '${k.label} look: $desc',
          container: true,
          onTap: () => s.setSkin(k),
          excludeSemantics: true,
          child: GestureDetector(
            onTap: () => s.setSkin(k),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AspectRatio(aspectRatio: 1.75, child: _LookPreview(skin: k, selected: sel)),
                const SizedBox(height: 10),
                Row(children: [
                  if (sel) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.check, size: 20, color: t.ink)),
                  Text(k.label, style: t.isPro ? t.body(17, weight: FontWeight.w700) : t.display(18, weight: FontWeight.w700)),
                ]),
                const SizedBox(height: 4),
                Text(desc, style: t.body(14, color: t.muted)),
              ]),
            ),
          ),
        ),
      );
    }

    return SkinCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (t.isFun) ...[Semantics(header: true, child: Text('Look', style: t.display(24))), const SizedBox(height: 14)],
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          option(Skin.pro, 'Navy, serif, Ember\'s red pencil'),
          const SizedBox(width: 16),
          option(Skin.fun, 'Bright, loud, stickers'),
        ]),
      ]),
    );
  }

  Widget _spend(AppState s) {
    final t = context.t;
    final spent = s.spentUsd;
    final share = (spent / s.budgetUsd).clamp(0.0, 1.0);
    final left = (s.budgetUsd - spent).clamp(0, double.infinity);
    final recent = s.ledger.reversed.take(5).toList();
    final semantics = 'Ember spend: ${usd(spent)} of your ${usd(s.budgetUsd, cents: false)} credit, ${usd(left.toDouble())} left.';
    final bar = Semantics(
      label: semantics,
      child: Container(
        height: t.isFun ? 30 : 10,
        decoration: BoxDecoration(
          color: t.isFun ? t.surface : t.primaryTint,
          borderRadius: BorderRadius.circular(t.isFun ? 999 : 0),
          border: t.isFun ? Border.all(color: t.ink, width: t.borderWidth) : null,
        ),
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: share == 0 ? 0.02 : share,
          child: Container(color: t.isFun ? t.coral : t.primary),
        ),
      ),
    );
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // The bar's label says spend, credit and what's left; the number, its caption and the sticker are for the eye.
      if (t.isFun) ExcludeSemantics(child: Align(alignment: Alignment.centerRight, child: Sticker('${usd(left.toDouble())} left', color: t.mint, angle: 3, size: 12))),
      ExcludeSemantics(
        child: Builder(builder: (context) {
          final amount = Text(t.isFun ? centsBig(spent) : usd(spent, precise: true), style: t.isPro ? t.display(40) : t.display(54));
          final caption = Text(t.isFun ? 'spent of your ${usd(s.budgetUsd, cents: false)}' : 'of your ${usd(s.budgetUsd, cents: false)} credit',
              style: t.isPro ? t.body(17, color: t.muted) : t.display(18, weight: FontWeight.w700));
          // Large text: the amount above its caption, scaled to fit the card.
          if (largeText(context)) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: amount),
              caption,
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [amount, const SizedBox(width: 12), Expanded(child: caption)]);
        }),
      ),
      const SizedBox(height: 12),
      bar,
      const SizedBox(height: 10),
      Text('Counted from Ember\'s reported token use, at list prices.', style: t.body(14, color: t.isFun ? t.ink : t.muted)),
      if (recent.isNotEmpty) ...[
        const SizedBox(height: 14),
        Semantics(header: true, child: Text(t.isPro ? 'LATEST' : 'Latest', semanticsLabel: 'Latest', style: t.isPro ? t.label() : t.body(14, weight: FontWeight.w700))),
        const SizedBox(height: 4),
        for (final e in recent)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text(e.what, style: t.body(14), maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text(usd(e.usd, precise: true), style: t.mono(13)),
              ]),
            ),
          ),
      ],
      const SizedBox(height: 4),
      Wrap(children: [
        TextButton(onPressed: () => _budget(s), child: Text('Change budget', style: t.body(14, weight: FontWeight.w600, color: t.ink))),
        if (s.ledger.isNotEmpty) TextButton(onPressed: () => _confirmReset(s), child: Text('Reset', style: t.body(14, weight: FontWeight.w600, color: t.ink))),
      ]),
    ]);
    return SkinCard(color: t.isFun ? t.lemon : null, child: body);
  }

  Future<void> _budget(AppState s) async {
    final c = TextEditingController(text: s.budgetUsd.toStringAsFixed(0));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Your Ember credit'),
        content: TextField(controller: c, keyboardType: TextInputType.number, decoration: const InputDecoration(prefixText: '\$ ')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, double.tryParse(c.text)), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (v != null && v >= 1) await s.setBudget(v);
  }

  Future<void> _confirmReset(AppState s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset the spend meter?'),
        content: const Text('This clears the app\'s record of what Ember cost. It doesn\'t change your Meta account.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok == true) await s.resetSpend();
  }

  Widget _keys(AppState s) {
    final t = context.t;
    InputDecoration deco(String hint) => InputDecoration(
          hintText: hint,
          prefixIcon: Icon(Icons.key_outlined, color: t.muted),
          suffixIcon: IconButton(
            icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: t.muted),
            tooltip: _show ? 'Hide keys' : 'Show keys',
            onPressed: () => setState(() => _show = !_show),
          ),
        );
    // The caption is for the eye; the field carries the same name for a screen reader (see [_named]).
    Widget label(String x) => ExcludeSemantics(child: Text(t.isPro ? x.toUpperCase() : x, style: t.isPro ? t.label() : t.body(16, weight: FontWeight.w700)));
    return SkinCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (t.isFun) ...[Semantics(header: true, child: Text('Keys', style: t.display(24))), const SizedBox(height: 12)],
        label('Meta Model API key'),
        const SizedBox(height: 8),
        _named(
          'Meta Model API key',
          TextField(
            controller: _ember,
            obscureText: !_show,
            autocorrect: false,
            enableSuggestions: false,
            decoration: deco('Paste your key'),
            onSubmitted: (_) => _saveKeys(),
          ),
        ),
        const SizedBox(height: 8),
        Text('Kept in this phone\'s secure storage. Sent only to api.meta.ai. Without a key, the app runs on saved answers.', style: t.body(14, color: t.muted)),
        const SizedBox(height: 18),
        label('SAM.gov API key (optional)'),
        const SizedBox(height: 8),
        _named(
          'SAM.gov API key',
          TextField(controller: _sam, obscureText: !_show, autocorrect: false, enableSuggestions: false, decoration: deco('Optional'), onSubmitted: (_) => _saveKeys()),
        ),
        const SizedBox(height: 8),
        Text(
          'Briefs and questions read a notice\'s attachments, up to ${SamPublic.limitText}, the most useful first, '
          'from SAM.gov\'s public listing with no key. A key is the backup '
          'if that listing is unavailable (keys have a low daily limit). Sent only to api.sam.gov'
          '${kIsWebBuild ? '. The web version can\'t read attachments' : ''}.',
          style: t.body(14, color: t.muted),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SkinButton(label: 'Save keys', trailing: null, onPressed: _saveKeys, height: 46),
          SkinButton(label: 'Test key', kind: ButtonKind.secondary, trailing: null, busy: _testing, onPressed: _testKey, height: 46),
        ]),
        if (_keyNote != null) ...[const SizedBox(height: 10), Text(_keyNote!, style: t.body(14, weight: FontWeight.w600, color: t.isFun ? t.ink : t.good))],
      ]),
    );
  }

  Widget _data(AppState s) {
    final t = context.t;
    final snap = s.snapshot;
    return SkinCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (t.isFun) ...[Semantics(header: true, child: Text('Data', style: t.display(24))), const SizedBox(height: 12)],
        Segmented<DataSource>(
          expand: true,
          options: const [(DataSource.live, 'Real snapshot'), (DataSource.demo, 'Made-up demo')],
          value: s.source == DataSource.url ? DataSource.live : s.source,
          onChanged: (v) => s.setSource(v),
        ),
        const SizedBox(height: 12),
        Text(
          s.loading
              ? 'Loading…'
              : '${snap.notices.length} notices · data from ${dateShort(snap.dataDate)}${snap.demo ? ' · made up for the demo' : ' · from SAM.gov'}',
          style: t.body(14, color: t.muted),
        ),
        if (s.loadError != null) ...[const SizedBox(height: 8), AmberNote(s.loadError!)],
        const SizedBox(height: 14),
        ExcludeSemantics(child: Text(t.isPro ? 'OR A LINK TO NOTICES.JSON' : 'Or a link to notices.json', style: t.isPro ? t.label() : t.body(15, weight: FontWeight.w700))),
        const SizedBox(height: 8),
        _named(
          'Link to a notices.json file',
          TextField(controller: _url, keyboardType: TextInputType.url, autocorrect: false, decoration: const InputDecoration(hintText: 'https://…/notices.json')),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: SkinButton(
            label: 'Load link',
            kind: ButtonKind.secondary,
            trailing: null,
            height: 46,
            onPressed: () {
              final u = _url.text.trim();
              if (Uri.tryParse(u)?.hasScheme ?? false) s.setSource(DataSource.url, url: u);
            },
          ),
        ),
      ]),
    );
  }
}

class _LookPreview extends StatelessWidget {
  const _LookPreview({required this.skin, required this.selected});
  final Skin skin;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final pro = SkinTokens.pro, fun = SkinTokens.fun;
    final border = Border.all(color: selected ? t.ink : t.line, width: selected ? 2.5 : 1.5);
    if (skin == Skin.pro) {
      // The bars have fixed sizes (71 px tall in all, plus the border); on a narrow phone the box
      // is shorter, so the picture is drawn smaller rather than spilling out. Full size when it fits.
      return LayoutBuilder(builder: (context, box) {
        final bw = selected ? 2.5 : 1.5;
        final room = box.maxHeight - 2 * bw;
        final k = box.hasBoundedHeight && room < 71 ? room / 71 : 1.0;
        return Container(
          padding: EdgeInsets.all(12 * k),
          decoration: BoxDecoration(color: pro.surface, borderRadius: BorderRadius.circular(10), border: border),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(height: 14 * k, color: pro.primary),
            SizedBox(height: 5 * k),
            Container(height: 5 * k, decoration: BoxDecoration(border: Border(top: BorderSide(color: pro.accent), bottom: BorderSide(color: pro.accent)))),
            SizedBox(height: 5 * k),
            FractionallySizedBox(widthFactor: 0.6, child: Container(height: 6 * k, color: pro.line)),
            const Spacer(),
            Container(width: 34 * k, height: 12 * k, decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: pro.pencil, width: 1.5))),
          ]),
        );
      });
    }
    Widget block(Color c) => Container(decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8), border: Border.all(color: fun.ink, width: 2)));
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: fun.bg, borderRadius: BorderRadius.circular(14), border: border),
      child: Column(children: [
        Expanded(child: block(fun.lemon)),
        const SizedBox(height: 6),
        Expanded(child: Row(children: [Expanded(child: block(fun.mint)), const SizedBox(width: 6), Expanded(child: block(fun.coral))])),
      ]),
    );
  }
}
