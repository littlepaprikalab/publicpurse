import 'dart:convert';

import '../models/brief.dart';
import '../models/notice.dart';
import 'ember_client.dart';
import 'quote_check.dart';
import 'sam_client.dart';

const String kBriefSystem = '''
You help a small business decide whether to bid on a U.S. federal contract.
Read the notice and any attachments. Use only what they say; never guess.
Return only a JSON object:
{
  "verdict": "GO" | "MAYBE" | "NO-GO",
  "headline": "what they are buying, 12 words or fewer",
  "items": [{"label": "...", "value": "...", "quote": "exact words copied from the notice"}],
  "risks": ["short phrase", ...],
  "next_steps": ["short phrase", ...]
}
Add items, when the notice states them, for: due date, site visit, scope and size,
what it takes to bid (references, insurance, licenses, clearance, bonding),
how the winner is picked, and wage rules.
Every quote must be copied word for word. If something is not stated, leave it out.
Base the verdict on the business profile: GO if it fits and nothing blocks it,
NO-GO if something rules them out, otherwise MAYBE.''';

class BriefService {
  const BriefService({this.ember, this.sam});

  final EmberClient? ember;
  final SamClient? sam;

  Future<Brief> run(Notice n, {required String profile}) async {
    final e = ember;
    if (e == null) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return demoBrief(n);
    }

    final notes = <String>[];
    var text = n.description;
    var files = <SamAttachment>[];
    final s = sam;

    if (s != null && !n.demo) {
      try {
        final opp = await s.findOpportunity(n.id, posted: n.posted);
        if (opp == null) {
          notes.add('SAM.gov did not return this notice, so only the saved description was read.');
        } else {
          final d = opp['description'];
          if (d is String && d.isNotEmpty) {
            final full = await s.fetchDescription(d);
            if (full.length > text.length) text = full;
          }
          final links = opp['resourceLinks'];
          if (links is List) {
            files = await s.downloadAttachments(links.map((x) => x.toString()).toList());
          }
        }
      } catch (err) {
        notes.add('Could not reach SAM.gov ($err), so only the saved description was read.');
      }
    } else if (!n.demo) {
      notes.add('Add a SAM.gov API key in Settings to read the attachments too.');
    }

    // Plain-text attachments go into the text we can check quotes against.
    var sourceText = text;
    final textFiles = files.where((a) => a.isText).toList();
    for (final f in textFiles) {
      sourceText += '\n\n--- ${f.name} ---\n${stripHtml(utf8.decode(f.bytes, allowMalformed: true))}';
    }
    final pdfs = files.where((a) => a.isPdf).toList();
    final skipped = files.length - pdfs.length - textFiles.length;
    if (skipped > 0) notes.add('Skipped $skipped attachment(s) the phone cannot read, such as Word files.');

    final userText = 'Business profile:\n$profile\n\n'
        'Notice fields:\n${jsonEncode(n.toPromptJson())}\n\n'
        'Notice text:\n${_clip(sourceText, 60000)}';

    late EmberResult result;
    if (pdfs.isEmpty) {
      result = await e.json(system: kBriefSystem, user: userText, maxTokens: 6000, cacheKey: 'notice-${n.id}');
    } else {
      final parts = <Map<String, dynamic>>[
        {'type': 'text', 'text': userText},
        for (final f in pdfs)
          {
            'type': 'file',
            'file': {
              'filename': f.name,
              'file_data': 'data:application/pdf;base64,${base64Encode(f.bytes)}',
            },
          },
      ];
      try {
        result = await e.json(system: kBriefSystem, user: parts, maxTokens: 6000, cacheKey: 'notice-${n.id}');
        notes.add('Read ${pdfs.length} PDF attachment(s). Quotes from PDFs can\'t be checked on the phone, so they show as "check this".');
      } on EmberException catch (err) {
        final code = err.statusCode ?? 0;
        if (code < 400 || code >= 500) rethrow;
        notes.add('Ember would not take the PDF files ($code), so this brief uses the description only.');
        result = await e.json(system: kBriefSystem, user: userText, maxTokens: 6000, cacheKey: 'notice-${n.id}');
      }
    }

    return Brief.fromEmber(
      result.data,
      sourceText: sourceText,
      costUsd: result.usage.usd,
      notes: notes,
    );
  }

  static String _clip(String s, int max) => s.length > max ? '${s.substring(0, max)}\n[cut off]' : s;
}

/// A brief made from saved fields only, with no Ember call.
Brief demoBrief(Notice n) {
  String dueText() {
    final d = n.due;
    if (d == null) return 'Not stated';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[d.month - 1]} ${d.day}, ${d.year}';
  }

  String? quoteFor(String field) {
    for (final e in n.evidence) {
      if (e.field == field) return e.quote;
    }
    return null;
  }

  final verdict = n.needsClearance
      ? 'NO-GO'
      : n.newcomerFriendly >= 4
          ? 'GO'
          : 'MAYBE';

  return Brief(
    verdict: verdict,
    headline: n.summary,
    items: [
      BriefItem(label: 'Due', value: dueText()),
      if (n.noticeType.isNotEmpty) BriefItem(label: 'Stage', value: n.noticeType),
      if (n.setAside.isNotEmpty) BriefItem(label: 'Who can bid', value: n.setAside),
      if (n.scale.isNotEmpty) BriefItem(label: 'Size', value: n.scale, quote: quoteFor('scale')),
      BriefItem(
        label: 'Security clearance',
        value: n.needsClearance ? 'Required' : 'Not mentioned',
        quote: quoteFor('needs_clearance'),
      ),
    ],
    risks: [
      ...n.barriers,
      if (n.isSourcesSought) 'Not a bid yet: reply to get on the agency\'s radar',
    ],
    nextSteps: const [
      'Open the full notice and attachments',
      'Confirm the due date and any site visit',
      'Line up past-performance references',
    ],
    notes: const ['Demo brief made from saved fields, with no Ember call. Add your Ember API key in Settings for a real read.'],
    demo: true,
  );
}
