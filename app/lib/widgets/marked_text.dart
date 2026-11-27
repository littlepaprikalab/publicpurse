import '../theme/skin.dart';
import '../ui.dart';
import 'skin_widgets.dart';

enum MarkKind { underline, circle, highlight }

/// A span of the text that Ember marked, by raw offsets.
class Mark {
  const Mark(this.start, this.end, this.kind);
  final int start;
  final int end;
  final MarkKind kind;
}

/// Text with Ember's marks on its own words: pencil underlines and circles
/// (Pro), or lemon highlights (Fun). Marks follow line breaks because they're
/// drawn from the laid-out line boxes. The marks draw themselves once.
class MarkedText extends StatefulWidget {
  const MarkedText({super.key, required this.text, required this.style, this.marks = const [], this.semanticsNote = ''});
  final String text;
  final TextStyle style;
  final List<Mark> marks;

  /// Read after the text by screen readers ("Ember marked: …").
  final String semanticsNote;

  @override
  State<MarkedText> createState() => _MarkedTextState();
}

class _MarkedTextState extends State<MarkedText> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.value = 1;
    } else if (_c.value == 0 && !_c.isAnimating) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final scaler = MediaQuery.textScalerOf(context);
    return Semantics(
      label: widget.semanticsNote.isEmpty ? widget.text : '${widget.text}\n${widget.semanticsNote}',
      child: ExcludeSemantics(
        child: LayoutBuilder(builder: (context, c) {
          final tp = TextPainter(
            text: TextSpan(text: widget.text, style: widget.style),
            textDirection: TextDirection.ltr,
            textScaler: wholeWordScaler(context, widget.text, widget.style, c.maxWidth, asText: false) ?? scaler,
          )..layout(maxWidth: c.maxWidth);
          return AnimatedBuilder(
            animation: _c,
            builder: (_, _) => CustomPaint(
              size: Size(c.maxWidth, tp.height + 8),
              painter: MarkPainter(tp, widget.marks, Curves.easeOut.transform(_c.value), t),
            ),
          );
        }),
      ),
    );
  }
}

/// Paints the laid-out text and its marks. Public so layout tests can read its lines.
class MarkPainter extends CustomPainter {
  MarkPainter(this.tp, this.marks, this.progress, this.t);
  final TextPainter tp;
  final List<Mark> marks;
  final double progress;
  final SkinTokens t;

  /// One rect per line for a span.
  List<Rect> _lines(Mark m) {
    final boxes = tp.getBoxesForSelection(TextSelection(baseOffset: m.start, extentOffset: m.end));
    final byLine = <double, Rect>{};
    for (final b in boxes) {
      final r = b.toRect();
      final key = (r.top / 4).roundToDouble();
      byLine[key] = byLine[key] == null ? r : byLine[key]!.expandToInclude(r);
    }
    return byLine.values.toList()..sort((a, b) => a.top.compareTo(b.top));
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Highlights go under the text.
    if (t.isFun) {
      for (final m in marks) {
        for (final r in _lines(m)) {
          canvas.drawRect(r.inflate(1), Paint()..color = t.lemon);
        }
      }
      tp.paint(canvas, Offset.zero);
      return;
    }
    tp.paint(canvas, Offset.zero);
    final pen = Paint()
      ..color = t.pencil
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final m in marks) {
      final lines = _lines(m);
      if (lines.isEmpty) continue;
      if (m.kind == MarkKind.circle && lines.length == 1) {
        final r = lines.first.inflate(5);
        final path = Path()
          ..moveTo(r.left + r.width * 0.09, r.top + r.height * 0.6)
          ..cubicTo(r.left + r.width * 0.06, r.top + r.height * 0.22, r.left + r.width * 0.38, r.top + r.height * 0.05, r.left + r.width * 0.68, r.top + r.height * 0.08)
          ..cubicTo(r.left + r.width * 0.95, r.top + r.height * 0.12, r.left + r.width * 0.99, r.top + r.height * 0.62, r.left + r.width * 0.81, r.top + r.height * 0.85)
          ..cubicTo(r.left + r.width * 0.6, r.top + r.height * 1.02, r.left + r.width * 0.17, r.top + r.height, r.left + r.width * 0.06, r.top + r.height * 0.72)
          ..cubicTo(r.left + r.width * 0.01, r.top + r.height * 0.55, r.left + r.width * 0.09, r.top + r.height * 0.3, r.left + r.width * 0.24, r.top + r.height * 0.2);
        _drawPartial(canvas, path, pen);
      } else {
        for (final r in lines) {
          final y = r.bottom + 1;
          final w = r.width + 6;
          final x = r.left - 3;
          final path = Path()
            ..moveTo(x, y + 1)
            ..cubicTo(x + w * 0.18, y - 1.5, x + w * 0.36, y + 2.5, x + w * 0.55, y)
            ..cubicTo(x + w * 0.74, y - 2.2, x + w * 0.86, y - 0.5, x + w, y + 1);
          _drawPartial(canvas, path, pen);
        }
      }
    }
  }

  void _drawPartial(Canvas canvas, Path path, Paint pen) {
    if (progress >= 1) {
      canvas.drawPath(path, pen);
      return;
    }
    for (final m in path.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * progress), pen);
    }
  }

  @override
  bool shouldRepaint(MarkPainter old) => old.progress != progress || old.tp != tp || old.t != t;
}
