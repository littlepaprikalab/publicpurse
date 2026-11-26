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

/// An attachment as SAM.gov's public listing describes it (before downloading).
class PublicAttachment {
  const PublicAttachment({required this.name, required this.resourceId, required this.size, this.order = 0, this.mime = ''});
  final String name;
  final String resourceId;

  /// Bytes, as listed; lets the app skip big files without downloading them.
  final int size;

  /// SAM.gov's attachmentOrder: higher is newer (an amendment's files come last).
  final int order;
  final String mime;

  /// What Ember and the phone can read: PDFs and plain text or HTML. Word and
  /// Excel files aren't downloaded, so they don't use up the 4 slots.
  bool get readable {
    // SAM.gov's "mimeType" is extension-style (".pdf"); the file name's extension wins when it has one.
    final n = name.toLowerCase(), m = mime.toLowerCase();
    final ext = RegExp(r'\.([a-z0-9]+)$').firstMatch(n)?.group(1) ?? RegExp(r'([a-z0-9]+)$').firstMatch(m.split('/').last)?.group(1) ?? '';
    return const {'pdf', 'txt', 'htm', 'html', 'plain'}.contains(ext) || (ext.isEmpty && m.isEmpty);
  }
}

class SamPublicException implements Exception {
  const SamPublicException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What a public download produced, and what it left out.
class PublicDownload {
  const PublicDownload(this.files, {this.tooBig = 0, this.beyondLimit = 0, this.failed = 0, this.unreadable = 0});
  final List<SamAttachment> files;
  final int tooBig;
  final int beyondLimit;
  final int failed;

  /// Word, Excel and other files the phone can't read (not downloaded).
  final int unreadable;
}

/// SAM.gov's own website endpoints for public notices: they list and download
/// a notice's public attachments with no key (verified Nov 26, 2026).
///
/// They're undocumented (the SAM.gov site uses them), so anything unexpected
/// throws and the brief falls back to the key route or the description.
/// Browsers block them (no CORS header), so the web build doesn't use them.
class SamPublic {
  SamPublic({http.Client? client}) : _http = client ?? http.Client();
  final http.Client _http;

  static const base = 'https://sam.gov/api/prod/opps/v3/opportunities';

  /// The notice's public, downloadable files, newest first.
  Future<List<PublicAttachment>> list(String noticeId) async {
    final r = await _http.get(Uri.parse('$base/${Uri.encodeComponent(noticeId)}/resources')).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw SamPublicException('the attachment listing returned ${r.statusCode}');
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
    } on FormatException {
      throw const SamPublicException('the attachment listing was not JSON');
    }
    final embedded = j is Map ? j['_embedded'] : null;
    // No "_embedded" at all is how the listing says "no attachments".
    if (embedded == null) return const [];
    final lists = embedded is Map ? embedded['opportunityAttachmentList'] : null;
    if (lists is! List) throw const SamPublicException('the attachment listing had an unexpected shape');
    final out = <PublicAttachment>[];
    for (final l in lists) {
      final atts = l is Map ? l['attachments'] : null;
      for (final a in atts is List ? atts : const []) {
        if (a is! Map) continue;
        String s(String k) => '${a[k] ?? ''}';
        final public = s('accessLevel') == 'public' && (s('accessStatus').isEmpty || s('accessStatus') == 'public');
        final usable = s('type') == 'file' && s('deletedFlag') != '1' && s('fileExists') != '0' && s('exportControlled') != '1';
        if (!public || !usable || s('resourceId').isEmpty) continue;
        out.add(PublicAttachment(
          name: s('name').isEmpty ? 'attachment' : s('name'),
          resourceId: s('resourceId'),
          size: a['size'] is num ? (a['size'] as num).toInt() : 0,
          order: a['attachmentOrder'] is num ? (a['attachmentOrder'] as num).toInt() : 0,
          mime: s('mimeType'),
        ));
      }
    }
    // Newest first: amendments change the rules, so they're read before older files.
    out.sort((a, b) => b.order.compareTo(a.order));
    return out;
  }

  /// Downloads up to [maxFiles] readable files (newest first), skipping any listed bigger than [maxBytes]
  /// before downloading, and stopping at [maxTotal] bytes in all.
  Future<PublicDownload> download(
    List<PublicAttachment> listed, {
    int maxFiles = 4,
    int maxBytes = 8 * 1024 * 1024,
    int maxTotal = 20 * 1024 * 1024,
  }) async {
    final files = <SamAttachment>[];
    var tooBig = 0, failed = 0, total = 0, unreadable = 0;
    final small = <PublicAttachment>[];
    for (final a in listed) {
      if (!a.readable) {
        unreadable++;
      } else if (a.size > maxBytes) {
        tooBig++;
      } else {
        small.add(a);
      }
    }
    for (final a in small.take(maxFiles)) {
      if (total + a.size > maxTotal) {
        tooBig++;
        continue;
      }
      try {
        final r = await _http.get(Uri.parse('$base/resources/files/${a.resourceId}/download')).timeout(const Duration(seconds: 45));
        if (r.statusCode != 200 || r.bodyBytes.length > maxBytes) {
          failed++;
          continue;
        }
        total += r.bodyBytes.length;
        files.add(SamAttachment(a.name, r.bodyBytes, r.headers['content-type'] ?? ''));
      } catch (_) {
        failed++;
      }
    }
    return PublicDownload(files, tooBig: tooBig, beyondLimit: small.length > maxFiles ? small.length - maxFiles : 0, failed: failed, unreadable: unreadable);
  }
}
