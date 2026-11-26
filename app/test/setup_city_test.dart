// Setup finds a business's city anywhere in the US, offline, and asks for the
// state when the name alone is ambiguous.
import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/ui.dart';

Future<AppState> _state() async {
  const link = {'screen': 'setup', 'skin': 'pro', 'data': 'demo'};
  final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
  s.loadMemoryNow();
  const DebugLink(params: link).applyTo(s);
  await s.init();
  return s;
}

void main() {
  testWidgets('a city in any state is placed; an ambiguous name asks for the state', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(_state))!;
    expect(s.places.isEmpty, isFalse);
    await tester.pumpWidget(PublicPurseApp(state: s, link: const DebugLink(params: {'screen': 'setup', 'skin': 'pro', 'data': 'demo'})));
    await tester.pump(const Duration(milliseconds: 300));

    final city = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST');
    expect(city, findsOneWidget);

    await tester.enterText(city, 'Springfield');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    // Setup waits for the city table, which loaded in real time (runAsync).
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('"Springfield" is in 22 states'), findsOneWidget);

    await tester.enterText(city, 'dayton, oh');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    // Setup waits for the city table, which loaded in real time (runAsync).
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('is in'), findsNothing);
    expect(find.text('Dayton, OH'), findsOneWidget, reason: 'the field shows the place it found');

    await tester.enterText(city, 'San Antonio');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    // Setup waits for the city table, which loaded in real time (runAsync).
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('San Antonio, TX'), findsOneWidget, reason: 'the Texas data prefers Texas');
    expect(tester.takeException(), isNull);
  });
}
