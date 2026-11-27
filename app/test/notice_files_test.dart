// The Notice screen's list of files on SAM.gov: what each one is, whether Ember
// reads it (the same rule the download follows), and one listing per notice per
// session that the brief and Ask reuse.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/screens/notice_screen.dart';
import 'package:public_purse/services/attachments.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/services/settings_store.dart';
import 'package:public_purse/services/sam_client.dart';
import 'package:public_purse/state/app_scope.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/theme/skin.dart';
import 'package:public_purse/ui.dart';
import 'package:public_purse/widgets/format.dart';
import 'package:public_purse/widgets/notice_files.dart';

import 'android_scaler.dart';
import 'app_fonts.dart';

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

/// Seven files, newest first: Ember reads the six PDFs, not the Word file.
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

/// SAM.gov's public endpoints. [failList] listings fail first; [failFile] won't
/// download; [big] is a file that downloads with that many bytes; while
/// [holdFiles] is set, downloads wait for it.
class Sam {
  Sam({this.files, this.failList = 0, this.failFile, this.listStatus = 503, this.hold, this.big, this.holdFiles});
  Completer<void>? holdFiles;
  List<(String, int)>? files;
  int failList;
  final int listStatus;
  final String? failFile;
  final (String, int)? big;

  /// While set, listings wait for it (a slow SAM.gov).
  Completer<void>? hold;

  /// Downloads fail (the listing itself may be from earlier).
  bool offline = false;
  int listings = 0, keyDownloads = 0;
  final downloads = <String>[];

  late final client = MockClient((req) async {
    final u = req.url.toString();
    if (req.url.path.endsWith('/resources')) {
      listings++;
      final body = listing(files ?? seven); // what SAM.gov had when asked
      await hold?.future;
      if (failList > 0) {
        failList--;
        return http.Response('', listStatus);
      }
      return http.Response(body, 200);
    }
    final m = RegExp(r'/files/(r\d+)/download').firstMatch(u);
    if (m != null) {
      downloads.add(m.group(1)!);
      await holdFiles?.future;
      if (offline || m.group(1) == failFile) throw http.ClientException('offline');
      final body = big != null && big!.$1 == m.group(1) ? List<int>.filled(big!.$2, 32) : utf8.encode('%PDF-1.4');
      return http.Response.bytes(body, 200, headers: {'content-type': 'application/pdf'});
    }
    if (u.startsWith('https://api.sam.gov/opportunities/v2/search')) {
      return http.Response(jsonEncode({'opportunitiesData': [{'resourceLinks': ['https://files.example/Key_Solicitation.pdf']}]}), 200);
    }
    if (u.startsWith('https://files.example/')) {
      keyDownloads++;
      return http.Response.bytes(utf8.encode('%PDF-1.4'), 200, headers: {'content-type': 'application/pdf'});
    }
    return http.Response('', 404);
  });
}

