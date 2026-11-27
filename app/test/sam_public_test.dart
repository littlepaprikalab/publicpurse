// Attachments for briefs: SAM.gov's public listing first (no key), the official
// API with a key as the fallback, the description alone as the last resort.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/services/brief_service.dart';
import 'package:public_purse/services/ember_client.dart';
import 'package:public_purse/services/sam_client.dart';

const n = Notice(
  id: 's-1',
  noticeId: 'abc123',
  title: 'S--JANITORIAL',
  summary: 'Cleaning',
  category: 'Custodial',
  description: 'The contractor shall clean approximately 42,000 square feet.',
);

Map<String, dynamic> att(String name, {String rid = 'r1', int size = 1000, String access = 'public', String type = 'file', String deleted = '0', String exportControlled = '0', int order = 1}) => {
      'attachmentId': 'a-$rid',
      'resourceId': rid,
      'attachmentOrder': order,
      'fileExists': '1',
      'name': name,
      'type': type,
      'accessLevel': access,
      'accessStatus': access,
      'exportControlled': exportControlled,
      'mimeType': name.contains('.') ? '.${name.split('.').last}' : '',  // SAM.gov lists the extension
      'size': size,
      'deletedFlag': deleted,
    };

String listing(List<Map<String, dynamic>> atts) => jsonEncode({
      '_embedded': {
        'opportunityAttachmentList': [
          {'opportunityId': 'abc123', 'attachments': atts},
        ],
      },
      '_links': {},
    });

final pdfBytes = utf8.encode('%PDF-1.4 tiny');

/// A fake network: SAM.gov's public endpoints, the official API, and Ember.
class Net {
  Net({this.list = 200, this.listBody, this.official = true});
  final int list;
  final String? listBody;
  final bool official;
  final calls = <String>[];
  Map<String, dynamic>? emberBody;

  late final client = MockClient((req) async {
    final u = req.url.toString();
    calls.add(u.replaceAll(RegExp(r'api_key=[^&]+'), 'api_key=KEY'));
    if (u.contains('/opportunities/abc123/resources')) {
      return http.Response(listBody ?? listing([att('Solicitation.pdf')]), list);
    }
    if (u.contains('/resources/files/')) return http.Response.bytes(pdfBytes, 200, headers: {'content-type': 'application/pdf'});
    if (u.startsWith('https://api.sam.gov/opportunities/v2/search')) {
      return official
          ? http.Response(jsonEncode({'opportunitiesData': [{'description': 'Full text: approximately 42,000 square feet and more.', 'resourceLinks': ['https://files.example/key.pdf']}]}), 200)
          : http.Response('', 500);
    }
    if (u.startsWith('https://files.example/')) return http.Response.bytes(pdfBytes, 200, headers: {'content-type': 'application/pdf'});
    if (u.endsWith('/chat/completions')) {
      emberBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'choices': [
            {'finish_reason': 'stop', 'message': {'content': '{"verdict":"BID","headline":"Cleaning","findings":[{"text":"Size","quote":"approximately 42,000 square feet"}]}'}}
          ],
          'usage': {'prompt_tokens': 10, 'completion_tokens': 10},
        }),
        200,
      );
    }
    return http.Response('unexpected $u', 404);
  });

  List<String> get fileParts => [
        for (final p in ((emberBody!['messages'] as List)[1] as Map)['content'] is List ? ((emberBody!['messages'] as List)[1] as Map)['content'] as List : const [])
          if ((p as Map)['type'] == 'file') ((p['file'] as Map)['filename'] as String),
      ];
}

Future<dynamic> brief(Net net, {bool key = false, bool public = true}) => BriefService(
      ember: EmberClient(apiKey: 'k', client: net.client),
      sam: key ? SamClient('sam-key', client: net.client) : null,
      samPublic: public ? SamPublic(client: net.client) : null,
    ).run(n, profile: 'p', today: DateTime(2026, 11, 26));

