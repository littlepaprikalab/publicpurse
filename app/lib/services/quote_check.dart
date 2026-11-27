/// Lowercases, straightens curly quotes and collapses whitespace so a quote
/// still matches the source after small formatting differences.
String normalizeForMatch(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[‘’]'), "'")
    .replaceAll(RegExp('[“”]'), '"')
    .replaceAll(RegExp('[\u200b\ufeff]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// True when [quote] really appears in [source]. Very short quotes don't count.
bool quoteFound(String quote, String source) {
  final q = normalizeForMatch(quote);
  if (q.length < 4) return false;
  return normalizeForMatch(source).contains(q);
}

/// Where [quote] sits in [source], as raw (start, end) offsets, matching the
/// same way [quoteFound] does (case, curly quotes and whitespace ignored).
/// Null when it isn't there.
final _space = RegExp(r'\s');

(int, int)? findSpan(String quote, String source) => SpanFinder(source).find(quote);

/// [findSpan] for many quotes in one text: the text is normalized once.
class SpanFinder {
  SpanFinder(String source) {
    // Normalize the source while remembering where each kept char came from.
    final buf = StringBuffer();
    var lastSpace = true;
    for (var i = 0; i < source.length; i++) {
      var c = source[i].toLowerCase();
      if (c == '‘' || c == '’') c = "'";
      if (c == '“' || c == '”') c = '"';
      if (_space.hasMatch(c)) {
        if (lastSpace) continue;
        c = ' ';
        lastSpace = true;
      } else {
        lastSpace = false;
      }
      buf.write(c);
      // Lowercasing can lengthen a char (on the web, "İ" becomes two), so map every unit written.
      for (var k = 0; k < c.length; k++) {
        _map.add(i);
      }
    }
    _norm = buf.toString();
  }

  late final String _norm;
  final _map = <int>[];

  (int, int)? find(String quote) {
    final q = normalizeForMatch(quote);
    if (q.length < 4) return null;
    final at = _norm.indexOf(q);
    if (at < 0) return null;
    return (_map[at], _map[at + q.length - 1] + 1);
  }
}

/// Turns HTML into plain text, good enough for notice descriptions.
String stripHtml(String html) {
  var t = html
      .replaceAll(RegExp(r'<(script|style)[^>]*>[\s\S]*?</\1>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<br\s*/?>|</p>|</li>|</div>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ');
  const entities = {
    '&nbsp;': ' ',
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&rsquo;': "'",
    '&lsquo;': "'",
    '&rdquo;': '"',
    '&ldquo;': '"',
  };
  entities.forEach((k, v) => t = t.replaceAll(k, v));
  return t
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\n\s*\n+'), '\n\n')
      .trim();
}
