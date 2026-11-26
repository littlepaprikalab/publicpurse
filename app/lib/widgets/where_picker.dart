import '../models/geo.dart';
import '../models/notice.dart';
import '../services/places.dart';
import '../state/app_scope.dart';
import '../theme/skin.dart';
import '../ui.dart';
import 'skin_widgets.dart';

/// A place picked with its state ("Dayton, OH"), so a name shared by several
/// states can't be mixed up.
class Where {
  const Where(this.name, this.lat, this.lon);
  final String name;
  final double lat;
  final double lon;

  String get city => name.split(', ').first;
  String get state => name.contains(', ') ? name.split(', ').last : '';

  /// Miles to a notice's place of work, or null when the notice doesn't say
  /// (a contracting office's city isn't where the work is).
  double? milesTo(Notice n) =>
      n.lat == null || n.lon == null || n.placeNote == 'office' ? null : milesBetween(lat, lon, n.lat!, n.lon!);

  @override
  bool operator ==(Object other) => other is Where && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// Radius choices: the same as Setup's, plus "any distance" where that makes sense.
const kRadii = [25, 50, 100];

/// "Within 25 mi of Austin, TX" or "Any distance from Austin, TX".
String whereLabel(Where? w, int? radiusMi) {
  if (w == null) return radiusMi == null ? 'Any distance' : 'Pick a city';
  return radiusMi == null ? 'Any distance from ${w.name}' : 'Within $radiusMi mi of ${w.name}';
}

/// The bar on search results: where and how far, tap to change.
class WhereBar extends StatelessWidget {
  const WhereBar({super.key, required this.where, required this.radiusMi, required this.onTap});
  final Where? where;
  final int? radiusMi;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final label = whereLabel(where, radiusMi);
    return Semantics(
      button: true,
      container: true,
      label: 'Where: $label. Change',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(t.isFun ? 16 : 8),
        child: Container(
          constraints: const BoxConstraints(minHeight: kTap + 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(t.isFun ? 16 : 8),
            border: Border.all(color: t.isFun ? t.ink : t.formLine, width: t.isFun ? 2 : 1),
          ),
          child: Row(children: [
            Icon(Icons.place_outlined, size: 20, color: t.isPro ? t.primary : t.ink),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: t.body(15, weight: FontWeight.w600))),
            Text('Change', style: t.body(14, weight: FontWeight.w700, color: t.isPro ? t.primary : t.ink).copyWith(decoration: TextDecoration.underline)),
          ]),
        ),
      ),
    );
  }
}

/// The one-line version: "Within 50 mi of San Antonio, TX  Change" (Explore, Near you).
class WhereLine extends StatelessWidget {
  const WhereLine({super.key, required this.label, required this.onTap, this.color});
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final c = color ?? t.muted;
    return Semantics(
      button: true,
      container: true,
      label: '$label. Change',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kTap),
          child: Row(children: [
            Icon(Icons.place_outlined, size: 18, color: c),
            const SizedBox(width: 6),
            Flexible(child: Text(label, style: t.body(15, color: c))),
            const SizedBox(width: 10),
            Text('Change', style: t.body(14, weight: FontWeight.w700, color: color ?? (t.isPro ? t.primary : t.ink)).copyWith(decoration: TextDecoration.underline)),
          ]),
        ),
      ),
    );
  }
}

/// Opens the picker; returns (place, radius) or null if dismissed. [allowAny]
/// adds "Any distance" (search); [home] is the business's own place.
Future<(Where?, int?)?> showWherePicker(
  BuildContext context, {
  required Where? current,
  required int? radiusMi,
  Where? home,
  bool allowAny = false,
  String initialText = '',
  String note = '',
}) {
  final still = reduceMotion(context);
  return showModalBottomSheet<(Where?, int?)>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    sheetAnimationStyle: AnimationStyle(
      duration: still ? Duration.zero : const Duration(milliseconds: 250),
      reverseDuration: still ? Duration.zero : const Duration(milliseconds: 200),
    ),
    builder: (_) => WherePicker(current: current, radiusMi: radiusMi, home: home, allowAny: allowAny, initialText: initialText, note: note),
  );
}

/// City (with its state, from the national table) and how far around it.
class WherePicker extends StatefulWidget {
  const WherePicker({super.key, required this.current, required this.radiusMi, this.home, this.allowAny = false, this.initialText = '', this.note = ''});
  final Where? current;
  final int? radiusMi;
  final Where? home;
  final bool allowAny;

  /// Words to start from ("kansas city", from a search), with suggestions shown.
  final String initialText;

  /// What applying does, when it's more than this screen ("Saved as your business's area").
  final String note;

  @override
  State<WherePicker> createState() => _WherePickerState();
}

