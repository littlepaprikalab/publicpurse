import 'dart:math' as math;

import 'package:url_launcher/url_launcher.dart';

import '../models/notice.dart';
import '../services/sam_client.dart';
import '../state/app_scope.dart';
import '../theme/skin.dart';
import '../ui.dart';
import 'format.dart';
import 'skin_widgets.dart';

/// What the row says about a file: "Ember reads it", or why not.
String fileStatus(ListedFile f) => switch (f.skip) {
      null => 'Ember reads it',
      SkipReason.format => 'Not read: Ember reads PDFs and text',
      SkipReason.tooBig => f.file.size > SamPublic.kMaxTotal ? 'Not read: over ${SamPublic.limitText}' : 'Not read: past ${SamPublic.limitText} in all',
      SkipReason.failed => 'Not read: it wouldn\'t download',
      SkipReason.refused => 'Not read: too much for Ember at once',
    };

/// The line under the list, counted from the files.
String filesSummary(List<ListedFile> files) {
  final read = files.where((f) => f.read).length;
  final all = files.length == 1 ? 'this file' : 'these ${files.length}';
  if (read == 0) return 'Ember reads none of these, so briefs and answers use the notice text.';
  if (read == files.length) return 'Ember reads ${files.length == 1 ? 'it' : 'all ${files.length}'} when you get a bid brief or ask a question.';
  return 'Ember reads $read of $all when you get a bid brief or ask a question.';
}

/// A notice's files on SAM.gov, newest first: what each one is, whether Ember
/// reads it, and a link to open it. The list costs nothing (no key, no Ember);
/// the Notice screen asks for it once per notice per session.
class NoticeFiles extends StatefulWidget {
  const NoticeFiles({super.key, required this.notice});
  final Notice notice;

  @override
  State<NoticeFiles> createState() => _NoticeFilesState();
}

class _NoticeFilesState extends State<NoticeFiles> {
  Future<List<PublicAttachment>>? _list;
  bool _asked = false;
  bool _all = false;

  /// Rows shown before "Show all": some notices list a hundred drawings.
  static const kShown = 8;

