// Large text on a small phone: every screen, both skins, at 200% text on a 320 px
// phone, lays out without overflowing, and no word breaks in the middle ("Newcome-r",
// "MAYB-E"); a long email or link may. Measured with the app's real fonts (the test
// font's square glyphs are about twice as wide as real type, so they'd flag rows that fit).
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/state/app_state.dart';

import 'app_fonts.dart';

/// Lines that end in the middle of a word (or just before its comma or full stop), as
/// "Newcome|r-friendly". Emails and links are single long tokens, so they're let off.
List<String> midWordBreaks(RenderObject root) {
  final letter = RegExp(r'[A-Za-z0-9]');
  final found = <String>[];
  void visit(RenderObject o) {
    if (o is RenderParagraph && o.hasSize && o.size.width > 0) {
      final text = o.text.toPlainText(includeSemanticsLabels: false);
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
      tp.dispose();
    }
    o.visitChildren(visit);
  }

  visit(root);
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
  for (final skin in ['pro', 'fun']) {
    for (final sc in screens) {
      final link = {...sc, 'skin': skin, 'data': 'demo'};
      testWidgets('$skin 200% text on 320 px: ${sc.values.join(' ')}', (tester) async {
        tester.view.physicalSize = const Size(320 * 3, 2400 * 3);
        tester.view.devicePixelRatio = 3;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
        s.loadMemoryNow();
        DebugLink(params: link).applyTo(s);
        await tester.runAsync(s.init);
        DebugLink(params: link).applyAfterLoad(s);
        await tester.pumpWidget(PublicPurseApp(state: s, link: DebugLink(params: link)));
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