AppState state(Sam sam, {DateTime Function()? clock}) =>
    AppState(store: LocalStore(MemoryKeyValue()), persist: false, httpClient: sam.client, clock: clock ?? () => DateTime(2026, 11, 26))
      ..profile = Profile.example.copyWith(setupDone: true);

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('which files Ember reads (from the listing alone)', () {
    test('every readable file, not just 4; Word is skipped and says why; the list stays newest first', () {
      final listed = [for (final (i, (name, size)) in seven.indexed) pa(name, size, order: 7 - i)];
      final plan = SamPublic.plan(listed);
      expect([for (final f in plan) fileStatus(f)], [
        'Ember reads it',
        'Not read: Ember reads PDFs and text',
        for (var i = 0; i < 5; i++) 'Ember reads it',
      ]);
      expect(filesSummary(plan), 'Ember reads 6 of these 7 when you get a bid brief or ask a question.');
      expect([for (final i in SamPublic.readOrder(listed)) if (listed[i].readable) listed[i].name],
          ['SOW.pdf', 'Amendment_02.pdf', 'QASP.pdf', 'Solicitation.pdf', 'Old_Notice.pdf', 'Drawings.pdf'],
          reason: 'the work statement first, drawings last, newest first within each');
    });

    test('past 60 MB in all, the least useful files are the ones left out, and each says why', () {
      final plan = SamPublic.plan([
        pa('Drawings.pdf', 50 * mb, order: 5),
        pa('Huge.pdf', 70 * mb, order: 4),
        pa('SOW.pdf', 8 * mb, order: 3),
        pa('Solicitation.pdf', 5 * mb, order: 2),
        pa('B03_WD.pdf', mb, order: 1),
      ]);
      expect([for (final f in plan) fileStatus(f)], ['Not read: past 60 MB in all', 'Not read: over 60 MB', 'Ember reads it', 'Ember reads it', 'Ember reads it']);
    });

    test('files are ranked by what they say about the job (real SAM.gov names)', () {
      const scope = [
        'Statement_of_Work.pdf',
        'A04_Statement_of_Work_Caliente_Janitorial.pdf',
        'Attachment 1_637 TRSS CARPET CLEANING_FA301627Q0012_ PWS_04Nov26_v1.pdf',
        'PJ SOW FY27.pdf',
        '2.4.1-A00002_Attachment 1 - SOW_Clean.pdf',
        'Attachment_2_UNR_WFO_Floor_Plan_layout_0003.pdf',
        'Attachment 2_637 TRSS CARPET CLEANING_FA301627Q0012_Bldg Layout.pdf',
        'A06_Bid_Schedule_L3926Q0031_updated_0001.xlsx',
        'B. CLIN - Pikes Peak Janitorial.docx',
        'Cleaning Specifications.pdf',
        'PWS and Section I Clauses.pdf',
        'Wage Determination and PWS.pdf',
        'Statement of Need.pdf',
        'Scope.pdf',
        'SOWClean.pdf',
      ];
      const middle = [
        'Sol_1305M327Q0049_Amd_0003.pdf',
        'Questions_and_Answers_Part_2_of_2_0002.pdf',
        'Combined Synopsis Solicitation_36C78627Q0023_final.pdf',
        'Solicitation Amendment FA301627Q00120001 SF 30.pdf',
        'Caliente_Field_Station_Building_0001.pdf',
        'Special Notice.pdf',
        'Window Washing.pdf',
        'Solicitation with Provisions and Clauses.pdf',
        'SF1449_W9126G27Q0011.pdf',
      ];
      const last = [
        'B03_Wage_Determination_2015-5599_Rv_32.pdf',
        'B03_-_WD.pdf',
        'WD 2015-4389 Rev 35.pdf',
        'Attachment 3_637 TRSS CARPET CLEANING_FA301627Q0012_WD No 2015-5253_31.pdf',
        'D. SCA Wage Determination 2015-5417.pdf',
        'EXPRESS-NDAA-CERTIFICATION-4.2026.pdf',
        'Clauses - Overseas Commercial Item - Update NDAA FAR 52.pdf',
        '2.2.1-Attachment 2 - Terms and Conditions.pdf',
        'Provision_Pkt__L3926Q0031_updated_0001.pdf',
        'Attachment 4_637 TRSS CARPET CLEANING_FA301627Q0012_Base Access Guest Information and Map.pdf',
        'Drawings.pdf',
        'WD2015-5599Rev32.pdf',
        'Wage Rates.pdf',
        'General Decision TX20260001.pdf',
        'Certification of Site Visit.pdf',
      ];
      expect({for (final n in scope) n: fileRank(n)}, {for (final n in scope) n: 0});
      expect({for (final n in middle) n: fileRank(n)}, {for (final n in middle) n: 1});
      expect({for (final n in last) n: fileRank(n)}, {for (final n in last) n: 2});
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

  group('the caps hold on the bytes that arrive, not the listed sizes', () {
    final big = List<int>.filled(7 * mb, 32);
    MockClient files({required bool declared}) => MockClient.streaming((req, _) async {
          final body = [for (var i = 0; i < big.length; i += 64 * 1024) big.sublist(i, math.min(i + 64 * 1024, big.length))];
          return http.StreamedResponse(Stream.fromIterable(body), 200, contentLength: declared ? big.length : null, headers: {'content-type': 'application/pdf'});
        });

    for (final declared in [true, false]) {
      test('four PDFs listed as 0 bytes, 7 MB each (${declared ? 'with' : 'without'} a length): the budget still holds', () async {
        final got = await SamPublic(client: files(declared: declared)).download([for (var i = 4; i > 0; i--) pa('f$i.pdf', 0, order: i)], maxTotal: 20 * mb);
        // Four download at once from one budget: which two finish depends on timing.
        expect([got.files.length, got.tooBig], [2, 2]);
      });
    }

    test('a file listed small but over the budget is too big, not "wouldn\'t download"', () async {
      final got = await SamPublic(client: files(declared: false)).download([pa('f.pdf', 10)], maxTotal: 1 * mb);
      expect([got.files.length, got.tooBig, got.failed], [0, 1, 0]);
    });
  });

  test('a big file that doesn\'t fit doesn\'t stop smaller ones after it', () {
    final plan = SamPublic.plan([pa('a.pdf', 7 * mb, order: 5), pa('b.pdf', 7 * mb, order: 4), pa('c.pdf', 7 * mb, order: 3), pa('d.pdf', mb, order: 2), pa('e.pdf', mb, order: 1)], maxTotal: 20 * mb);
    expect([for (final f in plan) f.read], [true, true, false, true, true]);
  });

  test('other notices\' downloads are let go once the files kept pass 60 MB (the newest stays)', () async {
    final s = state(Sam(big: ('r4', 31 * mb)));
    const other = Notice(id: 's-2', noticeId: 'abc123', title: 't', summary: 's', category: 'Custodial');
    await s.attachmentsFor(notice);
    await Future<void>.delayed(Duration.zero);
    expect(s.attachmentsKnown(notice.id)?.bytes, greaterThan(31 * mb));
    await s.attachmentsFor(other);
    await Future<void>.delayed(Duration.zero);
    expect([s.attachmentsKnown(notice.id), s.attachmentsKnown(other.id)?.pdfs.first.name], [null, 'SOW.pdf']);
  });

  test('a notice let go while its files download stops them, and the key route isn\'t tried for it', () async {
    final sam = Sam(holdFiles: Completer<void>());
    final s = state(sam)..keys = const Keys(sam: 'k');
    Notice other(String id) => Notice(id: id, noticeId: 'abc123', title: 't', summary: 's', category: 'Custodial');
    final first = s.attachmentsFor(notice);
    for (final id in ['b', 'c', 'd']) {
      s.attachmentsFor(other(id)); // the 4th notice lets the 1st go
    }
    sam.holdFiles!.complete();
    final b = await first;
    expect([b.reached, b.count, sam.keyDownloads], [false, 0, 0]);
    await Future<void>.delayed(Duration.zero);
    expect(s.attachmentsKnown(notice.id), isNull);
  });

  test('stale files for other notices are let go on the next fetch, not held for days', () async {
    var now = DateTime(2026, 11, 27, 9);
    final s = state(Sam(), clock: () => now);
    const other = Notice(id: 's-2', noticeId: 'abc123', title: 't', summary: 's', category: 'Custodial');
    await s.attachmentsFor(notice);
    await Future<void>.delayed(Duration.zero);
    final one = s.keptFileBytes;
    expect(one, greaterThan(0));
    now = now.add(const Duration(minutes: 31));
    await s.attachmentsFor(other);
    await Future<void>.delayed(Duration.zero);
    expect(s.keptFileBytes, one, reason: 'only the new notice\'s files');
  });

  group('downloads that fail after an earlier listing (went offline)', () {
    test('no key: not kept, and it says SAM.gov wasn\'t reached', () async {
      final sam = Sam();
      final s = state(sam);
      await s.listFiles(notice);
      sam.offline = true;
      final b = await s.attachmentsFor(notice);
      expect(b.reached, isFalse);
      expect(b.notes.single, contains("Couldn't reach SAM.gov to download the attachments"));
      await Future<void>.delayed(Duration.zero);
      expect(s.attachmentsKnown(notice.id), isNull, reason: 'the next brief tries again');
    });

    test('with a key: the key route is the fallback', () async {
      final sam = Sam();
      final s = state(sam)..keys = const Keys(sam: 'k');
      await s.listFiles(notice);
      sam.offline = true;
      final b = await s.attachmentsFor(notice);
      expect([b.reached, sam.keyDownloads, b.names.single], [true, 1, 'Key_Solicitation.pdf']);
    });
  });

  test('the download reads what the plan picks and marks one that fails', () async {
    final sam = Sam(failFile: 'r3');
    final pub = SamPublic(client: sam.client);
    final got = await pub.download(await pub.list('abc123'));
    expect(sam.downloads.toSet(), {'r4', 'r7', 'r3', 'r2', 'r1', 'r5'}, reason: 'the Word file isn\'t downloaded');
    expect(sam.downloads.first, 'r4', reason: 'the work statement first');
    expect(got.files.map((f) => f.name), ['SOW.pdf', 'Amendment_02.pdf', 'Solicitation.pdf', 'Old_Notice.pdf', 'Drawings.pdf']);
    expect(got.listed.map(fileStatus).toList()[4], "Not read: it wouldn't download");
    expect([got.failed, got.unreadable, got.tooBig], [1, 1, 0]);
  });

  group('one listing per notice per session', () {
    test('the brief and Ask reuse the Notice screen\'s listing', () async {
      final sam = Sam();
      final s = state(sam);
      final a = await s.listFiles(notice)!;
      expect(identical(a, await s.listFiles(notice)), isTrue);
      final bundle = await s.attachmentsFor(notice);
      expect(sam.listings, 1);
      expect(bundle.listed.where((f) => f.read).map((f) => f.file.name), ['Amendment_02.pdf', 'Drawings.pdf', 'SOW.pdf', 'QASP.pdf', 'Solicitation.pdf', 'Old_Notice.pdf']);
    });

    test('a failed listing isn\'t kept, so Try again asks again', () async {
      final sam = Sam(failList: 1);
      final s = state(sam);
      await expectLater(s.listFiles(notice)!, throwsA(isA<SamPublicException>()));
      await Future<void>.delayed(Duration.zero);
      expect(await s.listFiles(notice)!, hasLength(7));
      expect(sam.listings, 2);
    });

    test('Get bid brief while the list is still loading: one request, not two', () async {
      final sam = Sam(hold: Completer<void>());
      final s = state(sam);
      final list = s.listFiles(notice)!;
      final bundle = s.attachmentsFor(notice);
      await Future<void>.delayed(Duration.zero);
      sam.hold!.complete();
      expect(await list, hasLength(7));
      expect((await bundle).count, 6);
      expect(sam.listings, 1);
    });

    test('if the shared listing fails, the brief still falls back to the key route', () async {
      final sam = Sam(failList: 1);
      final s = state(sam)..keys = const Keys(sam: 'k');
      final list = s.listFiles(notice)!;
      final bundle = await s.attachmentsFor(notice);
      await expectLater(list, throwsA(isA<SamPublicException>()));
      expect(sam.listings, 1, reason: 'the brief waited for the same listing');
      expect(bundle.notes.join(' '), isNot(contains("Couldn't reach SAM.gov's attachment listing")), reason: 'with a key there is a second way in');
    });

    test('after 30 minutes the list and the downloads are fetched again (amendments add files)', () async {
      var now = DateTime(2026, 11, 26, 9);
      final sam = Sam();
      final s = state(sam, clock: () => now);
      await s.listFiles(notice);
      await s.attachmentsFor(notice);
      now = now.add(const Duration(minutes: 29));
      await s.listFiles(notice);
      expect([sam.listings, s.attachmentsKnown(notice.id)?.count], [1, 6], reason: 'still fresh');

      sam.files = [('Amendment_03.pdf', 1024), ...seven];
      now = now.add(const Duration(minutes: 2));
      expect(s.attachmentsKnown(notice.id), isNull, reason: 'stale downloads are not shown as current');
      expect(await s.listFiles(notice), hasLength(8));
      expect(sam.listings, 2);
      final again = await s.attachmentsFor(notice);
      expect(again.listed.first.file.name, 'Amendment_03.pdf');
      expect(sam.listings, 2, reason: 'the new download reuses the new listing');
    });

    test('a listing that was forgotten mid-flight can\'t overwrite the newer one', () async {
      var now = DateTime(2026, 11, 26, 9);
      final sam = Sam(hold: Completer<void>());
      final s = state(sam, clock: () => now);
      final first = s.listFiles(notice)!;
      await pumpEventQueue();
      expect(sam.listings, 1, reason: 'the first request reached SAM.gov before the files changed');
      now = now.add(const Duration(hours: 1));
      sam.files = [('New.pdf', 10)];
      final hold = sam.hold!;
      sam.hold = null;
      expect(await s.listFiles(notice)!, hasLength(1));
      hold.complete();
      await first;
      expect(s.filesListed(notice.id)!.single.name, 'New.pdf');
    });

    test('at most 40 notices\' lists are kept', () async {
      final s = state(Sam());
      for (var i = 0; i < 41; i++) {
        s.listFiles(Notice(id: 'n$i', noticeId: 'abc123', title: 't', summary: 's', category: 'c'));
      }
      await Future<void>.delayed(Duration.zero);
      expect(s.filesListed('n0'), isNull);
      expect(s.filesListed('n40'), isNotNull);
    });

    test('a listing arriving doesn\'t rebuild every screen (only fileListings ticks)', () async {
      final s = state(Sam());
      var rebuilt = 0;
      s.addListener(() => rebuilt++);
      await s.listFiles(notice);
      await Future<void>.delayed(Duration.zero);
      expect([rebuilt, s.fileListings.value], [0, 1]);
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
      expect(s.attachmentTokens(notice.id), AttachmentBundle.tokensFor((1.2 * mb).round() + 12 * mb + 300 * 1024 + 200 * 1024 + 900 * 1024 + 100 * 1024));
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
        expect(find.textContaining('Ember reads it'), findsNWidgets(6));
        expect(find.textContaining('Not read: Ember reads PDFs and text'), findsOneWidget);
        expect(find.textContaining('Ember reads 6 of these 7'), findsOneWidget);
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
      expect(find.textContaining('Ember reads 5 of these 7'), findsOneWidget);
      expect(sam.listings, 1);
    });

    testWidgets('SAM.gov unreachable: an amber note and Try again', (tester) async {
      final sam = Sam(failList: 1);
      await open(tester, sam);
      expect(find.textContaining("Couldn't reach SAM.gov's list of files"), findsOneWidget);
      sam.hold = Completer<void>();
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Checking SAM.gov for files…'), findsOneWidget, reason: 'the retry shows it is working');
      expect(find.textContaining("Couldn't reach"), findsNothing);
      sam.hold!.complete();
      await settle(tester);
      expect(find.text('Solicitation.pdf'), findsOneWidget);
      expect(sam.listings, 2);
    });

    testWidgets('SAM.gov doesn\'t know the notice (400): says so, not "couldn\'t reach"', (tester) async {
      await open(tester, Sam(failList: 1, listStatus: 400));
      expect(find.textContaining("doesn't know this notice"), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('a long list shows 8 and every file Ember reads, then all on request', (tester) async {
      final many = [for (var i = 0; i < 10; i++) ('Drawing_$i.dwg', 1024), ('Solicitation.pdf', 1024), for (var i = 0; i < 20; i++) ('Sheet_$i.dwg', 1024)];
      await open(tester, Sam(files: many));
      expect(find.text('Solicitation.pdf'), findsOneWidget, reason: 'the 11th row, but Ember reads it');
      expect(find.text('Sheet_0.dwg'), findsNothing);
      await tester.tap(find.text('Show all 31 files'));
      await settle(tester);
      expect(find.text('Sheet_19.dwg'), findsOneWidget);
      expect(find.text('Show fewer'), findsOneWidget);
    });

    testWidgets('thirty PDFs Ember reads: collapsed shows 16, then all on request', (tester) async {
      await open(tester, Sam(files: [for (var i = 0; i < 30; i++) ('Page_$i.pdf', 1024)]));
      expect(find.text('Page_15.pdf'), findsOneWidget);
      expect(find.text('Page_16.pdf'), findsNothing);
      expect(find.textContaining('Ember reads all 30'), findsOneWidget);
      await tester.tap(find.text('Show all 30 files'));
      await settle(tester);
      expect(find.text('Page_29.pdf'), findsOneWidget);
    });

    testWidgets('files Ember refused say so', (tester) async {
      final s = await open(tester, Sam());
      final b = (await tester.runAsync(() => s.attachmentsFor(notice)))!;
      b.refused(b.pdfs); // small files refused: from now on, the text only
      s.addSpend('Brief', 0.001); // a call finishing rebuilds the screen
      await settle(tester);
      expect(find.textContaining('Not read: too much for Ember at once'), findsNWidgets(6));
      expect(find.textContaining('Ember reads none of these'), findsOneWidget);
    });

    testWidgets('the brief button\'s price goes from "up to" to an estimate once the files are listed', (tester) async {
      final sam = Sam(hold: Completer<void>());
      tester.view.physicalSize = const Size(1170, 9000);
      addTearDown(tester.view.reset);
      final s = state(sam)..keys = const Keys(ember: 'k');
      await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(Skin.pro), home: const NoticeScreen(notice: notice))));
      await settle(tester);
      expect(find.textContaining('Get bid brief · up to'), findsOneWidget);
      sam.hold!.complete();
      await settle(tester);
      expect(find.textContaining('Get bid brief · up to'), findsNothing);
      expect(find.textContaining(RegExp(r'Get bid brief · (about \d+¢|under 1¢)')), findsOneWidget);
    });

    testWidgets('files from the key route: says so, doesn\'t claim they\'re all the files', (tester) async {
      final sam = Sam(failList: 99);
      final s = await open(tester, sam);
      s.keys = const Keys(sam: 'k');
      await tester.runAsync(() => s.attachmentsFor(notice));
      await settle(tester);
      expect(find.text('Key_Solicitation.pdf'), findsOneWidget);
      expect(find.textContaining('These came through your SAM.gov key'), findsOneWidget);
      expect(find.textContaining('Ember reads it when'), findsNothing);
      expect(find.textContaining('Tap a file'), findsNothing, reason: 'no public links for these');
    });

    // As main's large-text tests: real fonts, a 320 px phone, 200% text and Android's scaling.
    for (final skin in Skin.values) {
      for (final (name, scaler) in [('200%', const TextScaler.linear(2)), ('Android', const AndroidLikeScaler())]) {
        testWidgets('${skin.name}: file rows, the not-found line and Try again fit a 320 px phone at $name text', (tester) async {
          await tester.runAsync(loadAppFonts);
          tester.view.physicalSize = const Size(960, 30000);
          tester.view.devicePixelRatio = 3;
          addTearDown(tester.view.reset);
          for (final (sam, shows) in [
            (Sam(), 'Amendment_02.pdf'),
            (Sam(failList: 1, listStatus: 400), "doesn't know this notice"),
            (Sam(failList: 1), 'Try again'),
          ]) {
            final s = state(sam);
            await tester.pumpWidget(MediaQuery(
              key: ObjectKey(sam), // a fresh screen for each case
              data: MediaQueryData(size: const Size(320, 10000), textScaler: scaler),
              child: AppScope(state: s, child: MaterialApp(theme: buildTheme(skin), home: const NoticeScreen(notice: notice))),
            ));
            await settle(tester);
            expect(tester.takeException(), isNull, reason: shows);
            expect(find.textContaining(shows), findsOneWidget);
          }
        });
      }
    }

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
