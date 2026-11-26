import 'dart:convert';

import '../models/brief.dart';
import '../models/notice.dart';
import 'ask_service.dart' show noticeFieldsText;
import 'ember_client.dart';
import 'quote_check.dart';
import 'sam_client.dart';

const String kBriefSystem = '''
You help a small business decide whether to bid on one U.S. federal contract notice.
Read the notice and any attachments. Use only what they say and the business profile; never guess.
Return only a JSON object:
{
  "verdict": "BID" | "MAYBE" | "PASS",
  "headline": "what they are buying and where, 12 words or fewer",
  "why": "the main reason for the verdict, 8 words or fewer",
  "note": "your one-line margin note to the owner, 10 words or fewer",
  "findings": [{"text": "a short finding, 10 words or fewer", "quote": "exact words copied from the notice"}],
  "risks": [{"level": "high" | "medium" | "low", "text": "a short risk, 10 words or fewer"}],
  "actions": [{"text": "a short move, imperative", "by": "YYYY-MM-DD or null", "detail": "8 words or fewer"}]
}
Give 3 to 5 findings, when the notice states them: site visit, scope and size, what it takes to bid
(references, insurance, licenses, clearance, bonding), how the winner is picked, and wage rules.
Every finding needs a quote copied word for word from the notice text or the notice fields.
If you can't quote it, leave the finding out.
Give 3 actions with dates on or before the response deadline. Today is {today}.
BID if it fits the profile and nothing blocks it, PASS if something rules the business out, otherwise MAYBE.
No legal or pricing advice.''';

/// The cost of a brief before it runs, from the text size (code, not Ember).
double estimateBriefUsd(Notice n, {int attachmentTokens = 0}) {
  final input = 900 + n.description.length ~/ 4 + attachmentTokens;
  const output = 2600; // findings + reasoning
  return input * kPriceInput + output * kPriceOutput;
}

class BriefService {
  const BriefService({this.ember, this.sam, this.samPublic});

  final EmberClient? ember;

  /// The official API, with the user's SAM.gov key. The fallback.
  final SamClient? sam;

  /// SAM.gov's public listing, no key. Tried first (not on web: CORS).
  final SamPublic? samPublic;

