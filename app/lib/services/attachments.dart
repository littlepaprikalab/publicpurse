import 'dart:convert';

import '../models/notice.dart';
import 'ember_client.dart' show EmberCancel, EmberException, EmberFile, EmberResult;
import 'quote_check.dart';
import 'sam_client.dart';

/// What the app could read for one notice: the best description, its
/// attachments, and notes on anything it couldn't read. Brief and Ask share
/// one of these per notice, so the files are downloaded once.
class AttachmentBundle {
  AttachmentBundle({required this.text, this.pdfs = const [], this.textFiles = const [], this.notes = const [], this.reached = true, this.listed = const []});

  /// False when no route reached SAM.gov (worth trying again later).
  final bool reached;

  /// The description (the full one from the key route, when it's longer).
  final String text;

  /// Sent to Ember as files, best first, by Brief and Ask alike. Quotes from
  /// these can't be checked on the phone.
  final List<SamAttachment> pdfs;

  /// Plain-text files: added to the text that quotes are checked against.
  final List<SamAttachment> textFiles;
  final List<String> notes;

  /// What SAM.gov's public listing showed, newest first, and what became of each
  /// file. Empty when the files came by the key route (or there were none).
  final List<ListedFile> listed;

  int get count => pdfs.length + textFiles.length;
  int get pdfBytes => bytesOf(pdfs);
  static int bytesOf(List<SamAttachment> files) => files.fold(0, (a, f) => a + f.bytes.length);

  /// Everything held in memory for this notice's files.
  int get bytes => pdfBytes + bytesOf(textFiles);
  List<String> get names => [for (final f in [...sendPdfs, ...textFiles]) f.name];

  /// How much of each text file is read: Ember gets the first 60,000 characters
  /// of all the text, so a 40 MB HTML file isn't decoded and stripped in full.
  static const kTextFileBytes = 1024 * 1024;

  /// The text sent to Ember (clipped there) and that quotes are checked against:
  /// the description plus text attachments. Built once.
  late final String sourceText = () {
    final b = StringBuffer(text);
    for (final f in textFiles) {
      final head = f.bytes.length > kTextFileBytes ? f.bytes.sublist(0, kTextFileBytes) : f.bytes;
      b.write('\n\n--- ${f.name} ---\n${stripHtml(utf8.decode(head, allowMalformed: true))}');
    }
    return b.toString();
  }();

  /// After Ember refuses this notice's PDFs (for their size, it seems), the most
  /// PDF bytes sent: [kAfterRefusal], then none. Shared by Brief and Ask, so a
  /// refused upload isn't sent again with every question.
  int? _limit;
  static const kAfterRefusal = 6 * 1024 * 1024;

  /// The PDFs to send to Ember now, best first: all of them, or after a refusal
  /// the best that fit in what's left.
  List<SamAttachment> get sendPdfs {
    final limit = _limit;
    if (limit == null) return pdfs;
    final out = <SamAttachment>[];
    var total = 0;
    for (final f in pdfs) {
      if (total + f.bytes.length > limit) continue;
      total += f.bytes.length;
      out.add(f);
    }
    return out;
  }

  /// Ember refused [sent]: send less from now on.
  void refused(List<SamAttachment> sent) => _limit = bytesOf(sent) > kAfterRefusal ? kAfterRefusal : 0;

  /// SAM.gov ids of downloaded PDFs that Ember wouldn't take.
  Set<String> get refusedIds {
    final send = sendPdfs.toSet();
    return {for (final f in pdfs) if (!send.contains(f) && f.id.isNotEmpty) f.id};
  }

  /// What to tell the user when Ember got fewer PDFs than were downloaded.
  String? refusalNote(List<SamAttachment> sent) {
    if (_limit == null || pdfs.isEmpty) return null;
    if (sent.isEmpty) return 'Ember wouldn\'t take the PDF files, so this uses the notice text only.';
    return 'Ember wouldn\'t take all ${pdfs.length} PDFs at once, so this read the ${sent.length} most useful.';
  }

  /// Rough input tokens for the PDFs sent (a 3.4 MB solicitation PDF measured ~55,000).
  int get pdfTokens => tokensFor(bytesOf(sendPdfs));
  static int tokensFor(int pdfBytes) => pdfBytes ~/ 62;

  /// [pdfs] as content parts for Ember (base64 made as the request streams).
  static List<EmberFile> filesFor(List<SamAttachment> pdfs) => [for (final f in pdfs) EmberFile(f.name, f.bytes)];

  /// How long to wait for Ember with [pdfs]: 150 seconds, plus 3 a megabyte.
  /// 60 MB of PDFs is ~80 MB to upload, a minute or more on a phone connection.
  static Duration timeoutFor(List<SamAttachment> pdfs) => Duration(seconds: 150 + 3 * bytesOf(pdfs) ~/ (1024 * 1024));
}

/// Calls Ember with [b]'s PDFs ([call] gets them; none means text only). If
/// Ember seems to refuse them for size, tries again with fewer, then with none
/// ([AttachmentBundle.refused]): at most three calls, and the refusal is
/// remembered for the next one. Returns the result and the PDFs that went.
Future<(EmberResult, List<SamAttachment>)> callWithFiles(AttachmentBundle? b, Future<EmberResult> Function(List<SamAttachment> pdfs) call) async {
  var send = b?.sendPdfs ?? const <SamAttachment>[];
  while (true) {
    try {
      return (await call(send), send);
    } on EmberException catch (e) {
      if (b == null || send.isEmpty || !e.mayBeTooBig) rethrow;
      b.refused(send);
      send = b.sendPdfs;
    }
  }
}

