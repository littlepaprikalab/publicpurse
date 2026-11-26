// Opens every screen in both skins with the demo data and fails on any
// layout or build exception. Quiet: no output unless something breaks.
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
  for (final skin in ['pro', 'fun']) {
    for (final data in ['demo', 'live']) {
      for (final sc in screens) {
        final link = {...sc, 'skin': skin, 'data': data};
        if (data == 'live' && sc['id'] != null) link['id'] = '';
        testWidgets('$skin $data ${sc.values.join(' ')}', (tester) async {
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
        });
      }
    }
  }
}
