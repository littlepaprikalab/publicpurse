// The seam between backend/pipeline.py (and make_demo.py) and the app:
// every bundled data file must load, and every quote must pass the app's own check.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/services/quote_check.dart';

void main() {
  for (final file in ['assets/notices.json', 'assets/sample_notices.json']) {
    group(file, () {
      final raw = File(file).readAsStringSync();
      final snap = parseSnapshot(raw);
      final rows = (jsonDecode(raw) as Map)['notices'] as List;

      test('every row loads, with a unique id', () {
        expect(snap.notices, hasLength(rows.length));
        expect(snap.notices.map((n) => n.id).toSet(), hasLength(rows.length));
        expect(snap.dataDate, isNotNull);
        // A state edition (the demo set: Texas) or an all-states one (the real snapshot can be either).
        if (file.contains('sample')) expect(snap.editionState, 'TX');
        if (snap.allStates) expect(snap.hasNational, isTrue, reason: 'an all-states file carries nationwide counts');
      });

      test('every quote is in its own description', () {
        for (final n in snap.notices) {
          for (final e in n.evidence) {
            expect(quoteFound(e.quote, n.description), isTrue, reason: '${n.id} ${e.field}: ${e.quote}');
          }
        }
      });

      test('category counts match the notices, and every notice has a category row', () {
        final counts = <String, int>{};
        for (final n in snap.notices) {
          counts[n.category] = (counts[n.category] ?? 0) + 1;
        }
        for (final entry in counts.entries) {
          expect(snap.category(entry.key)?.open, entry.value, reason: entry.key);
        }
        for (final c in snap.categories) {
          expect(c.oneLiner, isNot(matches(RegExp(r'\d'))), reason: 'one-liners carry no numbers: ${c.name}');
          if (snap.allStates) {
            // Every notice is in the edition, so the nationwide count is the edition count.
            if (c.national != null) expect(c.national, c.open, reason: 'national = edition count: ${c.name}');
          } else if (c.states.isNotEmpty) {
            expect(c.states[snap.editionState] ?? 0, c.open, reason: 'home tile = edition count: ${c.name}');
          }
        }
      });

      test('places are real coordinates (states and territories: Guam is at 13 N, 145 E)', () {
        for (final n in snap.notices.where((n) => n.hasPlace)) {
          expect(n.lat!, inInclusiveRange(-15, 72), reason: n.id);
          expect(n.lon! <= -60 || (n.lon! >= 140 && n.lon! <= 150), isTrue, reason: '${n.id} ${n.lon}');
        }
      });
    });
  }

  test('an older file with only a notices list still loads', () {
    final snap = parseSnapshot('[{"id": "a", "title": "T", "category": "Custodial"}, {"id": "a"}, {"title": "no id"}, 7]');
    expect(snap.notices.map((n) => n.id), ['a']);
    expect(snap.categories.single.open, 1);
  });
}
