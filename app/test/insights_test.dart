import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:public_purse/models/memory.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/services/alerts.dart';
import 'package:public_purse/services/insights.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/services/places.dart';

Notice n(String id, {String cat = 'Custodial', int? days, int score = 4, bool clearance = false, String setAside = '', double? lat, double? lon, String type = 'Solicitation', DateTime? posted, bool amended = false, DateTime? first}) {
  final today = DateTime(2026, 11, 25);
  return Notice(
    id: id,
    title: id,
    summary: 'Notice $id',
    category: cat,
    due: days == null ? null : today.add(Duration(days: days)),
    newcomerFriendly: score,
    needsClearance: clearance,
    setAside: setAside,
    lat: lat ?? 29.46,
    lon: lon ?? -98.52,
    noticeType: type,
    posted: posted,
    firstPosted: first ?? posted,
    amended: amended,
  );
}

void main() {
  final today = DateTime(2026, 11, 25);
  const maria = Profile.example;

  group('set-asides', () {
    test('who can bid', () {
      expect(canBid('', {}), isTrue);
      expect(canBid('No Set aside used', {}), isTrue);
      expect(canBid('Women-owned small business (WOSB)', {Cert.smallBusiness, Cert.wosb}), isTrue);
      expect(canBid('Women-owned small business (WOSB)', {Cert.smallBusiness}), isFalse);
      expect(canBid('Service-Disabled Veteran-Owned Small Business (SDVOSB) Set-Aside (FAR 19.14)', {Cert.smallBusiness, Cert.vosb}), isFalse);
      expect(canBid('Veteran-owned small business', {Cert.sdvosb}), isTrue, reason: 'SDVOSB firms qualify for VOSB set-asides');
      expect(canBid('Small Business Set Aside - Total', {Cert.wosb}), isTrue, reason: 'socioeconomic certs imply small business');
      expect(canBid('8(a) Set-Aside (FAR 19.8)', {Cert.smallBusiness}), isFalse);
      expect(canBid('Indian Economic Enterprise (ISBEE) Set-Aside', {Cert.smallBusiness, Cert.wosb}), isFalse);
    });
  });

  group('good fits', () {
    test('every rule must hold', () {
      final list = [
        n('ok', days: 20),
        n('other-line', cat: 'Grounds', days: 20),
        n('far', days: 20, lat: 32.78, lon: -96.8), // Dallas, ~250 mi
        n('too-soon', days: 3),
        n('closed', days: -1),
        n('no-deadline'),
        n('set-aside-not-held', days: 20, setAside: '8(a) Set-Aside'),
      ];
      expect(goodFits(list, maria, today).map((x) => x.id), unorderedEquals(['ok', 'no-deadline']));
    });

    test('easiest first, then closer, then more time', () {
      final list = [n('a', days: 30, score: 3), n('b', days: 10, score: 5), n('c', days: 30, score: 5)];
      expect(goodFits(list, maria, today).map((x) => x.id), ['c', 'b', 'a']);
    });

    test('the one change that helps most', () {
      final list = [n('grounds1', cat: 'Grounds', days: 20), n('grounds2', cat: 'Grounds', days: 20), n('far', days: 20, lat: 30.27, lon: -97.74)];
      // Austin is ~74 mi: one more within 100 mi; two Grounds notices fit if added.
      expect(bestChange(list, maria, today)!.$1, 'Add Grounds: 2 open');
    });
  });

  group('sweet spot and bins', () {
    test('top 3 are in the spot, bid-able, easiest first', () {
      final list = [
        n('in1', days: 20, score: 5),
        n('in2', days: 40, score: 4),
        n('too-soon', days: 10, score: 5),
        n('hard', days: 30, score: 2),
        n('held', days: 25, score: 5, setAside: 'HUBZone'),
        n('clear', days: 30, score: 5, clearance: true),
      ];
      final s = sweetSpot(list, maria, today);
      expect(s.inSpot, 3); // in1, in2, held (clearance is never in the spot)
      expect(s.top3.map((x) => x.id), ['in1', 'in2']);
      expect(s.points.firstWhere((p) => p.notice.id == 'in2').days, 40);
    });

    test('week bins', () {
      final bins = weekBins([n('a', days: 0), n('b', days: 6), n('c', days: 7), n('d', days: 40), n('e')], today);
      expect(bins.map((b) => b.count), [2, 1, 0, 0, 0, 1]);
      expect(bins.first.tooSoon, isTrue);
    });

    test('map bins: fixed for big counts, scaled for small ones', () {
      expect(mapThresholds(120), [10, 25, 50, 80]);
      expect(mapBin(9, mapThresholds(120)), 0);
      expect(mapBin(80, mapThresholds(120)), 4);
      final small = mapThresholds(12);
      expect(small, [3, 6, 9, 12]);
      expect(mapLegend(small), ['under 3', '3–5', '6–8', '9–11', '12+']);
    });

    test('size buckets read what the notice states', () {
      expect(sizeBucket(const Notice(id: 'x', title: '', summary: '', category: '', scale: '8,000 sq ft, 1 site')), 0);
      expect(sizeBucket(const Notice(id: 'x', title: '', summary: '', category: '', scale: '42,000 sq ft')), 1);
      expect(sizeBucket(const Notice(id: 'x', title: '', summary: '', category: '', valueUsd: 2e6)), 2);
    });

    test('day math is in calendar days', () {
      expect(daysBetween(DateTime(2026, 3, 7), DateTime(2026, 3, 9)), 2); // spans the US spring change
      expect(daysBetween(DateTime(2026, 10, 31, 23, 59), DateTime(2026, 11, 2, 0, 1)), 2);
      expect(addDays(DateTime(2026, 3, 8), -1), DateTime(2026, 3, 7));
    });

    test('streak counts days in a row', () {
      expect(streak([DateTime(2026, 11, 23), DateTime(2026, 11, 24), DateTime(2026, 11, 25)], today), 3);
      expect(streak([DateTime(2026, 11, 22), DateTime(2026, 11, 25)], today), 1);
    });
  });

  group('alerts', () {
    final p = maria;
    Snapshot snap(List<Notice> l, DateTime date) => Snapshot(notices: l, dataDate: date);

    test('first look: amended in the last day, in your lines', () {
      final now = snap([
        n('amended', days: 20, posted: DateTime(2026, 11, 24), amended: true, first: DateTime(2026, 11, 1)),
        n('old-amend', days: 20, posted: DateTime(2026, 11, 10), amended: true, first: DateTime(2026, 11, 1)),
        n('other-line', cat: 'Grounds', days: 20, posted: DateTime(2026, 11, 24), amended: true),
      ], today);
      final a = diffSnapshots(now: now, seen: null, profile: p, savedIds: {}, today: today, source: 'demo');
      expect(a.map((x) => '${x.kind.name}:${x.id}'), ['amended:amended']);
    });

    test('next snapshot: later version = amended, with the due date change; new good fit = new match', () {
      final before = snap([n('a', days: 20, posted: DateTime(2026, 11, 20))], today);
      final seen = remember(before, today, 'live');
      final later = today.add(const Duration(days: 1));
      final now = snap([
        n('a', days: 25, posted: DateTime(2026, 11, 25)),
        n('fresh', days: 20, posted: DateTime(2026, 11, 26)),
      ], later);
      final a = diffSnapshots(now: now, seen: seen, profile: p, savedIds: {}, today: later, source: 'live');
      expect(a.map((x) => '${x.kind.name}:${x.id}'), ['amended:a', 'newMatch:fresh']);
      expect(a.first.detail, 'Due date moved to Dec 20');
      // Same data again: nothing new.
      expect(diffSnapshots(now: now, seen: remember(now, later, 'live'), profile: p, savedIds: {}, today: later, source: 'live'), isEmpty);
    });

    test('merging keeps unread first and drops duplicates', () {
      final x = AlertItem(kind: AlertKind.amended, id: 'a', summary: 's', dataDate: today);
      final merged = mergeAlerts([x.markRead()], [x, AlertItem(kind: AlertKind.newMatch, id: 'b', summary: 's', dataDate: today)]);
      expect(merged.map((a) => '${a.id}:${a.read}'), ['b:false', 'a:true']);
    });
  });

  group('storage heals itself', () {
    test('a value that will not decode is removed and the default used', () async {
      final kv = MemoryKeyValue({'profile': '{"half": ', 'saved': '[1, 2, {"id": "ok", "saved_at": "2026-11-25"}]'});
      final store = LocalStore(kv);
      expect(store.read('profile', (j) => Profile.fromJson(asMap(j)), Profile.example).business, Profile.example.business);
      expect(kv.data.containsKey('profile'), isFalse);
      final saved = store.read('saved', (j) => asList(j).map(SavedItem.fromJson).whereType<SavedItem>().toList(), <SavedItem>[]);
      expect(saved.map((s) => s.id), ['ok'], reason: 'bad rows are skipped, good ones kept');
    });

    test('a profile with odd fields falls back per field', () {
      final p = Profile.fromJson({'radius_mi': 'far', 'certs': ['wosb', 'not-a-cert'], 'lines': 'Custodial'});
      expect(p.radiusMi, 50);
      expect(p.certs, {Cert.wosb});
      expect(p.lines, isEmpty);
    });
  });

  test('places: any U.S. city is found offline, case and "St." forgiven', () {
    final places = Places.parse(File('assets/places.json').readAsStringSync());
    expect(places.lookup('san antonio, tx'), isNotNull);
    expect(places.lookup('Dayton, OH'), isNotNull);
    expect(places.lookup('st. louis, mo')!.$1, 'St. Louis|MO');
    expect(places.lookup('Nowhere Special, TX'), isNull);
    expect(places.suggest('New Bra'), contains('New Braunfels, TX'));
  });

  test('places: a city with no state uses the data\'s state, else a unique name, else asks', () {
    final places = Places.parse(File('assets/places.json').readAsStringSync());
    expect(places.lookup('San Antonio'), isNull, reason: 'strict: no state, no place');
    expect(places.lookup('Kalamazoo'), isNull, reason: 'even when only one state has the name');
    expect(places.resolve('kalamazoo michigan')!.$1, 'Kalamazoo, MI');
    expect(places.resolve('Dayton OH')!.$1, 'Dayton, OH');
    expect(places.resolve('Texas'), isNull, reason: 'a state alone is not a place');
    expect(places.unplacedNote('Kalamazoo'), contains('pick "Kalamazoo, MI"'));
    expect(places.unplacedNote('Springfield'), contains('is in 22 states'));
    expect(places.statesNamed('Springfield'), greaterThan(20));
    expect(places.suggest('Springfield, I'), ['Springfield, IL']);
    expect(places.suggest('Dayton', prefer: 'OH').first, 'Dayton, OH');
  });
}
