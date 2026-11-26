// Setup finds a business's city anywhere in the US, offline. A city counts only
// with its state; a name alone (even one only one state has) asks for it.
import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/screens/setup_screen.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/services/places.dart';
import 'package:public_purse/state/app_scope.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/theme/skin.dart';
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
  testWidgets('a city is placed only with its state; a name alone asks for it', (tester) async {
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

    // Strict: a city alone is never filled in, even in the data's own state or when it's the only one.
    Future<void> type(String text) async {
      await tester.enterText(city, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 300));
    }

    await type('San Antonio');
    expect(find.textContaining('"San Antonio" is in 4 states'), findsOneWidget);
    await type('Kalamazoo');
    expect(find.textContaining('"Kalamazoo" needs its state: pick "Kalamazoo, MI"'), findsOneWidget);
    await type('San Antonio TX');
    expect(find.text('San Antonio, TX'), findsOneWidget, reason: 'typed with its state: placed, and shown as City, ST');
    expect(find.textContaining('needs its state'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Finish saves a typed city with its state, and stays put when it still needs one', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(_state))!;
    await tester.pumpWidget(PublicPurseApp(state: s, link: const DebugLink(params: {'screen': 'setup', 'skin': 'pro', 'data': 'demo'})));
    await tester.pump(const Duration(milliseconds: 300));
    final city = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST');
    final before = s.profile.city;

    Future<void> finish() async {
      await tester.tap(find.text('Show my opportunities'));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    // Typed without its state, then Finish: nothing saved, the note says what's needed.
    await tester.enterText(city, 'Austin');
    await finish();
    expect(find.textContaining('"Austin" is in'), findsOneWidget);
    expect(s.profile.city, before);
    expect(s.profile.setupDone, isFalse, reason: 'still on Set up');

    // Typed with its state but never submitted, then Finish: the city is saved, not dropped.
    await tester.enterText(city, 'Austin, TX');
    await finish();
    expect((s.profile.city, s.profile.state, s.profile.hasPlace, s.profile.setupDone), ('Austin', 'TX', true, true));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a city the list doesn\'t have never saves: Finish stays, and says what to do', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(_state))!;
    await tester.pumpWidget(PublicPurseApp(state: s, link: const DebugLink(params: {'screen': 'setup', 'skin': 'pro', 'data': 'demo'})));
    await tester.pump(const Duration(milliseconds: 300));
    final city = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST');

    Future<void> finish() async {
      await tester.tap(find.text('Show my opportunities'));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await tester.enterText(city, 'Smallville, KS');
    await finish();
    await finish(); // a second tap doesn't get around it
    expect(find.textContaining('We couldn\'t find "Smallville, KS". Check the spelling, or pick the nearest town from the list'), findsOneWidget);
    expect(find.textContaining('or leave the city blank'), findsOneWidget);
    expect(s.profile.setupDone, isFalse, reason: 'still on Set up');

    // Leaving the city blank is always allowed.
    await tester.enterText(city, '');
    await finish();
    expect(s.profile.setupDone, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an older profile whose city was never placed: Save (edit mode) says why, and a blank city saves', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(_state))!;
    // Saved by a version that let a city through without its state.
    s.profile = const Profile(city: 'Dayton', lines: {'Custodial'}, setupDone: true);
    await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(Skin.fun), home: const SetupScreen(editing: true))));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Dayton'), findsOneWidget, reason: 'the old city is shown as it was saved');

    Future<void> save() async {
      await tester.tap(find.text('Save'));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await save();
    expect(find.textContaining('"Dayton" is in 18 states'), findsOneWidget);
    expect(s.profile.city, 'Dayton', reason: 'nothing saved yet');

    final city = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST');
    await tester.enterText(city, '');
    await save();
    expect((s.profile.city, s.profile.hasPlace), ('', false), reason: 'a blank city always saves');
    expect(tester.takeException(), isNull);
  });

  testWidgets('if the city list failed to load, Finish still saves (nothing to check against)', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(_state))!;
    s.places = Places.empty; // as after a failed load
    await tester.pumpWidget(PublicPurseApp(state: s, link: const DebugLink(params: {'screen': 'setup', 'skin': 'pro', 'data': 'demo'})));
    await tester.pump(const Duration(milliseconds: 300));
    final city = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST');
    await tester.enterText(city, 'Dayton, OH');
    await tester.tap(find.text('Show my opportunities'));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect((s.profile.city, s.profile.state, s.profile.hasPlace, s.profile.setupDone), ('Dayton', 'OH', false, true),
        reason: 'saved as typed; it is placed once the list loads');
    expect(tester.takeException(), isNull);
  });
}
