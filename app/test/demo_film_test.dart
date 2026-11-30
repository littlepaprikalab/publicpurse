// The demo video's phone scenes, filmed from the real app screens (docs/DEMO_VIDEO.md).
//
//   FILM_OUT=/abs/dir flutter test test/demo_film_test.dart            # every scene
//   FILM_OUT=/abs/dir FILM_SCENES=explore,brief flutter test test/demo_film_test.dart
//
// Skipped unless FILM_OUT is set. The demo scenes use bundled data and saved Ember replies.
// The live scene makes real calls: a real notice, its real SAM.gov attachments and Muse
// Ember with the key in MODEL_API_KEY (read here only, never written or shown). Each
// scene writes FILM_OUT/<scene>.mp4 (780x1688, 30 fps) for tool/video/compose.py.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/services/settings_store.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/ui.dart';

import 'app_fonts.dart';
import 'film/film.dart';

final _out = Platform.environment['FILM_OUT'];
final _only = {for (final s in (Platform.environment['FILM_SCENES'] ?? '').split(',')) if (s.trim().isNotEmpty) s.trim()};
bool _skip(String scene) => _out == null || (_only.isNotEmpty && !_only.contains(scene));

/// The real notice for the live scene: janitorial services in Edinburg, TX (USDA), the open
/// Texas cleaning solicitation nearest the demo business, with its forms as small PDFs.
const kLiveNotice = 's-47dcdeab0b5f';

/// Opens the app on a debug link, the way the web build does, and waits for its data.
Future<(Film, AppState)> _open(WidgetTester tester, String scene, Map<String, String> link, {http.Client? client}) async {
  await tester.runAsync(() async {
    await loadAppFonts();
    await loadIconFont();
  });
  final film = Film(tester, '$_out/$scene.mp4');
  await film.start();
  final l = DebugLink(params: link);
  final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, httpClient: client);
  s.loadMemoryNow();
  l.applyTo(s);
  await tester.pumpWidget(film.stage(PublicPurseApp(state: s, link: l)));
  await tester.runAsync(() => s.init());
  l.applyAfterLoad(s);
  // Off camera: let the pushed screen build and anything it fetches land.
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  return (film, s);
}

Finder _label(String pattern) => find.bySemanticsLabel(RegExp(pattern));
Finder _text(Pattern p) => find.textContaining(p, findRichText: true);

