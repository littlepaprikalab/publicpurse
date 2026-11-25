import '../models/filters.dart';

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

  static const Map<String, String> _stateNames = {
    'texas': 'TX',
    'oklahoma': 'OK',
    'california': 'CA',
    'virginia': 'VA',
    'florida': 'FL',
    'maryland': 'MD',
    'georgia': 'GA',
  };

  static const Map<String, String> _cityHints = {
    'san antonio': 'TX',
    'new braunfels': 'TX',
    'austin': 'TX',
    'houston': 'TX',
    'dallas': 'TX',
    'fort worth': 'TX',
    'killeen': 'TX',
    'el paso': 'TX',
    'oklahoma city': 'OK',
    'tulsa': 'OK',
  };

  static final RegExp _near = RegExp(r'near ([a-z .]+?)(,| no | with| in | for |$)');
  static final RegExp _noClearance = RegExp(r'no (security )?clearance|without (a )?clearance');
  static final RegExp _easy = RegExp(r'easy|first|newcomer|beginner|starter');
  static final RegExp _sourcesSought = RegExp(r'sources sought|get on the radar|early');
  static final RegExp _soon = RegExp(r'closing soon|due soon|this week|urgent');

  Filters parse(
    String text, {
    List<String> categories = const [],
    List<String> states = const [],
  }) {
    final t = ' ${text.toLowerCase()} ';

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
    for (final e in _stateNames.entries) {
      if (t.contains(e.key)) {
        state = e.value;
        break;
      }
    }
    if (state == null) {
      for (final e in _cityHints.entries) {
        if (t.contains(e.key)) {
          state = e.value;
          break;
        }
      }
    }
    if (state == null) {
      for (final s in states) {
        if (t.contains(' ${s.toLowerCase()} ')) {
          state = s;
          break;
        }
      }
    }
    if (state != null && states.isNotEmpty && !states.contains(state)) state = null;

    final near = _near.firstMatch(t)?.group(1)?.trim();

    return Filters(
      category: category,
      state: state,
      stage: _sourcesSought.hasMatch(t) ? 'Sources sought' : null,
      noClearance: _noClearance.hasMatch(t),
      newcomerMin: _easy.hasMatch(t) ? 4 : 0,
      dueWithinDays: _soon.hasMatch(t) ? 14 : 0,
      near: (near == null || near.isEmpty) ? null : near,
    );
  }
}
