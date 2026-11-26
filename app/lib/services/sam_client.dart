import 'dart:convert';

import 'package:http/http.dart' as http;

import 'quote_check.dart';

class SamAttachment {
  const SamAttachment(this.name, this.bytes, this.contentType);

  final String name;
  final List<int> bytes;
  final String contentType;

  bool get isPdf => contentType.contains('pdf') || name.toLowerCase().endsWith('.pdf');

  bool get isText {
    final n = name.toLowerCase();
    return contentType.startsWith('text/') ||
        n.endsWith('.txt') ||
        n.endsWith('.htm') ||
        n.endsWith('.html');
  }
}

/// The key's daily request limit was reached.
class SamLimitException implements Exception {
  const SamLimitException();
  @override
  String toString() => 'SAM.gov daily limit reached';
}

/// Minimal SAM.gov Get Opportunities client (public API key, low daily limit).
class SamClient {
  SamClient(this.apiKey, {http.Client? client}) : _http = client ?? http.Client();

  final String apiKey;
  final http.Client _http;

  static String _mdy(DateTime d) =>
      '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}/${d.year}';

  /// Looks one notice up by ID. postedFrom/postedTo are required by the API
  /// and may span at most a year, so a known posted date narrows the search.
  Future<Map<String, dynamic>?> findOpportunity(String noticeId, {DateTime? posted}) async {
    final now = DateTime.now();
    var from = posted?.subtract(const Duration(days: 2)) ?? now.subtract(const Duration(days: 364));
    var to = posted?.add(const Duration(days: 2)) ?? now;
    if (to.isAfter(now)) to = now;
    if (from.isAfter(to)) from = to.subtract(const Duration(days: 2));
    final uri = Uri.https('api.sam.gov', '/opportunities/v2/search', {
      'api_key': apiKey,
      'noticeid': noticeId,
      'postedFrom': _mdy(from),
      'postedTo': _mdy(to),
      'limit': '1',
    });
    final r = await _http.get(uri).timeout(const Duration(seconds: 30));
    if (r.statusCode == 429 || (r.statusCode == 403 && r.body.contains('RATE_LIMIT'))) throw const SamLimitException();
    if (r.statusCode != 200) {
      throw Exception('SAM.gov returned ${r.statusCode}');
    }
    final j = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
    final list = j is Map ? j['opportunitiesData'] : null;
    if (list is List && list.isNotEmpty && list.first is Map) {
      return Map<String, dynamic>.from(list.first as Map);
    }
    return null;
  }

  /// The API's description field is a link that needs the API key added.
  Future<String> fetchDescription(String urlOrText) async {
    if (!urlOrText.startsWith('http')) return stripHtml(urlOrText);
    final u = Uri.parse(urlOrText);
    final withKey = u.replace(queryParameters: {...u.queryParameters, 'api_key': apiKey});
    final r = await _http.get(withKey).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) return '';
    final body = utf8.decode(r.bodyBytes, allowMalformed: true);
    try {
      final j = jsonDecode(body);
      if (j is Map && j['description'] != null) {
        return stripHtml(j['description'].toString());
      }
    } on FormatException {
      // Not JSON: treat it as HTML or plain text.
    }
    return stripHtml(body);
  }

  /// Downloads up to [maxFiles] attachments, skipping any that fail or are too big.
  Future<List<SamAttachment>> downloadAttachments(
    List<String> links, {
    int maxFiles = 4,
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    final out = <SamAttachment>[];
    for (final link in links.take(maxFiles)) {
      try {
        final r = await _http.get(Uri.parse(link)).timeout(const Duration(seconds: 45));
        if (r.statusCode != 200 || r.bodyBytes.length > maxBytes) continue;
        out.add(SamAttachment(
          _filename(r.headers['content-disposition'], link),
          r.bodyBytes,
          r.headers['content-type'] ?? '',
        ));
      } catch (_) {
        // Skip this file; the brief notes how many were read.
      }
    }
    return out;
  }

  static String _filename(String? disposition, String link) {
    final m = RegExp(r'filename\*?="?([^";]+)"?').firstMatch(disposition ?? '');
    if (m != null) return Uri.decodeComponent(m.group(1)!.replaceFirst("UTF-8''", ''));
    final segs = Uri.parse(link).pathSegments.where((s) => s.isNotEmpty).toList();
    return segs.isEmpty ? 'attachment' : segs.last;
  }
}
