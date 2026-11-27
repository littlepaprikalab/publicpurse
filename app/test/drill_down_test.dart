// Every number you can tap opens a list of exactly that many notices: week bars,
// state bars and tiles, and "See all" after each short list (which continues it).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/screens/category_screen.dart';
import 'package:public_purse/screens/explore_screen.dart';
import 'package:public_purse/services/insights.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/state/app_scope.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/theme/skin.dart';
import 'package:public_purse/ui.dart';
import 'package:public_purse/widgets/charts.dart';
import 'package:public_purse/widgets/notice_tiles.dart';

AppState _blank() {
  final s = AppState(
    store: LocalStore(MemoryKeyValue()),
    persist: false,
    clock: () => DateTime(2026, 11, 25, 9),
    httpClient: MockClient((_) async => http.Response(jsonEncode(_allStatesFile), 200)),
  );
  s.loadMemoryNow();
  s.profile = Profile.example.copyWith(setupDone: true);
  return s;
}

Future<AppState> _demo() async {
  final s = _blank()..source = DataSource.demo;
  await s.init();
  return s;
}

/// A tiny all-states file: every state's notices are in it.
final _allStatesFile = {
  'data_date': '2026-11-25',
  'edition': {'state': '', 'name': 'All states'},
  'national': {'total': 3, 'place_stated': 3},
  'categories': [
    {'name': 'Custodial', 'group': 'Building services', 'open': 3, 'national': 3, 'states': {'TX': 2, 'OK': 1}},
  ],
  'notices': [
    {'id': 'a', 'title': 'A', 'summary': 'A', 'category': 'Custodial', 'city': 'Austin', 'state': 'TX', 'due': '2026-12-20'},
    {'id': 'b', 'title': 'B', 'summary': 'B', 'category': 'Custodial', 'city': 'Austin', 'state': 'TX', 'due': '2026-12-22'},
    {'id': 'c', 'title': 'C', 'summary': 'C', 'category': 'Custodial', 'city': 'Tulsa', 'state': 'OK', 'place_note': 'office', 'due': '2026-12-10'},
  ],
};

Future<AppState> _allStates() async {
  final s = _blank()
    ..source = DataSource.url
    ..dataUrl = 'https://example.test/notices.json';
  await s.init();
  return s;
}

Future<void> _open(WidgetTester tester, AppState s, Widget screen, {Skin skin = Skin.pro}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(skin), home: screen)));
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Scrolls [f] into view, then taps it.
Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await _settle(tester);
}

NoticeListScreen _list(WidgetTester tester) => tester.widget<NoticeListScreen>(find.byType(NoticeListScreen));

/// Taps the "See all N …" link and checks the list holds N notices and starts with [shortIds].
Future<void> _seeAll(WidgetTester tester, List<String> shortIds) async {
  final see = find.byType(SeeAll);
  expect(see, findsOneWidget);
  final n = int.parse(RegExp(r'\d+').firstMatch(tester.widget<SeeAll>(see).label)!.group(0)!);
  await _tap(tester, see);
  expect(_list(tester).notices, hasLength(n));
  expect(_list(tester).notices.take(shortIds.length).map((x) => x.id), shortIds, reason: 'See all continues the short list');
}

