// ignore_for_file: avoid_print
// One tiny live call through the app's EmberClient (about $0.0001).
//   MODEL_API_KEY=... dart run tool/ember_smoke.dart
// Prints the reply, usage and cost. Never prints the key.
import 'dart:io';

import 'package:public_purse/services/ember_client.dart';

Future<void> main() async {
  final key = Platform.environment['MODEL_API_KEY'] ?? '';
  if (key.isEmpty) {
    stderr.writeln('Set MODEL_API_KEY first.');
    exitCode = 2;
    return;
  }
  var metered = const EmberUsage();
  final ember = EmberClient(apiKey: key, onUsage: (u) => metered = metered + u);
  final sw = Stopwatch()..start();
  final r = await ember.json(
    system: 'Reply with only JSON: {"category": "<one of: Custodial, Grounds, HVAC repair>"}',
    user: 'S--JANITORIAL SVCS FED OFC BLDG SAN ANTONIO',
    maxTokens: 400,
    effort: EmberEffort.minimal,
  );
  print('reply: ${r.data}  finish: ${r.finishReason}  in ${sw.elapsedMilliseconds} ms');
  print('usage: in ${r.usage.input} (cached ${r.usage.cached}), out ${r.usage.output} '
      '(reasoning ${r.usage.reasoning}), cost \$${r.usage.usd.toStringAsFixed(6)}');
  print('spend meter saw: \$${metered.usd.toStringAsFixed(6)}');
}
