import 'dart:async';
import 'dart:convert';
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

  /// At most this many file requests per notice by this route: the key's daily
  /// limit is low, and these links may count against it.
  static const kMaxDownloads = 10;

  /// Downloads the attachments, up to [maxTotal] bytes in all and
  /// [kMaxDownloads] requests, skipping any that fail or would pass the budget.
  /// A Word, Excel or ZIP file is turned away from its headers (its body isn't
  /// read) and comes back empty, so the brief can say it was skipped. The names
  /// only come with the files, so they're ranked afterwards: best first ([fileRank]).
  Future<List<SamAttachment>> downloadAttachments(List<String> links, {int maxTotal = SamPublic.kMaxTotal, bool Function()? stopped}) async {
    final out = <(int, SamAttachment)>[];
    final budget = _Budget(maxTotal);
    for (final (i, link) in links.take(kMaxDownloads).indexed) {
      if (budget.left <= 0 || (stopped?.call() ?? false)) break;
      var name = 'attachment', type = '', readable = true;
      bool want(Map<String, String> h) {
        name = _filename(h['content-disposition'], link);
        type = h['content-type'] ?? '';
        final a = SamAttachment(name, const [], type);
        return readable = a.isPdf || a.isText;
      }

      try {
        final got = await _getCapped(_http, link, budget, want: want, stopped: stopped);
        if (got != null) {
          out.add((i, SamAttachment(name, got.$1, type)));
        } else if (!readable) {
          out.add((i, SamAttachment(name, const [], type))); // not readable: named, not kept
        }
      } catch (_) {
        // Skip this file; the brief notes how many were read.
      }
    }
    final ranks = {for (final (i, f) in out) i: fileRank(f.name)};
    out.sort((a, b) {
      final r = ranks[a.$1]!.compareTo(ranks[b.$1]!);
      return r != 0 ? r : a.$1.compareTo(b.$1);
    });
    return [for (final (_, f) in out) f];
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
  /// Excel files aren't downloaded, so they don't use up the budget.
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

  /// How much the file says about the job, from its name ([fileRank]).
  int get rank => fileRank(name);
}

/// How much a file says about the job, from its name alone (code, not Ember).
/// When a notice's files pass the budget, the lowest rank is read first:
///  0. what the work is: statement of work, specs, floor plans, bid schedules
///     (even "PWS and Section I Clauses")
///  1. the solicitation, amendments, Q&A, and any name it doesn't recognize
///     (even "Solicitation with Provisions and Clauses")
///  2. read last: wage determinations, clauses, forms, and drawings (big, and
///     mostly pictures)
/// Within a rank, newer files come first.
int fileRank(String name) {
  // Split glued words ("SOWClean", "WD2015-5599Rev32"), then keep letters and
  // digits only, one space between: " sow clean pdf ", so \b works.
  final split = name
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(RegExp(r'([A-Z]+)([A-Z][a-z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(RegExp(r'([A-Za-z])([0-9])|([0-9])([A-Za-z])'), (m) => m[1] != null ? '${m[1]} ${m[2]}' : '${m[3]} ${m[4]}');
  final n = ' ${split.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ')} ';
  if (_scope.hasMatch(n)) return 0;
  if (_solicitation.hasMatch(n)) return 1;
  if (_boilerplate.hasMatch(n) || _drawings.hasMatch(n)) return 2;
  return 1;
}

final _scope = RegExp(r'\b(pws|sow|soo|statements? of (work|objectives|need)|performance work|scope( of work)?|work statement|specs?|specifications?|floor ?plans?|layouts?|site plans?|(bid|price|pricing) schedule|schedule of (items|services)|clins?|frequenc(y|ies)|task list|cleaning schedule|square footage)\b');
final _solicitation = RegExp(r'\b(solicitation|rfq|rfp|ifb|request for (quotes?|quotations?|proposals?)|combined synopsis|sf ?(1449|1442|33|30)|amendment|amd)\b');
final _boilerplate = RegExp(r'\b(wage (determinations?|rates?|decisions?)|wd|general decision|davis bacon|clauses?|provisions?|representations?|certifications?|terms and conditions|ndaa|sf lll|past performance questionnaire|ppq|base access)\b');
final _drawings = RegExp(r'\b(drawings?|dwgs?)\b');

/// Why a listed file isn't given to Ember.
enum SkipReason {
  /// Word, Excel and the rest: Ember reads PDFs and text.
  format,

  /// Past the budget ([SamPublic.kMaxTotal]) in all.
  tooBig,

  /// Picked, but it wouldn't download.
  failed,

  /// Downloaded, but Ember wouldn't take that much at once, so fewer were sent.
  refused,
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
  const PublicDownload(this.files, {this.tooBig = 0, this.failed = 0, this.unreadable = 0, this.listed = const []});

  /// Best first ([fileRank]), the order Ember reads them in.
  final List<SamAttachment> files;

  /// Every listed file, newest first, with what happened to it.
  final List<ListedFile> listed;
  final int tooBig;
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
  SamPublic({http.Client? client, this.idle = kIdle}) : _http = client ?? http.Client();
  final http.Client _http;

  /// How long a download may go with no bytes before it counts as a stall.
  final Duration idle;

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

  /// How much Ember reads per notice, for the brief and every question: PDFs and
  /// text, best first ([fileRank]). 119 of 120 sampled notices had less (Nov 27).
  static const kMaxTotal = 60 * 1024 * 1024;

  /// "60 MB", for people.
  static const limitText = '${kMaxTotal ~/ (1024 * 1024)} MB';

