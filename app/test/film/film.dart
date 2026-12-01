// Films the real app screens for the demo video, one frame at a time on the test clock
// (docs/DEMO_VIDEO.md). Each frame is grabbed from a RepaintBoundary and piped to ffmpeg,
// so a scene comes out at a true 30 fps however slowly it renders. Taps show a ring;
// a real wait (a live Ember call) is skipped off camera and marked with a "▶▶" chip.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/ui.dart';

const double kW = 390, kH = 844, kDpr = 2;
const kFps = 30;
const kStep = Duration(microseconds: 1000000 ~/ kFps);

/// Flutter tests draw icons as boxes unless the Material icon font is loaded.
Future<void> loadIconFont() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter-sdk/flutter';
  final f = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  await loader.load();
}

class Film {
  Film(this.tester, this.path);

  final WidgetTester tester;
  final String path;
  final _key = GlobalKey();
  final _now = ValueNotifier<double>(0);
  final _rings = <(Offset, double)>[];
  String? _chip;
  double _chipFrom = -1;
  Process? _ff;
  int frames = 0;

  /// Text that must not appear in the film (a real person's name or email), with what the cover says.
  final redact = <(Finder, String)>[];

  /// Words that must not appear (a person's name inside an answer), covered word by word wherever
  /// they're drawn, so the rest of the text stays readable.
  final redactWords = <(RegExp, String)>[];
  List<(Rect, String)> _hidden = const [];

  /// Film time, in seconds.
  double get seconds => frames / kFps;

  /// When each skip happens (the first frame after it), in seconds. Written next to the film as
  /// NAME.skips.json, so tool/video/compose.py can dissolve across it instead of cutting.
  final skips = <double>[];

  /// The app with the film's overlay (tap rings, the skip chip), in what gets filmed.
  Widget stage(Widget app) => Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: _key,
          child: Stack(fit: StackFit.expand, children: [
            app,
            IgnorePointer(
              child: ValueListenableBuilder<double>(
                valueListenable: _now,
                builder: (_, now, _) => CustomPaint(painter: _Overlay(this, now), child: const SizedBox.expand()),
              ),
            ),
          ]),
        ),
      );

  Future<void> start() async {
    tester.view.physicalSize = const Size(kW * kDpr, kH * kDpr);
    tester.view.devicePixelRatio = kDpr;
    _ff = await tester.runAsync(() => Process.start('ffmpeg', [
          '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba', //
          '-s', '${(kW * kDpr).round()}x${(kH * kDpr).round()}', '-r', '$kFps', '-i', '-',
          '-c:v', 'libx264', '-crf', '16', '-preset', 'medium', '-pix_fmt', 'yuv420p', path,
        ]));
  }

  Future<void> finish() async {
    await tester.runAsync(() async {
      await _ff!.stdin.close();
      final code = await _ff!.exitCode;
      if (code != 0) throw StateError('ffmpeg exited with $code for $path');
      File(path.replaceFirst(RegExp(r'\.mp4$'), '.skips.json')).writeAsStringSync(jsonEncode(skips));
    });
  }

  /// Advances the clock one frame and films it. Real I/O (a live call) moves on meanwhile.
  Future<void> frame() async {
    _now.value = seconds;
    await tester.pump(kStep);
    if (redact.isNotEmpty || redactWords.isNotEmpty) {
      _hidden = [
        for (final (f, say) in redact)
          for (final e in f.evaluate())
            if (e.renderObject case final RenderBox b when b.attached && b.hasSize && _onstage(e))
              (b.localToGlobal(Offset.zero) & b.size, say),
        if (redactWords.isNotEmpty)
          for (final e in find.byType(RichText).evaluate())
            if (e.renderObject case final RenderParagraph p when p.attached && p.hasSize && _onstage(e))
              for (final (re, say) in redactWords)
                for (final m in re.allMatches(p.text.toPlainText(includeSemanticsLabels: false)))
                  for (final tb in p.getBoxesForSelection(TextSelection(baseOffset: m.start, extentOffset: m.end)))
                    (tb.toRect().shift(p.localToGlobal(Offset.zero)), say),
      ];
      _now.value = seconds + 1e-9; // repaint the overlay over the new spots
      await tester.pump(Duration.zero);
    }
    final box = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final img = await box.toImage(pixelRatio: kDpr);
      final data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      img.dispose();
      _ff!.stdin.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      await _ff!.stdin.flush();
    });
    frames++;
  }

  /// False for a screen the navigator has put offstage under an opaque one: it keeps its old layout,
  /// but it isn't drawn, so nothing should be covered there.
  static bool _onstage(Element e) {
    var on = true;
    e.visitAncestorElements((a) {
      if (a.widget case TickerMode(enabled: false)) on = false;
      return on;
    });
    return on;
  }

  Future<void> hold(double s) async {
    final end = seconds + s;
    while (seconds < end - 1e-6) {
      await frame();
    }
  }

  Future<void> until(double t) async {
    while (seconds < t - 1e-6) {
      await frame();
    }
  }

  /// A tap where a person would: the ring shows, then the finger lands.
  Future<void> tap(Finder f) async {
    final at = tester.getCenter(f.first);
    _rings.add((at, seconds));
    await hold(0.25);
    await tester.tapAt(at);
    await frame();
  }

  /// Types into a field a few letters a frame.
  Future<void> type(Finder field, String text, {double seconds = 2}) async {
    final n = math.max(1, (seconds * kFps).round());
    for (var i = 1; i <= n; i++) {
      await tester.enterText(field.first, text.substring(0, (text.length * i / n).round()));
      await frame();
    }
  }

  /// The screen's main vertical list: on the top route, the last one built.
  ScrollPosition _main() {
    final all = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .where((s) => ModalRoute.of(s.context)?.isCurrent ?? true) // not a screen on its way out
        .map((s) => s.position)
        .where((p) => p.axis == Axis.vertical && p.hasViewportDimension && p.viewportDimension > 300 && p.maxScrollExtent > 0)
        .toList();
    return all.last;
  }

  /// Scrolls by [px] over [secs], easing in and out.
  Future<void> scrollBy(double px, double secs) async {
    final p = _main();
    final from = p.pixels, to = (from + px).clamp(p.minScrollExtent, p.maxScrollExtent);
    final n = math.max(1, (secs * kFps).round());
    for (var i = 1; i <= n; i++) {
      final x = i / n;
      final e = x < .5 ? 2 * x * x : 1 - math.pow(-2 * x + 2, 2) / 2;
      p.jumpTo(from + (to - from) * e);
      await frame();
    }
  }

  /// Scrolls (eased, over [secs]) until [f]'s top sits at [y]. Finds the distance first,
  /// off camera, so the move is one smooth glide even through lazily built lists.
  Future<void> scrollTo(Finder f, double y, {double secs = 2.5}) async {
    final p = _main();
    final start = p.pixels;
    var top = f.evaluate().isEmpty ? null : tester.getTopLeft(f.first).dy;
    while (top == null && p.pixels < p.maxScrollExtent - 0.5) {
      p.jumpTo(math.min(p.pixels + 300, p.maxScrollExtent));
      await tester.pump();
      top = f.evaluate().isEmpty ? null : tester.getTopLeft(f.first).dy;
    }
    if (top == null) throw StateError('never found $f');
    final target = (p.pixels + top - y).clamp(p.minScrollExtent, p.maxScrollExtent);
    p.jumpTo(start);
    await tester.pump();
    await scrollBy(target - start, secs);
  }

  /// Off camera: scrolls straight to where [f]'s top sits at [y], so a scene can start where another ended.
  Future<void> jumpTo(Finder f, double y) async {
    final p = _main();
    var top = f.evaluate().isEmpty ? null : tester.getTopLeft(f.first).dy;
    while (top == null && p.pixels < p.maxScrollExtent - 0.5) {
      p.jumpTo(math.min(p.pixels + 300, p.maxScrollExtent));
      await tester.pump();
      top = f.evaluate().isEmpty ? null : tester.getTopLeft(f.first).dy;
    }
    if (top == null) throw StateError('never found $f');
    p.jumpTo((p.pixels + top - y).clamp(p.minScrollExtent, p.maxScrollExtent));
    await tester.pump();
  }

  /// Shows the start of a real wait, waits off camera until [done], then marks the jump
  /// with a "▶▶ N s later" chip so the cut is never hidden.
  Future<void> skipUntil(bool Function() done, {double showFirst = 1.0, Duration timeout = const Duration(minutes: 6)}) async {
    await hold(showFirst);
    final watch = Stopwatch()..start();
    while (!done()) {
      if (watch.elapsed > timeout) throw TimeoutException('still waiting after $timeout');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50)); // let the result lay out
    }
    final s = watch.elapsed.inMilliseconds / 1000 + showFirst;
    _chip = '▶▶  ${s.round()} s later';
    _chipFrom = seconds;
    skips.add(seconds);
  }
}

