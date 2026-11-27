// Opens every screen in both skins with the demo data and fails on any
// layout or build exception. Quiet: no output unless something breaks.
// Also the screen-reader basics on every screen, by structure, not by length (a long passage
// of a notice is still one passage): no heading wraps a button (the web build then drops the
// heading), and every heading is a title, not a merged block (those ran 5 to 40 parts).
import 'dart:convert';

import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/main.dart';
import 'package:public_purse/screens/routes.dart';
import 'package:public_purse/services/local_store.dart';
import 'package:public_purse/state/app_state.dart';
import 'package:public_purse/ui.dart';

/// SAM.gov's file listing for any notice (long names, every reason a file is skipped),
/// so a real notice lays out its attachment list; nothing else answers.
final _sam = MockClient((req) async {
  if (!req.url.path.endsWith('/resources')) return http.Response('', 404);
  Map<String, Object> f(String name, int size, int order) => {
        'resourceId': 'r$order', 'attachmentOrder': order, 'name': name, 'type': 'file', 'accessLevel': 'public',
        'accessStatus': 'public', 'mimeType': '.${name.split('.').last}', 'size': size, 'deletedFlag': '0', 'fileExists': '1',
      };
  return http.Response(
      jsonEncode({
        '_embedded': {
          'opportunityAttachmentList': [
            {
              'attachments': [
                f('Amendment_0002_Revised_Performance_Work_Statement_and_Wage_Determination_Update.pdf', 1258291, 6),
                f('Wage_Determination_2015-5191_Rev_27.docx', 40960, 5),
                f('Site_Drawings_All_Floors.pdf', 12582912, 4),
                f('SOW.pdf', 307200, 3),
                f('QASP.pdf', 204800, 2),
                f('Solicitation.pdf', 921600, 1),
                f('Old.pdf', 1024, 0),
              ]
            }
          ]
        }
      }),
      200);
});

Future<AppState> _state(Map<String, String> link) async {
  final s = AppState(store: LocalStore(MemoryKeyValue()), persist: false, clock: () => DateTime(2026, 11, 25, 9), httpClient: _sam);
  s.loadMemoryNow();
  DebugLink(params: link).applyTo(s);
  await s.init();
  DebugLink(params: link).applyAfterLoad(s);
  return s;
}

void main() {
  const screens = [
    {'screen': 'setup'},
    {'screen': 'explore'},
    {'screen': 'browse'},
    {'screen': 'category', 'view': 'best'},
    {'screen': 'category', 'view': 'near'},
    {'screen': 'category', 'view': 'due'},
    {'screen': 'category', 'view': 'us'},
    {'screen': 'notice', 'id': 'demo-01'},
    {'screen': 'brief', 'id': 'demo-01'},
    {'screen': 'ask', 'id': 'demo-01'},
    {'screen': 'where'},
    {'screen': 'search', 'q': 'cleaning near austin, no clearance'},
    {'screen': 'saved', 'save': 'demo-01,demo-05'},
    {'screen': 'settings'},
  ];
  for (final skin in ['pro', 'fun']) {
    for (final data in ['demo', 'live']) {
      for (final sc in screens) {
        final link = {...sc, 'skin': skin, 'data': data};
        if (data == 'live' && sc['id'] != null) link['id'] = '';
        testWidgets('$skin $data ${sc.values.join(' ')}', (tester) async {
          final sem = tester.ensureSemantics();
          tester.view.physicalSize = const Size(390 * 3, 844 * 3);
          tester.view.devicePixelRatio = 3;
          addTearDown(tester.view.reset);
          final state = await tester.runAsync(() => _state(link));
          await tester.pumpWidget(PublicPurseApp(state: state!, link: DebugLink(params: link)));
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
          final e = tester.takeException();
          if (e != null) {
            final where = e is FlutterError ? e.diagnostics.map((d) => d.toString()).where((l) => l.contains('lib/')).take(3).join(' | ') : '';
            fail('$e $where');
          }
          expect(find.byType(ErrorWidget), findsNothing);
          if (sc['screen'] == 'notice' && data == 'live') {
            expect(find.text('SOW.pdf'), findsOneWidget, reason: 'a real notice lists its SAM.gov files');
          }
          bool hasButton(SemanticsNode n) {
            var found = false;
            n.visitChildren((c) {
              final d = c.getSemanticsData();
              found = d.flagsCollection.isButton || d.hasAction(SemanticsAction.tap) || hasButton(c);
              return !found;
            });
            return found;
          }

          void check(SemanticsNode n) {
            final d = n.getSemanticsData();
            if (d.flagsCollection.isHeader) {
              expect(hasButton(n), isFalse, reason: 'a heading wraps a button: "${d.label}"');
              final parts = d.label.split('\n').length;
              if (parts > 4) fail('a heading reads as a block ($parts parts): "${d.label.replaceAll('\n', ' / ')}"');
            }
            n.visitChildren((c) {
              check(c);
              return true;
            });
          }

          check(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
          sem.dispose();
        });
      }
    }
  }
}
