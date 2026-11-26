// ignore_for_file: avoid_print
// One live brief for one real notice, end to end: SAM.gov's public attachment
// listing (no key), the download, and Ember. Usually well under 1 cent.
//   MODEL_API_KEY=... dart run tool/brief_smoke.dart [notice-id]
import 'dart:io';

import 'package:public_purse/models/notice.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/services/brief_service.dart';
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
  var spent = const EmberUsage();
  final sw = Stopwatch()..start();
  final b = await BriefService(ember: EmberClient(apiKey: key, onUsage: (u) => spent = spent + u), samPublic: SamPublic())
      .run(n, profile: Profile.example.toPromptText(), today: DateTime.now(), progress: (p) => print('... $p'));
  print('notice: ${n.summary} (${n.noticeId})');
  print('verdict ${b.verdict.name}: ${b.why}');
  for (final f in b.findings) {
    print('  ${f.verified ? 'checked' : f.fromAttachment ? 'from PDF' : 'CHECK THIS'}: ${f.text}');
  }
  for (final note in b.notes) {
    print('note: $note');
  }
  print('cost \$${spent.usd.toStringAsFixed(4)} (in ${spent.input}, out ${spent.output}) in ${sw.elapsed.inSeconds}s');
}
