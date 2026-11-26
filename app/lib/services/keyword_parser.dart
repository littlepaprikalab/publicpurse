import '../models/filters.dart';
import '../models/states.dart';
import 'places.dart';

/// Turns a search into filters without Ember. Used when no API key is set,
/// or as a fallback if the Ember call fails.
class KeywordParser {
  const KeywordParser();

  static final List<(RegExp, String)> _categoryHints = [
    (RegExp(r'clean|janitor|custod|porter|floor'), 'Custodial'),
    (RegExp(r'mow|landscap|grounds|tree|snow'), 'Grounds'),
    (RegExp(r'hvac|boiler|chiller|heating|cooling'), 'HVAC repair'),
    (RegExp(r'help desk| it |computer'), 'IT help desk'),
    (RegExp(r'glove|medical|suppl'), 'Medical supplies'),
  ];

  /// Every state's name, longest first, so "west virginia" wins over "virginia".
  static final List<(String, String)> _stateNames = [
    ('washington dc', 'DC'),
    ('washington, dc', 'DC'),
    for (final e in kStateNames.entries) (e.value.toLowerCase(), e.key),
  ]..sort((a, b) => b.$1.length - a.$1.length);

  static final RegExp _near = RegExp(r'near ([a-z .]+?)(,| no | with| in | for |$)');
  static final RegExp _noClearance = RegExp(r'no (security )?clearance|without (a )?clearance');
  static final RegExp _easy = RegExp(r'easy|first|newcomer|beginner|starter');
  static final RegExp _sourcesSought = RegExp(r'sources sought|get on the radar|early');
  static final RegExp _soon = RegExp(r'closing soon|due soon|this week|urgent');

  /// [places] (the national city table) finds the place in "near fort worth" or
  /// "in dayton, oh"; [prefer] is the state to assume for a city typed alone.
  Filters parse(
    String text, {
    List<String> categories = const [],
    List<String> states = const [],
    Places? places,
    String prefer = '',
  }) {
    // The place first, then look for a state in the other words, so
    // "near kansas city" doesn't also mean Kansas.
    final hit = places?.findIn(text, prefer: prefer);
    var rest = hit == null ? text : '${text.substring(0, hit.start)} ${text.substring(hit.end)}';
    // A place the table couldn't pin down ("near kansas city": KS or MO) is still
    // a place, not a state; "near texas" is a state.
    String? typed;
    var nearMe = false;
    if (hit == null) {
      final m = _near.firstMatch(' ${text.toLowerCase()} ');
      final words = m?.group(1)?.trim() ?? '';
      if (kNearMe.contains(words)) {
        nearMe = true;
        rest = rest.replaceFirst(RegExp('near ${RegExp.escape(words)}', caseSensitive: false), ' ');
      } else if (words.isNotEmpty && stateCode(words) == null) {
        typed = words;
        rest = rest.replaceFirst(RegExp(RegExp.escape(words), caseSensitive: false), ' ');
      }
    }
    final t = ' ${rest.toLowerCase()} ';

    String? category;
    for (final (re, cat) in _categoryHints) {
      if (re.hasMatch(t) && (categories.isEmpty || categories.contains(cat))) {
        category = cat;
        break;
      }
    }
    if (category == null) {
      for (final c in categories) {
        if (t.contains(c.toLowerCase())) {
          category = c;
          break;
        }
      }
    }

    String? state;
    for (final (name, code) in _stateNames) {
      if (RegExp('\\b${RegExp.escape(name)}\\b').hasMatch(t)) {
        state = code;
        break;
      }
    }
    // A two-letter code only in capitals ("in TX"), so the word "in" isn't Indiana.
    state ??= RegExp(r'\b([A-Z]{2})\b').allMatches(rest).map((m) => m.group(1)!).where(kStateNames.containsKey).firstOrNull;
    if (state != null && states.isNotEmpty && !states.contains(state)) state = null;

    final near = hit?.name ?? typed;

    return Filters(
      category: category,
      state: state,
      stage: _sourcesSought.hasMatch(t) ? 'Sources sought' : null,
      noClearance: _noClearance.hasMatch(t),
      newcomerMin: _easy.hasMatch(t) ? 4 : 0,
      dueWithinDays: _soon.hasMatch(t) ? 14 : 0,
      near: (near == null || near.isEmpty) ? null : near,
      nearLat: hit?.lat,
      nearLon: hit?.lon,
      nearMe: nearMe,
    );
  }
}
