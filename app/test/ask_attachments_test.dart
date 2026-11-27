// Ask Ember reads the notice's attachments: one download shared with the brief,
// the same leading context for every question (cache-friendly), PDF quotes
// marked "from the attachment".
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/screens/ask_sheet.dart';
import 'package:public_purse/services/ask_service.dart';
import 'package:public_purse/services/attachments.dart';
import 'package:public_purse/services/ember_client.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/services/sam_client.dart';
import 'package:public_purse/services/settings_store.dart';
import 'package:public_purse/state/app_scope.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/theme/skin.dart';
import 'package:public_purse/ui.dart';

const notice = Notice(
  id: 's-1',
  noticeId: 'abc123',
  title: 'S--JANITORIAL',
  summary: 'Cleaning',
  category: 'Custodial',
  description: 'The contractor shall clean approximately 42,000 square feet.',
);

final bundle = AttachmentBundle(
  text: notice.description,
  pdfs: [SamAttachment('Solicitation.pdf', utf8.encode('%PDF-1.4 x'), 'application/pdf')],
  textFiles: [SamAttachment('Q&A.txt', utf8.encode('Supplies are furnished by the contractor.'), 'text/plain')],
);

/// Records Ember requests and answers with [reply].
class FakeEmber {
  FakeEmber(this.reply);
  final Map<String, dynamic> reply;
  final sent = <Map<String, dynamic>>[];
  late final client = MockClient((req) async {
    sent.add(jsonDecode(req.body) as Map<String, dynamic>);
    return http.Response(
      jsonEncode({
        'choices': [
          {'finish_reason': 'stop', 'message': {'content': jsonEncode(reply)}}
        ],
        'usage': {'prompt_tokens': 50000, 'completion_tokens': 300, 'prompt_tokens_details': {'cached_tokens': sent.length > 1 ? 49000 : 0}},
      }),
      200,
    );
  });
  List<dynamic> userParts(int i) => ((sent[i]['messages'] as List)[1] as Map)['content'] as List;
}

