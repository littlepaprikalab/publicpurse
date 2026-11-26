import 'dart:convert';

import '../models/brief.dart';
import '../models/notice.dart';
import 'ask_service.dart' show noticeFieldsText;
import 'attachments.dart';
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

/// The most attachments can add: 20 MB of PDFs (the download cap) at ~62 bytes a token.
const kMaxAttachmentTokens = 20 * 1024 * 1024 ~/ 62;

/// The brief's price as the button shows it. Once the files are known (or can't be
/// fetched: demo, web), an estimate; before that, the most it could cost, since a
/// notice's PDFs can be most of the price.
String briefPriceLabel(Notice n, {int? knownTokens, bool canFetch = false, bool short = false}) {
  if (knownTokens != null || !canFetch || n.demo) {
    final usd = estimateBriefUsd(n, attachmentTokens: knownTokens ?? 0);
    return short ? _centsShort(usd) : (usd * 100 < 1 ? 'under 1¢' : 'about ${(usd * 100).round()}¢');
  }
  final most = estimateBriefUsd(n, attachmentTokens: kMaxAttachmentTokens);
  return 'up to ${_centsShort(most)}';
}

String _centsShort(double usd) {
  final c = usd * 100;
  if (c > 0 && c < 1) return 'under 1¢';
  return usd >= 1 ? '\$${usd.toStringAsFixed(2)}' : '${c.round()}¢';
}

class BriefService {
  const BriefService({this.ember, this.sam, this.samPublic});

  final EmberClient? ember;

  /// The official API, with the user's SAM.gov key. The fallback.
  final SamClient? sam;

  /// SAM.gov's public listing, no key. Tried first (not on web: CORS).
  final SamPublic? samPublic;

  /// Writes a brief with Ember. Without a client, use [fieldsBrief] or a saved one.
  Future<Brief> run(
    Notice n, {
    required String profile,
    required DateTime today,
    EmberCancel? cancel,
    void Function(String)? progress,
    AttachmentBundle? attachments,
  }) async {
    final e = ember;
    if (e == null) return fieldsBrief(n, today);

    // The attachments may already be here (Ask fetched them); else fetch them now.
    final bundle = attachments ?? await fetchAttachments(n, pub: samPublic, sam: sam, progress: progress);
    final notes = [...bundle.notes];
    final sourceText = bundle.sourceText;
    final pdfs = bundle.pdfs;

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
        ...bundle.pdfParts,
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
      // The quote names the place; an office's city (shown when the notice gives none) is not it.
      'city' => n.placeNote == 'office' || n.place.isEmpty ? 'Place named in the notice' : 'Place: ${n.place}',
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