  /// Collapsed, it shows rows down to the last file Ember reads, but no more
  /// than this: Ember can read a hundred small PDFs.
  static const kShownMost = 16;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_asked) {
      _asked = true;
      _list = AppScope.of(context).listFiles(widget.notice);
    }
  }

  Future<void> _open(String url, String label) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Couldn\'t open $label.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = AppScope.of(context);
    final n = widget.notice;
    // As the Notice screen's other titles: the note sits beside the title, or under it
    // when they don't fit (narrow phone, large text), and both read as one heading.
    final header = t.isPro
        ? Semantics(
            container: true,
            header: true,
            child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.end, spacing: 12, children: [
              Text('Attachments', style: t.display(20)),
              Padding(padding: const EdgeInsets.only(bottom: 2), child: Text('from SAM.gov, newest first', style: t.body(14, color: t.muted))),
            ]),
          )
        : Semantics(container: true, header: true, child: Text('Files on SAM.gov', style: t.display(22)));

    Widget body;
    final known = s.attachmentsKnown(n.id);
    if (n.demo) {
      body = _line('Made-up demo notices have no files. A real notice lists its SAM.gov files here.');
    } else if (known != null && known.listed.isNotEmpty) {
      // Downloaded this session: say what really happened to each file,
      // including any Ember wouldn't take.
      final refused = known.refusedIds;
      body = _rows([for (final f in known.listed) f.read && refused.contains(f.file.resourceId) ? ListedFile(f.file, SkipReason.refused) : f]);
    } else if (known != null && known.count > 0) {
      // They came by the key route: only what it downloaded is known (no full
      // list, no public links), so say that rather than "Ember reads all".
      body = _rows(
        [for (final f in [...known.pdfs, ...known.textFiles]) ListedFile(PublicAttachment(name: f.name, resourceId: '', size: f.bytes.length))],
        summary: 'These came through your SAM.gov key, and Ember reads them. '
            '${known.notes.isEmpty ? '' : '${known.notes.join(' ')} '}The notice\'s SAM.gov page may have more files.',
      );
    } else if (_list == null) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _line('The web version can\'t list a notice\'s files: SAM.gov doesn\'t answer browsers. They\'re on the notice\'s SAM.gov page.'),
        if (n.samUrl.isNotEmpty) _textButton('Open on SAM.gov', () => _open(n.samUrl, 'the link')),
      ]);
    } else {
      body = FutureBuilder<List<PublicAttachment>>(
        // A new request gets a fresh builder: Try again shows "Checking…", not the old error.
        key: ObjectKey(_list),
        future: _list,
        initialData: s.filesListed(n.id),
        builder: (context, snap) {
          if (snap.hasData) {
            final files = snap.data!;
            if (files.isEmpty) return _line('SAM.gov lists no public files for this notice. Briefs and answers use the notice text.');
            return _rows(SamPublic.plan(files));
          }
          if (snap.error case SamPublicException(notFound: true)) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _line('SAM.gov\'s file list doesn\'t know this notice. Its SAM.gov page may still have files.'),
              if (n.samUrl.isNotEmpty) _textButton('Open on SAM.gov', () => _open(n.samUrl, 'the link')),
            ]);
          }
          if (snap.hasError) {
            return AmberNote(
              'Couldn\'t reach SAM.gov\'s list of files.',
              action: 'Try again',
              onAction: () => setState(() {
                _list = s.listFiles(n);
              }),
            );
          }
          return Semantics(liveRegion: true, child: _line('Checking SAM.gov for files…'));
        },
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [header, const SizedBox(height: 10), body]);
  }

  Widget _line(String text) => Text(text, style: context.t.body(15, color: context.t.muted));

  Widget _textButton(String label, VoidCallback onTap) {
    final t = context.t;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
      child: Text(label, style: t.body(15, weight: FontWeight.w600, color: t.isPro ? t.primary : t.ink).copyWith(decoration: TextDecoration.underline)),
    );
  }

  Widget _rows(List<ListedFile> files, {String? summary}) {
    final t = context.t;
    // Collapsed, it still shows the files Ember reads, up to [kShownMost] rows.
    final shown = _all ? files.length : math.min(math.max(kShown, files.lastIndexWhere((f) => f.read) + 1), kShownMost);
    final divider = Container(height: 1, color: t.isPro ? t.line : t.ink.withValues(alpha: 0.15));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SkinCard(
        padding: EdgeInsets.zero,
        clip: true,
        // The card paints an opaque box; the rows' ripples need a Material above it.
        child: Material(
          type: MaterialType.transparency,
          child: Column(children: [
            for (final (i, f) in files.take(shown).indexed) ...[
              if (i > 0) divider,
              _row(f),
            ],
          ]),
        ),
      ),
      if (_all || shown < files.length) _textButton(_all ? 'Show fewer' : 'Show all ${files.length} files', () => setState(() => _all = !_all)),
      const SizedBox(height: 10),
      Text(
        summary ?? '${filesSummary(files)}${files.any((f) => f.file.resourceId.isNotEmpty) ? ' Tap a file to open it on SAM.gov.' : ''}',
        style: t.body(14, color: t.muted),
      ),
    ]);
  }

  Widget _row(ListedFile f) {
    final t = context.t;
    final a = f.file;
    final size = bytesText(a.size);
    final status = fileStatus(f);
    final facts = [a.kind, if (size.isNotEmpty) size].join(' · ');
    final canOpen = a.resourceId.isNotEmpty;
    final icon = switch (a.kind) {
      'PDF' => Icons.picture_as_pdf_outlined,
      'Word' || 'Text' || 'Web page' => Icons.description_outlined,
      'Excel' => Icons.table_chart_outlined,
      'Image' => Icons.image_outlined,
      'ZIP' => Icons.folder_zip_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 22, color: f.read ? (t.isPro ? t.primary : t.ink) : t.muted)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.name, style: t.body(15, weight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 3),
            Text.rich(TextSpan(children: [
              TextSpan(text: '$facts · ', style: t.isPro ? t.mono(12, color: t.muted) : t.body(13, color: t.muted)),
              TextSpan(text: status, style: t.body(13, weight: f.read ? FontWeight.w600 : FontWeight.w400, color: f.read ? t.good : t.muted)),
            ])),
          ]),
        ),
        if (canOpen) Padding(padding: const EdgeInsets.only(left: 8, top: 2), child: Icon(Icons.open_in_new, size: 18, color: t.muted)),
      ]),
    );
    final label = '${a.name}. $facts. $status.';
    if (!canOpen) return Semantics(label: label, excludeSemantics: true, container: true, child: row);
    return Semantics(
      button: true,
      label: '$label Opens on SAM.gov.',
      excludeSemantics: true,
      container: true,
      onTap: () => _open(a.downloadUrl, a.name),
      child: InkWell(
        onTap: () => _open(a.downloadUrl, a.name),
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: kTap), child: row),
      ),
    );
  }
}
