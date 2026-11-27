// The seam between backend/pipeline.py (and make_demo.py) and the app:
// every bundled data file must load, and every quote must pass the app's own check.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/services/excerpts.dart';
import 'package:public_purse/services/quote_check.dart';

void main() {
  test('the app knows where the pipeline cuts descriptions (DESC_LIMIT)', () {
    final m = RegExp(r'^DESC_LIMIT = (\d+)', multiLine: true).firstMatch(File('../backend/pipeline.py').readAsStringSync());
    expect(int.parse(m!.group(1)!), kDescriptionLimit);
  });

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

      test('"What Ember marked": every mark is on its quote, and passages stay short', () {
        // Every 10th notice of the big file (the whole check takes ~11 s), all of the demo set.
        final step = file.contains('sample') ? 1 : 10;
        for (var i = 0; i < snap.notices.length; i += step) {
          final n = snap.notices[i];
          expect(n.description.length, lessThanOrEqualTo(kDescriptionLimit), reason: '${n.id}: "first N words" relies on the cut');
          for (final e in noticeExcerpts(n.description, n.evidence)) {
            // Only the "…" the passage added at its ends; the notice may use the character itself.
            expect(n.description.contains(e.text.replaceAll(RegExp(r'^…|…$'), '')), isTrue, reason: '${n.id}: the notice\'s own words');
            // The passage on screen stays short: that is the point of the section (no wall of text).
            expect(e.text.length, lessThanOrEqualTo(4 * kExcerptMax), reason: n.id);
            for (final s in e.spans) {
              expect(normalizeForMatch(e.text.substring(s.start, s.end)), normalizeForMatch(s.quote), reason: '${n.id} ${s.field}');
            }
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

      test('a day later, counts, state tiles and lists still agree', () {
        final day = snap.dataDate!.add(const Duration(days: 1));
        final later = snap.recountAsOf(day);
        final open = snap.notices.where((n) => (n.daysLeft(day) ?? 0) >= 0).toList();
        final byCat = <String, int>{};
        final byCatState = <String, Map<String, int>>{};
        for (final n in open) {
          byCat[n.category] = (byCat[n.category] ?? 0) + 1;
          final m = byCatState.putIfAbsent(n.category, () => {});
          m[n.state] = (m[n.state] ?? 0) + 1;
        }
        for (final c in later.categories) {
          expect(c.open, byCat[c.name] ?? 0, reason: 'list count: ${c.name}');
          if (later.allStates) {
            if (c.national != null) expect(c.national, c.open, reason: c.name);
            for (final e in c.states.entries) {
              expect(e.value, byCatState[c.name]?[e.key] ?? 0, reason: '${c.name} in ${e.key}');
            }
          } else if (c.states.isNotEmpty) {
            expect(c.states[later.editionState] ?? 0, c.open, reason: 'home tile: ${c.name}');
          }
        }
        if (later.allStates && later.nationalTotal != null) expect(later.nationalTotal, open.length);
        expect(snap.recountAsOf(snap.dataDate!), same(snap), reason: 'on the data date nothing changes');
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
