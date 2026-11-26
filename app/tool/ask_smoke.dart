// ignore_for_file: avoid_print
// Two live questions about one real notice, with its attachments from SAM.gov's
// public listing: checks the PDF is read and the second question hits the cache.
//   MODEL_API_KEY=... dart run tool/ask_smoke.dart [notice-id]
import 'dart:io';

import 'package:public_purse/models/notice.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/services/ask_service.dart';
import 'package:public_purse/services/attachments.dart';
import 'package:public_purse/services/ember_client.dart';
import 'package:public_purse/services/sam_client.dart';

Future<void> main(List<String> args) async {
  final key = Platform.environment['MODEL_API_KEY'] ?? '';
  if (key.isEmpty) {
    stderr.writeln('Set MODEL_API_KEY first.');
    exitCode = 2;
    return;
  }
  final snap = parseSnapshot(File('assets/notices.json').readAsStringSync());
  final n = args.isEmpty
      ? snap.notices.firstWhere((x) => x.noticeType.startsWith('Solicitation'))
      : snap.notices.firstWhere((x) => x.noticeId == args.first || x.id == args.first);
  final a = await fetchAttachments(n, pub: SamPublic(), progress: (p) => print('... $p'));
  print('attachments: ${a.names}');
  final usages = <EmberUsage>[];
  final ask = AskService(EmberClient(apiKey: key, onUsage: usages.add));
  for (final q in ['How will they pick the winner?', 'What do I have to submit, and by when?']) {
    final t = await ask.ask(n, q, profile: Profile.example.toPromptText(), attachments: a);
    final u = usages.last;
    print('\nQ: $q\n[${t.status.name}] ${t.answer}');
    for (final x in t.quotes) {
      print('  "${x.quote}" (${x.fromAttachment ? 'from ${x.source}; check it' : 'checked in ${x.source}'})');
    }
    print('  usage: in ${u.input}, cached ${u.cached}, out ${u.output}: \$${u.usd.toStringAsFixed(4)}');
  }
}
