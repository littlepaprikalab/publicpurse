import '../models/filters.dart';

/// Turns a search into filters without Ember. Used when no API key is set,
/// or as a fallback if the Ember call fails. It reads the work only (what,
/// clearance, newcomer, deadline); where comes from the where control.
class KeywordParser {
  const KeywordParser();

  static final List<(RegExp, String)> _categoryHints = [
    (RegExp(r'clean|janitor|custod|porter|floor'), 'Custodial'),
    (RegExp(r'mow|landscap|grounds|tree|snow'), 'Grounds'),
    (RegExp(r'hvac|boiler|chiller|heating|cooling'), 'HVAC repair'),
    (RegExp(r'help desk| it |computer'), 'IT help desk'),
    (RegExp(r'glove|medical|suppl'), 'Medical supplies'),
  ];

  static final RegExp _noClearance = RegExp(r'no (security )?clearance|without (a )?clearance');
  static final RegExp _easy = RegExp(r'easy|first|newcomer|beginner|starter');
  static final RegExp _sourcesSought = RegExp(r'sources sought|get on the radar|early');
  static final RegExp _soon = RegExp(r'closing soon|due soon|this week|urgent');

  Filters parse(String text, {List<String> categories = const []}) {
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

    return Filters(
      category: category,
      stage: _sourcesSought.hasMatch(t) ? 'Sources sought' : null,
      noClearance: _noClearance.hasMatch(t),
      newcomerMin: _easy.hasMatch(t) ? 4 : 0,
      dueWithinDays: _soon.hasMatch(t) ? 14 : 0,
    );
  }
}
