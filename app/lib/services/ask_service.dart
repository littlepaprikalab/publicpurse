import 'dart:convert';

import '../models/ask.dart';
import '../models/notice.dart';
import '../models/states.dart';
import 'attachments.dart';
import 'ember_client.dart';
import 'quote_check.dart';
import 'sam_client.dart' show SamAttachment;

const String kAskSystem = '''
You answer a small-business owner's question about one U.S. federal contract notice.
Use only the notice text, the attachments and the business profile below. Never guess.
If the answer is not stated, say so with status "not_stated".
Copy every quote word for word from the notice or an attachment.
Keep the answer under 80 words, in plain English. Label any estimate as an estimate and show its inputs.
No legal or pricing advice.
Return only this JSON object:
{"status": "answered" | "partly" | "not_stated",
 "answer": "plain English, 80 words or fewer",
 "quotes": [{"quote": "exact words from the notice", "source": "description"}],
 "estimate": "optional labeled estimate with the numbers it used, or empty",
 "follow_ups": ["up to 3 short questions"]}''';

const String kOfficerSystem = '''
You draft a short, polite question from a small business to a federal contracting officer.
Write 2 or 3 sentences. Name the solicitation number if given. Cite the section if known.
Do not invent facts. Return only JSON: {"draft": "the message"}''';

const kNotAdvice = 'You decide, price and submit.';

/// Suggested questions: first from what Ember already found in this notice,
/// then a fixed set by notice type. Code picks them; no Ember call.
List<String> suggestedQuestions(Notice n) {
  final out = <String>[];
  final b = n.barriers.map((x) => x.toLowerCase()).join(' | ');
  final text = n.description.toLowerCase();
  if (n.siteVisit != null || b.contains('site visit')) {
    out.add(n.siteVisit != null
        ? 'What happens at the ${_md(n.siteVisit!)} site visit, and how do I sign up?'
        : 'What happens at the site visit, and how do I sign up?');
  }
  if (n.needsClearance || b.contains('clearance')) out.add('What clearance is needed, and can I get it in time?');
  if (b.contains('bond') || text.contains('performance bond') || text.contains('bid bond')) out.add('How much bonding do I need?');
  if (b.contains('brand name') || text.contains('brand name or equal')) out.add('Can I offer an equal product?');
  if (b.contains('wage') || text.contains('wage determination')) out.add('What wage rates do I have to pay?');
  if (RegExp(r'\b(\d+|multiple|several) (separate )?sites\b').hasMatch(b) || RegExp(r'\b(\d+|multiple|several) separate sites\b').hasMatch(text)) {
    out.add('How many sites, and how far apart?');
  }
  final byType = n.isSourcesSought
      ? ['Should I reply?', 'What should my reply include?', 'Draft my reply']
      : n.isPresolicitation
          ? ['When will the real solicitation post?', 'How do I get ready?']
          : ['Can I bid on this?', 'What do I have to submit, and by when?', 'How will they pick the winner?', "What's the catch?", 'How big is the job, really?'];
  for (final q in byType) {
    if (!out.contains(q)) out.add(q);
  }
  return out;
}

String _md(DateTime d) => '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.day}';

/// The same leading context every time, so follow-ups read it from the cache.
/// With [attachments], the text includes plain-text files and names the PDFs
/// that follow as file parts ([pdfs], or the ones the bundle sends now).
String askContext(Notice n, String profile, [AttachmentBundle? attachments, List<SamAttachment>? pdfs]) {
  final text = _clip(attachments?.sourceText ?? n.description, 60000);
  pdfs ??= attachments?.sendPdfs ?? const [];
  return 'Business profile:\n$profile\n\n'
      'Notice fields:\n${jsonEncode(n.toPromptJson())}\n\n'
      'Notice text (description):\n${text.isEmpty ? '(no description saved)' : text}'
      '${pdfs.isEmpty ? '' : '\n\nAttached files: ${pdfs.map((f) => f.name).join(', ')}. For quotes from a file, use its name as the source.'}';
}

