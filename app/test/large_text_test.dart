// Large text on a small phone: with the phone set to 200% text, every screen, both skins,
// on a 320 px phone, lays out without overflowing, and no word breaks in the middle
// ("Newcome-r", "MAYB-E"); a long email or link may. The app draws text at most 130%
// (main.dart, DESIGN.md), so this is the largest it gets. Measured with the app's real fonts
// (the test font's square glyphs are about twice as wide as real type, so they'd flag rows
// that fit). Twice: one factor for all sizes (iPhone, web) and Android's curve, which grows
// small type far more than big type (see android_scaler.dart).
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/ui.dart';
import 'package:public_purse/widgets/marked_text.dart';
import 'package:public_purse/widgets/skin_widgets.dart';

import 'android_scaler.dart';
import 'app_fonts.dart';

/// Lines that end in the middle of a word (or just before its comma or full stop), as
/// "Newcome|r-friendly". Emails and links are single long tokens, so they're let off.
/// Plain text is laid out again as its paragraph was; Ember's marked text (the Pro notice
/// title, the passages) paints its own lines, so those are read from its painter.
List<String> midWordBreaks(RenderObject root) {
  final found = <String>[];
  void visit(RenderObject o) {
    if (o is RenderParagraph && o.hasSize && o.size.width > 0) {
      final tp = TextPainter(
        text: o.text,
        textAlign: o.textAlign,
        textDirection: o.textDirection,
        textScaler: o.textScaler,
        maxLines: o.maxLines,
        locale: o.locale,
        strutStyle: o.strutStyle,
        textWidthBasis: o.textWidthBasis,
        ellipsis: o.overflow == TextOverflow.ellipsis ? '\u2026' : null,
      )..layout(maxWidth: o.constraints.maxWidth);
      found.addAll(_breaks(tp, o.text.toPlainText(includeSemanticsLabels: false)));
      tp.dispose();
    } else if (o is RenderCustomPaint && o.painter is MarkPainter) {
      final tp = (o.painter! as MarkPainter).tp;
      found.addAll(_breaks(tp, tp.plainText));
    }
    o.visitChildren(visit);
  }

  visit(root);
  return found;
}

List<String> _breaks(TextPainter tp, String text) {
  final letter = RegExp(r'[A-Za-z0-9]');
  final found = <String>[];
  final lines = tp.computeLineMetrics();
  for (var i = 0; i < lines.length - 1; i++) {
    final lm = lines[i];
    final end = tp.getLineBoundary(tp.getPositionForOffset(Offset(lm.left + lm.width - 0.5, lm.baseline - 1))).end;
    if (end <= 0 || end >= text.length) continue;
    if (!((letter.hasMatch(text[end - 1]) && letter.hasMatch(text[end])) || ',.;:!?)'.contains(text[end]))) continue;
    final token = RegExp(r'\S+').allMatches(text).firstWhere((m) => m.start < end && end < m.end || m.end == end, orElse: () => RegExp('x').firstMatch('x')!).group(0)!;
    if (token.contains('@') || token.contains('://')) continue;
    found.add('${text.substring((end - 12).clamp(0, end), end)}|${text.substring(end, (end + 12).clamp(end, text.length))}');
  }
  return found;
}

void main() {
  setUpAll(loadAppFonts);
  const screens = [
    {'screen': 'setup'},
    {'screen': 'explore'},
    {'screen': 'browse'},
    {'screen': 'category', 'view': 'best'},
    {'screen': 'category', 'view': 'near'},
    {'screen': 'category', 'view': 'due'},
    {'screen': 'category', 'view': 'us'},
    {'screen': 'notice', 'id': 'demo-01'},
    {'screen': 'brief', 'id': 'demo-01'},
    {'screen': 'ask', 'id': 'demo-01'},
    {'screen': 'where'},
    {'screen': 'search', 'q': 'cleaning near austin, no clearance'},
    {'screen': 'saved', 'save': 'demo-01,demo-05'},
    {'screen': 'settings'},
  ];
  for (final android in [false, true]) {
    for (final skin in ['pro', 'fun']) {
      for (final sc in screens) {
        final link = {...sc, 'skin': skin, 'data': 'demo'};
        testWidgets('$skin phone at 200% text${android ? ' (Android)' : ''} on 320 px: ${sc.values.join(' ')}', (tester) async {
          tester.view.physicalSize = const Size(320 * 3, 2400 * 3);
          tester.view.devicePixelRatio = 3;
          if (!android) tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
          s.loadMemoryNow();
          DebugLink(params: link).applyTo(s);
          await tester.runAsync(s.init);
          DebugLink(params: link).applyAfterLoad(s);
          final app = PublicPurseApp(state: s, link: DebugLink(params: link));
          // The app reads the platform's scaler through the MediaQuery above it; keep the rest.
          await tester.pumpWidget(
            android ? Builder(builder: (c) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const AndroidLikeScaler()), child: app)) : app,
          );
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
          final e = tester.takeException();
          if (e != null) {
            final where = e is FlutterError ? e.diagnostics.map((d) => d.toString()).where((l) => l.contains('lib/')).take(3).join(' | ') : '';
            fail('$e $where');
          }
          expect(midWordBreaks(tester.binding.renderViews.first), isEmpty, reason: 'words broken mid-word');
        });
      }
    }
  }

  // "Large text" means body text is over 115%, whatever the curve: Android at 200% grows
  // 14 pt to 26 but leaves 100 pt alone, and that must still count.
  for (final (scaler, large) in [
    (TextScaler.noScaling, false),
    (const TextScaler.linear(1.15), false),
    (const TextScaler.linear(1.3), true),
    (const TextScaler.linear(2), true),
    (const AndroidLikeScaler(), true),
  ]) {
    testWidgets('largeText with $scaler is $large', (tester) async {
      bool? seen;
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData(textScaler: scaler),
        child: Builder(builder: (c) {
          seen = largeText(c);
          return const SizedBox();
        }),
      ));
      expect(seen, large);
    });
  }

  // Fun Explore shows a streak pill instead of the alerts button from a 2-day streak.
  for (final scale in [1.0, 2.0]) {
    testWidgets('fun explore with a streak, ${scale}x text on 320 px', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 2400 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const link = {'screen': 'explore', 'skin': 'fun', 'data': 'demo'};
      final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
      s.loadMemoryNow();
      DebugLink(params: link).applyTo(s);
      await tester.runAsync(s.init);
      s.openedDays = [DateTime(2026, 11, 24), DateTime(2026, 11, 25)];
      await tester.pumpWidget(PublicPurseApp(state: s, link: const DebugLink(params: link)));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(s.streak, 2);
      expect(find.text('2-day streak'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (scale > 1) expect(midWordBreaks(tester.binding.renderViews.first), isEmpty);
    });
  }
}
