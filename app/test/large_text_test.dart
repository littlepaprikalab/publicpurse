// Large text on a small phone: every screen, both skins, at 200% text on a 320 px
// phone, lays out without overflowing. Measured with the app's real fonts (the test
// font's square glyphs are about twice as wide as real type, so they'd flag rows that fit).
import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/ui.dart';

import 'app_fonts.dart';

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
      });
    }
  }
}