/// The same cut as the brief's, so a huge text attachment can't blow up every question.
String _clip(String s, int max) => s.length > max ? '${s.substring(0, max)}\n[cut off]' : s;

/// The notice's own SAM.gov form fields, which quotes may also come from.
/// Only fields from SAM.gov itself; never Ember's own readings (summary, scale).
String noticeFieldsText(Notice n) => [
      n.title,
      n.setAside,
      n.agency,
      n.noticeType,
      n.solNumber,
      n.naics,
      // The place counts only when it came from the SAM.gov form itself.
      if (n.placeSource == 'sam' || (n.placeSource.isEmpty && n.placeNote != 'office')) ...[n.place, '${n.city}, ${_stateName(n.state)}', '${n.city} ${n.state}'],
      if (n.due != null) n.due!.toIso8601String().substring(0, 10),
    ].where((x) => x.trim().isNotEmpty).join('\n');

String _stateName(String st) => kStateNames[st] ?? st;

/// Checks Ember's reply against [sourceText]: quotes that aren't there are dropped.
/// A quote that isn't in [sourceText] or [fieldsText] is dropped, unless PDFs
/// were sent ([attachmentNames]): then it's kept but marked "from the
/// attachment; check it", since the phone can't search inside a PDF.
AskTurn parseAnswer(
  Map<String, dynamic> j, {
  required String question,
  required String sourceText,
  String fieldsText = '',
  List<String> attachmentNames = const [],
  String note = '',
  double costUsd = 0,
  DateTime? at,
}) {
  final quotes = <AskQuote>[];
  var dropped = 0;
  final raw = j['quotes'];
  if (raw is List) {
    for (final q in raw) {
      final text = (q is Map ? q['quote'] : q)?.toString().trim() ?? '';
      if (text.isEmpty) continue;
      if (quoteFound(text, sourceText)) {
        quotes.add(AskQuote(text, 'description'));
      } else if (fieldsText.isNotEmpty && quoteFound(text, fieldsText)) {
        quotes.add(AskQuote(text, 'Notice field'));
      } else if (attachmentNames.isNotEmpty) {
        final said = (q is Map ? '${q['source'] ?? ''}' : '').toLowerCase();
        final name = attachmentNames.firstWhere((a) => said.isNotEmpty && (said.contains(a.toLowerCase()) || a.toLowerCase().contains(said)), orElse: () => 'an attachment');
        quotes.add(AskQuote(text, name, fromAttachment: true));
      } else {
        dropped++;
      }
    }
  }
  var answer = '${j['answer'] ?? ''}'.trim();
  final words = answer.split(RegExp(r'\s+'));
  if (words.length > 95) answer = '${words.take(90).join(' ')}…';
  return AskTurn(
    question: question,
    status: parseAskStatus(j['status']),
    answer: answer.isEmpty ? 'Ember didn\'t give an answer.' : answer,
    quotes: quotes,
    estimate: '${j['estimate'] ?? ''}'.trim(),
    followUps: [for (final f in (j['follow_ups'] is List ? j['follow_ups'] as List : const [])) '$f'.trim()].where((f) => f.isNotEmpty).take(3).toList(),
    droppedQuotes: dropped,
    note: note,
    costUsd: costUsd,
    at: at,
  );
}

class AskService {
  const AskService(this.ember);
  final EmberClient ember;

  /// [attachments] (from fetchAttachments; the same files the brief reads) go
  /// first, the question last, so every question about this notice shares one
  /// cached prefix.
  Future<AskTurn> ask(Notice n, String question, {required String profile, DateTime? now, EmberCancel? cancel, AttachmentBundle? attachments}) async {
    Future<EmberResult> call(Object user, {Duration timeout = const Duration(seconds: 90)}) => ember.json(
          system: kAskSystem,
          user: user,
          maxTokens: 3000,
          effort: EmberEffort.low,
          cacheKey: 'ask-${n.id}',
          cancel: cancel,
          timeout: timeout,
        );
    // With the PDFs, best first; with fewer, or none, if Ember refuses them for size.
    final (r, sent) = await callWithFiles(attachments, (pdfs) {
      final context = askContext(n, profile, attachments, pdfs);
      if (pdfs.isEmpty) return call('$context\n\nQuestion: $question');
      return call([
        {'type': 'text', 'text': context},
        ...AttachmentBundle.filesFor(pdfs),
        {'type': 'text', 'text': 'Question: $question'},
      ], timeout: AttachmentBundle.timeoutFor(pdfs));
    });
    return parseAnswer(
      r.data,
      question: question,
      // Quotes are checked against exactly the text that was sent.
      sourceText: _clip(attachments?.sourceText ?? n.description, 60000),
      fieldsText: noticeFieldsText(n),
      attachmentNames: [for (final f in sent) f.name],
      note: attachments?.refusalNote(sent) ?? '',
      costUsd: r.usage.usd,
      at: now,
    );
  }

