// The city + radius control: a place always has its state, the radius filters
// by place of work, and notices that don't say where are counted, not lost.
import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/ui.dart';
import 'package:public_purse/widgets/notice_tiles.dart';
import 'package:public_purse/widgets/where_picker.dart';

Future<AppState> _state(Map<String, String> link) async {
  final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
  s.loadMemoryNow();
  DebugLink(params: link).applyTo(s);
  await s.init();
  DebugLink(params: link).applyAfterLoad(s);
  return s;
}

Future<AppState> _open(WidgetTester tester, Map<String, String> link) async {
  tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final s = (await tester.runAsync(() => _state(link)))!;
  await tester.pumpWidget(PublicPurseApp(state: s, link: DebugLink(params: link)));
  for (var i = 0; i < 6; i++) {
    // The city table loaded in real time (runAsync); let its waiters run.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 300));
  }
  return s;
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    // The picker waits for the city table, which loaded in real time (runAsync).
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  test('distance counts only the place of work', () {
    const austin = Where('Austin, TX', 30.27, -97.74);
    expect(austin.milesTo(const Notice(id: 'a', title: 'a', summary: 'a', category: 'c', lat: 30.27, lon: -97.74))!.round(), 0);
    expect(austin.milesTo(const Notice(id: 'b', title: 'b', summary: 'b', category: 'c', lat: 30.27, lon: -97.74, placeNote: 'office')), isNull);
    expect(austin.milesTo(const Notice(id: 'c', title: 'c', summary: 'c', category: 'c')), isNull);
    expect((austin.city, austin.state), ('Austin', 'TX'));
    expect(whereLabel(austin, 25), 'Within 25 mi of Austin, TX');
    expect(whereLabel(austin, null), 'Any distance from Austin, TX');
  });

  testWidgets('a city in the search words isn\'t used; the where bar sets the place and the radius filters', (tester) async {
    await _open(tester, {'screen': 'search', 'q': 'cleaning near Austin, TX', 'skin': 'pro', 'data': 'demo'});
    expect(find.bySemanticsLabel('Where: Any distance from San Antonio, TX. Change'), findsOneWidget, reason: 'the words never set the place');
    await tester.tap(find.bySemanticsLabel('Where: Any distance from San Antonio, TX. Change'));
    await settle(tester);
    final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST').last;
    await tester.enterText(field, 'Austin, TX');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    await tester.tap(find.text('50 mi'));
    await settle(tester);
    await tester.tap(find.text('Within 50 mi of Austin, TX'));
    await settle(tester);
    expect(find.bySemanticsLabel('Where: Within 50 mi of Austin, TX. Change'), findsOneWidget);
    const austin = Where('Austin, TX', 30.2672, -97.7431);
    final shown = [for (final e in find.byType(NoticeRow).evaluate()) (e.widget as NoticeRow).notice];
    expect(shown, isNotEmpty);
    expect(shown.every((n) => (austin.milesTo(n) ?? 999) <= 50.5), isTrue, reason: 'only work within 50 mi of Austin');

    // Any distance: everything matching, closest first.
    await tester.tap(find.text('Any distance'));
    await settle(tester);
    expect(find.bySemanticsLabel('Where: Any distance from Austin, TX. Change'), findsOneWidget);
    expect(find.textContaining('Closest to Austin, TX first'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the picker takes a city with its state: a shared name asks which one', (tester) async {
    await _open(tester, {'screen': 'search', 'q': 'cleaning', 'skin': 'fun', 'data': 'demo'});
    expect(find.bySemanticsLabel('Where: Any distance from San Antonio, TX. Change'), findsOneWidget, reason: 'starts at the business');
    await tester.tap(find.bySemanticsLabel('Where: Any distance from San Antonio, TX. Change'));
    await settle(tester);

    final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST').last;
    await tester.enterText(field, 'springfield');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.textContaining('"springfield" is in 22 states'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Springfield, IL'));
    await settle(tester);
    await tester.tap(find.text('25 mi'));
    await settle(tester);
    await tester.tap(find.text('Within 25 mi of Springfield, IL'));
    await settle(tester);
    expect(find.bySemanticsLabel('Where: Within 25 mi of Springfield, IL. Change'), findsOneWidget);
    expect(find.textContaining('more beyond 25 mi'), findsOneWidget, reason: 'the Texas notices are counted, not lost');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Near you can look around another city and come back', (tester) async {
    await _open(tester, {'screen': 'category', 'view': 'near', 'cat': 'Custodial', 'skin': 'pro', 'data': 'demo'});
    expect(find.bySemanticsLabel('Around San Antonio, TX. Change'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Around San Antonio, TX. Change'));
    await settle(tester);
    final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST').last;
    await tester.enterText(field, 'Austin, TX');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    await tester.tap(find.text('Within 50 mi of Austin, TX'));
    await settle(tester);
    expect(find.bySemanticsLabel('Around Austin, TX. Change'), findsOneWidget);
    await tester.tap(find.text('Back to San Antonio, TX'));
    await settle(tester);
    expect(find.bySemanticsLabel('Around San Antonio, TX. Change'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final skin in ['pro', 'fun']) {
    testWidgets('Explore ($skin): the area line changes the business\'s area, and good fits follow', (tester) async {
      final s = await _open(tester, {'screen': 'explore', 'skin': skin, 'data': 'demo'});
      final before = s.fits.map((n) => n.id).toSet();
      expect(find.bySemanticsLabel('Within 50 mi of San Antonio, TX. Change'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Within 50 mi of San Antonio, TX. Change'));
      await settle(tester);
      expect(find.textContaining('Saved as your business\'s area'), findsOneWidget);
      final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST').last;
      await tester.enterText(field, 'Austin, TX');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      await tester.tap(find.text('25 mi'));
      await settle(tester);
      await tester.tap(find.text('Within 25 mi of Austin, TX'));
      await settle(tester);
      expect((s.profile.city, s.profile.state, s.profile.radiusMi), ('Austin', 'TX', 25));
      expect(find.bySemanticsLabel('Within 25 mi of Austin, TX. Change'), findsOneWidget);
      expect(s.fits.map((n) => n.id).toSet(), isNot(before), reason: 'good fits are measured from the new area');
      const austin = Where('Austin, TX', 30.2672, -97.7431);
      expect(s.fits.every((n) => (austin.milesTo(n) ?? 999) <= 25.5), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('typing over a picked city can\'t apply the old one', (tester) async {
    await _open(tester, {'screen': 'search', 'q': 'cleaning', 'skin': 'pro', 'data': 'demo'});
    await tester.tap(find.bySemanticsLabel('Where: Any distance from San Antonio, TX. Change'));
    await settle(tester);
    final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST').last;
    await tester.enterText(field, 'Dayton, OH'); // typed, not submitted or picked
    await settle(tester);
    expect(find.text('Use "Dayton, OH"'), findsOneWidget, reason: 'the button offers the typed city, not the old one');
    await tester.tap(find.text('Use "Dayton, OH"'));
    await settle(tester);
    expect(find.bySemanticsLabel('Where: Any distance from Dayton, OH. Change'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the picker never fills in a state: a name alone, even a unique one, asks for it', (tester) async {
    await _open(tester, {'screen': 'search', 'q': 'cleaning', 'skin': 'fun', 'data': 'demo'});
    await tester.tap(find.bySemanticsLabel('Where: Any distance from San Antonio, TX. Change'));
    await settle(tester);
    final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'City, ST').last;
    await tester.enterText(field, 'Kalamazoo');
    await settle(tester);
    await tester.tap(find.text('Use "Kalamazoo"'));
    await settle(tester);
    expect(find.textContaining('"Kalamazoo" needs its state: pick "Kalamazoo, MI"'), findsOneWidget);
    expect(find.bySemanticsLabel('Where: Any distance from San Antonio, TX. Change'), findsOneWidget, reason: 'nothing applied');
    await tester.tap(find.bySemanticsLabel('Kalamazoo, MI'));
    await settle(tester);
    await tester.tap(find.text('Any distance from Kalamazoo, MI'));
    await settle(tester);
    expect(find.bySemanticsLabel('Where: Any distance from Kalamazoo, MI. Change'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
