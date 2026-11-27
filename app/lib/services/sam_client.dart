import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'quote_check.dart';

class SamAttachment {
  const SamAttachment(this.name, this.bytes, this.contentType, {this.id = ''});

  final String name;
  final List<int> bytes;
  final String contentType;

  /// SAM.gov's resourceId, when it came from the public listing (names can repeat).
  final String id;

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

  /// "PDF", "Word", "Excel": what kind of file it is, for people.
  String get kind {
    final n = name.toLowerCase();
    final ext = RegExp(r'\.([a-z0-9]+)$').firstMatch(n)?.group(1) ?? mime.toLowerCase().replaceAll(RegExp(r'^.*[./]'), '');
    return switch (ext) {
      'pdf' => 'PDF',
      'doc' || 'docx' => 'Word',
      'xls' || 'xlsx' || 'csv' => 'Excel',
      'txt' || 'plain' => 'Text',
      'htm' || 'html' => 'Web page',
      'zip' => 'ZIP',
      'jpg' || 'jpeg' || 'png' || 'gif' || 'tif' || 'tiff' => 'Image',
      'dwg' || 'dxf' => 'Drawing',
      '' => 'File',
      _ => ext.toUpperCase(),
    };
  }

  /// SAM.gov's own download link: opens the file in a browser, no key.
  String get downloadUrl => '${SamPublic.base}/resources/files/${Uri.encodeComponent(resourceId)}/download';
}

/// Why a listed file isn't given to Ember.
enum SkipReason {
  /// Word, Excel and the rest: Ember reads PDFs and text.
  format,

  /// Over 8 MB, or past 20 MB in all.
  tooBig,

  /// Past the 4 newest readable files.
  older,

  /// Picked, but it wouldn't download.
  failed,
}

/// A file SAM.gov lists for a notice, and whether Ember reads it.
class ListedFile {
  const ListedFile(this.file, [this.skip]);
  final PublicAttachment file;

  /// Null when Ember reads it.
  final SkipReason? skip;
  bool get read => skip == null;
}

class SamPublicException implements Exception {
  const SamPublicException(this.message, {this.status});
  final String message;

  /// The HTTP status, when SAM.gov answered. 400 or 404: it doesn't know the notice.
  final int? status;
  bool get notFound => status == 400 || status == 404;
  @override
  String toString() => message;
}

/// What a public download produced, and what it left out.
class PublicDownload {
  const PublicDownload(this.files, {this.tooBig = 0, this.beyondLimit = 0, this.failed = 0, this.unreadable = 0, this.listed = const []});
  final List<SamAttachment> files;

  /// Every listed file, newest first, with what happened to it.
  final List<ListedFile> listed;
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
    if (r.statusCode != 200) throw SamPublicException('the attachment listing returned ${r.statusCode}', status: r.statusCode);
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

  static const kMaxFiles = 4;
  static const kMaxBytes = 8 * 1024 * 1024;
  static const kMaxTotal = 20 * 1024 * 1024;

  /// Which listed files Ember gets, from the listing alone (nothing downloaded):
  /// up to [maxFiles] readable ones, newest first, none listed bigger than
  /// [maxBytes], and [maxTotal] bytes in all. Word and Excel files don't use a slot.
  static List<ListedFile> plan(
    List<PublicAttachment> listed, {
    int maxFiles = kMaxFiles,
    int maxBytes = kMaxBytes,
    int maxTotal = kMaxTotal,
  }) {
    var picked = 0, total = 0;
    SkipReason? why(PublicAttachment a) {
      if (!a.readable) return SkipReason.format;
      if (a.size > maxBytes) return SkipReason.tooBig;
      if (picked >= maxFiles) return SkipReason.older;
      if (total + a.size > maxTotal) return SkipReason.tooBig; // doesn't use a slot
      picked++;
      total += a.size;
      return null;
    }

    return [for (final a in listed) ListedFile(a, why(a))];
  }

  /// Downloads the files [plan] picks. Listed sizes can be missing or wrong, so
  /// the caps are kept on the bytes that actually arrive: a file is dropped (too
  /// big) as soon as it would pass [maxBytes] or [maxTotal], without holding the
  /// rest of it. One that won't download is marked failed.
  Future<PublicDownload> download(
    List<PublicAttachment> listed, {
    int maxFiles = kMaxFiles,
    int maxBytes = kMaxBytes,
    int maxTotal = kMaxTotal,
  }) async {
    final files = <SamAttachment>[];
    final out = <ListedFile>[];
    var total = 0;
    for (final f in plan(listed, maxFiles: maxFiles, maxBytes: maxBytes, maxTotal: maxTotal)) {
      if (!f.read) {
        out.add(f);
        continue;
      }
      try {
        final got = await _fetchCapped(f.file.downloadUrl, math.min(maxBytes, maxTotal - total)).timeout(const Duration(seconds: 45));
        if (got == null) {
          out.add(ListedFile(f.file, SkipReason.tooBig));
          continue;
        }
        total += got.$1.length;
        files.add(SamAttachment(f.file.name, got.$1, got.$2, id: f.file.resourceId));
        out.add(f);
      } catch (_) {
        out.add(ListedFile(f.file, SkipReason.failed));
      }
    }
    int count(SkipReason r) => out.where((f) => f.skip == r).length;
    return PublicDownload(
      files,
      tooBig: count(SkipReason.tooBig),
      beyondLimit: count(SkipReason.older),
      failed: count(SkipReason.failed),
      unreadable: count(SkipReason.format),
      listed: out,
    );
  }

  /// The body and content type, or null once it passes [limit] bytes (the rest
  /// isn't read). Throws on a non-200 answer or a broken connection.
  Future<(Uint8List, String)?> _fetchCapped(String url, int limit) async {
    final r = await _http.send(http.Request('GET', Uri.parse(url)));
    if (r.statusCode != 200) {
      unawaited(r.stream.listen(null).cancel()); // don't download what won't be kept
      throw SamPublicException('a download returned ${r.statusCode}', status: r.statusCode);
    }
    final declared = r.contentLength;
    if (declared != null && declared > limit) {
      unawaited(r.stream.listen(null).cancel()); // don't download what won't be kept
      return null;
    }
    final b = BytesBuilder(copy: false);
    await for (final chunk in r.stream) {
      b.add(chunk);
      if (b.length > limit) return null; // leaving the loop cancels the download
    }
    return (b.takeBytes(), r.headers['content-type'] ?? '');
  }
}
