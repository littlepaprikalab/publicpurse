// The real snapshot (assets/notices.json) is harder on layouts than the demo set: places
// like "Mechanicsburg, PA", sizes like "30,461-31,984 sq ft", agencies in capitals
// ("TELECOMMUNICATIONS DIVISION"), titles with "Telecommunications" in them, counts in the
// thousands. Each screen, in both skins, lays out without an error and without breaking
// a word in the middle: on a 320 px phone at normal text and with the phone set to 200%
// (the app draws text at most 130%), and on a 390 px phone at normal text. The notices
// and categories are picked from the data (longest words, longest name, most notices), so
// the test keeps working when the pipeline refreshes the file.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/ui.dart';

import 'app_fonts.dart';
import 'large_text_test.dart' show midWordBreaks;

int _longestWord(String s) => s.split(RegExp(r'\s+')).fold(0, (m, w) => math.max(m, w.length));

/// The notice whose [field] has the longest word (capitals count wider), and isn't in [not].
Notice _widest(List<Notice> all, String Function(Notice) field, Set<String> not) {
  double score(Notice n) {
    final f = field(n);
    return _longestWord(f) * (f == f.toUpperCase() ? 1.3 : 1.0);
  }

  return all.where((n) => !not.contains(n.id)).reduce((a, b) => score(b) > score(a) ? b : a);
}

void main() {
  setUpAll(loadAppFonts);
  final snap = parseSnapshot(File('assets/notices.json').readAsStringSync());
  final notices = snap.notices;
  final picked = <String>{};
  final glance = _widest(notices, (n) => '${n.place} ${n.scale} ${n.city}', picked);
  picked.add(glance.id);
  final agency = _widest(notices, (n) => n.agency, picked);
  picked.add(agency.id);
  final titles = <Notice>[];
  for (var i = 0; i < 3; i++) {
    titles.add(_widest(notices, (n) => n.summary, picked));
    picked.add(titles.last.id);
  }
  final longName = snap.categories.reduce((a, b) => b.name.length > a.name.length ? b : a).name;
  final longWord = snap.categories.reduce((a, b) => _longestWord(b.name) > _longestWord(a.name) ? b : a).name;
  final biggest = snap.categories.reduce((a, b) => b.open > a.open ? b : a).name;
  final screens = <Map<String, String>>[
    {'screen': 'explore'},
    {'screen': 'browse'},
    {'screen': 'category', 'cat': longName, 'view': 'us'},
    {'screen': 'category', 'cat': biggest, 'view': 'best'},
    {'screen': 'category', 'cat': longWord, 'view': 'near'},
    {'screen': 'category', 'cat': biggest, 'view': 'due'},
    {'screen': 'notice', 'id': glance.id},
    {'screen': 'notice', 'id': agency.id},
    {'screen': 'saved', 'save': [...titles, glance, agency].map((n) => n.id).join(',')},
  ];
  // One test per text size, loading the real file once: the test binding keeps every
  // finished widget test's app alive, and each copy of the national file is ~100 MB.
  // The app itself frees an old snapshot on reload, and a closed screen.
  for (final (width, scale) in [(320.0, 1.0), (320.0, 2.0), (390.0, 1.0)]) {
    testWidgets('phone at ${(scale * 100).round()}% text on $width px, real data: ${screens.length} screens in both skins', (tester) async {
      tester.view.physicalSize = Size(width * 3, 2400 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
      s.loadMemoryNow();
      DebugLink(params: {...screens.first, 'data': 'live'}).applyTo(s);
      await tester.runAsync(s.init);
      expect(s.notices, hasLength(notices.length), reason: 'the real file loaded');
      final problems = <String>[];
      for (final skin in ['pro', 'fun']) {
        for (final sc in screens) {
          final link = DebugLink(params: {...sc, 'skin': skin, 'data': 'live'});
          link.applyTo(s);
          link.applyAfterLoad(s);
          await tester.pumpWidget(PublicPurseApp(key: UniqueKey(), state: s, link: link));
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
          final where = '$skin ${sc.values.join(' ')}';
          final e = tester.takeException();
          if (e != null) problems.add('$where: $e');
          final breaks = midWordBreaks(tester.binding.renderViews.first);
          if (breaks.isNotEmpty) problems.add('$where: words broken mid-word $breaks');
        }
      }
      expect(problems, isEmpty);
    });
  }
}
