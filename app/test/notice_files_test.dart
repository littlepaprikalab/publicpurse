// The Notice screen's list of files on SAM.gov: what each one is, whether Ember
// reads it (the same rule the download follows), and one listing per notice per
// session that the brief and Ask reuse.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/screens/notice_screen.dart';
import 'package:public_purse/services/attachments.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/services/sam_client.dart';
import 'package:public_purse/state/app_scope.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/theme/skin.dart';
import 'package:public_purse/ui.dart';
import 'package:public_purse/widgets/format.dart';
import 'package:public_purse/widgets/notice_files.dart';

const notice = Notice(
  id: 's-1',
  noticeId: 'abc123',
  title: 'S--JANITORIAL',
  summary: 'Nightly cleaning',
  category: 'Custodial',
  description: 'The contractor shall clean approximately 42,000 square feet.',
);

const mb = 1024 * 1024;

PublicAttachment pa(String name, int size, {int order = 1}) => PublicAttachment(name: name, resourceId: 'r$order', size: size, order: order, mime: '.${name.split('.').last}');

/// Seven files, newest first: four Ember reads, and one of each reason it doesn't.
final seven = [
  ('Amendment_02.pdf', (1.2 * mb).round()),
  ('Wage_Determination.docx', 40 * 1024),
  ('Drawings.pdf', 12 * mb),
  ('SOW.pdf', 300 * 1024),
  ('QASP.pdf', 200 * 1024),
  ('Solicitation.pdf', 900 * 1024),
  ('Old_Notice.pdf', 100 * 1024),
];

String listing(List<(String, int)> files) => jsonEncode({
      '_embedded': {
        'opportunityAttachmentList': [
          {
            'attachments': [
              for (final (i, (name, size)) in files.indexed)
                {
                  'resourceId': 'r${files.length - i}',
                  'attachmentOrder': files.length - i,
                  'name': name,
                  'type': 'file',
                  'accessLevel': 'public',
                  'accessStatus': 'public',
                  'mimeType': '.${name.split('.').last}',
                  'size': size,
                  'deletedFlag': '0',
                  'fileExists': '1',
                  'exportControlled': '0',
                }
            ]
          }
        ]
      }
    });

/// SAM.gov's public endpoints. [failList] listings fail first; [failFile] won't download.
class Sam {
  Sam({this.files, this.failList = 0, this.failFile});
  final List<(String, int)>? files;
  int failList;
  final String? failFile;
  int listings = 0;
  final downloads = <String>[];

  late final client = MockClient((req) async {
    final u = req.url.toString();
    if (u.contains('/abc123/resources')) {
      listings++;
      if (failList > 0) {
        failList--;
        return http.Response('', 503);
      }
      return http.Response(listing(files ?? seven), 200);
    }
    final m = RegExp(r'/files/(r\d+)/download').firstMatch(u);
    if (m != null) {
      downloads.add(m.group(1)!);
      if (m.group(1) == failFile) return http.Response('', 500);
      return http.Response.bytes(utf8.encode('%PDF-1.4'), 200, headers: {'content-type': 'application/pdf'});
    }
    return http.Response('', 404);
  });
}

