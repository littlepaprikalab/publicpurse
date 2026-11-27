import '../models/profile.dart';
import '../state/app_scope.dart';
import '../theme/skin.dart';
import '../ui.dart';
import '../widgets/pencil.dart';
import '../widgets/skin_widgets.dart';

const kQuickLines = ['Custodial', 'Grounds', 'HVAC repair', 'IT help desk', 'Medical supplies'];

/// Lines of work by group, for "More…" (matches backend/categories.json).
const kLineGroups = {
  'Building services': ['Custodial', 'Grounds', 'HVAC repair', 'Pest control', 'Security guards', 'Waste and recycling'],
  'Construction': ['Construction and renovation', 'Plumbing and electrical', 'Roofing and painting', 'Engineering and architecture'],
  'Supplies and equipment': ['Office supplies and furniture', 'Tools and hardware', 'Uniforms and clothing', 'Vehicles and parts', 'Fuel and energy'],
  'IT and telecom': ['Software and IT services', 'Computers and electronics', 'IT help desk', 'Telecom and networking'],
  'Medical': ['Medical supplies', 'Medical and health services', 'Lab equipment and supplies'],
  'Defense and aerospace': ['Aircraft and ship parts', 'Defense equipment'],
  'Professional services': ['Consulting and research', 'Training and education', 'Translation and interpreting', 'Printing and media', 'Environmental services'],
  'Logistics and hospitality': ['Moving and storage', 'Food service', 'Laundry and linens', 'Travel and lodging', 'Real estate and leasing'],
};

