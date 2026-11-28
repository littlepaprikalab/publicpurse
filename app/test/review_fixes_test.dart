// Fixes from the reliability/scale review: ended contracts say so, Cancel works
// during downloads, Ask doesn't re-send big PDFs, prices before files are known.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/awards.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/services/ask_service.dart';
import 'package:public_purse/services/attachments.dart';
import 'package:public_purse/services/brief_service.dart';
import 'package:public_purse/services/ember_client.dart';
import 'package:public_purse/services/sam_client.dart';
import 'package:public_purse/theme/skin.dart';
import 'package:public_purse/ui.dart';
import 'package:public_purse/widgets/past_awards.dart';

const notice = Notice(id: 's-1', noticeId: 'abc', title: 'S--JANITORIAL', summary: 'Cleaning', category: 'Custodial', description: 'The contractor shall clean.');

SamAttachment pdf(String name, int mb) => SamAttachment(name, Uint8List(mb * 1024 * 1024), 'application/pdf');

void main() {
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

  test('Ask sends the same PDFs as the brief, best first, as exact base64', () async {
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      sent.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response(jsonEncode({
        'choices': [{'finish_reason': 'stop', 'message': {'content': jsonEncode({'status': 'answered', 'answer': 'Yes.', 'quotes': []})}}],
        'usage': {'prompt_tokens': 10, 'completion_tokens': 5},
      }), 200);
    });
    final b = AttachmentBundle(text: notice.description, pdfs: [pdf('SOW.pdf', 4), pdf('Solicitation.pdf', 5)]);
    await AskService(EmberClient(apiKey: 'k', client: client)).ask(notice, 'q', profile: 'p', attachments: b);
    final parts = ((sent.single['messages'] as List)[1] as Map)['content'] as List;
    expect([for (final p in parts) if ((p as Map)['type'] == 'file') (p['file'] as Map)['filename']], ['SOW.pdf', 'Solicitation.pdf']);
    expect(((parts[1] as Map)['file'] as Map)['file_data'], 'data:application/pdf;base64,${base64Encode(b.pdfs.first.bytes)}');
    expect((parts.first as Map)['text'], contains('Attached files: SOW.pdf, Solicitation.pdf.'));
    expect(AskService.estimateUsd(notice, b, first: true), lessThan(estimateBriefUsd(notice, attachmentTokens: b.pdfTokens)));
    expect(AskService.estimateUsd(notice, b, first: false), lessThan(AskService.estimateUsd(notice, b, first: true) / 5), reason: 'follow-ups read the files from the cache');
  });

  test('before the files are known, the brief shows the most it could cost', () {
    final unknown = briefPriceLabel(notice, canFetch: true);
    expect(unknown, 'up to 10¢', reason: '60 MB of PDFs');
    expect(briefPriceLabel(notice, knownTokens: 0, canFetch: true), anyOf(startsWith('about'), 'under 1¢'));
    expect(briefPriceLabel(notice), anyOf(startsWith('about'), 'under 1¢'), reason: 'web or no files: the estimate');
    expect(briefPriceLabel(const Notice(id: 'd', title: 't', summary: 's', category: 'c', demo: true), canFetch: true), isNot(startsWith('up to')));
  });
}