AppState state(Sam sam) => AppState(store: LocalStore(MemoryKeyValue()), persist: false, httpClient: sam.client, clock: () => DateTime(2026, 11, 26))
  ..profile = Profile.example.copyWith(setupDone: true);

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('which files Ember reads (from the listing alone)', () {
    test('the 4 newest readable files; Word, over 8 MB and older ones are skipped, each with its reason', () {
      final listed = [for (final (i, (name, size)) in seven.indexed) pa(name, size, order: 7 - i)];
      final plan = SamPublic.plan(listed);
      expect([for (final f in plan) if (f.read) f.file.name], ['Amendment_02.pdf', 'SOW.pdf', 'QASP.pdf', 'Solicitation.pdf']);
      expect([for (final f in plan) fileStatus(f)], [
        'Ember reads it',
        'Not read: Ember reads PDFs and text',
        'Not read: over 8 MB',
        'Ember reads it',
        'Ember reads it',
        'Ember reads it',
        'Not read: Ember reads the 4 newest',
      ]);
      expect(filesSummary(plan), 'Ember reads 4 of these 7 when you get a bid brief or ask a question.');
    });

    test('20 MB in all: the file that would pass it is skipped and says so', () {
      final plan = SamPublic.plan([pa('a.pdf', 7 * mb, order: 3), pa('b.pdf', 7 * mb, order: 2), pa('c.pdf', 7 * mb, order: 1)]);
      expect([for (final f in plan) fileStatus(f)], ['Ember reads it', 'Ember reads it', 'Not read: past 20 MB in all']);
    });

    test('summaries for none and all', () {
      expect(filesSummary(SamPublic.plan([pa('a.docx', 10)])), 'Ember reads none of these, so briefs and answers use the notice text.');
      expect(filesSummary(SamPublic.plan([pa('a.pdf', 10)])), 'Ember reads it when you get a bid brief or ask a question.');
      expect(filesSummary(SamPublic.plan([pa('a.pdf', 10, order: 2), pa('b.pdf', 10)])), 'Ember reads all 2 when you get a bid brief or ask a question.');
    });

    test('kinds and sizes in plain words', () {
      expect([for (final n in ['a.pdf', 'b.DOCX', 'c.xlsx', 'd.txt', 'e.zip', 'f.dwg', 'g']) pa(n, 1).kind], ['PDF', 'Word', 'Excel', 'Text', 'ZIP', 'Drawing', 'G']);
      expect(const PublicAttachment(name: 'Notice', resourceId: 'r', size: 1, mime: '.pdf').kind, 'PDF', reason: 'no extension: the listed type');
      expect([bytesText(0), bytesText(850), bytesText(40 * 1024), bytesText((1.2 * mb).round())], ['', '1 KB', '40 KB', '1.2 MB']);
      expect(pa('a.pdf', 1, order: 9).downloadUrl, 'https://sam.gov/api/prod/opps/v3/opportunities/resources/files/r9/download');
    });
  });

  test('the download reads what the plan picks and marks one that fails', () async {
    final sam = Sam(failFile: 'r3');
    final pub = SamPublic(client: sam.client);
    final got = await pub.download(await pub.list('abc123'));
    expect(sam.downloads, ['r7', 'r4', 'r3', 'r2'], reason: 'nothing skipped by the plan is downloaded');
    expect(got.files.map((f) => f.name), ['Amendment_02.pdf', 'SOW.pdf', 'Solicitation.pdf']);
    expect(got.listed.map(fileStatus).toList()[4], "Not read: it wouldn't download");
    expect([got.failed, got.unreadable, got.tooBig, got.beyondLimit], [1, 1, 1, 1]);
  });

  group('one listing per notice per session', () {
    test('the brief and Ask reuse the Notice screen\'s listing', () async {
      final sam = Sam();
      final s = state(sam);
      final a = await s.listFiles(notice)!;
      expect(identical(a, await s.listFiles(notice)), isTrue);
      final bundle = await s.attachmentsFor(notice);
      expect(sam.listings, 1);
      expect(bundle.listed.where((f) => f.read).map((f) => f.file.name), ['Amendment_02.pdf', 'SOW.pdf', 'QASP.pdf', 'Solicitation.pdf']);
    });

    test('a failed listing isn\'t kept, so Try again asks again', () async {
      final sam = Sam(failList: 1);
      final s = state(sam);
      await expectLater(s.listFiles(notice)!, throwsA(isA<SamPublicException>()));
      await Future<void>.delayed(Duration.zero);
      expect(await s.listFiles(notice)!, hasLength(7));
      expect(sam.listings, 2);
    });

    test('made-up demo notices never ask SAM.gov', () {
      final sam = Sam();
      expect(state(sam).listFiles(Notice.fromJson({'id': 'demo-01', 'title': 'x', 'demo': true})), isNull);
      expect(sam.listings, 0);
    });

    test('once listed, the brief\'s price counts the PDFs Ember would read', () async {
      final s = state(Sam());
      expect(s.attachmentTokens(notice.id), isNull);
      await s.listFiles(notice);
      expect(s.attachmentTokens(notice.id), AttachmentBundle.tokensFor((1.2 * mb).round() + 300 * 1024 + 200 * 1024 + 900 * 1024));
    });
  });

  group('Notice screen', () {
    Future<AppState> open(WidgetTester tester, Sam sam, {Skin skin = Skin.pro, Notice n = notice}) async {
      tester.view.physicalSize = const Size(1170, 9000);
      addTearDown(tester.view.reset);
      final s = state(sam);
      await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(skin), home: NoticeScreen(notice: n))));
      await settle(tester);
      return s;
    }

    for (final skin in Skin.values) {
      testWidgets('${skin.name}: lists every file, says whether Ember reads it, and links each to SAM.gov', (tester) async {
        final semantics = tester.ensureSemantics();
        await open(tester, Sam(), skin: skin);
        expect(find.text(skin == Skin.pro ? 'Attachments' : 'Files on SAM.gov'), findsOneWidget);
        for (final (name, _) in seven) {
          expect(find.text(name), findsOneWidget);
        }
        expect(find.textContaining('Ember reads it'), findsNWidgets(4));
        expect(find.textContaining('Not read: over 8 MB'), findsOneWidget);
        expect(find.textContaining('Ember reads 4 of these 7'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp(r'^Amendment_02\.pdf\. PDF · 1\.2 MB\. Ember reads it\. Opens on SAM\.gov\.$')), findsOneWidget);
        semantics.dispose();
      });
    }

    testWidgets('after the brief downloads them, a file that failed says so', (tester) async {
      final sam = Sam(failFile: 'r3');
      final s = await open(tester, sam);
      await tester.runAsync(() => s.attachmentsFor(notice));
      await settle(tester);
      expect(find.textContaining("Not read: it wouldn't download"), findsOneWidget);
      expect(find.textContaining('Ember reads 3 of these 7'), findsOneWidget);
      expect(sam.listings, 1);
    });

    testWidgets('SAM.gov unreachable: an amber note and Try again', (tester) async {
      final sam = Sam(failList: 1);
      await open(tester, sam);
      expect(find.textContaining("Couldn't reach SAM.gov's list of files"), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Solicitation.pdf'), findsOneWidget);
      expect(sam.listings, 2);
    });

    testWidgets('no public files', (tester) async {
      await open(tester, Sam(files: const []));
      expect(find.textContaining('SAM.gov lists no public files for this notice'), findsOneWidget);
    });

    testWidgets('a made-up demo notice says it has none, without asking SAM.gov', (tester) async {
      final sam = Sam();
      await open(tester, sam, n: Notice.fromJson({'id': 'demo-01', 'title': 'x', 'summary': 'Demo', 'demo': true}));
      expect(find.textContaining('Made-up demo notices have no files'), findsOneWidget);
      expect(sam.listings, 0);
    });
  });
}
