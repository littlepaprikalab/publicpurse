// ignore_for_file: avoid_print
// Builds assets/demo_answers.json: real Ember briefs and answers for the demo
// notices (and the demo persona's best real ones), so demo mode works with no key.
//
//   MODEL_API_KEY=... dart run tool/make_saved_answers.dart [--max-usd 1.0]
//
// Uses the app's own BriefService, AskService and prompts. Resumable: what's
// already in the file is skipped. Stops calling Ember at --max-usd.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:public_purse/models/ask.dart';
import 'package:public_purse/models/notice.dart';
import 'package:public_purse/models/profile.dart';
import 'package:public_purse/services/ask_service.dart';
import 'package:public_purse/services/brief_service.dart';
import 'package:public_purse/services/ember_client.dart';
import 'package:public_purse/services/insights.dart';

const _out = 'assets/demo_answers.json';

Future<void> main(List<String> args) async {
  final key = Platform.environment['MODEL_API_KEY'] ?? '';
  if (key.isEmpty) {
    stderr.writeln('Set MODEL_API_KEY first.');
    exitCode = 2;
    return;
  }
  final maxUsd = args.contains('--max-usd') ? double.parse(args[args.indexOf('--max-usd') + 1]) : 1.0;
  var spent = const EmberUsage();
  final ember = EmberClient(apiKey: key, onUsage: (u) => spent = spent + u);

  final file = File(_out);
  final data = file.existsSync() ? jsonDecode(file.readAsStringSync()) as Map<String, dynamic> : <String, dynamic>{};
  final briefs = Map<String, dynamic>.from(data['briefs'] as Map? ?? {});
  final answers = Map<String, dynamic>.from(data['answers'] as Map? ?? {});

  final demo = parseSnapshot(File('assets/sample_notices.json').readAsStringSync());
  final live = parseSnapshot(File('assets/notices.json').readAsStringSync());
  const profile = Profile.example;
  final ptext = profile.toPromptText();

  // Every made-up notice, plus the persona's best real ones.
  final liveDay = live.dataDate ?? DateTime(2026, 11, 25);
  final liveCustodial = live.notices.where((n) => n.category == 'Custodial').toList();
  final picks = <Notice>{
    ...goodFits(live.notices, profile, liveDay).take(6),
    ...sweetSpot(liveCustodial, profile, liveDay).top3,
    ...(live.notices.where((n) => n.enriched && n.description.isNotEmpty && n.category == 'Custodial').toList()
          ..sort((a, b) => (b.posted ?? liveDay).compareTo(a.posted ?? liveDay)))
        .take(4),
  };
  final targets = [
    for (final n in demo.notices) (n, demo.dataDate ?? DateTime(2026, 11, 25)),
    for (final n in picks) (n, liveDay),
  ];
  print('${targets.length} notices; spend cap \$${maxUsd.toStringAsFixed(2)}');

  void save() {
    final tmp = File('$_out.tmp')..writeAsStringSync(const JsonEncoder.withIndent(' ').convert({'briefs': briefs, 'answers': answers}));
    tmp.renameSync(_out);
  }

  var done = 0, failed = 0;
  Future<void> work((Notice, DateTime) item) async {
    final (n, today) = item;
    if (spent.usd >= maxUsd) return;
    final have = [for (final a in (answers[n.id] as List? ?? const [])) AskTurn.fromJson(a)].whereType<AskTurn>().toList();
    try {
      if (!briefs.containsKey(n.id)) {
        final b = await BriefService(ember: ember).run(n, profile: ptext, today: today);
        briefs[n.id] = b.toJson();
      }
      for (final q in suggestedQuestions(n).take(3)) {
        if (spent.usd >= maxUsd) break;
        if (have.any((a) => a.question == q)) continue;
        try {
          var turn = await AskService(ember).ask(n, q, profile: ptext);
          if (turn.status == AskStatus.notStated) {
            final (draft, cost) = await AskService(ember).officerDraft(n, q, business: profile.business);
            turn = turn.withDraft(draft, cost: cost);
          }
          have.add(turn);
        } on EmberException catch (e) {
          if (!e.isFiltered) rethrow;
          // Record it honestly: the app says the filter declined; it never invents an answer.
          have.add(AskTurn(question: q, status: AskStatus.partly, answer: '', filtered: true));
        }
      }
      done++;
    } catch (e) {
      failed++;
      stderr.writeln('${n.id}: $e');
    } finally {
      // Keep every answer already paid for, even if a later one failed.
      answers[n.id] = [for (final a in have) a.toJson()..remove('at')];
      save();
    }
  }

  // Six at a time.
  final queue = [...targets];
  await Future.wait([
    for (var w = 0; w < 6; w++)
      () async {
        while (queue.isNotEmpty) {
          await work(queue.removeAt(0));
        }
      }(),
  ]);
  save();
  _addToLedger(spent);
  final nAnswers = answers.values.fold<int>(0, (a, l) => a + (l as List).length);
  final notStated = answers.values.expand((l) => l as List).where((a) => (a as Map)['status'] == 'notStated').length;
  final unverified = briefs.values.fold<int>(0, (a, b) => a + ((b as Map)['findings'] as List).where((f) => (f as Map)['verified'] == false).length);
  print('done $done, failed $failed. ${briefs.length} briefs ($unverified findings flagged "check this"), '
      '$nAnswers answers ($notStated not stated). This run cost \$${spent.usd.toStringAsFixed(4)} '
      '(in ${spent.input}, cached ${spent.cached}, out ${spent.output}).');
}

/// Adds this run's spend to the pipeline's ledger, so the total covers every Ember call.
void _addToLedger(EmberUsage u) {
  if (u.isEmpty) return;
  final f = File('../backend/data/ledger.json');
  try {
    final j = f.existsSync() ? jsonDecode(f.readAsStringSync()) as Map<String, dynamic> : <String, dynamic>{};
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    final input = n('input_tokens') + u.input, cached = n('cached_tokens') + u.cached, output = n('output_tokens') + u.output;
    final usd = (input - cached) * kPriceInput + cached * kPriceCachedInput + output * kPriceOutput;
    f.writeAsStringSync(const JsonEncoder.withIndent(' ').convert({
      'calls': n('calls'),
      'input_tokens': input,
      'cached_tokens': cached,
      'output_tokens': output,
      'usd': double.parse(usd.toStringAsFixed(6)),
      'note': 'includes app/tool/make_saved_answers.dart runs (call counts only from the pipeline)',
    }));
  } catch (e) {
    stderr.writeln('could not update the ledger: $e');
  }
}