void main() {
  test('the public listing keeps only public, downloadable files, newest first', () async {
    final net = Net(listBody: listing([
      att('b.pdf', rid: 'b', order: 2),
      att('a.pdf', rid: 'a', order: 1),
      att('secret.pdf', rid: 'x', access: 'private'),
      att('gone.pdf', rid: 'y', deleted: '1'),
      att('ITAR.pdf', rid: 'z', exportControlled: '1'),
      att('Link', rid: 'l', type: 'link'),
    ]));
    final got = await SamPublic(client: net.client).list('abc123');
    expect(got.map((a) => a.name), ['b.pdf', 'a.pdf'], reason: 'a higher attachmentOrder is newer (an amendment)');
  });

  test('no "_embedded" means no attachments (as SAM.gov answers)', () async {
    final net = Net(listBody: jsonEncode({'_links': {}}));
    expect(await SamPublic(client: net.client).list('abc123'), isEmpty);
  });

  test('no key: attachments come from the public listing and go to Ember as files', () async {
    final net = Net();
    final b = await brief(net);
    expect(net.fileParts, ['Solicitation.pdf']);
    expect(net.calls.where((c) => c.contains('api.sam.gov')), isEmpty, reason: 'the key route is not needed');
    expect(b.notes.join(' '), contains('Read 1 PDF attachment'));
  });

  test('with a key, the public listing is still tried first (it saves the key\'s small quota)', () async {
    final net = Net();
    await brief(net, key: true);
    expect(net.calls.where((c) => c.contains('api.sam.gov')), isEmpty);
    expect(net.fileParts, ['Solicitation.pdf']);
  });

  test('if the public listing fails, the key route is the fallback', () async {
    final net = Net(list: 503);
    final b = await brief(net, key: true);
    expect(net.calls.any((c) => c.startsWith('https://api.sam.gov/opportunities/v2/search')), isTrue);
    expect(net.fileParts, ['key.pdf']);
    expect(b.notes.join(' '), isNot(contains('Couldn\'t reach')));
  });

  test('if the public listing fails and there is no key, the description is read and the brief says so', () async {
    final net = Net(list: 400);
    final b = await brief(net);
    expect(net.fileParts, isEmpty);
    expect(b.notes.join(' '), contains("Couldn't reach SAM.gov's attachment listing"));
    expect(b.findings.single.verified, isTrue);
  });

  test('a file listed over 60 MB is skipped without downloading it', () async {
    final net = Net(listBody: listing([att('huge.pdf', rid: 'h', size: 70 * 1024 * 1024), att('ok.pdf', rid: 'o', order: 2)]));
    final b = await brief(net);
    expect(net.calls.where((c) => c.contains('/files/h/')), isEmpty);
    expect(net.fileParts, ['ok.pdf']);
    expect(b.notes.join(' '), contains('Read the most useful files first, up to 60 MB; 1 more is on SAM.gov.'));
  });

  test('every file is read, not just 4: the work statement first, then newest first, wage tables last', () async {
    final net = Net(listBody: listing([
      att('Statement_of_Work.pdf', rid: 'sow', order: 1),
      for (var i = 2; i <= 7; i++) att('f$i.pdf', rid: 'r$i', order: i),
      att('B03_Wage_Determination.pdf', rid: 'wd', order: 8),
    ]));
    final b = await brief(net);
    expect(net.fileParts, ['Statement_of_Work.pdf', 'f7.pdf', 'f6.pdf', 'f5.pdf', 'f4.pdf', 'f3.pdf', 'f2.pdf', 'B03_Wage_Determination.pdf']);
    expect(b.notes.join(' '), isNot(contains('on SAM.gov')), reason: 'nothing was left out');
  });

  test('the key route reads every file up to the budget, ranked once the names are known', () async {
    final big = List<int>.filled(3000, 32);
    final client = MockClient((req) async => http.Response.bytes(big, 200, headers: {'content-type': 'application/pdf'}));
    final got = await SamClient('k', client: client).downloadAttachments([
      for (final name in ['Sol_Amd_0001.pdf', 'WD_2015-5599.pdf', 'PWS.pdf', 'Questions.pdf']) 'https://files.example/$name',
    ], maxTotal: 10000);
    expect(got.map((f) => f.name), ['PWS.pdf', 'Sol_Amd_0001.pdf', 'WD_2015-5599.pdf'], reason: 'the 4th would pass the budget');
  });

  test('Word and Excel files are not downloaded and don\'t use up the budget', () async {
    final net = Net(listBody: listing([
      att('Wage determination.docx', rid: 'w', order: 9),
      att('Price sheet.xlsx', rid: 'x', order: 8),
      for (var i = 1; i <= 4; i++) att('f$i.pdf', rid: 'r$i', order: i),
    ]));
    final b = await brief(net);
    expect(net.calls.where((c) => c.contains('/files/w/') || c.contains('/files/x/')), isEmpty);
    expect(net.fileParts, ['f4.pdf', 'f3.pdf', 'f2.pdf', 'f1.pdf']);
    expect(b.notes.join(' '), contains('Skipped 2 attachments the phone can\'t read'));
  });

  test('the web build (no public client, no key) reads the description and says why', () async {
    final net = Net();
    final b = await brief(net, public: false);
    expect(net.calls.where((c) => !c.endsWith('/chat/completions')), isEmpty);
    expect(b.notes.join(' '), contains("can't fetch SAM.gov attachments"));
  });

  test('made-up demo notices never call SAM.gov', () async {
    final net = Net();
    await BriefService(ember: EmberClient(apiKey: 'k', client: net.client), samPublic: SamPublic(client: net.client))
        .run(const Notice(id: 'demo-01', noticeId: 'demo-01', title: 't', summary: 's', category: 'Custodial', description: 'x', demo: true), profile: 'p', today: DateTime(2026, 11, 26));
    expect(net.calls.where((c) => c.contains('sam.gov')), isEmpty);
  });
}
