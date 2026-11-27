// End-to-end checks from docs/BUILD_PLAN.md (M4, M5) against a fake Ember.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsData, SemanticsNode;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/models/ask.dart';
import 'package:public_purse/models/memory.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/screens/ask_sheet.dart';
import 'package:public_purse/screens/brief_screen.dart';
import 'package:public_purse/screens/category_screen.dart';
import 'package:public_purse/screens/notice_screen.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/screens/saved_screen.dart';
import 'package:public_purse/screens/settings_screen.dart';
import 'package:public_purse/services/ask_service.dart';
import 'package:public_purse/services/excerpts.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/services/settings_store.dart';
import 'package:public_purse/state/app_scope.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/theme/skin.dart';
import 'package:public_purse/ui.dart';
import 'package:public_purse/widgets/format.dart';

/// A fake Meta Model API: answers by which prompt it was sent.
MockClient fakeEmber({required Map<String, dynamic> Function(String system, String user) reply}) => MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final msgs = body['messages'] as List;
      final system = (msgs[0] as Map)['content'] as String;
      final user = '${(msgs[1] as Map)['content']}';
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'finish_reason': 'stop',
              'message': {'content': jsonEncode(reply(system, user))}
            }
          ],
          'usage': {'prompt_tokens': 3000, 'completion_tokens': 1500, 'prompt_tokens_details': {'cached_tokens': 0}},
        }),
        200,
      );
    });

Future<AppState> makeState(http.Client client, {bool key = true}) async {
  final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9), httpClient: client);
  s.loadMemoryNow();
  s.source = DataSource.demo;
  s.profile = Profile.example.copyWith(setupDone: true);
  await s.init();
  if (key) s.keys = const Keys(ember: 'test-key');
  return s;
}

Widget host(AppState s, Widget child, {Skin skin = Skin.pro}) => AppScope(
      state: s,
      child: MaterialApp(theme: buildTheme(skin), home: child),
    );