  /// Which listed files Ember gets, from the listing alone (nothing downloaded):
  /// the readable ones, best first, up to [maxTotal] bytes in all. Word and
  /// Excel files don't use any of it. Returned in the listing's order.
  static List<ListedFile> plan(List<PublicAttachment> listed, {int maxTotal = kMaxTotal}) {
    final skip = List<SkipReason?>.filled(listed.length, null);
    var total = 0;
    for (final i in readOrder(listed)) {
      final a = listed[i];
      if (!a.readable) {
        skip[i] = SkipReason.format;
      } else if (total + a.size > maxTotal) {
        skip[i] = SkipReason.tooBig;
      } else {
        total += a.size;
      }
    }
    return [for (final (i, a) in listed.indexed) ListedFile(a, skip[i])];
  }

  /// Indexes into [listed] in the order Ember reads them: by [fileRank], then
  /// as listed (newest first).
  static List<int> readOrder(List<PublicAttachment> listed) {
    final ranks = [for (final a in listed) a.rank]; // once each, not per comparison
    return [for (var i = 0; i < listed.length; i++) i]..sort((a, b) {
        final r = ranks[a].compareTo(ranks[b]);
        return r != 0 ? r : a.compareTo(b);
      });
  }

  /// Files downloaded at once. Each one costs a request and a redirect: 11 PDFs
  /// took 4.6 s one at a time and 1.4 s four at a time (Nov 27, from a server;
  /// more on a phone).
  static const kParallel = 4;

  /// After this many stalls (30 s with no bytes) SAM.gov is struggling: files
  /// not yet started are marked failed rather than waited for one by one.
  static const kStallsBeforeGivingUp = 2;

  /// Downloads the files [plan] picks, [kParallel] at a time, best first.
  /// Listed sizes can be missing or wrong, so the budget is kept on the bytes
  /// that actually arrive, shared by the downloads running together: a file is
  /// dropped (too big) as soon as it would pass [maxTotal], without holding the
  /// rest of it. One that won't download is marked failed, and so is the rest
  /// once [stopped] says so (the notice was let go).
  Future<PublicDownload> download(List<PublicAttachment> listed, {int maxTotal = kMaxTotal, bool Function()? stopped}) async {
    final planned = plan(listed, maxTotal: maxTotal);
    final out = [...planned];
    final queue = [for (final i in readOrder(listed)) if (planned[i].read) i];
    final got = <int, SamAttachment>{};
    final budget = _Budget(maxTotal);
    var next = 0, stalls = 0;
    Future<void> worker() async {
      while (next < queue.length) {
        final i = queue[next++];
        final f = planned[i].file;
        if (stalls >= kStallsBeforeGivingUp || (stopped?.call() ?? false)) {
          out[i] = ListedFile(f, SkipReason.failed);
          continue;
        }
        try {
          final r = await _getCapped(_http, f.downloadUrl, budget, stopped: stopped, idle: idle);
          if (r == null) {
            out[i] = ListedFile(f, SkipReason.tooBig);
          } else {
            got[i] = SamAttachment(f.name, r.$1, r.$2['content-type'] ?? '', id: f.resourceId);
          }
        } on TimeoutException {
          stalls++;
          out[i] = ListedFile(f, SkipReason.failed);
        } catch (_) {
          out[i] = ListedFile(f, SkipReason.failed);
        }
      }
    }

    await Future.wait([for (var k = 0; k < kParallel; k++) worker()]);
    int count(SkipReason r) => out.where((f) => f.skip == r).length;
    return PublicDownload(
      [for (final i in queue) ?got[i]],
      tooBig: count(SkipReason.tooBig),
      failed: count(SkipReason.failed),
      unreadable: count(SkipReason.format),
      listed: out,
    );
  }
}

/// 30 seconds with no bytes: a stall, not a big file (60 MB on a slow phone
/// connection takes minutes, but the bytes keep coming).
const kIdle = Duration(seconds: 30);

/// Bytes the downloads still running may bring in all.
class _Budget {
  _Budget(this.left);
  int left;
}

/// Downloads [url] within [budget], or null once it would pass it (the rest
/// isn't read, and its bytes go back to the budget) or when [want] turns it away
/// from its headers. Throws on a non-200 answer, a broken connection, [stopped],
/// or [idle] with no bytes ([TimeoutException]).
Future<(Uint8List, Map<String, String>)?> _getCapped(
  http.Client client,
  String url,
  _Budget budget, {
  bool Function(Map<String, String> headers)? want,
  bool Function()? stopped,
  Duration idle = kIdle,
}) async {
  final r = await client.send(http.Request('GET', Uri.parse(url))).timeout(idle);
  void drop() => unawaited(r.stream.listen(null).cancel()); // don't download what won't be kept
  if (r.statusCode != 200) {
    drop();
    throw SamPublicException('a download returned ${r.statusCode}', status: r.statusCode);
  }
  final declared = r.contentLength;
  if ((want != null && !want(r.headers)) || (declared != null && declared > budget.left)) {
    drop();
    return null;
  }
  final b = BytesBuilder(copy: false);
  try {
    await for (final chunk in r.stream.timeout(idle)) {
      if (stopped?.call() ?? false) throw const SamPublicException('stopped');
      if (chunk.length > budget.left) {
        budget.left += b.length;
        return null; // leaving the loop cancels the download
      }
      budget.left -= chunk.length;
      b.add(chunk);
    }
  } catch (_) {
    budget.left += b.length;
    rethrow;
  }
  return (b.takeBytes(), r.headers);
}
