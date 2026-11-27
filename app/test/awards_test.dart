// Past awards: the file's "awards" block loads for any state, falls back to the
// nationwide range, survives a broken block, and the section reads as facts.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/theme/skin.dart';
import 'package:public_purse/ui.dart';
import 'package:public_purse/widgets/past_awards.dart';

Map<String, dynamic> file({Object? awards, Map<String, dynamic>? incumbent}) => {
      'data_date': '2026-11-25',
      'notices': [
        {'id': 'oh-1', 'title': 'Janitorial', 'naics': '561720', 'state': 'OH', 'incumbent': ?incumbent},
        {'id': 'tx-1', 'title': 'Janitorial', 'naics': '561720', 'state': 'TX'},
        {'id': 'ak-1', 'title': 'Mowing', 'naics': '561730', 'state': 'AK'},
      ],
      'awards': ?awards,
    };

final block = {
  'since': '2023-11-26',
  'by_state': {
    '561720|OH': {
      'count': 212,
      'per_year': [48000, 95000, 210000],
      'per_year_n': 80,
      'months_median': 12,
      'recent': [
        {'who': 'BUCKEYE CLEANING AND SUPPLY LLC', 'value': 240000, 'per_year': 80000, 'start': '2026-01-01', 'end': '2028-12-31', 'url': 'https://www.usaspending.gov/award/X'},
        {'who': 'NEW WINNER INC', 'amount': 51000, 'start': '2026-10-01', 'source': 'sam'},
      ],
    },
    '561730|AK': {'count': 2, 'per_year': null, 'per_year_n': 1},
  },
  'national': {
    '561730': {'count': 4100, 'per_year': [20000, 41000, 90000], 'per_year_n': 180, 'months_median': 12},
  },
};

void main() {
  test('each notice gets its own state\'s awards, any state', () {
    final s = parseSnapshot(jsonEncode(file(awards: block)));
    final oh = s.awardsFor(s.notices[0])!;
    expect(oh.here!.count, 212);
    expect(oh.range!.$2, isFalse, reason: 'Ohio has its own range');
    expect(oh.range!.$1.perYear, [48000, 95000, 210000]);
    expect(oh.here!.recent.last.fromSam, isTrue);
    expect(s.awardsFor(s.notices[1]), isNull, reason: 'no Texas awards in this file');
  });

  test('too few in the state for a range: the nationwide one, labeled', () {
    final s = parseSnapshot(jsonEncode(file(awards: block)));
    final ak = s.awardsFor(s.notices[2])!;
    expect(ak.here!.count, 2);
    expect(ak.range!.$2, isTrue);
    expect(ak.range!.$1.perYear![1], 41000);
  });

  test('a broken awards block loses only the awards', () {
    final s = parseSnapshot(jsonEncode(file(awards: {'by_state': 'oops', 'national': [1, 2]})));
    expect(s.notices, hasLength(3));
    expect(s.awardsFor(s.notices[0]), isNull);
    final none = parseSnapshot(jsonEncode(file()));
    expect(none.awards, isNull);
  });

  test('the incumbent comes from the notice row', () {
    final s = parseSnapshot(jsonEncode(file(awards: block, incumbent: {'who': 'BUCKEYE CLEANING AND SUPPLY LLC', 'end': '2027-01-31', 'miles': 3})));
    final inc = s.awardsFor(s.notices[0])!.incumbent!;
    expect((inc.who, inc.end, inc.miles), ('BUCKEYE CLEANING AND SUPPLY LLC', DateTime(2027, 1, 31), 3));
  });

  test('both bundled files carry awards for their notices', () {
    for (final f in ['assets/notices.json', 'assets/sample_notices.json']) {
      final s = parseSnapshot(File(f).readAsStringSync());
      expect(s.awards, isNotNull, reason: f);
      final covered = s.notices.where((n) => n.naics.isNotEmpty && s.awardsFor(n) != null).length;
      expect(covered, greaterThan(s.notices.where((n) => n.naics.isNotEmpty).length ~/ 2), reason: f);
    }
    final demo = parseSnapshot(File('assets/sample_notices.json').readAsStringSync());
    expect(demo.awards!.demo, isTrue);
    expect(demo.awardsFor(demo.notices.firstWhere((n) => n.id == 'demo-01'))!.incumbent, isNotNull);
  });

  test('plain money and names', () {
    expect([moneyShort(850), moneyShort(95400), moneyShort(1250000), moneyShort(12500000)], [r'$850', r'$95K', r'$1.3M', r'$13M']);
    expect(niceName('BUCKEYE CLEANING AND SUPPLY LLC'), 'Buckeye Cleaning and Supply LLC');
    expect(niceName('Already Mixed Case Inc'), 'Already Mixed Case Inc');
    expect(niceName('THE NATIONAL REGISTRY OF EMERGENCY MEDICAL TECHNICIANS INC'), 'The National Registry of Emergency Medical Technicians INC');
  });

  for (final skin in Skin.values) {
    testWidgets('the section in ${skin.name}: counts, range, incumbent, not advice; fits a small phone', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 2400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final s = parseSnapshot(jsonEncode(file(awards: block, incumbent: {'who': 'BUCKEYE CLEANING AND SUPPLY LLC', 'agency': 'General Services Administration', 'end': '2027-01-31', 'miles': 3})));
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(skin),
        home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: PastAwardsSection(view: s.awardsFor(s.notices[0])!))),
      ));
      expect(find.text('212'), findsOneWidget);
      expect(find.textContaining(r'$48K to $210K'), findsOneWidget);
      expect(find.textContaining('Similar work running nearby: Buckeye Cleaning and Supply LLC'), findsOneWidget);
      expect(find.textContaining('3 mi from here'), findsOneWidget);
      expect(find.textContaining('You decide, price and submit.'), findsOneWidget);
      expect(find.textContaining('SAM.gov award notice'), findsWidgets);
      expect(find.bySemanticsLabel(RegExp(r'212 contracts like this in Ohio since Nov 2023')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a state that was never looked up says so instead of "0 awards"', (tester) async {
    final national = {...block['national']! as Map, '561720': {'count': 9000, 'per_year': [30000, 70000, 150000], 'per_year_n': 400}};
    final s = parseSnapshot(jsonEncode(file(awards: {...block, 'national': national})));
    final tx = s.awardsFor(s.notices.firstWhere((n) => n.id == 'tx-1'))!;
    expect(tx.here, isNull, reason: 'Texas has no entry');
    expect(tx.nationwide, isNotNull);
    final h = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Skin.pro),
      home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: PastAwardsSection(view: tx))),
    ));
    expect(find.text("Texas wasn't looked up in this data."), findsOneWidget);
    expect(find.text('0'), findsNothing);
    expect(find.textContaining('No contracts like this'), findsNothing);
    expect(find.textContaining('Too few in Texas'), findsNothing, reason: 'nationwide because Texas has no lookup, not too few');
    expect(find.bySemanticsLabel(RegExp(r"^Texas wasn't looked up in this data\. Nationwide, the middle half ran")), findsOneWidget);
    h.dispose();
  });
}
