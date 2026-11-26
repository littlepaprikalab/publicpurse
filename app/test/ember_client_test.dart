import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:public_purse/services/ember_client.dart';

http.Response _reply(String content, {String finish = 'stop', int out = 200, int reasoning = 150}) => http.Response(
      jsonEncode({
        'choices': [
          {
            'finish_reason': finish,
            'message': {'content': content}
          }
        ],
        'usage': {
          'prompt_tokens': 1000,
          'completion_tokens': out,
          'completion_tokens_details': {'reasoning_tokens': reasoning},
          'prompt_tokens_details': {'cached_tokens': 400},
        },
      }),
      200,
    );

void main() {
  test('sends effort, JSON mode and cache key; meters usage', () async {
    late Map<String, dynamic> sent;
    final metered = <EmberUsage>[];
    final ember = EmberClient(
      apiKey: 'test-key',
      onUsage: metered.add,
      client: MockClient((req) async {
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return _reply('{"ok": true}');
      }),
    );
    final r = await ember.json(system: 's', user: 'u', effort: EmberEffort.minimal, cacheKey: 'notice-1');
    expect(r.data['ok'], isTrue);
    expect(sent['reasoning_effort'], 'minimal');
    expect(sent['response_format'], {'type': 'json_object'});
    expect(sent['prompt_cache_key'], 'notice-1');
    expect(r.usage.cached, 400);
    expect(r.usage.reasoning, 150);
    expect(r.usage.usd, closeTo(600 * kPriceInput + 400 * kPriceCachedInput + 200 * kPriceOutput, 1e-12));
    expect(metered.single.usd, r.usage.usd);
  });

  test('empty reply after reasoning still reports billed usage', () async {
    final metered = <EmberUsage>[];
    final ember = EmberClient(
      apiKey: 'k',
      onUsage: metered.add,
      client: MockClient((_) async => _reply('', finish: 'length', out: 300, reasoning: 300)),
    );
    await expectLater(
      ember.json(system: 's', user: 'u'),
      throwsA(isA<EmberException>()
          .having((e) => e.message, 'message', contains('ran out of room'))
          .having((e) => e.usage.output, 'usage.output', 300)),
    );
    expect(metered, hasLength(1));
  });

  test('a bad key is not retried and reads as an auth problem', () async {
    var calls = 0;
    final ember = EmberClient(
      apiKey: 'bad',
      client: MockClient((_) async {
        calls++;
        return http.Response('{"error":{"code":"invalid_api_key","message":"Unauthorized"}}', 401);
      }),
    );
    await expectLater(
      ember.json(system: 's', user: 'u'),
      throwsA(isA<EmberException>().having((e) => e.isAuth, 'isAuth', isTrue).having((e) => e.message, 'message', 'Unauthorized')),
    );
    expect(calls, 1);
  });

  test('a busy answer (429) is retried once', () async {
    var calls = 0;
    final ember = EmberClient(
      apiKey: 'k',
      client: MockClient((_) async => ++calls == 1 ? http.Response('{"error":{"message":"slow down"}}', 429) : _reply('{"a": 1}')),
    );
    expect((await ember.json(system: 's', user: 'u')).data['a'], 1);
    expect(calls, 2);
  });

  test('cancel stops waiting; a reply that still arrives is billed, so it is metered', () async {
    final hold = Completer<http.Response>();
    final metered = <EmberUsage>[];
    final ember = EmberClient(apiKey: 'k', onUsage: metered.add, client: MockClient((_) => hold.future));
    final cancel = EmberCancel();
    final call = ember.json(system: 's', user: 'u', cancel: cancel);
    cancel.cancel();
    await expectLater(call, throwsA(isA<EmberException>().having((e) => e.canceled, 'canceled', isTrue)));
    expect(metered, isEmpty, reason: 'nothing billed yet');
    hold.complete(_reply('{"late": true}'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(metered, hasLength(1), reason: 'the server billed it, so the meter counts it');
  });

  test('a timeout stops waiting but still meters a late reply', () async {
    final hold = Completer<http.Response>();
    final metered = <EmberUsage>[];
    final ember = EmberClient(apiKey: 'k', onUsage: metered.add, client: MockClient((_) => hold.future));
    await expectLater(
      ember.json(system: 's', user: 'u', timeout: const Duration(milliseconds: 20)),
      throwsA(isA<EmberException>().having((e) => e.message, 'message', contains('too long'))),
    );
    hold.complete(_reply('{"late": true}'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(metered, hasLength(1));
  });

  test('a failed connection is not metered', () async {
    final metered = <EmberUsage>[];
    final ember = EmberClient(apiKey: 'k', onUsage: metered.add, client: MockClient((_) async => throw Exception('offline')));
    await expectLater(ember.json(system: 's', user: 'u'), throwsA(isA<EmberException>()));
    expect(metered, isEmpty);
  });
}
