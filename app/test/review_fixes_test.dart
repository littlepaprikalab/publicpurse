// Fixes from the reliability/scale review: everyday words aren't places, "near me"
// is the business's area, ended contracts say so, Cancel works during downloads,
// Ask doesn't re-send big PDFs, prices before files are known, a stale pick can't apply.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/models/awards.dart';
import 'package:public_purse/models/filters.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/ask_service.dart';
import 'package:public_purse/services/attachments.dart';
import 'package:public_purse/services/brief_service.dart';
import 'package:public_purse/services/ember_client.dart';
import 'package:public_purse/services/keyword_parser.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/services/places.dart';
import 'package:public_purse/services/sam_client.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/theme/skin.dart';
import 'package:public_purse/ui.dart';
import 'package:public_purse/widgets/past_awards.dart';

final places = Places.parse(File('assets/places.json').readAsStringSync());
Filters kw(String q, {String prefer = 'TX'}) => const KeywordParser().parse(q, categories: const ['Custodial'], places: places, prefer: prefer);

const notice = Notice(id: 's-1', noticeId: 'abc', title: 'S--JANITORIAL', summary: 'Cleaning', category: 'Custodial', description: 'The contractor shall clean.');

SamAttachment pdf(String name, int mb) => SamAttachment(name, Uint8List(mb * 1024 * 1024), 'application/pdf');

void main() {
  test('everyday words after "in" or "by" are not places', () {
    for (final q in ['cleaning by may', 'cleaning by august', 'work in house', 'cleaning in post', 'mowing in park', 'work in progress', 'jobs in the area']) {
      expect(kw(q).nearPlaced, isFalse, reason: q);
    }
    expect(kw('mowing in austin').near, 'Austin, TX', reason: 'a real city in the data\'s state still counts');
    expect(kw('mowing in kalamazoo').nearPlaced, isFalse, reason: 'a lone word after "in" must be in the data\'s state');
    expect(kw('mowing near kalamazoo').near, 'Kalamazoo, MI', reason: '"near" always means a place');
    expect(kw('mowing in fort worth').near, 'Fort Worth, TX');
    expect(kw('cleaning in Dayton, OH').near, 'Dayton, OH');
  });

  test('"near me" means the business\'s own area, from keywords or from Ember', () {
    final f = kw('cleaning near me');
    expect((f.nearMe, f.near), (true, null));
    final e = Filters.fromJson({'near': 'me'});
    expect((e.nearMe, e.near), (true, null));
  });

  testWidgets('search "near me" opens within the business\'s radius', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    const link = {'screen': 'search', 'q': 'cleaning near me', 'skin': 'pro', 'data': 'demo'};
    final s = (await tester.runAsync(() async {
      final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
      s.loadMemoryNow();
      const DebugLink(params: link).applyTo(s);
      await s.init();
      return s;
    }))!;
    await tester.pumpWidget(PublicPurseApp(state: s, link: const DebugLink(params: link)));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.bySemanticsLabel('Where: Within 50 mi of San Antonio, TX. Change'), findsOneWidget);
    expect(find.textContaining('could be in more than one state'), findsNothing);
  });

  testWidgets('an incumbent whose contract has ended is described as ended', (tester) async {
    final view = AwardsView(
      naics: '561720',
      state: 'TX',
      since: DateTime(2023, 11, 26),
      here: const AwardSummary(count: 3),
      incumbent: PastAward(who: 'MARFRAN CLEANING LLC', start: DateTime(2025, 10, 1), end: DateTime(2026, 9, 30), miles: 2),
    );
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Skin.pro), home: Scaffold(body: SingleChildScrollView(child: PastAwardsSection(view: view, today: DateTime(2026, 11, 25))))));
    expect(find.textContaining('Similar work nearby ended Sep 30, 2026'), findsOneWidget);
    expect(find.textContaining('running nearby'), findsNothing);
  });

  test('Cancel stops the wait for attachments; the download keeps going and stays cached', () async {
    final slow = Completer<AttachmentBundle>();
    final cancel = EmberCancel();
    final waiting = untilCanceled(slow.future, cancel);
    cancel.cancel();
    expect(await waiting, isNull);
    slow.complete(AttachmentBundle(text: 'x'));
    expect((await slow.future).text, 'x');
  });

  test('Ask sends PDFs up to 6 MB per question, names the rest, and encodes once', () async {
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      sent.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response(jsonEncode({
        'choices': [{'finish_reason': 'stop', 'message': {'content': jsonEncode({'status': 'answered', 'answer': 'Yes.', 'quotes': []})}}],
        'usage': {'prompt_tokens': 10, 'completion_tokens': 5},
      }), 200);
    });
    final b = AttachmentBundle(text: notice.description, pdfs: [pdf('Amendment 1.pdf', 4), pdf('Solicitation.pdf', 5)]);
    expect(b.askPdfs.map((f) => f.name), ['Amendment 1.pdf']);
    expect(identical(b.askPdfParts, b.askPdfParts), isTrue, reason: 'encoded once, reused');
    await AskService(EmberClient(apiKey: 'k', client: client)).ask(notice, 'q', profile: 'p', attachments: b);
    final parts = ((sent.single['messages'] as List)[1] as Map)['content'] as List;
    expect(parts.where((p) => (p as Map)['type'] == 'file').length, 1);
    expect((parts.first as Map)['text'], contains('Not attached here (too large to send with each question): Solicitation.pdf'));
    expect(AskService.estimateUsd(notice, b, first: true), lessThan(estimateBriefUsd(notice, attachmentTokens: b.pdfTokens)));
  });

  test('before the files are known, the brief shows the most it could cost', () {
    final unknown = briefPriceLabel(notice, canFetch: true);
    expect(unknown, startsWith('up to '));
    expect(briefPriceLabel(notice, knownTokens: 0, canFetch: true), anyOf(startsWith('about'), 'under 1¢'));
    expect(briefPriceLabel(notice), anyOf(startsWith('about'), 'under 1¢'), reason: 'web or no files: the estimate');
    expect(briefPriceLabel(const Notice(id: 'd', title: 't', summary: 's', category: 'c', demo: true), canFetch: true), isNot(startsWith('up to')));
  });
}
