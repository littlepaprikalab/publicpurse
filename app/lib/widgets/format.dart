import 'package:flutter/foundation.dart' show kIsWeb;

import '../theme/skin.dart';
import '../ui.dart';

const kIsWebBuild = kIsWeb;

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Nov 25".
String dateShort(DateTime? d) => d == null ? 'no date' : '${_months[d.month - 1]} ${d.day}';

/// "Wed, Nov 25, 2026".
String dateLong(DateTime? d) => d == null ? '' : '${_days[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}, ${d.year}';

/// "$0.07"; [precise] shows sub-cent amounts ("$0.0034"); [cents] false gives "$10".
String usd(double v, {bool cents = true, bool precise = false}) {
  if (!cents) return '\$${v.round()}';
  if (precise && v > 0 && v < 0.01) return '\$${v.toStringAsFixed(4)}';
  return '\$${v.toStringAsFixed(2)}';
}

/// "7¢" under a dollar, "$1.23" above. Sub-cent shows as "<1¢".
String centsBig(double v) {
  if (v >= 1) return usd(v);
  final c = v * 100;
  if (c > 0 && c < 1) return '<1¢';
  return '${c.round()}¢';
}

/// "about 5¢" for a cost estimate shown on a button.
String aboutCents(double v) {
  final c = v * 100;
  if (c < 1) return 'under 1¢';
  return 'about ${c.round()}¢';
}

/// "25 days", "1 day", "today", "closed", "no deadline".
String daysLeftText(int? d) {
  if (d == null) return 'no deadline';
  if (d < 0) return 'closed';
  if (d == 0) return 'today';
  return d == 1 ? '1 day' : '$d days';
}

/// "1 wk", "2 wks", "1 mo" for chart axes.
String miText(double mi) => mi < 10 ? '${mi.toStringAsFixed(1)} mi' : '${mi.round()} mi';

/// Thousands separators: 10226 -> "10,226".
String commas(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// A round initial badge (Fun).
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.letter, this.size = 54});
  final String letter;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: t.violet, shape: BoxShape.circle, border: Border.all(color: t.ink, width: t.borderWidth)),
        child: Text(letter.toUpperCase(), style: t.display(size * 0.42, color: t.ink)),
      ),
    );
  }
}

/// File sizes: 850 -> "1 KB", 1258291 -> "1.2 MB". Unknown (0) is "".
String bytesText(int b) {
  if (b <= 0) return '';
  if (b < 1024 * 1024) return '${(b / 1024).ceil()} KB';
  return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
}
