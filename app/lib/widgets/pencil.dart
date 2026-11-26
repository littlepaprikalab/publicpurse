import 'dart:ui' as ui;

import '../theme/skin.dart';
import '../ui.dart';

/// Ember's red pencil (Pro only). Every mark sits on the notice's own words or
/// on a number computed from them. In Fun these render their child unmarked.

/// Paths from design/mocks (stroke="#B8321A"), in their own viewBox units.
Path _circlePath(Size s) {
  // viewBox 0 0 100 40, stretched to the box (preserveAspectRatio none).
  final sx = s.width / 100, sy = s.height / 40;
  return Path()
    ..moveTo(9 * sx, 24 * sy)
    ..cubicTo(6 * sx, 9 * sy, 38 * sx, 2 * sy, 68 * sx, 3 * sy)
    ..cubicTo(95 * sx, 5 * sy, 99 * sx, 25 * sy, 81 * sx, 34 * sy)
    ..cubicTo(60 * sx, 41 * sy, 17 * sx, 40 * sy, 6 * sx, 29 * sy)
    ..cubicTo(1 * sx, 22 * sy, 9 * sx, 12 * sy, 24 * sx, 8 * sy);
}

Path _underlinePath(Size s) {
  // viewBox 0 0 100 8: M1 5 C 18 2, 36 7, 55 4 S 86 3, 99 5
  final sx = s.width / 100, sy = s.height / 8;
  return Path()
    ..moveTo(1 * sx, 5 * sy)
    ..cubicTo(18 * sx, 2 * sy, 36 * sx, 7 * sy, 55 * sx, 4 * sy)
    ..cubicTo(74 * sx, 1 * sy, 86 * sx, 3 * sy, 99 * sx, 5 * sy);
}

Path _downArrowPath(Size s) {
  final w = s.width, h = s.height;
  return Path()
    ..moveTo(w * 0.8, 0)
    ..cubicTo(w * 0.65, h * 0.35, w * 0.5, h * 0.6, w * 0.4, h * 0.95)
    ..moveTo(w * 0.4, h * 0.95)
    ..lineTo(w * 0.05, h * 0.68)
    ..moveTo(w * 0.4, h * 0.95)
    ..lineTo(w * 0.72, h * 0.72);
}

Path _arrowPath(Size s) {
  // A short curved arrow pointing up-left, with a head.
  final w = s.width, h = s.height;
  return Path()
    ..moveTo(w * 0.95, h * 0.95)
    ..cubicTo(w * 0.7, h * 0.7, w * 0.45, h * 0.45, w * 0.08, h * 0.12)
    ..moveTo(w * 0.08, h * 0.12)
    ..lineTo(w * 0.36, h * 0.14)
    ..moveTo(w * 0.08, h * 0.12)
    ..lineTo(w * 0.12, h * 0.42);
}

class _PencilPainter extends CustomPainter {
  _PencilPainter(this.build, this.color, this.progress, this.width);
  final Path Function(Size) build;
  final Color color;
  final double progress;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = build(size);
    if (progress >= 1) {
      canvas.drawPath(path, paint);
      return;
    }
    // Stroke reveal: draw the first [progress] of the path's length.
    final metrics = path.computeMetrics().toList();
    final total = metrics.fold<double>(0, (a, m) => a + m.length);
    var left = total * progress;
    final partial = Path();
    for (final ui.PathMetric m in metrics) {
      if (left <= 0) break;
      partial.addPath(m.extractPath(0, left.clamp(0, m.length)), Offset.zero);
      left -= m.length;
    }
    canvas.drawPath(partial, paint);
  }

  @override
  bool shouldRepaint(_PencilPainter old) => old.progress != progress || old.color != color;
}

/// Plays a ~400 ms stroke reveal once, unless animations are off.
class _Reveal extends StatefulWidget {
  const _Reveal({required this.builder, this.animate = true});
  final Widget Function(double progress) builder;
  final bool animate;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!widget.animate || still) {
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
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => widget.builder(Curves.easeOut.transform(_c.value)),
      );
}

/// A hand-drawn ellipse around [child] (two overlapping loops).
class PencilCircle extends StatelessWidget {
  const PencilCircle({super.key, required this.child, this.padX = 12, this.padY = 10, this.animate = true, this.width = 2.2});
  final Widget child;
  final double padX;
  final double padY;
  final bool animate;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    if (!t.isPro) return child;
    return _Reveal(
      animate: animate,
      builder: (p) => CustomPaint(
        foregroundPainter: _InflatedPainter(_PencilPainter(_circlePath, t.pencil, p, width), padX, padY),
        child: child,
      ),
    );
  }
}

/// Paints [inner] over a box grown by (dx, dy) on each side.
class _InflatedPainter extends CustomPainter {
  _InflatedPainter(this.inner, this.dx, this.dy);
  final _PencilPainter inner;
  final double dx;
  final double dy;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(-dx, -dy);
    inner.paint(canvas, Size(size.width + 2 * dx, size.height + 2 * dy));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InflatedPainter old) => inner.shouldRepaint(old.inner);
}

/// A slightly wavy line under [child].
class PencilUnderline extends StatelessWidget {
  const PencilUnderline({super.key, required this.child, this.animate = true, this.gap = 2});
  final Widget child;
  final bool animate;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    if (!t.isPro) return child;
    return _Reveal(
      animate: animate,
      builder: (p) => Padding(
        padding: EdgeInsets.only(bottom: 6 + gap),
        child: CustomPaint(
          foregroundPainter: _UnderPainter(_PencilPainter(_underlinePath, t.pencil, p, 2), gap),
          child: child,
        ),
      ),
    );
  }
}

class _UnderPainter extends CustomPainter {
  _UnderPainter(this.inner, this.gap);
  final _PencilPainter inner;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(-2, size.height + gap - 2);
    inner.paint(canvas, Size(size.width + 4, 8));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_UnderPainter old) => inner.shouldRepaint(old.inner);
}

/// A short arrow, for "start with these 3".
class PencilArrow extends StatelessWidget {
  const PencilArrow({super.key, this.size = const Size(40, 30), this.flip = false, this.down = false});
  final Size size;
  final bool flip;

  /// Points down at a number below (e.g. a bar's count).
  final bool down;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    if (!t.isPro) return const SizedBox.shrink();
    return Transform.flip(
      flipX: flip,
      child: _Reveal(builder: (p) => CustomPaint(size: size, painter: _PencilPainter(down ? _downArrowPath : _arrowPath, t.pencil, p, 2))),
    );
  }
}

/// Ember's handwritten margin note (Pro). In Fun, the same words appear as a
/// plain bold note, so no information is lost.
class HandNote extends StatelessWidget {
  const HandNote(this.text, {super.key, this.size = 21, this.angle = -1.5, this.semanticsPrefix = 'Ember\'s note: '});
  final String text;
  final double size;

  /// Degrees.
  final double angle;
  final String semanticsPrefix;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final label = Text(
      text,
      style: t.isPro ? t.hand(size) : t.body(14, weight: FontWeight.w700),
      semanticsLabel: '$semanticsPrefix$text',
    );
    if (!t.isPro) return label;
    return Transform.rotate(angle: angle * 3.14159 / 180, alignment: Alignment.centerLeft, child: label);
  }
}
