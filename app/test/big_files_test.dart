// Attachments at the 60 MB scale: the Ember request streams its files (exact
// length, nothing held twice), a refusal falls back to fewer files and is
// remembered, quotes are checked against the text that was sent, and downloads
// run four at a time, give up on a stalling SAM.gov and stop when told.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/ask.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/services/ask_service.dart';
import 'package:public_purse/services/attachments.dart';
import 'package:public_purse/services/brief_service.dart';
import 'package:public_purse/services/ember_client.dart';
import 'package:public_purse/services/sam_client.dart';

const notice = Notice(
  id: 's-1',
  noticeId: 'abc123',
  title: 'S--JANITORIAL',
  summary: 'Cleaning',
  category: 'Custodial',
  description: 'The contractor shall clean approximately 42,000 square feet.',
);

const mb = 1024 * 1024;

Uint8List pattern(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) (i * 31 + 7) & 0xff]);
SamAttachment pdf(String name, int bytes) => SamAttachment(name, Uint8List(bytes), 'application/pdf', id: name);

/// One answer that reads as a brief and as an Ask reply.
http.Response ok() => http.Response(
      jsonEncode({
        'choices': [
          {
            'finish_reason': 'stop',
            'message': {
              'content': jsonEncode({'verdict': 'BID', 'headline': 'Cleaning', 'findings': [], 'status': 'answered', 'answer': 'Yes.', 'quotes': []}),
            },
          }
        ],
        'usage': {'prompt_tokens': 100, 'completion_tokens': 10},
      }),
      200,
    );

http.Response error(int code) => http.Response(jsonEncode({'error': {'code': 'x', 'message': 'nope'}}), code);

/// Ember's side: reads each streamed body as a server would, keeps its declared
/// and real lengths, and answers with [answer] (call numbers start at 1).
class FakeEmber extends http.BaseClient {
  FakeEmber(this.answer);
  final FutureOr<http.Response> Function(int call, List<String> files) answer;
  final bodies = <Map<String, dynamic>>[];
  final lengths = <(int?, int)>[];

  List<Map<String, dynamic>> parts(int i) {
    final c = ((bodies[i]['messages'] as List)[1] as Map)['content'];
    return c is List ? [for (final p in c) Map<String, dynamic>.from(p as Map)] : const [];
  }

  List<String> files(int i) => [for (final p in parts(i)) if (p['type'] == 'file') (p['file'] as Map)['filename'] as String];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final raw = await request.finalize().toBytes();
    lengths.add((request.contentLength, raw.length));
    bodies.add(jsonDecode(utf8.decode(raw)) as Map<String, dynamic>);
    final r = await answer(bodies.length, files(bodies.length - 1));
    return http.StreamedResponse(Stream.value(r.bodyBytes), r.statusCode, headers: r.headers);
  }
}