/// Waits for [f] unless [cancel] comes first (then null). The download keeps going
/// in the background and stays cached, so the next try doesn't start over.
Future<AttachmentBundle?> untilCanceled(Future<AttachmentBundle> f, EmberCancel cancel) =>
    Future.any<AttachmentBundle?>([f, cancel.whenCanceled.then((_) => null)]);

/// Gets a notice's attachments: SAM.gov's public listing first (no key, and it
/// doesn't use the key's small daily quota), then the official API with the
/// user's key, then the description alone. Never throws; notes say what happened.
/// [listing] is the Notice screen's request for the public listing (done or
/// still running), so it isn't asked for twice; if it fails, the key route is next.
/// Once [stopped] says so (the app let this notice go), downloads stop and the
/// key route isn't tried.
Future<AttachmentBundle> fetchAttachments(Notice n, {SamPublic? pub, SamClient? sam, Future<List<PublicAttachment>>? listing, void Function(String)? progress, bool Function()? stopped}) async {
  final notes = <String>[];
  var text = n.description;
  var files = <SamAttachment>[];
  var outcomes = <ListedFile>[];
  if (!n.demo) {
    var done = false, downloadsFailed = false;
    if (pub != null) {
      progress?.call('Checking SAM.gov for attachments');
      try {
        final listed = await (listing ?? pub.list(n.samId));
        if (listed.isEmpty) {
          notes.add('SAM.gov lists no public attachments for this notice, so the description was read.');
        } else {
          final readable = listed.where((a) => a.readable).length;
          final picked = SamPublic.plan(listed).where((f) => f.read).length;
          progress?.call(picked < readable ? 'Downloading $picked of $readable attachments from SAM.gov' : 'Downloading $readable attachment${readable == 1 ? '' : 's'} from SAM.gov');
          final got = await pub.download(listed, stopped: stopped);
          if (got.files.isEmpty && got.failed > 0) {
            // Listed but nothing came down (offline, or the listing is from earlier):
            // not a result to keep. Try the key route; else say SAM.gov wasn't reached.
            downloadsFailed = true;
            throw const SamPublicException('no attachment would download');
          }
          files = got.files;
          outcomes = got.listed;
          if (got.tooBig > 0) {
            notes.add('Read the most useful files first, up to ${SamPublic.limitText}; ${got.tooBig} more ${got.tooBig == 1 ? 'is' : 'are'} on SAM.gov.');
          }
          if (got.unreadable > 0) notes.add('Skipped ${got.unreadable} attachment${got.unreadable == 1 ? '' : 's'} the phone can\'t read, such as Word or Excel files.');
          if (got.failed > 0) notes.add('${got.failed} attachment${got.failed == 1 ? '' : 's'} wouldn\'t download.');
        }
        done = true;
      } catch (_) {
        // The listing is undocumented: on any surprise, fall back below.
      }
    }
    if (!done && sam != null && !(stopped?.call() ?? false)) {
      progress?.call('Getting the full notice from SAM.gov');
      try {
        final opp = await sam.findOpportunity(n.samId, posted: n.posted);
        if (opp == null) {
          notes.add('SAM.gov did not return this notice, so only the saved description was read.');
        } else {
          final d = opp['description'];
          if (d is String && d.isNotEmpty) {
            final full = await sam.fetchDescription(d);
            if (full.length > text.length) text = full;
          }
          final links = opp['resourceLinks'];
          if (links is List) {
            progress?.call('Downloading the attachments');
            files = await sam.downloadAttachments(links.map((x) => x.toString()).toList(), stopped: stopped);
          }
        }
        done = true;
      } on SamLimitException {
        notes.add('Attachments not read today: the SAM.gov key hit its daily limit.');
        done = true;
      } catch (_) {
        notes.add('Could not reach SAM.gov, so only the saved description was read.');
        done = true;
      }
    }
    if (!done) {
      notes.add(pub == null
          ? 'Only the description was read: this version of the app can\'t fetch SAM.gov attachments.'
          : downloadsFailed
              ? 'Couldn\'t reach SAM.gov to download the attachments, so only the description was read.'
              : 'Couldn\'t reach SAM.gov\'s attachment listing, so only the description was read. A SAM.gov key in Settings adds a second way in.');
    }
  }
  final textFiles = files.where((a) => a.isText).toList();
  final pdfs = files.where((a) => a.isPdf).toList();
  final skipped = files.length - pdfs.length - textFiles.length;
  if (skipped > 0) notes.add('Skipped $skipped attachment(s) the phone can\'t read, such as Word files.');
  final reached = n.demo || notes.every((x) => !x.startsWith('Couldn\'t reach') && !x.startsWith('Could not reach') && !x.startsWith('Attachments not read today'));
  return AttachmentBundle(text: text, pdfs: pdfs, textFiles: textFiles, notes: notes, reached: reached, listed: outcomes);
}
