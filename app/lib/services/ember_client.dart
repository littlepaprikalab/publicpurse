import 'dart:convert';

import 'package:http/http.dart' as http;

// Meta Model API list prices for muse-ember-1.0, in dollars per token.
const double kPriceInput = 0.10 / 1000000;
const double kPriceCachedInput = 0.004 / 1000000;
const double kPriceOutput = 0.50 / 1000000;

class EmberUsage {
  const EmberUsage({this.input = 0, this.cached = 0, this.output = 0});

  final int input;
  final int cached;

  /// Includes reasoning tokens, which are billed as output.
  final int output;

  double get usd {
    final uncached = input - cached < 0 ? 0 : input - cached;
    return uncached * kPriceInput + cached * kPriceCachedInput + output * kPriceOutput;
  }

  factory EmberUsage.fromJson(Map<String, dynamic>? u) {
    if (u == null) return const EmberUsage();
    int n(Object? v) => v is num ? v.toInt() : 0;
    final details = u['prompt_tokens_details'] ?? u['input_tokens_details'];
    final cached = details is Map ? n(details['cached_tokens']) : 0;
    return EmberUsage(
      input: n(u['prompt_tokens'] ?? u['input_tokens']),
      cached: cached,
      output: n(u['completion_tokens'] ?? u['output_tokens']),
    );
  }
}

class EmberException implements Exception {
  EmberException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => statusCode == null ? message : 'Ember error $statusCode: $message';
}

class EmberResult {
  const EmberResult(this.data, this.usage);

  final Map<String, dynamic> data;
  final EmberUsage usage;
}

/// Calls Muse Ember through the Meta Model API's OpenAI-style
/// chat completions endpoint and expects a JSON object back.
class EmberClient {
  EmberClient({
    required this.apiKey,
    this.baseUrl = 'https://api.meta.ai/v1',
    this.model = 'muse-ember-1.0',
    http.Client? client,
  }) : _http = client ?? http.Client();

  final String apiKey;
  final String baseUrl;
  final String model;
  final http.Client _http;

  /// [user] is a string, or a list of content parts (text and files).
  Future<EmberResult> json({
    required String system,
    required Object user,
    int maxTokens = 2000,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final body = jsonEncode({
      'model': model,
      'max_tokens': maxTokens,
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ],
    });

    late final http.Response resp;
    try {
      resp = await _http
          .post(
            Uri.parse('$baseUrl/chat/completions'),
            headers: {
              'Authorization': 'Bearer $apiKey',
              'Content-Type': 'application/json',
            },
            body: body,
          )
          .timeout(timeout);
    } catch (e) {
      throw EmberException('Could not reach Ember: $e');
    }

    final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw EmberException(_short(text), statusCode: resp.statusCode);
    }

    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw EmberException('Ember sent a reply that is not JSON');
    }
    if (decoded is! Map) throw EmberException('Unexpected reply from Ember');

    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      throw EmberException('Ember returned no answer');
    }
    final message = (choices.first as Map)['message'];
    final content = message is Map ? message['content'] : null;
    final usageRaw = decoded['usage'];
    final usage = EmberUsage.fromJson(
      usageRaw is Map ? Map<String, dynamic>.from(usageRaw) : null,
    );
    return EmberResult(extractJson(_contentText(content)), usage);
  }

  static String _contentText(Object? content) {
    if (content is String) return content;
    if (content is List) {
      return content.map((p) => p is Map ? (p['text'] ?? '').toString() : p.toString()).join();
    }
    return '';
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