void main() {
  test('the files go first and the question last, so every question shares one cached prefix', () async {
    final e = FakeEmber({'status': 'answered', 'answer': 'Yes.', 'quotes': []});
    final ask = AskService(EmberClient(apiKey: 'k', client: e.client));
    await ask.ask(notice, 'Who provides supplies?', profile: 'p', attachments: bundle);
    await ask.ask(notice, 'Is there a site visit?', profile: 'p', attachments: bundle);
    final a = e.userParts(0), b = e.userParts(1);
    expect(a.map((p) => (p as Map)['type']), ['text', 'file', 'text']);
    expect(jsonEncode(a.sublist(0, 2)), jsonEncode(b.sublist(0, 2)), reason: 'identical leading context');
    expect((a.last as Map)['text'], 'Question: Who provides supplies?');
    expect((a.first as Map)['text'], contains('Supplies are furnished by the contractor.'), reason: 'text files go in the text');
    expect((a.first as Map)['text'], contains('Attached files: Solicitation.pdf'));
    expect(e.sent.every((s) => s['prompt_cache_key'] == 'ask-s-1'), isTrue);
  });

  test('quotes: in a text file = checked; only in a PDF = "from the attachment"; nowhere = dropped', () async {
    final e = FakeEmber({
      'status': 'answered',
      'answer': 'The contractor provides supplies.',
      'quotes': [
        {'quote': 'Supplies are furnished by the contractor.', 'source': 'Q&A.txt'},
        {'quote': 'all consumables are included', 'source': 'Solicitation.pdf'},
      ],
    });
    final turn = await AskService(EmberClient(apiKey: 'k', client: e.client)).ask(notice, 'q', profile: 'p', attachments: bundle);
    expect(turn.quotes.map((q) => (q.quote, q.fromAttachment, q.source)), [
      ('Supplies are furnished by the contractor.', false, 'description'),
      ('all consumables are included', true, 'Solicitation.pdf'),
    ]);
    expect(turn.unsupported, isFalse);

    // Without attachments, the same unfound quote is dropped.
    final plain = await AskService(EmberClient(apiKey: 'k', client: e.client)).ask(notice, 'q', profile: 'p');
    expect(plain.quotes.where((q) => q.fromAttachment), isEmpty);
    expect(plain.droppedQuotes, 2);
  });

  test('the second question costs much less: the prefix is cached', () {
    final first = AskService.estimateUsd(notice, bundle, first: true);
    final next = AskService.estimateUsd(notice, bundle, first: false);
    expect(next, lessThan(first));
  });

  group('one download per notice per session', () {
    late int listings;
    MockClient sam({int status = 200}) => MockClient((req) async {
          final u = req.url.toString();
          if (u.contains('/abc123/resources')) {
            listings++;
            return status == 200
                ? http.Response(
                    jsonEncode({
                      '_embedded': {
                        'opportunityAttachmentList': [
                          {
                            'attachments': [
                              {'resourceId': 'r1', 'name': 'Solicitation.pdf', 'type': 'file', 'accessLevel': 'public', 'accessStatus': 'public', 'size': 10, 'deletedFlag': '0', 'fileExists': '1', 'exportControlled': '0'}
                            ]
                          }
                        ]
                      }
                    }),
                    200)
                : http.Response('', status);
          }
          if (u.contains('/files/r1/download')) return http.Response.bytes(utf8.encode('%PDF-1.4'), 200, headers: {'content-type': 'application/pdf'});
          return http.Response('', 404);
        });

    setUp(() => listings = 0);

    test('Brief and Ask share it', () async {
      final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, httpClient: sam());
      final a = await s.attachmentsFor(notice);
      final b = await s.attachmentsFor(notice);
      expect(identical(a, b), isTrue);
      expect(listings, 1);
      expect(s.attachmentsKnown('s-1')?.names, ['Solicitation.pdf']);
    });

    test('a failed fetch is not kept, so the next try goes again', () async {
      final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, httpClient: sam(status: 503));
      final a = await s.attachmentsFor(notice);
      expect(a.reached, isFalse);
      await Future<void>.delayed(Duration.zero);
      await s.attachmentsFor(notice);
      expect(listings, 2);
    });
  });

  testWidgets('before the files are downloaded, the price counts them, or says the most they could cost', (tester) async {
    final hold = Completer<void>();
    final net = MockClient((req) async {
      if (req.url.path.endsWith('/resources')) {
        await hold.future;
        return http.Response(
            jsonEncode({
              '_embedded': {
                'opportunityAttachmentList': [
                  {
                    'attachments': [
                      {'resourceId': 'r1', 'name': 'SOW.pdf', 'type': 'file', 'accessLevel': 'public', 'accessStatus': 'public', 'size': 6200000, 'mimeType': '.pdf', 'deletedFlag': '0', 'fileExists': '1', 'exportControlled': '0'}
                    ]
                  }
                ]
              }
            }),
            200);
      }
      return http.Response('', 404);
    });
    final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, httpClient: net, clock: () => DateTime(2026, 11, 26));
    s.profile = Profile.example.copyWith(setupDone: true);
    s.keys = const Keys(ember: 'k');
    final listing = s.listFiles(notice)!;
    await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(Skin.pro), home: const Scaffold(body: AskSheet(notice: notice)))));
    expect(find.textContaining('up to 10¢ the first time'), findsOneWidget, reason: 'not "about 0.1¢": the files go with the first question');
    hold.complete();
    await tester.runAsync(() => listing);
    await tester.pump();
    expect(find.textContaining('about 1¢ the first time, less after'), findsOneWidget, reason: '6.2 MB of PDFs, from the listing');
  });

  testWidgets('the Ask sheet says what answers are based on, and labels PDF quotes', (tester) async {
    tester.view.physicalSize = const Size(1170, 6000);
    addTearDown(tester.view.reset);
    final net = MockClient((req) async {
      final u = req.url.toString();
      if (u.contains('/resources') && !u.contains('/files/')) {
        return http.Response(
            jsonEncode({
              '_embedded': {
                'opportunityAttachmentList': [
                  {
                    'attachments': [
                      {'resourceId': 'r1', 'name': 'Solicitation.pdf', 'type': 'file', 'accessLevel': 'public', 'accessStatus': 'public', 'size': 10, 'deletedFlag': '0', 'fileExists': '1', 'exportControlled': '0'}
                    ]
                  }
                ]
              }
            }),
            200);
      }
      if (u.contains('/files/')) return http.Response.bytes(utf8.encode('%PDF-1.4'), 200, headers: {'content-type': 'application/pdf'});
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'finish_reason': 'stop',
              'message': {
                'content': jsonEncode({
                  'status': 'answered',
                  'answer': 'Yes, a bond is required.',
                  'quotes': [{'quote': 'a payment bond is required', 'source': 'Solicitation.pdf'}],
                })
              }
            }
          ],
          'usage': {'prompt_tokens': 100, 'completion_tokens': 10},
        }),
        200,
      );
    });
    final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, httpClient: net, clock: () => DateTime(2026, 11, 26));
    s.profile = Profile.example.copyWith(setupDone: true);
    s.keys = const Keys(ember: 'k');
    await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(Skin.pro), home: const Scaffold(body: AskSheet(notice: notice)))));
    await tester.enterText(find.byType(TextField), 'Is a bond required?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Yes, a bond is required.'), findsOneWidget);
    expect(find.textContaining('From the attachment; check it'), findsOneWidget);
    expect(find.textContaining('Solicitation.pdf'), findsWidgets);
    expect(find.textContaining('Answers use the notice text and 1 attachment'), findsOneWidget);
    expect(find.textContaining("couldn't point to the notice"), findsNothing);
  });
}
