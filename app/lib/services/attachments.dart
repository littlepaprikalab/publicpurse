import 'dart:convert';

import '../models/notice.dart';
import 'quote_check.dart';
import 'sam_client.dart';

/// What the app could read for one notice: the best description, its
/// attachments, and notes on anything it couldn't read. Brief and Ask share
/// one of these per notice, so the files are downloaded once.
class AttachmentBundle {
  const AttachmentBundle({required this.text, this.pdfs = const [], this.textFiles = const [], this.notes = const [], this.reached = true});

  /// False when no route reached SAM.gov (worth trying again later).
  final bool reached;

  /// The description (the full one from the key route, when it's longer).
  final String text;

  /// Sent to Ember as files. Quotes from these can't be checked on the phone.
  final List<SamAttachment> pdfs;

  /// Plain-text files: added to the text that quotes are checked against.
  final List<SamAttachment> textFiles;
  final List<String> notes;

  int get count => pdfs.length + textFiles.length;
  int get pdfBytes => pdfs.fold(0, (a, f) => a + f.bytes.length);
  List<String> get names => [for (final f in [...pdfs, ...textFiles]) f.name];

  /// The text quotes are checked against: the description plus text attachments.
  String get sourceText {
    final b = StringBuffer(text);
    for (final f in textFiles) {
      b.write('\n\n--- ${f.name} ---\n${stripHtml(utf8.decode(f.bytes, allowMalformed: true))}');
    }
    return b.toString();
  }

  /// PDFs as chat content parts (OpenAI-style file parts; verified with the API).
  List<Map<String, dynamic>> get pdfParts => [
        for (final f in pdfs)
          {
            'type': 'file',
            'file': {'filename': f.name, 'file_data': 'data:application/pdf;base64,${base64Encode(f.bytes)}'},
          },
      ];

  /// Rough input tokens for the PDFs (a 3.4 MB solicitation PDF measured ~55,000).
  int get pdfTokens => pdfBytes ~/ 62;
}

/// Gets a notice's attachments: SAM.gov's public listing first (no key, and it
/// doesn't use the key's small daily quota), then the official API with the
/// user's key, then the description alone. Never throws; notes say what happened.
Future<AttachmentBundle> fetchAttachments(Notice n, {SamPublic? pub, SamClient? sam, void Function(String)? progress}) async {
  final notes = <String>[];
  var text = n.description;
  var files = <SamAttachment>[];
  if (!n.demo) {
    var done = false;
    if (pub != null) {
      progress?.call('Checking SAM.gov for attachments');
      try {
        final listed = await pub.list(n.samId);
        if (listed.isEmpty) {
          notes.add('SAM.gov lists no public attachments for this notice, so the description was read.');
        } else {
          progress?.call('Downloading ${listed.length > 4 ? 'the first 4 of ${listed.length}' : '${listed.length}'} attachment${listed.length == 1 ? '' : 's'} from SAM.gov');
          final got = await pub.download(listed);
          files = got.files;
          if (got.tooBig > 0) notes.add('Skipped ${got.tooBig} attachment${got.tooBig == 1 ? '' : 's'} too large for the phone (over 8 MB, or 20 MB in all).');
          if (got.beyondLimit > 0) notes.add('Read the first 4 attachments; ${got.beyondLimit} more are on SAM.gov.');
          if (got.failed > 0) notes.add('${got.failed} attachment${got.failed == 1 ? '' : 's'} wouldn\'t download.');
        }
        done = true;
      } catch (_) {
        // The listing is undocumented: on any surprise, fall back below.
      }
    }
    if (!done && sam != null) {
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
            progress?.call('Downloading up to 4 attachments');
            files = await sam.downloadAttachments(links.map((x) => x.toString()).toList());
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
          : 'Couldn\'t reach SAM.gov\'s attachment listing, so only the description was read. A SAM.gov key in Settings adds a second way in.');
    }
  }
  final textFiles = files.where((a) => a.isText).toList();
  final pdfs = files.where((a) => a.isPdf).toList();
  final skipped = files.length - pdfs.length - textFiles.length;
  if (skipped > 0) notes.add('Skipped $skipped attachment(s) the phone can\'t read, such as Word files.');
  final reached = n.demo || notes.every((x) => !x.startsWith('Couldn\'t reach') && !x.startsWith('Could not reach') && !x.startsWith('Attachments not read today'));
  return AttachmentBundle(text: text, pdfs: pdfs, textFiles: textFiles, notes: notes, reached: reached);
}