/// Every node a screen reader can reach, in tree order.
List<SemanticsData> allSemantics(WidgetTester tester) {
  final out = <SemanticsData>[];
  void visit(SemanticsNode n) {
    out.add(n.getSemanticsData());
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  visit(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return out;
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() {
    // Tall enough to show a whole brief without scrolling.
    TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher.views.first.physicalSize = const Size(1170, 6000);
  });

  testWidgets('M4: a fabricated quote shows "Check this"; the cost lands on the button and in Settings', (tester) async {
    final sem = tester.ensureSemantics();
    final client = fakeEmber(reply: (system, user) => {
          'verdict': 'BID',
          'headline': 'Nightly cleaning, San Antonio',
          'why': 'Fits your work and set-aside',
          'note': 'Worth it.',
          'findings': [
            {'text': 'Site visit is required', 'quote': 'attendance is mandatory'},
            {'text': 'Bond required', 'quote': 'a bid bond of one million dollars is required'},
          ],
          'risks': [],
          'actions': [{'text': 'Register for the site visit', 'by': '2026-11-25'}],
        });
    final s = (await tester.runAsync(() => makeState(client)))!;
    final notice = s.byId('demo-01')!;

    await tester.pumpWidget(host(s, NoticeScreen(notice: notice)));
    await settle(tester);
    expect(find.textContaining('Get bid brief · under 1¢'), findsOneWidget, reason: 'the cost is on the button');

    await tester.pumpWidget(host(s, BriefScreen(notice: notice)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await settle(tester);
    expect(find.text('Site visit is required'), findsOneWidget);
    expect(find.text('“attendance is mandatory”'), findsOneWidget);
    expect(find.textContaining('Check this'), findsOneWidget);
    expect(find.textContaining('one million dollars'), findsNothing, reason: 'an unverified quote is never shown');

    expect(s.ledger, hasLength(1));
    final cost = s.ledger.single.usd;
    expect(cost, closeTo(3000 * 0.10e-6 + 1500 * 0.50e-6, 1e-9));
    expect(find.textContaining('This read cost'), findsOneWidget);
    // A screen reader hears the warning with its finding, in one stop.
    expect(allSemantics(tester).where((d) => d.label.contains('Bond required') && d.label.contains('Check this')), hasLength(1));

    await tester.pumpWidget(host(s, const SettingsScreen()));
    await settle(tester);
    expect(find.text(usd(cost, precise: true)), findsWidgets, reason: 'the spend meter shows it');
    // With spending history: "Latest" is a heading, and each line reads with its cost.
    final all = allSemantics(tester);
    expect(all.where((d) => d.flagsCollection.isHeader && d.label == 'Latest'), hasLength(1));
    expect(all.where((d) => d.label.endsWith('\n${usd(cost, precise: true)}') && !d.label.startsWith('\n')), hasLength(1));
    expect(all.where((d) => d.label == 'Reset' && d.hasAction(SemanticsAction.tap)), hasLength(1));
    sem.dispose();
  });

  group('M5: Ask Ember', () {
    testWidgets('1. a fabricated quote is dropped and the answer says to check it', (tester) async {
      final client = fakeEmber(reply: (system, user) => {
            'status': 'answered',
            'answer': 'Yes, you need a bond.',
            'quotes': [{'quote': 'a payment bond of 100 percent is required', 'source': 'description'}],
            'follow_ups': ['How much?'],
          });
      final s = (await tester.runAsync(() => makeState(client)))!;
      await tester.pumpWidget(host(s, Scaffold(body: AskSheet(notice: s.byId('demo-01')!))));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'Do I need a bond?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await settle(tester);
      expect(find.text('Yes, you need a bond.'), findsOneWidget);
      expect(find.textContaining('payment bond of 100 percent'), findsNothing);
      expect(find.textContaining("couldn't point to the notice"), findsOneWidget);
      expect(find.textContaining('1 quote Ember gave'), findsOneWidget);
      expect(find.text(kNotAdvice), findsOneWidget);
    });

    testWidgets('2. "not stated" always offers the officer draft', (tester) async {
      final sem = tester.ensureSemantics();
      final client = fakeEmber(
        reply: (system, user) => system.contains('contracting officer')
            ? {'draft': 'Will the contractor provide all cleaning supplies?'}
            : {'status': 'not_stated', 'answer': "The notice doesn't say who provides supplies.", 'quotes': [], 'follow_ups': []},
      );
      final s = (await tester.runAsync(() => makeState(client)))!;
      await tester.pumpWidget(host(s, Scaffold(body: AskSheet(notice: s.byId('demo-01')!))));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'Who provides supplies?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await settle(tester);
      expect(find.textContaining('Not in the notice'.toUpperCase()), findsOneWidget);
      final draft = find.textContaining('Draft a question for the contracting officer');
      expect(draft, findsOneWidget);
      expect(find.textContaining("couldn't point to the notice"), findsNothing, reason: 'not stated is a real answer, not an unsupported one');
      await tester.tap(draft);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await settle(tester);
      expect(find.text('Will the contractor provide all cleaning supplies?'), findsOneWidget);
      expect(find.text('Copy it'), findsOneWidget);
      expect(s.ledger, hasLength(2), reason: 'the answer and the draft were both billed');
      // A screen reader gets the draft as text; SelectableText read as an empty edit box on the web.
      final node = tester.getSemantics(find.text('Will the contractor provide all cleaning supplies?')).getSemanticsData();
      expect(node.label, contains('Will the contractor provide all cleaning supplies?'));
      expect(node.flagsCollection.isTextField, isFalse);
      sem.dispose();
    });

    test('3. a notice with a site visit gets the site-visit question first', () {
      final demo = parseSnapshot(File('assets/sample_notices.json').readAsStringSync());
      final n = demo.notices.firstWhere((x) => x.id == 'demo-01');
      expect(suggestedQuestions(n).first, 'What happens at the Dec 3 site visit, and how do I sign up?');
      final noVisit = demo.notices.firstWhere((x) => x.siteVisit == null && x.isSolicitation && x.barriers.isEmpty);
      expect(suggestedQuestions(noVisit).first, 'Can I bid on this?');
      final sought = demo.notices.firstWhere((x) => x.isSourcesSought && x.barriers.isEmpty);
      expect(suggestedQuestions(sought).first, 'Should I reply?');
    });

    test('4. demo mode: the 3 most common questions per demo notice have saved answers', () {
      final demo = parseSnapshot(File('assets/sample_notices.json').readAsStringSync());
      final saved = jsonDecode(File('assets/demo_answers.json').readAsStringSync()) as Map<String, dynamic>;
      final answers = saved['answers'] as Map<String, dynamic>;
      final briefs = saved['briefs'] as Map<String, dynamic>;
      final missing = <String>[];
      for (final n in demo.notices) {
        // A question Ember's safety filter declined is saved as such (shown as a note, never an invented answer).
        final have = [for (final a in (answers[n.id] as List? ?? const [])) AskTurn.fromJson(a)!.question];
        for (final q in suggestedQuestions(n).take(3)) {
          if (!have.contains(q)) missing.add('${n.id}: $q');
        }
        if (!briefs.containsKey(n.id)) missing.add('${n.id}: brief');
      }
      expect(missing, isEmpty);
    });

    testWidgets('with no key, a saved answer still works and free text asks for a key', (tester) async {
      final s = (await tester.runAsync(() => makeState(MockClient((_) async => http.Response('', 500)), key: false)))!;
      final n = s.byId('demo-01')!;
      await tester.pumpWidget(host(s, Scaffold(body: AskSheet(notice: n))));
      await settle(tester);
      final first = suggestedQuestions(n).first;
      await tester.tapAt(tester.getTopLeft(find.text(first)) + const Offset(8, 8));
      await settle(tester);
      expect(find.text('saved answer'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Something nobody asked?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await settle(tester);
      expect(find.textContaining('Add your Meta Model API key'), findsOneWidget);
      expect(s.ledger, isEmpty);
    });
  });

  testWidgets('M6: the demo shows an amended alert; the watchlist keeps a notice that left the data', (tester) async {
    final s = (await tester.runAsync(() => makeState(MockClient((_) async => http.Response('', 500)), key: false)))!;
    expect(s.alerts.where((a) => a.kind == AlertKind.amended).map((a) => a.id), contains('demo-05'));
    expect(s.unreadAlerts, greaterThan(0));
    s.toggleSave(s.byId('demo-01')!);
    s.saved['gone'] = SavedItem(id: 'gone', savedAt: DateTime(2026, 11, 20), summary: 'An older notice', due: DateTime(2026, 12, 1));
    await tester.pumpWidget(host(s, const SavedScreen()));
    await settle(tester);
    expect(find.textContaining('Amended'), findsWidgets);
    expect(find.text('An older notice'), findsOneWidget);
    expect(find.text('No longer listed'.toUpperCase()), findsOneWidget);
    await tester.tap(find.text('Mark read'));
    await settle(tester);
    expect(s.unreadAlerts, 0);
    s.unsave('gone');
    await settle(tester);
    expect(find.text('An older notice'), findsNothing);
  });

  testWidgets('Fun notice: a closed notice says Closed, and an office place says so', (tester) async {
    final s = (await tester.runAsync(() => makeState(fakeEmber(reply: (_, _) => {}))))!;
    final n = Notice.fromJson({
      'id': 'office-1', 'title': 'Snow removal', 'category': 'Grounds', 'city': 'Seattle', 'state': 'WA',
      'place_note': 'office', 'place_source': 'office', 'due': '2026-11-24',
    });
    await tester.pumpWidget(host(s, NoticeScreen(notice: n), skin: Skin.fun));
    await settle(tester);
    expect(find.text('Closed'), findsOneWidget);
    expect(find.text('days to bid'), findsNothing, reason: 'not "0 days to bid" after the due date');
    expect(find.text('Seattle (office)'), findsOneWidget, reason: 'the office is not the place of work');
  });

  group('Notice: what Ember marked', () {
    Future<AppState> state(WidgetTester tester) async => (await tester.runAsync(() => makeState(fakeEmber(reply: (_, _) => {}))))!;

    testWidgets('Pro: short passages in the notice\'s words, the catch first, jargon in plain words, the rest folded', (tester) async {
      final sem = tester.ensureSemantics();
      final s = await state(tester);
      await tester.pumpWidget(host(s, NoticeScreen(notice: s.byId('demo-01')!)));
      await settle(tester);
      expect(find.text('What Ember marked'), findsOneWidget);
      expect(find.text('Ember\'s markup'), findsNothing, reason: 'renamed: it read like a summary');
      expect(find.text('in the notice\'s own words'), findsOneWidget);
      final watch = tester.getTopLeft(find.text('WATCH OUT')).dy;
      expect(watch, lessThan(tester.getTopLeft(find.text('SIZE')).dy), reason: 'hurdles before size');
      // One screen-reader stop per passage (what it is, the notice's words, what Ember marked, Ember's note),
      // then the plain-words note as its own stop.
      expect(
          find.bySemanticsLabel(RegExp(r"^WATCH OUT\nA site visit will be held on December 3, 2026; attendance is mandatory\.\n"
              r"Ember marked: “attendance is mandatory”\nEmber's note: This is the catch\.\nBook Dec 3 today\.$")),
          findsOneWidget,
          reason: 'the passage is the whole sentence, with what Ember marked');
      expect(find.bySemanticsLabel(RegExp(r'^Site visit, in plain words: a scheduled tour')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^SIZE\nThe contractor shall provide')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Award will be made')), findsNothing, reason: 'unmarked sentences stay folded');

      await tester.tap(find.textContaining('Read the whole notice ('));
      await settle(tester);
      expect(find.bySemanticsLabel(RegExp(r'^The contractor shall provide[\s\S]*Award will be made to the lowest priced')), findsOneWidget);
      expect(find.text('Hide the whole notice'), findsOneWidget);
      sem.dispose();
    });

    testWidgets('Fun: the same passages as receipts', (tester) async {
      final sem = tester.ensureSemantics();
      final s = await state(tester);
      await tester.pumpWidget(host(s, NoticeScreen(notice: s.byId('demo-01')!), skin: Skin.fun));
      await settle(tester);
      expect(find.text('Receipts from Ember'), findsOneWidget);
      expect(find.text('Watch out'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Watch out\nA site visit[\s\S]*Ember marked: “attendance is mandatory”$')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Site visit, in plain words')), findsOneWidget);
      expect(find.textContaining('Read the whole notice ('), findsOneWidget);
      sem.dispose();
    });

    testWidgets('nothing marked: a short notice is shown whole; a long one stays folded', (tester) async {
      final sem = tester.ensureSemantics();
      final s = await state(tester);
      Notice bare(String text) => Notice.fromJson({'id': 'bare', 'title': 'Mowing', 'category': 'Grounds', 'description': text});
      await tester.pumpWidget(host(s, NoticeScreen(notice: bare('Mow the lawn at the reserve center twice a month.'))));
      await settle(tester);
      expect(find.textContaining('Here it is in full'), findsOneWidget);
      expect(find.bySemanticsLabel('Mow the lawn at the reserve center twice a month.'), findsOneWidget);
      expect(find.textContaining('Read the whole notice'), findsNothing);

      await tester.pumpWidget(host(s, NoticeScreen(notice: bare(List.filled(120, 'The government is under no obligation.').join(' ')))));
      await settle(tester);
      expect(find.textContaining('or read it below'), findsOneWidget);
      expect(find.text('Read the whole notice (720 words)'), findsOneWidget);
      sem.dispose();
    });

    // A notice the pipeline cut at its limit, with hurdles and jargon, on a small phone set to 200% text (drawn at the app's 130%).
    final cutNotice = Notice.fromJson({
      'id': 'cut', 'title': 'Custodial', 'category': 'Custodial', 'state': 'WV',
      'barriers': ['Service Contract Act'],
      'evidence': [
        {'field': 'barriers', 'quote': 'Service Contract Act'},
        {'field': 'barriers', 'quote': 'the small business prime must perform at least 50% of the work themselves'},
        {'field': 'scale', 'quote': 'base year plus 4, 12-months'},
      ],
      'description': ('SPECIAL REQUIREMENTS • Service Contract Act applies. Please note that the small business prime must perform '
              'at least 50% of the work themselves. The estimated period of performance consists of base year plus 4, 12-months. '
              '${List.filled(400, 'THIS SOURCES SOUGHT IS FOR INFORMATIONAL PURPOSES ONLY').join(' ')}')
          .substring(0, kDescriptionLimit),
    });

    for (final skin in Skin.values) {
      testWidgets('${skin.name}: a cut notice says so, and a 320 px phone at 200% text doesn\'t overflow', (tester) async {
        tester.view.physicalSize = const Size(960, 9000);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final s = await state(tester);
        await tester.pumpWidget(host(s, NoticeScreen(notice: cutNotice), skin: skin));
        await settle(tester);
        expect(find.textContaining('Read the notice text (first '), findsOneWidget);
        expect(find.textContaining('Read the whole notice'), findsNothing, reason: 'the pipeline kept only the start');
        await tester.ensureVisible(find.textContaining('Read the notice text'));
        await settle(tester);
        await tester.tap(find.textContaining('Read the notice text'));
        await settle(tester);
        await tester.ensureVisible(find.textContaining('The notice goes on'));
        await settle(tester);
        expect(find.textContaining('The notice goes on'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('Notice: "Also in the file" can still be selected and copied (an email, say)', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final s = (await tester.runAsync(() => makeState(fakeEmber(reply: (_, _) => {}))))!;
    await tester.pumpWidget(host(s, NoticeScreen(notice: s.byId('demo-01')!)));
    await settle(tester);
    final email = find.textContaining('officer@example.com');
    await tester.ensureVisible(email);
    await settle(tester);
    await tester.longPress(email);
    await settle(tester);
    await tester.tap(find.text('Select all'));
    await settle(tester);
    await tester.tap(find.text('Copy'));
    await settle(tester);
    expect(copied, contains('officer@example.com'));
  });

  group('Screen reader', () {
    List<SemanticsData> nodes(WidgetTester tester) => allSemantics(tester);

    const headers = {
      Skin.pro: ['Nightly cleaning of a 42,000 sq ft federal office', 'At a glance', "What Ember marked\nin the notice's own words",
        'Past awards like this', 'MOST RECENT', 'Also in the file', 'Attachments\nfrom SAM.gov, newest first'],
      Skin.fun: ['Nightly cleaning of a 42,000 sq ft federal office', "Receipts from Ember\nin the notice's own words",
        'Who won before', 'Most recent', 'More details', 'Files on SAM.gov'],
    };

    for (final skin in Skin.values) {
      testWidgets('${skin.name} notice: one stop per part, and only section titles are headings', (tester) async {
        tester.view.physicalSize = const Size(1170, 15000);
        final sem = tester.ensureSemantics();
        final s = (await tester.runAsync(() => makeState(fakeEmber(reply: (_, _) => {}))))!;
        await tester.pumpWidget(host(s, NoticeScreen(notice: s.byId('demo-01')!), skin: skin));
        await settle(tester);
        final all = nodes(tester);
        expect([for (final d in all) if (d.flagsCollection.isHeader) d.label], headers[skin],
            reason: 'a heading flag on a merged block made the whole screen read as one heading');
        expect(all.where((d) => d.label.contains('Response due') && d.label.contains('Past awards')), isEmpty);
        expect(all.where((d) => d.label.contains('As posted') && d.label.contains('CASE FILE')), isEmpty);
        // At a glance: one stop per fact.
        expect(all.where((d) => d.label == (skin == Skin.pro ? 'Time left 17 days' : 'Clearance: None needed')), hasLength(1));
        // Also in the file: the name and its value in one stop, the value still selectable.
        expect(all.where((d) => d.label == 'Agency\nFederal office building'), hasLength(1));
        // SelectableText reads as an empty, unnamed edit box on the web; these are plain (selectable) text.
        expect(all.where((d) => d.flagsCollection.isTextField), isEmpty, reason: 'nothing on the Notice screen is an edit box');
        sem.dispose();
      });
    }
    const briefHeaders = {
      Skin.pro: ['Bid brief', 'Findings', 'Action items\n0 of 3 done'],
      Skin.fun: ['Your brief', 'Your 3 moves\n0 of 3 done', 'What Ember found'],
    };

    for (final skin in Skin.values) {
      testWidgets('${skin.name} brief: the memo reads part by part, not as one long stop', (tester) async {
        tester.view.physicalSize = const Size(1170, 15000);
        final sem = tester.ensureSemantics();
        final s = (await tester.runAsync(() => makeState(fakeEmber(reply: (_, _) => {}), key: false)))!;
        await tester.pumpWidget(host(s, BriefScreen(notice: s.byId('demo-01')!), skin: skin));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await settle(tester);
        final all = nodes(tester);
        expect([for (final d in all) if (d.flagsCollection.isHeader) d.label], briefHeaders[skin]);
        expect(all.map((d) => d.label.length).reduce(math.max), lessThan(300), reason: 'it was one 1,358-character stop');
        if (skin == Skin.pro) {
          expect(all.where((d) => d.label == "TO\nMaria, owner · Maria's Clean Co."), hasLength(1), reason: 'a memo line with its value');
          expect(all.where((d) => d.label == 'Ember recommends MAYBE'), hasLength(1));
        }
        expect(all.where((d) => d.label == 'High risk: Site visit is in 8 days'), hasLength(1), reason: 'a risk with its level');
        expect(all.where((d) => d.label.contains('Mandatory site visit December 3, 2026\nThe notice says: A site visit will be held')),
            hasLength(1), reason: 'a finding with its quote, in one stop');
        final item = all.where((d) => d.label.startsWith('Attend mandatory site visit')).single;
        expect(item.hasAction(SemanticsAction.tap), isTrue, reason: 'checklist items still tick');
        sem.dispose();
      });
    }
    for (final skin in Skin.values) {
      testWidgets('${skin.name} settings: fields carry their names, the spend is said once, no long stops', (tester) async {
        tester.view.physicalSize = const Size(1170, 15000);
        final sem = tester.ensureSemantics();
        final s = (await tester.runAsync(() => makeState(fakeEmber(reply: (_, _) => {}))))!;
        await tester.pumpWidget(host(s, const SettingsScreen(), skin: skin));
        await settle(tester);
        final all = nodes(tester);
        expect([for (final d in all) if (d.flagsCollection.isHeader) d.label],
            skin == Skin.pro ? ['Settings', '01\nYour business', '02\nLook', '03\nSpend', '04\nKeys', '05\nData'] : ['Settings', 'Look', 'Keys', 'Data']);
        expect(all.map((d) => d.label.length).reduce(math.max), lessThan(250), reason: 'it was one 689-character stop');
        expect(all.where((d) => d.label.contains('Counted from') && d.label.contains('Kept in this phone')), isEmpty);
        // Each field is named on the field itself, not only by its placeholder.
        final fields = [for (final d in all) if (d.flagsCollection.isTextField) d.label.split('\n').first];
        expect(fields, ['Meta Model API key', 'SAM.gov API key', 'Link to a notices.json file']);
        expect(all.where((d) => d.tooltip == 'Show keys' && d.hasAction(SemanticsAction.tap)), hasLength(2), reason: 'still its own button');
        expect(all.where((d) => d.label.contains(r'$10.00 left')), hasLength(1), reason: 'the meter is said once');
        sem.dispose();
      });

      testWidgets('${skin.name} category: the chart is one described stop, its dots still tap', (tester) async {
        tester.view.physicalSize = const Size(1170, 15000);
        final sem = tester.ensureSemantics();
        final s = (await tester.runAsync(() => makeState(fakeEmber(reply: (_, _) => {}))))!;
        await tester.pumpWidget(host(s, const CategoryScreen(category: 'Custodial'), skin: skin));
        await settle(tester);
        final all = nodes(tester);
        expect([for (final d in all) if (d.flagsCollection.isHeader) d.label], ['Custodial', 'Best bets\n11 in the sweet spot', 'Top 3 picks']);
        expect(all.map((d) => d.label.length).reduce(math.max), lessThan(400), reason: 'it was one 642-character stop');
        if (skin == Skin.pro) {
          expect(all.where((d) => d.label == '39 open'), hasLength(1));
          expect(all.where((d) => d.label.startsWith("Ember's read\nMostly nightly office cleaning.")), hasLength(1));
        }
        expect(all.where((d) => d.label.startsWith('Best bets chart: 39 notices')), hasLength(1));
        for (final tick in ['easy', 'hard', 'today', '1 wk', 'SWEET SPOT', 'Sweet spot']) {
          expect(all.where((d) => d.label.split('\n').contains(tick)), isEmpty, reason: 'axis words are for the eye: $tick');
        }
        final pick = all.where((d) => d.label.startsWith('Pick 1: ')).first;
        expect(pick.hasAction(SemanticsAction.tap), isTrue, reason: 'chart dots still open their notice');
        sem.dispose();
      });

      for (final view in [CategoryView.near, CategoryView.due, CategoryView.us]) {
        testWidgets('${skin.name} category ${view.name}: no long stops', (tester) async {
          tester.view.physicalSize = const Size(1170, 15000);
          final sem = tester.ensureSemantics();
          final s = (await tester.runAsync(() => makeState(fakeEmber(reply: (_, _) => {}))))!;
          await tester.pumpWidget(host(s, CategoryScreen(category: 'Custodial', initial: view), skin: skin));
          await settle(tester);
          expect(nodes(tester).map((d) => d.label.length).reduce(math.max), lessThan(400));
          sem.dispose();
        });
      }
    }
    // Explore and Saved, opened the way the app opens them (debug links, demo data).
    Future<void> openLinked(WidgetTester tester, Map<String, String> link) async {
      tester.view.physicalSize = const Size(1170, 15000);
      final st = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9));
      st.loadMemoryNow();
      DebugLink(params: link).applyTo(st);
      await tester.runAsync(st.init);
      DebugLink(params: link).applyAfterLoad(st);
      await tester.pumpWidget(PublicPurseApp(state: st, link: DebugLink(params: link)));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    for (final skin in Skin.values) {
      testWidgets('${skin.name} explore: the masthead is read, the search field is named, headings hold no buttons', (tester) async {
        final sem = tester.ensureSemantics();
        await openLinked(tester, {'screen': 'explore', 'skin': skin.name, 'data': 'demo'});
        final all = nodes(tester);
        expect([for (final d in all) if (d.flagsCollection.isHeader) d.label],
            skin == Skin.pro ? ['Public Purse', "Today's lead", 'By the numbers', 'Your lines of work'] : ['Morning, Maria', 'Quick picks', 'Pick your lane']);
        // It was named by every line above it, and by only its placeholder once you typed.
        expect([for (final d in all) if (d.flagsCollection.isTextField) d.label.split('\n').first], ['Search notices']);
        if (skin == Skin.pro) {
          expect(all.where((d) => d.label.startsWith('The Morning Bulletin. Texas edition, data from')), hasLength(1),
              reason: 'the masthead line was on a zero-size node, which Flutter drops');
          expect(all.where((d) => d.label.contains('LINE OF WORK')), isEmpty, reason: 'column titles are for the eye');
        } else {
          expect(all.where((d) => d.label.startsWith('Overnight, Ember read') && d.label.contains('look winnable for you')), hasLength(1));
        }
        expect(all.where((d) => d.label.startsWith('Custodial: 39 open') && d.hasAction(SemanticsAction.tap)), hasLength(1));
        sem.dispose();
      });

      testWidgets('${skin.name} saved: the heading is the title, "Mark read" stays a button', (tester) async {
        final sem = tester.ensureSemantics();
        await openLinked(tester, {'screen': 'saved', 'save': 'demo-01,demo-05', 'skin': skin.name, 'data': 'demo'});
        final all = nodes(tester);
        expect([for (final d in all) if (d.flagsCollection.isHeader) d.label],
            skin == Skin.pro ? ['Alerts and watchlist\nSaved', '01\nOvernight', '02\nYour watchlist'] : ['Saved\n2 new', 'Saved\n2 notices']);
        expect(all.where((d) => d.label == 'Mark read' && d.hasAction(SemanticsAction.tap)), hasLength(1));
        expect(all.where((d) => d.label == 'Amended'), isEmpty, reason: 'the card already reads "Amended: ..."');
        sem.dispose();
      });
    }
  });
}