class _WherePickerState extends State<WherePicker> {
  late Where? _where = widget.current;
  late int? _radius = widget.radiusMi ?? (widget.allowAny ? null : 50);
  late final _city = TextEditingController(text: widget.initialText.isNotEmpty ? widget.initialText : widget.current?.name ?? '');
  String? _note;
  List<String> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    if (widget.initialText.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _typed(widget.initialText) : null);
  }

  @override
  void dispose() {
    _city.dispose();
    super.dispose();
  }

  String get _prefer {
    final s = AppScope.read(context);
    return s.snapshot.editionState.isNotEmpty ? s.snapshot.editionState : s.profile.state;
  }

  void _typed(String text) {
    final places = AppScope.read(context).places;
    setState(() {
      _note = null;
      // Typing over a picked city un-picks it, so Apply can't use the old one.
      if (text.trim() != _where?.name) _where = null;
      _suggestions = text.trim().length < 2 || text == _where?.name ? const [] : places.suggest(text, max: 8, prefer: _prefer);
    });
  }

  /// A typed name becomes a place only with its state: picked from the list,
  /// typed as "City, ST", or the one place with that name (shown with its state).
  void _resolve(String text) {
    final places = AppScope.read(context).places;
    final hit = places.resolve(text, prefer: _prefer);
    setState(() {
      _suggestions = const [];
      if (hit != null) {
        _where = Where(hit.$1, hit.$2, hit.$3);
        _city.text = hit.$1;
        _note = null;
        return;
      }
      final name = text.split(',').first.trim();
      final n = text.contains(',') ? 0 : places.statesNamed(name);
      _note = n > 1
          ? '"$name" is in $n states. Pick yours from the list, or type it like "$name, OH".'
          : 'We couldn\'t find "${text.trim()}". Check the spelling, or try a nearby city with its state.';
      _suggestions = n > 1 ? places.suggest(name, max: 8, prefer: _prefer) : const [];
    });
  }

  void _pick(String name) {
    _city.text = name;
    _resolve(name);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final bottom = MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom;
    final home = widget.home;
    final options = <(int?, String)>[for (final r in kRadii) (r, '$r mi'), if (widget.allowAny) (null, 'Any')];
    final typed = _city.text.trim();
    final canApply = _where != null || typed.isNotEmpty || (widget.allowAny && _radius == null);
    return Container(
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: t.isFun ? Border(top: BorderSide(color: t.ink, width: 2)) : null,
      ),
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Semantics(header: true, child: Text('Where', style: t.display(t.isPro ? 24 : 26)))),
            SquareIconButton(icon: Icons.close, label: 'Close', onTap: () => Navigator.of(context).pop()),
          ]),
          const SizedBox(height: 14),
          Text(t.isPro ? 'CITY AND STATE' : 'City and state', style: t.isPro ? t.label() : t.body(14, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          TextField(
            controller: _city,
            autofocus: widget.current == null || widget.initialText.isNotEmpty,
            textInputAction: TextInputAction.done,
            onChanged: _typed,
            onSubmitted: _resolve,
            style: t.isPro ? t.mono(17) : t.body(18, weight: FontWeight.w500),
            decoration: InputDecoration(
              hintText: 'City, ST',
              prefixIcon: Icon(Icons.place_outlined, color: t.isPro ? t.muted : t.ink),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            ),
          ),
          for (final sug in _suggestions)
            Semantics(
              button: true,
              container: true,
              label: sug,
              onTap: () => _pick(sug),
              excludeSemantics: true,
              child: InkWell(
                onTap: () => _pick(sug),
                child: Container(
                  constraints: const BoxConstraints(minHeight: kTap),
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.isPro ? t.line : t.ink.withValues(alpha: 0.15)))),
                  child: Text(sug, style: t.body(16)),
                ),
              ),
            ),
          if (_note != null) ...[const SizedBox(height: 8), AmberNote(_note!)],
          if (home != null && home != _where)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap)),
                onPressed: () => setState(() {
                  _where = home;
                  _city.text = home.name;
                  _suggestions = const [];
                  _note = null;
                }),
                icon: Icon(Icons.home_outlined, size: 18, color: t.isPro ? t.primary : t.ink),
                label: Text('Use my business\'s city (${home.name})', style: t.body(14, weight: FontWeight.w600, color: t.isPro ? t.primary : t.ink)),
              ),
            ),
          const SizedBox(height: 16),
          Text(t.isPro ? 'HOW FAR' : 'How far', style: t.isPro ? t.label() : t.body(14, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          Segmented<int?>(options: options, value: _radius, expand: true, onChanged: (v) => setState(() => _radius = v)),
          const SizedBox(height: 6),
          Text('Straight-line miles from the city\'s center to where the work is.', style: t.body(13, color: t.muted)),
          if (widget.note.isNotEmpty) ...[const SizedBox(height: 12), Text(widget.note, style: t.body(13, color: t.muted))],
          const SizedBox(height: 18),
          SkinButton(
            label: _where == null && typed.isNotEmpty ? 'Use "$typed"' : (canApply ? whereLabel(_where, _radius) : 'Pick a city first'),
            icon: Icons.check,
            trailing: null,
            expand: true,
            onPressed: canApply
                ? () {
                    // Typed but not picked: find it first; if it can't be found, say so and stay.
                    if (_where == null && typed.isNotEmpty) {
                      _resolve(typed);
                      if (_where == null) return;
                    }
                    Navigator.of(context).pop((_where, _radius));
                  }
                : null,
          ),
        ]),
      ),
    );
  }
}

/// The business's own place, from the profile, if it has one.
Where? homeWhere(String city, String state, double? lat, double? lon) =>
    lat == null || lon == null || city.isEmpty ? null : Where(state.isEmpty ? city : '$city, $state', lat, lon);

/// Convenience for screens: the picked place, or the profile's.
extension PlacesWhere on Places {
  Where? where(String text, {String prefer = ''}) {
    final hit = resolve(text, prefer: prefer);
    return hit == null ? null : Where(hit.$1, hit.$2, hit.$3);
  }
}