void main() {
  const long = Timeout(Duration(minutes: 30));

  testWidgets('film: browse (real snapshot)', timeout: long, skip: _skip('browse'), (tester) async {
    final (film, _) = await _open(tester, 'browse', {'skin': 'pro', 'screen': 'browse', 'data': 'live'});
    await film.hold(2.5);
    await film.scrollBy(420, 3);
    await film.until(7.5);
    await film.finish();
  });

  testWidgets('film: where (real snapshot)', timeout: long, skip: _skip('where'), (tester) async {
    final (film, _) = await _open(tester, 'where', {'skin': 'pro', 'screen': 'where', 'data': 'live'});
    await film.hold(3);
    await film.scrollBy(260, 2);
    await film.until(7.5);
    await film.finish();
  });

  // 0:48-1:33 in one take: the bulletin, Best bets, then the 42,000 sq ft office (cut at 20 s).
  testWidgets('film: explore → best bets → the notice', timeout: long, skip: _skip('explore'), (tester) async {
    final sem = tester.ensureSemantics();
    final (film, _) = await _open(tester, 'explore', {'skin': 'pro', 'screen': 'explore', 'data': 'demo'});
    await film.hold(4);
    await film.scrollBy(160, 1.5);
    await film.hold(1.2);
    await film.tap(_label(r'^Custodial: '));
    await film.until(19.6);
    await film.tap(_label(r'^Nightly cleaning of a 42,000 sq ft federal office, 17 days left')); // its dot in the sweet spot
    await film.until(23.5);
    await film.scrollTo(_text(RegExp('watch out', caseSensitive: false)), 330); // What Ember marked
    await film.until(33);
    await film.scrollTo(_text('Similar work running nearby'), 250); // Past awards like this
    await film.until(45.5);
    await film.finish();
    sem.dispose();
  });

  testWidgets('film: the bid brief', timeout: long, skip: _skip('brief'), (tester) async {
    final (film, _) = await _open(tester, 'brief', {'skin': 'pro', 'screen': 'brief', 'id': 'demo-01', 'data': 'demo'});
    await film.hold(3.5);
    await film.scrollTo(_text('Five nights weekly'), 300);
    await film.until(9.5);
    await film.scrollTo(_text('Attend mandatory site visit'), 500, secs: 2);
    await film.until(15.5);
    await film.finish();
  });

  // A real Ember reply whose quote the app couldn't find: "Check this".
  testWidgets('film: check this', timeout: long, skip: _skip('checkthis'), (tester) async {
    final (film, _) = await _open(tester, 'checkthis', {'skin': 'pro', 'screen': 'brief', 'id': 'demo-06', 'data': 'demo'});
    await film.hold(2.5);
    await film.scrollTo(_text('Check this: quote'), 430, secs: 3);
    await film.until(20.5);
    await film.finish();
  });

  // Live: a real notice, its real attachments, real Ember calls and their real cost.
  testWidgets('film: live brief and questions (real Ember)', timeout: long, skip: _skip('live'), (tester) async {
    final key = Platform.environment['MODEL_API_KEY'] ?? '';
    if (key.isEmpty) fail('MODEL_API_KEY is not set');
    HttpOverrides.global = null; // the test binding blocks the network; this scene is real
    final sem = tester.ensureSemantics();
    final client = IOClient(HttpClient());
    final (film, s) = await _open(tester, 'live', {'skin': 'pro', 'screen': 'notice', 'id': kLiveNotice, 'data': 'live'}, client: client);
    await s.saveKeys(Keys(ember: key)); // in memory only: this state never persists
    film.redact.add(find.textContaining('@', findRichText: true)); // the contracting officer's contact
    await film.hold(2.5);
    final calls = s.ledger.length;

    await film.tap(_label(r'^Get bid brief'));
    await film.skipUntil(() => _text('This read cost').evaluate().isNotEmpty, showFirst: 1.5);
    await film.hold(4);
    await film.scrollBy(520, 2.5);
    await film.hold(3);
    await film.scrollTo(_text('This read cost'), 470, secs: 2);
    await film.hold(1.5);

    await film.tap(find.text('Ask Ember').first);
    await film.hold(1.5);
    final afterBrief = s.ledger.length;
    await film.tap(_label(r"^What's the catch\?$"));
    await film.skipUntil(() => s.ledger.length > afterBrief, showFirst: 0.8);
    await film.scrollTo(find.text("What's the catch?").last, 150, secs: 1.2); // the answer, from the top
    await film.hold(3.5);

    final field = find.byType(TextField);
    await film.tap(field.last);
    await film.type(field.last, 'Is there parking for my crew at night?', seconds: 1.8);
    final afterQ1 = s.ledger.length;
    await film.tap(_label(r'^Ask$').last);
    await film.skipUntil(() => s.ledger.length > afterQ1, showFirst: 0.6);
    await film.hold(3);
    final draft = _label(r'^Draft a question for the contracting officer');
    if (draft.evaluate().isNotEmpty) {
      final afterQ2 = s.ledger.length;
      await film.tap(draft);
      await film.skipUntil(() => s.ledger.length > afterQ2, showFirst: 0.5);
    }
    await film.until(40);
    await film.finish();
    // What each real call cost, for checking the narration (no key in it).
    File('$_out/live_ledger.json').writeAsStringSync(jsonEncode([for (final e in s.ledger) e.toJson()]));
    sem.dispose();
    client.close();
    expect(s.ledger.length, greaterThan(calls), reason: 'the scene made real, billed Ember calls');
  });
}