  /// Writes a brief with Ember. Without a client, use [fieldsBrief] or a saved one.
  Future<Brief> run(Notice n, {required String profile, required DateTime today, EmberCancel? cancel, void Function(String)? progress}) async {
    final e = ember;
    if (e == null) return fieldsBrief(n, today);

    final notes = <String>[];
    var text = n.description;
    var files = <SamAttachment>[];
    final s = sam;

    if (!n.demo) {
      // 1. SAM.gov's public listing: no key, and it doesn't use the key's small daily quota.
      var done = false;
      final p = samPublic;
      if (p != null) {
        progress?.call('Checking SAM.gov for attachments');
        try {
          final listed = await p.list(n.samId);
          if (listed.isEmpty) {
            notes.add('SAM.gov lists no public attachments for this notice, so the description was read.');
          } else {
            progress?.call('Downloading ${listed.length > 4 ? 'the first 4 of ${listed.length}' : '${listed.length}'} attachment${listed.length == 1 ? '' : 's'} from SAM.gov');
            final got = await p.download(listed);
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
      // 2. The official API with the user's key: the full description and attachments.
      if (!done && s != null) {
        progress?.call('Getting the full notice from SAM.gov');
        try {
          final opp = await s.findOpportunity(n.samId, posted: n.posted);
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
              progress?.call('Downloading up to 4 attachments');
              files = await s.downloadAttachments(links.map((x) => x.toString()).toList());
            }
          }
          done = true;
        } on SamLimitException {
          notes.add('Attachments not read today: the SAM.gov key hit its daily limit.');
          done = true;
        } catch (err) {
          notes.add('Could not reach SAM.gov, so only the saved description was read.');
          done = true;
        }
      }
      // 3. Neither: the description only, and say so.
      if (!done) {
        notes.add(p == null
            ? 'Only the description was read: this version of the app can\'t fetch SAM.gov attachments.'
            : 'Couldn\'t reach SAM.gov\'s attachment listing, so only the description was read. A SAM.gov key in Settings adds a second way in.');
      }
    }

    // Plain-text attachments join the text that quotes are checked against.
    var sourceText = text;
    final textFiles = files.where((a) => a.isText).toList();
    for (final f in textFiles) {
      sourceText += '\n\n--- ${f.name} ---\n${stripHtml(utf8.decode(f.bytes, allowMalformed: true))}';
    }
    final pdfs = files.where((a) => a.isPdf).toList();
    final skipped = files.length - pdfs.length - textFiles.length;
    if (skipped > 0) notes.add('Skipped $skipped attachment(s) the phone can\'t read, such as Word files.');

    final system = kBriefSystem.replaceAll('{today}', today.toIso8601String().substring(0, 10));
    final userText = 'Business profile:\n$profile\n\n'
        'Notice fields:\n${jsonEncode(n.toPromptJson())}\n\n'
        'Notice text:\n${_clip(sourceText, 60000)}';

    progress?.call(pdfs.isEmpty ? 'Reading the notice' : 'Reading the notice and ${pdfs.length} attachment${pdfs.length == 1 ? '' : 's'}');
    late EmberResult result;
    var sentPdfs = false;
    if (pdfs.isEmpty) {
      result = await e.json(system: system, user: userText, maxTokens: 6000, cacheKey: 'notice-${n.id}', cancel: cancel);
    } else {
      final parts = <Map<String, dynamic>>[
        {'type': 'text', 'text': userText},
        for (final f in pdfs)
          {
            'type': 'file',
            'file': {'filename': f.name, 'file_data': 'data:application/pdf;base64,${base64Encode(f.bytes)}'},
          },
      ];
      try {
        result = await e.json(system: system, user: parts, maxTokens: 6000, cacheKey: 'notice-${n.id}', cancel: cancel, timeout: const Duration(seconds: 150));
        sentPdfs = true;
        notes.add('Read ${pdfs.length} PDF attachment(s). Quotes from PDFs can\'t be checked on the phone; they say "from the attachment".');
      } on EmberException catch (err) {
        final code = err.statusCode ?? 0;
        if (err.canceled || code < 400 || code >= 500 || err.isAuth || err.isRateLimit || err.isFiltered) rethrow;
        notes.add('Ember wouldn\'t take the PDF files, so this brief uses the description only.');
        result = await e.json(system: system, user: userText, maxTokens: 6000, cacheKey: 'notice-${n.id}', cancel: cancel);
      }
    }

    return Brief.fromEmber(
      result.data,
      sourceText: '$sourceText\n${noticeFieldsText(n)}',
      due: n.due,
      today: today,
      attachmentsSent: sentPdfs,
      costUsd: result.usage.usd,
      notes: notes,
    );
  }

  static String _clip(String s, int max) => s.length > max ? '${s.substring(0, max)}\n[cut off]' : s;
}

/// A brief made from the stored fields only, with no Ember call. Every quote
/// comes from the pipeline's verified evidence; dates come from the data.
Brief fieldsBrief(Notice n, DateTime today) {
  final verdict = n.needsClearance
      ? Verdict.pass
      : n.newcomerFriendly >= 4
          ? Verdict.bid
          : Verdict.maybe;
  final findings = <Finding>[
    for (final e in n.evidence)
      if (quoteFound(e.quote, n.description)) Finding(text: _fieldLabel(e.field, n), quote: e.quote) else Finding(text: _fieldLabel(e.field, n), verified: false),
    for (final f in n.unverified) Finding(text: '${f.replaceAll('_', ' ')}: Ember\'s reading couldn\'t be checked', verified: false),
  ];
  final days = n.daysLeft(today);
  final actions = <ActionItem>[
    if (n.siteVisit != null && !n.siteVisit!.isBefore(today)) ActionItem(text: 'Register for the site visit', by: today, detail: 'Visit is ${_md(n.siteVisit!)}'),
    if (n.questionsDue != null && !n.questionsDue!.isBefore(today)) ActionItem(text: 'Send any questions', by: n.questionsDue, detail: 'Questions due ${_md(n.questionsDue!)}'),
    ActionItem(text: 'Read the full notice and attachments', by: today),
    if (n.due != null) ActionItem(text: 'Decide go or no-go', by: addDays(n.due!, (days ?? 0) > 10 ? -7 : -1)),
  ];
  return Brief(
    verdict: verdict,
    headline: n.summary,
    why: verdict == Verdict.pass ? 'Needs a security clearance' : verdict == Verdict.bid ? 'Newcomer-friendly, no clearance' : 'Some hurdles to check',
    findings: findings,
    risks: [for (final b in n.barriers.take(3)) Risk(RiskLevel.medium, b)],
    actions: actions.take(3).toList(),
    notes: const ['Made from the saved fields, with no Ember call. Add your Ember key in Settings for a full read.'],
    fromFields: true,
    createdAt: today,
  );
}

String _fieldLabel(String field, Notice n) => switch (field) {
      'scale' => n.scale.isEmpty ? 'Size' : 'Size: ${n.scale}',
      'value' => 'Value: ${n.value}',
      'needs_clearance' => n.needsClearance ? 'Security clearance required' : 'Clearance',
      'barriers' => 'Watch out',
      'site_visit_date' => 'Site visit',
      'questions_due' => 'Questions deadline',
      'city' => 'Place: ${n.place}',
      _ => field.replaceAll('_', ' '),
    };

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _md(DateTime d) => '${_months[d.month - 1]} ${d.day}';

/// Checks a stored brief's quotes again against the notice as it is now.
Brief reverifyBrief(Brief b, Notice n) {
  final fields = noticeFieldsText(n);
  var changed = false;
  final findings = [
    for (final f in b.findings)
      if (f.verified && f.quote != null && !quoteFound(f.quote!, n.description) && !quoteFound(f.quote!, fields))
        (() {
          changed = true;
          return Finding(text: f.text, verified: false);
        })()
      else
        f,
  ];
  if (!changed) return b;
  return Brief(
    verdict: b.verdict,
    headline: b.headline,
    why: b.why,
    note: b.note,
    findings: findings,
    risks: b.risks,
    actions: b.actions,
    notes: b.notes,
    costUsd: b.costUsd,
    saved: b.saved,
    fromFields: b.fromFields,
    createdAt: b.createdAt,
  );
}