void main() {
  test('a state\'s count is the notices the data holds for it', () {
    Notice n(String id, String st) => Notice.fromJson({'id': id, 'title': id, 'category': 'Custodial', 'state': st});
    final open = [n('a', 'TX'), n('b', 'TX'), n('c', 'OK'), n('d', 'GU')];
    final file = {'TX': 5, 'OK': 9, 'CA': 3};
    final all = Snapshot(notices: open, allStates: true);
    expect(stateCounts(file, open, all), {'TX': 2, 'OK': 1}, reason: 'all states: counted from the notices (Guam has no tile)');
    final tx = Snapshot(notices: open, editionState: 'TX');
    expect(stateCounts(file, open, tx), {'OK': 9, 'CA': 3, 'TX': 2}, reason: 'a state edition lists only its own state');
    expect((listsState(tx, 'TX'), listsState(tx, 'CA'), listsState(all, 'CA')), (true, false, true));
  });

  testWidgets('the sweet spot\'s full list starts with the top 3 and matches the badge', (tester) async {
    final s = (await tester.runAsync(_demo))!;
    final open = openNotices(s.notices.where((n) => n.category == 'Custodial'), s.today);
    final spot = sweetSpot(open, s.profile, s.today);
    expect(spot.ranked.take(3).map((n) => n.id), spot.top3.map((n) => n.id));
    expect(spot.ranked, hasLength(spot.inSpot));
  });

  for (final skin in Skin.values) {
    testWidgets('${skin.name}: a week bar opens exactly that week\'s notices', (tester) async {
      final s = (await tester.runAsync(_demo))!;
      await _open(tester, s, const CategoryScreen(category: 'Custodial', initial: CategoryView.due), skin: skin);
      final bins = weekBins(openNotices(s.notices.where((n) => n.category == 'Custodial'), s.today), s.today);
      expect(bins[1].count, greaterThan(0));
      final h = tester.ensureSemantics();
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Due next week: \d+ notices?\. Opens the list\.$')));
      await _settle(tester);
      expect(_list(tester).title, 'Due next week');
      expect(_list(tester).notices.map((n) => n.id), bins[1].notices.map((n) => n.id));
      h.dispose();
    });
  }

  testWidgets('Across US (demo): the home state opens its list; other states say they\'re counts only', (tester) async {
    final s = (await tester.runAsync(_demo))!;
    await _open(tester, s, const CategoryScreen(category: 'Custodial', initial: CategoryView.us));
    final want = openNotices(s.notices.where((n) => n.category == 'Custodial' && n.state == 'TX'), s.today).length;
    final h = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Texas: $want. Opens the list.'), findsOneWidget, reason: 'the home state shows even outside the top 5');

    await _tap(tester, find.bySemanticsLabel(RegExp(r'^California: [\d,]+\. Count only')));
    expect(find.byType(NoticeListScreen), findsNothing);
    expect(find.textContaining('The demo lists Texas notices only'), findsOneWidget);

    await _tap(tester, find.descendant(of: find.byType(TileMap), matching: find.text('TX')));
    expect(_list(tester).title, 'Custodial in Texas');
    expect(find.textContaining('The demo lists Texas notices only'), findsNothing, reason: 'the note doesn\'t follow you to the list');
    expect(_list(tester).notices, hasLength(want));
    h.dispose();
  });

  testWidgets('Across US (all states): any state opens its list, office places noted', (tester) async {
    final s = (await tester.runAsync(_allStates))!;
    await _open(tester, s, const CategoryScreen(category: 'Custodial', initial: CategoryView.us));
    final h = tester.ensureSemantics();
    await _tap(tester, find.bySemanticsLabel('Oklahoma: 1. Opens the list.'));
    expect(_list(tester).notices.map((n) => n.id), ['c']);
    expect(_list(tester).note, contains('1 notice names no place of work, so it\'s listed by the contracting office\'s state'));
    h.dispose();
  });

  // "See all" continues the short list above it, in the same order.
  testWidgets('See all: best bets', (tester) async {
    final s = (await tester.runAsync(_demo))!;
    await _open(tester, s, const CategoryScreen(category: 'Custodial', initial: CategoryView.best));
    await _seeAll(tester, tester.widgetList<PickRow>(find.byType(PickRow)).map((r) => r.notice.id).toList());
  });

  testWidgets('See all: due when', (tester) async {
    final s = (await tester.runAsync(_demo))!;
    await _open(tester, s, const CategoryScreen(category: 'Custodial', initial: CategoryView.due));
    await _seeAll(tester, tester.widgetList<NoticeRow>(find.byType(NoticeRow)).map((r) => r.notice.id).toList());
  });

  testWidgets('See all: near you', (tester) async {
    final s = (await tester.runAsync(_demo))!;
    await _open(tester, s, const CategoryScreen(category: 'Custodial', initial: CategoryView.near));
    await _seeAll(tester, tester.widgetList<NoticeRow>(find.byType(NoticeRow)).map((r) => r.notice.id).toList());
  });

  for (final skin in Skin.values) {
    testWidgets('${skin.name}: a distance band opens exactly its notices, closest first', (tester) async {
      final s = (await tester.runAsync(_demo))!;
      await _open(tester, s, const CategoryScreen(category: 'Custodial', initial: CategoryView.near), skin: skin);
      final h = tester.ensureSemantics();
      final band = find.bySemanticsLabel(RegExp(r'^Under \d+ mi: \d+\. .*Opens the list\.$'));
      final count = int.parse(RegExp(r': (\d+)\.').firstMatch(tester.getSemantics(band).label)!.group(1)!);
      await _tap(tester, band);
      expect(_list(tester).notices, hasLength(count));
      final miles = [for (final n in _list(tester).notices) distanceTo(n, s.profile)!];
      expect(miles, [...miles]..sort());
      expect(miles.every((d) => d >= 5), isTrue, reason: 'the "in your city" band holds the ones under 5 mi');
      h.dispose();
    });
  }

  testWidgets('Near you: notices that name no place of work open as a list too', (tester) async {
    final s = (await tester.runAsync(_allStates))!;
    await _open(tester, s, const CategoryScreen(category: 'Custodial', initial: CategoryView.near));
    expect(find.textContaining('3 notices name no place of work'), findsOneWidget);
    await _tap(tester, find.text('See them'));
    expect(_list(tester).title, 'No place of work');
    expect(_list(tester).notices, hasLength(3));
  });
}
