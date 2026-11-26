import 'dart:convert';

import '../models/ask.dart';
import '../models/notice.dart';
import 'ember_client.dart';
import 'quote_check.dart';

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
String askContext(Notice n, String profile) => 'Business profile:\n$profile\n\n'
    'Notice fields:\n${jsonEncode(n.toPromptJson())}\n\n'
    'Notice text (description):\n${n.description.isEmpty ? '(no description saved)' : n.description}';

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

String _stateName(String st) => const {'TX': 'Texas', 'OK': 'Oklahoma', 'NM': 'New Mexico', 'LA': 'Louisiana', 'AR': 'Arkansas'}[st] ?? st;

/// Checks Ember's reply against [sourceText]: quotes that aren't there are dropped.
AskTurn parseAnswer(Map<String, dynamic> j, {required String question, required String sourceText, String fieldsText = '', double costUsd = 0, DateTime? at}) {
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
    costUsd: costUsd,
    at: at,
  );
}

class AskService {
  const AskService(this.ember);
  final EmberClient ember;

  Future<AskTurn> ask(Notice n, String question, {required String profile, DateTime? now, EmberCancel? cancel}) async {
    final r = await ember.json(
      system: kAskSystem,
      user: '${askContext(n, profile)}\n\nQuestion: $question',
      maxTokens: 3000,
      effort: EmberEffort.low,
      cacheKey: 'ask-${n.id}',
      cancel: cancel,
    );
    return parseAnswer(r.data, question: question, sourceText: n.description, fieldsText: noticeFieldsText(n), costUsd: r.usage.usd, at: now);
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
