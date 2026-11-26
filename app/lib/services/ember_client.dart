// Muse Ember through the Meta Model API: what was verified (Nov 25, 2026,
// with backend/probe_ember.py) and what is still assumed.
//
// Verified
// - Base https://api.meta.ai/v1, OpenAI-style POST /chat/completions with
//   `Authorization: Bearer <key>`. GET /models lists `muse-ember-1.0`.
// - Errors are OpenAI-shaped: {"error": {"code", "message", "type", "param"}};
//   a bad key is 401 `invalid_api_key`.
// - Ember is a reasoning model. Reasoning tokens count against `max_tokens`
//   and are billed as output (`usage.completion_tokens` includes them;
//   `completion_tokens_details.reasoning_tokens` breaks them out). With a small
//   `max_tokens` the reply can be empty with finish_reason "length".
// - `reasoning_effort`: minimal | low | medium | high | xhigh | max ("none" is
//   rejected). "minimal" cut a trivial reply from ~200 to ~30 output tokens.
// - `response_format: {"type": "json_object"}` is accepted.
// - PDF file parts work: {"type": "file", "file": {"filename", "file_data":
//   "data:application/pdf;base64,..."}}. A one-line PDF cost ~2,500 input tokens.
// - Prompt caching works: with `prompt_cache_key`, a repeated 2,271-token
//   prompt reported 2,164 `prompt_tokens_details.cached_tokens`.
// - CORS: api.meta.ai answers preflight with `access-control-allow-origin: *`,
//   so web builds can call it. api.sam.gov does not, so web skips SAM.gov.
//
// Still assumed: list prices ($0.10 / $0.004 cached / $0.50 per million
// tokens) and rate limits. Keep every API detail in this file.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

// Meta Model API list prices for muse-ember-1.0, in dollars per token.
const double kPriceInput = 0.10 / 1000000;
const double kPriceCachedInput = 0.004 / 1000000;
const double kPriceOutput = 0.50 / 1000000;

/// How hard Ember thinks before answering. Lower is cheaper and faster.
enum EmberEffort { minimal, low, medium, high }

class EmberUsage {
  const EmberUsage({this.input = 0, this.cached = 0, this.output = 0, this.reasoning = 0});

  final int input;
  final int cached;

  /// Includes reasoning tokens, which are billed as output.
  final int output;
  final int reasoning;

  bool get isEmpty => input == 0 && output == 0;

  double get usd {
    final uncached = input - cached < 0 ? 0 : input - cached;
    return uncached * kPriceInput + cached * kPriceCachedInput + output * kPriceOutput;
  }

  EmberUsage operator +(EmberUsage o) => EmberUsage(
        input: input + o.input,
        cached: cached + o.cached,
        output: output + o.output,
        reasoning: reasoning + o.reasoning,
      );

  factory EmberUsage.fromJson(Map<String, dynamic>? u) {
    if (u == null) return const EmberUsage();
    int n(Object? v) => v is num ? v.toInt() : 0;
    final inDetails = u['prompt_tokens_details'] ?? u['input_tokens_details'];
    final outDetails = u['completion_tokens_details'] ?? u['output_tokens_details'];
    return EmberUsage(
      input: n(u['prompt_tokens'] ?? u['input_tokens']),
      cached: inDetails is Map ? n(inDetails['cached_tokens']) : 0,
      output: n(u['completion_tokens'] ?? u['output_tokens']),
      reasoning: outDetails is Map ? n(outDetails['reasoning_tokens']) : 0,
    );
  }
}

class EmberException implements Exception {
  EmberException(this.message, {this.statusCode, this.usage = const EmberUsage(), this.canceled = false});

  final String message;
  final int? statusCode;

  /// Tokens billed even though the call failed (e.g. it ran out of room).
  final EmberUsage usage;
  final bool canceled;

  bool get isAuth => statusCode == 401 || statusCode == 403;
  bool get isRateLimit => statusCode == 429;

  /// The API's safety filter declined the prompt (verified: HTTP 400,
  /// "filtered due to the prompt triggering our content management policy").
  bool get isFiltered => message.contains('content management policy') || message.contains('was filtered');

  /// A short, plain message for the screen. Amber, never red.
  String get friendly {
    if (canceled) return 'Canceled.';
    if (isAuth) return 'Ember didn\'t accept your key. Check it in Settings → Keys.';
    if (isRateLimit) return 'Ember is busy. Try again in a minute.';
    if (isFiltered) return 'Ember\'s safety filter declined this notice. Read it on SAM.gov, or try a different question.';
    return 'Ember couldn\'t answer. Try again.';
  }

  @override
  String toString() => statusCode == null ? message : 'Ember error $statusCode: $message';
}

class EmberResult {
  const EmberResult(this.data, this.usage, {this.finishReason = ''});

  final Map<String, dynamic> data;
  final EmberUsage usage;
  final String finishReason;
}

/// Lets a screen stop a call that is taking too long.
class EmberCancel {
  final _c = Completer<void>();
  bool get isCanceled => _c.isCompleted;
  Future<void> get whenCanceled => _c.future;
  void cancel() {
    if (!_c.isCompleted) _c.complete();
  }
}

/// Calls Muse Ember and expects a JSON object back.
class EmberClient {
  EmberClient({
    required this.apiKey,
    this.baseUrl = 'https://api.meta.ai/v1',
    this.model = 'muse-ember-1.0',
    this.onUsage,
    http.Client? client,
  }) : _http = client;

  final String apiKey;
  final String baseUrl;
  final String model;

  /// Called with the billed usage of every reply that reported one, including
  /// replies that then failed to parse. This is what feeds the spend meter.
  final void Function(EmberUsage usage)? onUsage;
  final http.Client? _http;