/// Set up: what you do, where, certifications. Also the "Edit" screen from Settings.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, this.editing = false, this.onDone});
  final bool editing;
  final VoidCallback? onDone;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late Profile _p;
  late final TextEditingController _city;
  late final TextEditingController _business;
  late final TextEditingController _name;
  late final TextEditingController _largest;
  final _cityFocus = FocusNode();
  final _cityKey = GlobalKey();
  String? _cityNote;
  bool _init = false;

  /// Finish is checking the city (the button shows it's busy; a second tap waits).
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    _p = AppScope.read(context).profile;
    _city = TextEditingController(text: _p.place);
    _business = TextEditingController(text: _p.business);
    _name = TextEditingController(text: _p.name);
    _largest = TextEditingController(text: _p.largestJobUsd > 0 ? '${_p.largestJobUsd}' : '');
  }

  @override
  void dispose() {
    _city.dispose();
    _cityFocus.dispose();
    _business.dispose();
    _name.dispose();
    _largest.dispose();
    super.dispose();
  }

  void _toggleLine(String l) => setState(() {
        final s = {..._p.lines};
        s.contains(l) ? s.remove(l) : s.add(l);
        _p = _p.copyWith(lines: s);
      });

  void _toggleCert(Cert c) => setState(() {
        final s = {..._p.certs};
        s.contains(c) ? s.remove(c) : s.add(c);
        _p = _p.copyWith(certs: s);
      });

  /// Looks the typed city up offline. Unknown cities keep the text but no map position.
  Future<void> _resolveCity() async {
    final app = AppScope.read(context);
    // The city table loads in the background at launch; wait for it rather than miss the city.
    await app.placesReady;
    if (!mounted) return;
    final places = app.places;
    final text = _city.text.trim();
    if (text.isEmpty) {
      setState(() {
        _p = _p.copyWith(city: '', state: '', clearPlace: true);
        _cityNote = null;
      });
      return;
    }
    // Strict: a city counts only with its state (picked from the list, or typed with it).
    final hit = places.resolve(text);
    setState(() {
      if (hit == null) {
        final parts = text.split(',');
        _p = _p.copyWith(city: parts.first.trim(), state: parts.length > 1 ? parts[1].trim().toUpperCase() : '', clearPlace: true);
        _cityNote = places.isEmpty
            ? 'The city list didn\'t load, so distances won\'t show. Restart the app to try again.'
            : places.unplacedNote(text, prefer: app.snapshot.editionState.isNotEmpty ? app.snapshot.editionState : _p.state, blankOk: true);
      } else {
        final (name, lat, lon) = hit;
        final i = name.lastIndexOf(', ');
        _p = _p.copyWith(city: name.substring(0, i), state: name.substring(i + 2), lat: lat, lon: lon);
        _city.text = name;
        _cityNote = null;
      }
    });
  }

  Future<void> _finish({bool skip = false}) async {
    final state = AppScope.read(context);
    if (!skip) {
      if (_saving) return;
      setState(() => _saving = true);
      // Wait for the typed city to be placed: saving first would drop it.
      await _resolveCity();
      if (!mounted) return;
      setState(() => _saving = false);
      final text = _city.text.trim();
      if (text.isNotEmpty && !_p.hasPlace && !state.places.isEmpty) {
        // Strict: a typed city that isn't on the map never saves. Without a position no
        // notice is ever within the radius, so good fits would stay empty for good. The
        // note says what to do: add the state, pick the nearest listed town, or leave it
        // blank. (If the city list itself failed to load, there's nothing to check
        // against, so it saves, and is placed once the list loads.)
        _showCityNote();
        return;
      }
      final largest = int.tryParse(_largest.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? _p.largestJobUsd;
      _p = _p.copyWith(business: _business.text.trim(), name: _name.text.trim(), largestJobUsd: largest);
    }
    await state.setProfile((skip ? state.profile : _p).copyWith(setupDone: true));
    if (!mounted) return;
    if (widget.onDone != null) {
      widget.onDone!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  /// Brings the city field and its note into view, focused, so a blocked Finish is
  /// never silent (the note is also a live region for screen readers).
  void _showCityNote() {
    final c = _cityKey.currentContext;
    if (c != null) Scrollable.ensureVisible(c, duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 250), alignment: 0.2);
    _cityFocus.requestFocus();
  }

  Future<void> _more() async {
    final t = context.t;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          builder: (ctx, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Text('All lines of work', style: t.display(24)),
              const SizedBox(height: 8),
              for (final g in kLineGroups.entries) ...[
                const SizedBox(height: 14),
                SectionLabel(g.key),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final l in g.value)
                    SkinChip(
                      label: l,
                      selected: _p.lines.contains(l),
                      onTap: () {
                        _toggleLine(l);
                        setSheet(() {});
                      },
                    ),
                ]),
              ],
              const SizedBox(height: 20),
              SkinButton(label: 'Done', expand: true, onPressed: () => Navigator.of(ctx).pop()),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final extra = _p.lines.where((l) => !kQuickLines.contains(l)).toList()..sort();
    final lines = [...kQuickLines, ...extra];
    final bottom = MediaQuery.paddingOf(context).bottom;

    final form = <Widget>[
      if (widget.editing) ...[
        NumberedHeading(0, 'Your business'),
        const SizedBox(height: 12),
        _field('Business name', _business, hint: "Maria's Clean Co."),
        const SizedBox(height: 10),
        _field('Your first name', _name, hint: 'Maria'),
        const SizedBox(height: 10),
        _field('Largest current job, \$ a year', _largest, hint: '300000', number: true),
        const SizedBox(height: 28),
      ],
      t.isPro ? const NumberedHeading(1, 'What you do') : Text('What do you do?', style: t.display(24)),
      const SizedBox(height: 14),
      if (t.isPro) _checkGrid(lines) else _chipWrap(lines),
      const SizedBox(height: 28),
      t.isPro ? const NumberedHeading(2, 'Where') : Text('Where?', style: t.display(24)),
      const SizedBox(height: 12),
      if (t.isPro) ...[Text('BUSINESS LOCATION', style: t.label()), const SizedBox(height: 8)],
      KeyedSubtree(key: _cityKey, child: _cityField()),
      if (_cityNote != null) ...[const SizedBox(height: 8), Semantics(liveRegion: true, child: AmberNote(_cityNote!))],
      const SizedBox(height: 12),
      Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (t.isPro) Text('TRAVEL UP TO', style: t.label()),
        Container(
          child: t.isPro
              ? Segmented<int>(
                  options: const [(25, '25 mi'), (50, '50 mi'), (100, '100 mi')],
                  value: _p.radiusMi,
                  onChanged: (v) => setState(() => _p = _p.copyWith(radiusMi: v)),
                )
              : Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final r in const [25, 50, 100])
                    SkinChip(label: '$r mi', selected: _p.radiusMi == r, funColor: t.mint, onTap: () => setState(() => _p = _p.copyWith(radiusMi: r))),
                ]),
        ),
      ]),
      const SizedBox(height: 28),
      Wrap(
        spacing: 12,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          t.isPro ? const IntrinsicWidth(child: NumberedHeading(3, 'Certifications')) : Text('Your certifications', style: t.display(24)),
          if (t.isPro) const HandNote('these unlock set-asides', size: 20, angle: -3) else Sticker('Unlocks set-asides', color: t.mint, angle: -2, size: 12),
        ],
      ),
      const SizedBox(height: 14),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final c in const [Cert.smallBusiness, Cert.wosb, Cert.vosb, Cert.sdvosb, Cert.eightA, Cert.hubzone])
          SkinChip(
            label: t.isFun && c == Cert.wosb ? 'Women-owned' : c.label,
            selected: _p.certs.contains(c),
            funColor: c == Cert.wosb ? t.pink : t.mint,
            onTap: () => _toggleCert(c),
          ),
      ]),
    ];

    final actions = t.isPro
        ? Container(
            decoration: BoxDecoration(color: t.surface, border: Border(top: BorderSide(color: t.line))),
            padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + bottom),
            // Large text or a narrow phone: the two buttons stack (main one first, full width), as in Fun.
            child: tightRow(context)
                ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SkinButton(label: widget.editing ? 'Save' : 'Show my opportunities', expand: true, onPressed: _finish, busy: _saving, height: 52),
                    if (!widget.editing) ...[
                      const SizedBox(height: 8),
                      SkinButton(label: 'Skip, just browse', kind: ButtonKind.quiet, onPressed: () => _finish(skip: true)),
                    ],
                  ])
                : Row(children: [
                    if (!widget.editing) ...[
                      SkinButton(label: 'Skip, just browse', kind: ButtonKind.quiet, onPressed: () => _finish(skip: true)),
                      const SizedBox(width: 16),
                    ],
                    Expanded(child: SkinButton(label: widget.editing ? 'Save' : 'Show my opportunities', onPressed: _finish, busy: _saving, height: 52)),
                  ]),
          )
        : Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + bottom),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SkinButton(label: widget.editing ? 'Save' : 'Show me what I can win', expand: true, onPressed: _finish, busy: _saving, height: 64),
              if (!widget.editing) ...[
                const SizedBox(height: 8),
                SkinButton(label: 'Skip, just browse', kind: ButtonKind.quiet, onPressed: () => _finish(skip: true)),
              ],
            ]),
          );

    return Scaffold(
      backgroundColor: t.bg,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _header(),
                MaxWidth(child: Padding(padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: form))),
              ],
            ),
          ),
          MaxWidth(child: actions),
        ],
      ),
    );
  }

  Widget _header() {
    final t = context.t;
    final top = MediaQuery.paddingOf(context).top;
    if (t.isPro) {
      return Container(
        color: t.primary,
        padding: EdgeInsets.fromLTRB(20, top + 24, 20, 20),
        child: MaxWidth(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              if (widget.editing) ...[
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.chevron_left, color: t.onPrimary),
                  tooltip: 'Back',
                ),
                const SizedBox(width: 4),
              ],
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(border: Border.all(color: t.accent, width: 1.5), borderRadius: BorderRadius.circular(8)),
                child: Icon(Icons.shopping_basket_outlined, color: t.accent, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(child: Text(widget.editing ? 'Your business' : 'Public Purse', style: t.display(widget.editing ? 30 : 38, color: t.onPrimary))),
            ]),
            const SizedBox(height: 12),
            Container(height: 4, decoration: BoxDecoration(border: Border(top: BorderSide(color: t.accent), bottom: BorderSide(color: t.accent)))),
            const SizedBox(height: 12),
            Text(
              'Find your share of federal work. Ember reads every open notice overnight and keeps the ones you can win.',
              style: t.body(15, color: t.onNavy),
            ),
          ]),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: t.lemon,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        border: Border(bottom: BorderSide(color: t.ink, width: t.borderWidth)),
      ),
      padding: EdgeInsets.fromLTRB(20, top + 18, 20, 22),
      child: MaxWidth(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Align(alignment: Alignment.centerRight, child: Sticker(widget.editing ? 'Edit' : "Let's go", color: t.coral, angle: 4)),
          Row(children: [
            if (widget.editing)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: SquareIconButton(icon: Icons.chevron_left, label: 'Back', onTap: () => Navigator.of(context).maybePop()),
              ),
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: t.surface,
                shape: BoxShape.circle,
                border: Border.all(color: t.ink, width: t.borderWidth),
                boxShadow: [BoxShadow(color: t.ink, offset: const Offset(3, 3))],
              ),
              child: Icon(Icons.shopping_basket_outlined, color: t.ink, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(widget.editing ? 'Your business' : 'Public Purse', style: t.display(widget.editing ? 32 : 40))),
          ]),
          const SizedBox(height: 14),
          Text('Find your share of federal work.', style: t.display(19, weight: FontWeight.w700)),
        ]),
      ),
    );
  }

  Widget _checkGrid(List<String> lines) {
    final t = context.t;
    final cells = [
      for (final l in lines) _CheckCell(label: l, checked: _p.lines.contains(l), onTap: () => _toggleLine(l)),
      _CheckCell(label: 'More…', checked: false, onTap: _more),
    ];
    final rows = <Widget>[];
    // Large text: one per row (two across, "Custodial" broke mid-word).
    if (largeText(context)) {
      for (final (i, c) in cells.indexed) {
        if (i > 0) rows.add(Container(height: 1, color: t.formLine));
        rows.add(c);
      }
    }
    for (var i = 0; i < cells.length && !largeText(context); i += 2) {
      rows.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: cells[i]),
          Container(width: 1, color: t.formLine),
          Expanded(child: i + 1 < cells.length ? cells[i + 1] : const SizedBox()),
        ]),
      ));
      if (i + 2 < cells.length) rows.add(Container(height: 1, color: t.formLine));
    }
    return Container(
      decoration: BoxDecoration(color: t.surface, border: Border.all(color: t.formLine)),
      child: Column(children: rows),
    );
  }

  Widget _chipWrap(List<String> lines) {
    final t = context.t;
    return Wrap(spacing: 10, runSpacing: 10, children: [
      for (final l in lines) SkinChip(label: l, selected: _p.lines.contains(l), funColor: t.blue, onTap: () => _toggleLine(l)),
      SkinChip(label: 'More…', selected: false, onTap: _more),
    ]);
  }

  Widget _cityField() {
    final t = context.t;
    final app = AppScope.read(context);
    return Autocomplete<String>(
      textEditingController: _city,
      focusNode: _cityFocus,
      // Read at each keystroke: the city table may still be loading when this screen opens.
      optionsBuilder: (v) => app.places.suggest(v.text, prefer: app.snapshot.editionState.isNotEmpty ? app.snapshot.editionState : _p.state),
      onSelected: (v) {
        _city.text = v;
        _resolveCity();
      },
      fieldViewBuilder: (ctx, ctrl, focus, onSubmit) {
        return Focus(
          onFocusChange: (f) {
            if (!f) _resolveCity();
          },
          child: TextField(
            controller: ctrl,
            focusNode: focus,
            onSubmitted: (_) => _resolveCity(),
            textInputAction: TextInputAction.done,
            style: t.isPro ? t.mono(17) : t.body(18, weight: FontWeight.w500),
            decoration: InputDecoration(
              hintText: 'City, ST',
              prefixIcon: Icon(Icons.place_outlined, color: t.isPro ? t.muted : t.ink),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            ),
          ),
        );
      },
    );
  }

  Widget _field(String label, TextEditingController c, {String? hint, bool number = false}) {
    final t = context.t;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(t.isPro ? label.toUpperCase() : label, style: t.isPro ? t.label() : t.body(15, weight: FontWeight.w700)),
      const SizedBox(height: 6),
      TextField(
        controller: c,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(hintText: hint),
      ),
    ]);
  }
}

class _CheckCell extends StatelessWidget {
  const _CheckCell({required this.label, required this.checked, required this.onTap});
  final String label;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Semantics(
      checked: checked,
      button: true,
      label: label,
      container: true,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: checked ? t.primary : t.surface,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: t.primary, width: 1.8),
              ),
              child: checked ? Icon(Icons.check, size: 16, color: t.onPrimary) : null,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: t.body(15, weight: FontWeight.w500))),
          ]),
        ),
      ),
    );
  }
}
