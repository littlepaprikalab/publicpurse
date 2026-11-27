// Opens every screen in both skins with the demo data and fails on any
// layout or build exception. Quiet: no output unless something breaks.
// Also the screen-reader basics on every screen, by structure, not by length (a long passage
// of a notice is still one passage): no heading wraps a button (the web build then drops the
// heading), and every heading is a title, not a merged block (those ran 5 to 40 parts).
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/ui.dart';

Future<AppState> _state(Map<String, String> link) async {
  final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
  s.loadMemoryNow();
  DebugLink(params: link).applyTo(s);
  await s.init();
  DebugLink(params: link).applyAfterLoad(s);
  return s;
}

void main() {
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
  // Large text (200%) on a small phone (320 px): every screen lays out without overflowing.
  for (final skin in ['pro', 'fun']) {
    for (final sc in screens) {
      final link = {...sc, 'skin': skin, 'data': 'demo'};
      testWidgets('$skin 200% text on 320 px: ${sc.values.join(' ')}', (tester) async {
        tester.view.physicalSize = const Size(320 * 3, 2400 * 3);
        tester.view.devicePixelRatio = 3;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final state = await tester.runAsync(() => _state(link));
        await tester.pumpWidget(PublicPurseApp(state: state!, link: DebugLink(params: link)));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
        final e = tester.takeException();
        if (e != null) {
          final where = e is FlutterError ? e.diagnostics.map((d) => d.toString()).where((l) => l.contains('lib/')).take(3).join(' | ') : '';
          fail('$e $where');
        }
      });
    }
  }

  for (final skin in ['pro', 'fun']) {
    for (final data in ['demo', 'live']) {
      for (final sc in screens) {
        final link = {...sc, 'skin': skin, 'data': data};
        if (data == 'live' && sc['id'] != null) link['id'] = '';
        testWidgets('$skin $data ${sc.values.join(' ')}', (tester) async {
          final sem = tester.ensureSemantics();
          tester.view.physicalSize = const Size(390 * 3, 844 * 3);
          tester.view.devicePixelRatio = 3;
          addTearDown(tester.view.reset);
          final state = await tester.runAsync(() => _state(link));
          await tester.pumpWidget(PublicPurseApp(state: state!, link: DebugLink(params: link)));
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
          final e = tester.takeException();
          if (e != null) {
            final where = e is FlutterError ? e.diagnostics.map((d) => d.toString()).where((l) => l.contains('lib/')).take(3).join(' | ') : '';
            fail('$e $where');
          }
          expect(find.byType(ErrorWidget), findsNothing);
          bool hasButton(SemanticsNode n) {
            var found = false;
            n.visitChildren((c) {
              final d = c.getSemanticsData();
              found = d.flagsCollection.isButton || d.hasAction(SemanticsAction.tap) || hasButton(c);
              return !found;
            });
            return found;
          }

          void check(SemanticsNode n) {
            final d = n.getSemanticsData();
            if (d.flagsCollection.isHeader) {
              expect(hasButton(n), isFalse, reason: 'a heading wraps a button: "${d.label}"');
              final parts = d.label.split('\n').length;
              if (parts > 4) fail('a heading reads as a block ($parts parts): "${d.label.replaceAll('\n', ' / ')}"');
            }
            n.visitChildren((c) {
              check(c);
              return true;
            });
          }

          check(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
          sem.dispose();
        });
      }
    }
  }
}