void main() {
  group('the Ember request streams its files', () {
    test('each file arrives as exact base64, and the length is declared up front', () async {
      final sizes = [1, 2, 3, 3 * 64 * 1024 + 1, 1000003];
      final ember = FakeEmber((_, _) => ok());
      await EmberClient(apiKey: 'k', client: ember).json(system: 's', user: [
        {'type': 'text', 'text': 'Before "the files" – naïve ünïcode'},
        for (final (i, n) in sizes.indexed) EmberFile('f$i.pdf', pattern(n)),
        {'type': 'text', 'text': 'Question: after'},
      ]);
      expect(ember.lengths.single.$1, ember.lengths.single.$2, reason: 'Content-Length matches the bytes sent');
      final parts = ember.parts(0);
      expect(parts.first['text'], 'Before "the files" – naïve ünïcode');
      expect(parts.last['text'], 'Question: after');
      for (final (i, n) in sizes.indexed) {
        expect((parts[i + 1]['file'] as Map)['filename'], 'f$i.pdf');
        expect((parts[i + 1]['file'] as Map)['file_data'], 'data:application/pdf;base64,${base64Encode(pattern(n))}', reason: '$n bytes');
      }
    });

    test('a busy answer is retried for a small request, not when big files go along', () async {
      final small = FakeEmber((call, _) => call == 1 ? error(503) : ok());
      await EmberClient(apiKey: 'k', client: small).json(system: 's', user: [EmberFile('a.pdf', Uint8List(10))]);
      expect(small.bodies, hasLength(2));

      final big = FakeEmber((_, _) => error(503));
      await expectLater(
        EmberClient(apiKey: 'k', client: big).json(system: 's', user: [EmberFile('a.pdf', Uint8List(EmberClient.kRetryMaxFileBytes + 1))]),
        throwsA(isA<EmberException>().having((e) => e.statusCode, 'status', 503)),
      );
      expect(big.bodies, hasLength(1), reason: 'the user can try again; the app doesn\'t resend 8 MB on its own');
    });

    test('cancel during the upload stops sending, and nothing is metered', () async {
      final upload = _SlowUpload();
      final metered = <EmberUsage>[];
      final cancel = EmberCancel();
      final call = EmberClient(apiKey: 'k', client: upload, onUsage: metered.add).json(system: 's', user: [EmberFile('a.pdf', Uint8List(3 * mb))], cancel: cancel);
      await upload.started.future;
      cancel.cancel();
      await expectLater(call, throwsA(isA<EmberException>().having((e) => e.canceled, 'canceled', isTrue)));
      expect(await upload.ended.future, isNotNull, reason: 'the body ended with an error: the upload stopped');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(metered, isEmpty);
    });

    test('what may be a size refusal: a 4xx or a dropped connection; not a bad key, the filter, a timeout or a cancel', () {
      expect(EmberException('too large', statusCode: 413).mayBeTooBig, isTrue);
      expect(EmberException('bad', statusCode: 400).mayBeTooBig, isTrue);
      expect(EmberException('reset', unreachable: true).mayBeTooBig, isTrue);
      expect(EmberException('key', statusCode: 401).mayBeTooBig, isFalse);
      expect(EmberException('busy', statusCode: 429).mayBeTooBig, isFalse);
      expect(EmberException('busy', statusCode: 503).mayBeTooBig, isFalse);
      expect(EmberException('filtered due to the prompt triggering our content management policy', statusCode: 400).mayBeTooBig, isFalse);
      expect(EmberException('slow', timedOut: true).mayBeTooBig, isFalse, reason: 'a sent request may still be billed');
      expect(EmberException('Canceled', canceled: true).mayBeTooBig, isFalse);
      expect(EmberException('not JSON').mayBeTooBig, isFalse, reason: 'a bad reply came after a billed answer');
    });
  });

  group('when Ember refuses the files', () {
    test('the brief tries again with the best files that fit, and Ask remembers it', () async {
      final ember = FakeEmber((call, files) => files.length > 1 ? error(413) : ok());
      final client = EmberClient(apiKey: 'k', client: ember);
      final b = AttachmentBundle(text: notice.description, pdfs: [pdf('SOW.pdf', 5 * mb), pdf('Drawings.pdf', 4 * mb)]);
      final brief = await BriefService(ember: client).run(notice, profile: 'p', today: DateTime(2026, 11, 27), attachments: b);
      expect([ember.files(0), ember.files(1)], [
        ['SOW.pdf', 'Drawings.pdf'],
        ['SOW.pdf'],
      ]);
      expect(brief.notes.join(' '), contains("Ember wouldn't take all 2 PDFs at once, so this read the 1 most useful."));
      expect(b.refusedIds, {'Drawings.pdf'});

      final turn = await AskService(client).ask(notice, 'How big?', profile: 'p', attachments: b);
      expect(ember.bodies, hasLength(3), reason: 'no second refused upload');
      expect(ember.files(2), ['SOW.pdf']);
      expect(turn.note, contains("wouldn't take all 2 PDFs"));
      expect(AskTurn.fromJson(jsonDecode(jsonEncode(turn.toJson())))!.note, turn.note, reason: 'the note is saved with the answer');
    });

    test('a dropped connection counts as a refusal; after two, the text alone', () async {
      final ember = FakeEmber((_, files) => files.isEmpty ? ok() : throw http.ClientException('Connection reset by peer'));
      final b = AttachmentBundle(text: notice.description, pdfs: [pdf('SOW.pdf', 5 * mb), pdf('Drawings.pdf', 4 * mb)]);
      final brief = await BriefService(ember: EmberClient(apiKey: 'k', client: ember)).run(notice, profile: 'p', today: DateTime(2026, 11, 27), attachments: b);
      expect([for (var i = 0; i < 3; i++) ember.files(i).length], [2, 1, 0]);
      expect(brief.notes.join(' '), contains("Ember wouldn't take the PDF files, so this uses the notice text only."));
      expect(b.sendPdfs, isEmpty);
    });

    test('a bad key is not a refusal: no smaller retry', () async {
      final ember = FakeEmber((_, _) => error(401));
      final b = AttachmentBundle(text: notice.description, pdfs: [pdf('SOW.pdf', 7 * mb)]);
      await expectLater(
        BriefService(ember: EmberClient(apiKey: 'k', client: ember)).run(notice, profile: 'p', today: DateTime(2026, 11, 27), attachments: b),
        throwsA(isA<EmberException>().having((e) => e.isAuth, 'auth', isTrue)),
      );
      expect(ember.bodies, hasLength(1));
      expect(b.sendPdfs, hasLength(1), reason: 'nothing remembered');
    });
  });

  test('quotes are checked against the text that was sent, not text past the cut', () async {
    final late = '${'filler words here. ' * 4000}The late clause says a payment bond is required.';
    final b = AttachmentBundle(text: notice.description, textFiles: [SamAttachment('QA.txt', utf8.encode(late), 'text/plain')]);
    final ember = FakeEmber((_, _) => http.Response(
          jsonEncode({
            'choices': [
              {
                'finish_reason': 'stop',
                'message': {
                  'content': jsonEncode({
                    'status': 'answered',
                    'answer': 'Yes.',
                    'quotes': [
                      {'quote': 'a payment bond is required', 'source': 'QA.txt'},
                      {'quote': 'approximately 42,000 square feet', 'source': 'description'},
                    ],
                  }),
                },
              }
            ],
            'usage': {'prompt_tokens': 100, 'completion_tokens': 10},
          }),
          200,
        ));
    final turn = await AskService(EmberClient(apiKey: 'k', client: ember)).ask(notice, 'Bond?', profile: 'p', attachments: b);
    expect(turn.quotes.map((q) => q.quote), ['approximately 42,000 square feet']);
    expect(turn.droppedQuotes, 1, reason: 'Ember never saw the late clause');
  });

  group('downloads', () {
    PublicAttachment listed(String name, int order) => PublicAttachment(name: name, resourceId: name, size: 1000, order: order, mime: '.pdf');
    final seven = [for (final (i, n) in ['Amd_03.pdf', 'Amd_02.pdf', 'B03_WD.pdf', 'Statement_of_Work.pdf', 'Q&A.pdf', 'Sol.pdf', 'Floor_Plan.pdf'].indexed) listed(n, 7 - i)];

    test('four at a time, and the files come back best first', () async {
      var now = 0, most = 0;
      final client = MockClient((req) async {
        now++;
        most = now > most ? now : most;
        await Future<void>.delayed(const Duration(milliseconds: 15));
        now--;
        return http.Response.bytes(utf8.encode('%PDF-1.4'), 200, headers: {'content-type': 'application/pdf'});
      });
      final got = await SamPublic(client: client).download(seven);
      expect(most, SamPublic.kParallel);
      expect(got.files.map((f) => f.name), ['Statement_of_Work.pdf', 'Floor_Plan.pdf', 'Amd_03.pdf', 'Amd_02.pdf', 'Q&A.pdf', 'Sol.pdf', 'B03_WD.pdf']);
      expect(got.listed.map((f) => f.file.name), seven.map((f) => f.name), reason: 'the list stays as SAM.gov had it');
    });

    test('after two stalls, files not yet started are marked failed, not waited for', () async {
      var requests = 0;
      final client = MockClient.streaming((req, _) async {
        requests++;
        return http.StreamedResponse(StreamController<List<int>>().stream, 200); // never sends a byte
      });
      final watch = Stopwatch()..start();
      final got = await SamPublic(client: client, idle: const Duration(milliseconds: 40)).download(seven);
      // The first four stall together; one worker may start a fifth file between
      // the first stall and the second. The rest never start.
      expect(requests, inInclusiveRange(SamPublic.kParallel, SamPublic.kParallel + SamPublic.kStallsBeforeGivingUp - 1));
      expect([got.files.length, got.failed], [0, 7]);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('once stopped, the rest is dropped and nothing is kept', () async {
      var stop = false, requests = 0;
      final client = MockClient.streaming((req, _) async {
        requests++;
        stop = true; // the app lets the notice go while files are coming
        return http.StreamedResponse(Stream.fromIterable([List<int>.filled(1000, 1), List<int>.filled(1000, 2)]), 200);
      });
      final got = await SamPublic(client: client).download(seven, stopped: () => stop);
      expect(got.files, isEmpty);
      expect(requests, lessThanOrEqualTo(SamPublic.kParallel));
    });

    test('the key route turns Word files away from their headers and makes at most 10 requests', () async {
      final requests = <String>[];
      Stream<List<int>> big() async* {
        for (var i = 0; i < 30; i++) {
          yield Uint8List(mb);
        }
      }

      final client = MockClient.streaming((req, _) async {
        final name = req.url.pathSegments.last;
        requests.add(name);
        final word = name.endsWith('.docx');
        return http.StreamedResponse(word ? big() : Stream.value(utf8.encode('%PDF-1.4')), 200, headers: {
          'content-type': word ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' : 'application/pdf',
          'content-disposition': 'attachment; filename="$name"',
        });
      });
      final links = [
        for (final n in ['Wage.docx', 'Price.docx', 'Sol.pdf', 'Amd_01.pdf', 'Amd_02.pdf', 'QA.pdf', 'Map.pdf', 'Form.pdf', 'PWS.pdf', 'Plan.pdf', 'Late1.pdf', 'Late2.pdf']) 'https://files.example/$n',
      ];
      final got = await SamClient('k', client: client).downloadAttachments(links, maxTotal: 40 * mb);
      expect(requests, hasLength(SamClient.kMaxDownloads));
      expect(got.first.name, 'PWS.pdf', reason: 'ranked once the names are known');
      expect([for (final f in got) if (f.name.endsWith('.docx')) f.bytes.length], [0, 0], reason: 'named, so the brief can say they were skipped, but not kept');
      expect(got.where((f) => f.isPdf), hasLength(8), reason: 'the two 30 MB Word files didn\'t use up the 40 MB');
    });
  });
}

/// Reads the first two chunks of the body (the text, then a file's data URL
/// prefix), waits, then reads on: by then a cancel should have stopped it.
class _SlowUpload extends http.BaseClient {
  final started = Completer<void>();
  final ended = Completer<Object?>();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final reply = Completer<http.StreamedResponse>();
    var chunks = 0;
    late final StreamSubscription<List<int>> sub;
    sub = request.finalize().listen(
      (_) {
        if (++chunks == 2) {
          sub.pause();
          started.complete();
          Future<void>.delayed(const Duration(milliseconds: 30), sub.resume);
        }
      },
      onError: (Object e) {
        if (ended.isCompleted) return;
        ended.complete(e);
        reply.completeError(e);
      },
      onDone: () {
        if (ended.isCompleted) return; // a stream that errs is then done too
        ended.complete(null);
        reply.complete(http.StreamedResponse(Stream.value(ok().bodyBytes), 200));
      },
    );
    return reply.future;
  }
}