  /// How long Ember keeps a notice's files in its prompt cache, as the price
  /// estimate assumes (not measured; a guess on the cautious side).
  static const kCacheFresh = Duration(minutes: 5);

  /// A rough cost for the next question: the whole context the first time,
  /// mostly cached after that.
  /// [pdfTokens] stands in for the files before they're downloaded (from the
  /// listing, or the most they could be).
  static double estimateUsd(Notice n, AttachmentBundle? a, {required bool first, int? pdfTokens}) {
    final input = 900 + _clip(a?.sourceText ?? n.description, 60000).length ~/ 4 + (pdfTokens ?? a?.pdfTokens ?? 0);
    // After the first question only the new question is uncached; the rest is read from the cache.
    return (first ? input * kPriceInput : 150 * kPriceInput + input * kPriceCachedInput) + 900 * kPriceOutput;
  }

  Future<(String, double)> officerDraft(Notice n, String question, {String business = '', EmberCancel? cancel}) async {
    final r = await ember.json(
      system: kOfficerSystem,
      user: 'Solicitation: ${n.solNumber.isEmpty ? '(no number)' : n.solNumber}\nTitle: ${n.title}\n'
          'Agency: ${n.agency}\nBusiness: ${business.isEmpty ? 'a small business' : business}\n'
          'Draft 2 or 3 polite sentences asking the contracting officer: $question',
      maxTokens: 1200,
      effort: EmberEffort.minimal,
      cancel: cancel,
    );
    final d = '${r.data['draft'] ?? ''}'.trim();
    if (d.isEmpty) throw EmberException('Ember returned an empty draft');
    return (d, r.usage.usd);
  }
}

/// A plain officer question made by code, for when there's no key.
String templateDraft(Notice n, String question, {String business = ''}) {
  final to = n.contactName.isEmpty ? 'Contracting Officer' : n.contactName;
  final ref = n.solNumber.isEmpty ? '"${n.title}"' : 'solicitation ${n.solNumber} ("${n.title}")';
  final q = question.trim().replaceAll(RegExp(r'[?.]+$'), '');
  return 'Dear $to,\n\nRegarding $ref: the notice doesn\'t say, so could you please clarify: ${q[0].toLowerCase()}${q.substring(1)}?\n\n'
      'Thank you,\n${business.isEmpty ? '[Your name]' : business}';
}

/// Checks a stored answer's quotes again against the notice as it is now.
/// A quote that's no longer there is dropped, like at answer time.
AskTurn reverifyTurn(AskTurn t, Notice n) {
  if (t.quotes.isEmpty) return t;
  final fields = noticeFieldsText(n);
  final kept = [for (final q in t.quotes) if (q.fromAttachment || quoteFound(q.quote, n.description) || quoteFound(q.quote, fields)) q];
  if (kept.length == t.quotes.length) return t;
  return AskTurn(
    question: t.question,
    status: t.status,
    answer: t.answer,
    quotes: kept,
    estimate: t.estimate,
    followUps: t.followUps,
    officerDraft: t.officerDraft,
    droppedQuotes: t.droppedQuotes + t.quotes.length - kept.length,
    costUsd: t.costUsd,
    at: t.at,
    saved: t.saved,
    templateDraft: t.templateDraft,
    filtered: t.filtered,
  );
}