class _Overlay extends CustomPainter {
  _Overlay(this.film, this.now);
  final Film film;
  final double now;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (r, say) in film._hidden) {
      final box = RRect.fromRectAndRadius(r.inflate(3), const Radius.circular(4));
      canvas.drawRRect(box, Paint()..color = const Color(0xFFE7EDF5));
      final tp = TextPainter(
        text: TextSpan(text: say, style: const TextStyle(fontFamily: 'IBM Plex Mono', fontSize: 12, color: Color(0xFF4D5A6A))),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: r.width);
      tp.paint(canvas, Offset(r.left, r.center.dy - tp.height / 2));
    }
    // Tap rings in gold, never red: in the app, red means Ember's pencil.
    for (final (at, t0) in film._rings) {
      final age = now - t0;
      if (age < 0 || age > 0.7) continue;
      final k = age / 0.7, fade = 1 - k;
      final r = 22 * (1 + 0.5 * k);
      canvas.drawCircle(at, r, Paint()..color = const Color(0xFFD6AE45).withValues(alpha: 0.30 * fade));
      canvas.drawCircle(
          at,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = const Color(0xFF7D5C0F).withValues(alpha: 0.85 * fade));
    }
    final chip = film._chip;
    final age = now - film._chipFrom;
    if (chip != null && age >= 0 && age <= 1.8) {
      final a = (age < 0.2 ? age / 0.2 : age > 1.5 ? (1.8 - age) / 0.3 : 1.0).clamp(0.0, 1.0);
      final tp = TextPainter(
        text: TextSpan(
            text: chip,
            style: TextStyle(fontFamily: 'IBM Plex Mono', fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: a))),
        textDirection: TextDirection.ltr,
      )..layout();
      final rect = Rect.fromCenter(center: Offset(size.width / 2, 118), width: tp.width + 32, height: tp.height + 16);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(20)), Paint()..color = const Color(0xFF0E2A47).withValues(alpha: 0.92 * a));
      tp.paint(canvas, Offset(rect.left + 16, rect.top + 8));
    }
  }

  @override
  bool shouldRepaint(_Overlay old) => old.now != now;
}
