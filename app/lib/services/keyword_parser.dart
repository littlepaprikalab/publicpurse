import '../models/filters.dart';

/// Turns a search into filters without Ember. Used when no API key is set,
/// or as a fallback if the Ember call fails. It reads the work only (what,
/// clearance, newcomer, deadline); where comes from the where control.
class KeywordParser {
  const KeywordParser();

  /// Whole words only ("porter", not "Porterville"; "tree", not "Peachtree").
  static final List<(RegExp, String)> _categoryHints = [
    (RegExp(r'\b(clean|cleans|cleaning|cleaners?|janitors?|janitorial|custodial|custodians?|porters?|floors?|flooring)\b'), 'Custodial'),
    (RegExp(r'\b(mow|mows|mowing|landscape|landscaping|landscapers?|grounds|trees?|snow)\b'), 'Grounds'),
    (RegExp(r'\b(hvac|boilers?|chillers?|heating|cooling)\b'), 'HVAC repair'),
    (RegExp(r'\b(help ?desk|computers?|it support)\b'), 'IT help desk'),
    (RegExp(r'\b(gloves?|medical|supply|supplies)\b'), 'Medical supplies'),
  ];

  /// Words that start a place ("near Porterville", "around Snow Hill"). The words after
  /// them are dropped before reading the work, and never used as a place.
  static final RegExp _placeStart = RegExp(r'\b(near|around|close to|outside of|outside)\s+', caseSensitive: false);
  static const _stopWords = {'no', 'with', 'without', 'for', 'that', 'due', 'and', 'under', 'over', 'closing', 'easy', 'newcomer', 'which', 'who'};

  /// The search without place names: what follows "near"/"around" (up to a comma or a
  /// word like "with"), and capitalized names after "in"/"by" ("IT in Snow Hill").
  static String withoutPlaces(String text) {
    var out = text;
    for (final m in _placeStart.allMatches(text).toList().reversed) {
      final rest = text.substring(m.end);
      var end = 0;
      for (final w in RegExp(r"[^\s,]+").allMatches(rest)) {
        if (_stopWords.contains(w.group(0)!.toLowerCase()) || rest.substring(end, w.start).contains(',')) break;
        end = w.end;
      }
      out = out.replaceRange(m.start, m.end + end, ' ');
    }
    return out.replaceAllMapped(RegExp(r"\b(in|by)\s+((?:[A-Z][\w'.-]*\s*)+)"), (m) => ' ');
  }

  static final RegExp _noClearance = RegExp(r'no (security )?clearance|without (a )?clearance');
  static final RegExp _easy = RegExp(r'easy|first|newcomer|beginner|starter');
  static final RegExp _sourcesSought = RegExp(r'sources sought|get on the radar|early');
  static final RegExp _soon = RegExp(r'closing soon|due soon|this week|urgent');

  Filters parse(String text, {List<String> categories = const []}) {
    final work = withoutPlaces(text);
    final t = ' ${work.toLowerCase()} ';

    // The hint that comes first in the search wins ("hvac in snow hill" is HVAC).
    String? category;
    var at = 1 << 30;
    for (final (re, cat) in _categoryHints) {
      final m = re.firstMatch(t);
      if (m != null && m.start < at && (categories.isEmpty || categories.contains(cat))) {
        category = cat;
        at = m.start;
      }
    }
    // "IT" only in capitals, so the word "it" isn't the IT help desk.
    final it = RegExp(r'\bIT\b').firstMatch(' $work ');
    if (it != null && it.start < at && (categories.isEmpty || categories.contains('IT help desk'))) category = 'IT help desk';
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
