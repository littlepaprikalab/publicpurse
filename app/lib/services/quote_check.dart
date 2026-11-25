/// Lowercases, straightens curly quotes and collapses whitespace so a quote
/// still matches the source after small formatting differences.
String normalizeForMatch(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[‘’]'), "'")
    .replaceAll(RegExp('[“”]'), '"')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// True when [quote] really appears in [source]. Very short quotes don't count.
bool quoteFound(String quote, String source) {
  final q = normalizeForMatch(quote);
  if (q.length < 4) return false;
  return normalizeForMatch(source).contains(q);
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