  /// [user] is a string, or a list of content parts (text and files).
  /// [cacheKey] groups calls that share a long prefix (e.g. one notice), so
  /// follow-ups read it from the cache.
  Future<EmberResult> json({
    required String system,
    required Object user,
    int maxTokens = 2000,
    EmberEffort effort = EmberEffort.low,
    String? cacheKey,
    Duration timeout = const Duration(seconds: 90),
    EmberCancel? cancel,
  }) async {
    final body = jsonEncode({
      'model': model,
      'max_tokens': maxTokens,
      'reasoning_effort': effort.name,
      'response_format': {'type': 'json_object'},
      'prompt_cache_key': ?cacheKey,
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ],
    });

    // One retry for "busy" answers (429, 5xx). Never retry a bad key.
    for (var attempt = 0;; attempt++) {
      final resp = await _post(body, timeout, cancel, attempt);
      final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
      final code = resp.statusCode;
      if (code >= 200 && code < 300) return _parse(text);
      final retryable = code == 429 || code >= 500;
      if (retryable && attempt == 0 && !(cancel?.isCanceled ?? false)) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        continue;
      }
      throw EmberException(_errorMessage(text), statusCode: code);
    }
  }

  Future<http.Response> _post(String body, Duration timeout, EmberCancel? cancel, int attempt) async {
    // A private client per call, so a cancel or timeout can't disturb other calls.
    final client = _http ?? http.Client();
    final ownsClient = _http == null;
    final request = client.post(
      Uri.parse('$baseUrl/chat/completions'),
      headers: {
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
      },
      body: body,
    );
    const canceled = #canceled, timedOut = #timedOut;
    final first = Completer<Object?>();
    void settle(Object? v) {
      if (!first.isCompleted) first.complete(v);
    }

    // A real Timer, cancelled as soon as the reply lands (no stray timers).
    final timer = Timer(timeout, () => settle(timedOut));
    request.then(settle, onError: (Object e, StackTrace st) {
      if (!first.isCompleted) first.completeError(e, st);
    });
    cancel?.whenCanceled.then((_) => settle(canceled));
    Object? winner;
    try {
      winner = await first.future;
    } catch (e) {
      if (ownsClient) client.close();
      throw EmberException('Could not reach Ember: $e');
    } finally {
      timer.cancel();
    }
    if (winner is http.Response) {
      if (ownsClient) client.close();
      return winner;
    }
    // Canceled or too slow: stop waiting, but let the request finish. The
    // server bills it anyway, so whatever usage it reports reaches the meter.
    unawaited(request.then((r) {
      if (r.statusCode >= 200 && r.statusCode < 300) {
        try {
          final j = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
          if (j is Map && j['usage'] is Map) {
            final u = EmberUsage.fromJson(Map<String, dynamic>.from(j['usage'] as Map));
            if (!u.isEmpty) onUsage?.call(u);
          }
        } catch (_) {}
      }
    }, onError: (_) {}).whenComplete(() {
      if (ownsClient) client.close();
    }));
    if (winner == canceled) throw EmberException('Canceled', canceled: true);
    throw EmberException('Ember took too long to answer');
  }

  EmberResult _parse(String text) {
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw EmberException('Ember sent a reply that is not JSON');
    }
    if (decoded is! Map) throw EmberException('Unexpected reply from Ember');

    final usageRaw = decoded['usage'];
    final usage = EmberUsage.fromJson(usageRaw is Map ? Map<String, dynamic>.from(usageRaw) : null);
    if (!usage.isEmpty) onUsage?.call(usage);

    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      throw EmberException('Ember returned no answer', usage: usage);
    }
    final choice = choices.first as Map;
    final finish = (choice['finish_reason'] ?? '').toString();
    final message = choice['message'];
    final content = _contentText(message is Map ? message['content'] : null);
    if (content.trim().isEmpty) {
      throw EmberException(
        finish == 'length' ? 'Ember ran out of room before answering' : 'Ember returned an empty answer',
        usage: usage,
      );
    }
    try {
      return EmberResult(extractJson(content), usage, finishReason: finish);
    } on EmberException catch (e) {
      throw EmberException(e.message, usage: usage);
    }
  }

  static String _contentText(Object? content) {
    if (content is String) return content;
    if (content is List) {
      return content.map((p) => p is Map ? (p['text'] ?? '').toString() : p.toString()).join();
    }
    return '';
  }

  static String _errorMessage(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map && j['error'] is Map) {
        final m = (j['error'] as Map)['message'];
        if (m != null) return _short(m.toString());
      }
    } on FormatException {
      // Fall through to the raw text.
    }
    return _short(body);
  }

  static String _short(String s) => s.length > 300 ? '${s.substring(0, 300)}…' : s;
}

/// Pulls a JSON object out of a model reply, tolerating code fences or
/// a sentence before or after it.
Map<String, dynamic> extractJson(String text) {
  var t = text.trim();
  if (t.startsWith('```')) {
    t = t.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
    t = t.replaceFirst(RegExp(r'```\s*$'), '');
  }
  Map<String, dynamic>? tryParse(String s) {
    try {
      final v = jsonDecode(s);
      if (v is Map) return Map<String, dynamic>.from(v);
    } on FormatException {
      return null;
    }
    return null;
  }

  final whole = tryParse(t);
  if (whole != null) return whole;
  final start = t.indexOf('{');
  final end = t.lastIndexOf('}');
  if (start >= 0 && end > start) {
    final inner = tryParse(t.substring(start, end + 1));
    if (inner != null) return inner;
  }
  throw EmberException('Ember did not return valid JSON');
}
