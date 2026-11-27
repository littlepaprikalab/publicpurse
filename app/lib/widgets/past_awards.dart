import 'package:url_launcher/url_launcher.dart';

import '../models/awards.dart';
import '../theme/skin.dart';
import '../ui.dart';
import 'charts.dart' show kStateNames;
import 'format.dart';
import 'skin_widgets.dart';

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Nov 2023".
String monthYear(DateTime? d) => d == null ? '' : '${_mon[d.month - 1]} ${d.year}';

/// "$95K", "$1.2M", "$850".
String moneyShort(double v) {
  if (v >= 1e9) return '\$${(v / 1e9).toStringAsFixed(v >= 1e10 ? 0 : 1)}B';
  if (v >= 1e6) return '\$${(v / 1e6).toStringAsFixed(v >= 1e7 ? 0 : 1)}M';
  if (v >= 1e3) return '\$${(v / 1e3).round()}K';
  return '\$${v.round()}';
}

/// "ACME CLEANING SERVICES LLC" -> "Acme Cleaning Services LLC" (records are all caps).
String niceName(String s) {
  const upper = {'LLC', 'INC', 'LLP', 'LP', 'PC', 'PLLC', 'JV', 'USA', 'II', 'III', 'IV', 'DBA'};
  if (s != s.toUpperCase()) return s;
  final words = s.split(' ');
  return [
    for (final (i, w) in words.indexed)
      () {
        final bare = w.replaceAll(RegExp(r'[^A-Z0-9]'), '');
        if (w.isEmpty || upper.contains(bare)) return w;
        // "and", "of", "the" stay small inside a name, never as its first word.
        if (i > 0 && (bare == 'AND' || bare == 'OF' || bare == 'THE')) return w.toLowerCase();
        return w[0] + w.substring(1).toLowerCase();
      }(),
  ].join(' ');
}

/// One award's numbers in plain words.
String awardLine(PastAward a) {
  final parts = <String>[];
  if (a.fromSam) {
    if (a.amount != null) parts.add('awarded ${moneyShort(a.amount!)}');
    if (a.start != null) parts.add(dateLong(a.start).split(', ').skip(1).join(', '));
  } else {
    if (a.perYear != null) parts.add('${moneyShort(a.perYear!)} a year');
    final total = a.value ?? a.amount;
    if (total != null) parts.add('${moneyShort(total)} ${a.value != null ? 'with options' : 'paid so far'}');
    if (a.start != null) parts.add(a.end == null ? 'from ${monthYear(a.start)}' : '${monthYear(a.start)} to ${monthYear(a.end)}');
  }
  return parts.join(' · ');
}

/// "Past awards like this": who won similar work, for how much, and who may hold
/// this job now. Code-computed facts from public records; not a price.
class PastAwardsSection extends StatelessWidget {
  const PastAwardsSection({super.key, required this.view, this.today, this.officeState = false});
  final AwardsView view;
  final DateTime? today;

  /// The notice names no place of work, so its state is the contracting office's.
  final bool officeState;

  Future<void> _open(BuildContext context, String url) async {
    final u = Uri.tryParse(url);
    if (u == null || url.isEmpty) return;
    final ok = await launchUrl(u, mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t open the link.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final v = view;
    final stateName = kStateNames[v.state] ?? v.state;
    final here = v.here;
    final range = v.range;
    final since = monthYear(v.since);
    final count = here?.count ?? 0;
    // No entry means this trade was never looked up in this state (a territory, a short code, or a
    // place corrected after the lookups ran): say so, never "0 awards".
    final looked = here != null;
    final notLooked = '$stateName wasn\'t looked up in this data.';
    final fewHere = looked ? ' Too few in $stateName for a range.' : '';
    final inc = v.incumbent;
    final divider = t.isPro ? t.line : t.ink.withValues(alpha: 0.15);

    Widget row(PastAward a, {bool first = false}) {
      final line = awardLine(a);
      final label = '${niceName(a.who)}. ${line.isEmpty ? 'No amount reported' : line}. ${a.sourceName}.${a.url.isEmpty ? '' : ' Opens the record.'}';
      return Semantics(
        label: label,
        button: a.url.isNotEmpty,
        container: true,
        excludeSemantics: true,
        onTap: a.url.isEmpty ? null : () => _open(context, a.url),
        child: InkWell(
          onTap: a.url.isEmpty ? null : () => _open(context, a.url),
          child: Container(
            constraints: const BoxConstraints(minHeight: kTap),
            decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: divider))),
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(niceName(a.who), style: t.body(15, weight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(line.isEmpty ? 'No amount reported' : line, style: t.isPro ? t.mono(12.5, color: t.muted) : t.body(13, color: t.muted)),
                  if (a.fromSam) Text('SAM.gov award notice', style: t.body(12, color: t.muted)),
                ]),
              ),
              if (a.url.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 8, top: 2), child: Icon(Icons.open_in_new, size: 18, color: t.muted)),
            ]),
          ),
        ),
      );
    }

    final summaryText = [
      if (!looked) notLooked,
      if (looked && count > 0) '${commas(count)} contract${count == 1 ? '' : 's'} like this in $stateName since $since.',
      if (looked && count == 0) 'No contracts like this in $stateName since $since.',
      if (range != null)
        '${range.$2 ? 'Nationwide${looked ? ' (too few in $stateName for a range)' : ''}, the' : 'The'} middle half ran '
            '${moneyShort(range.$1.perYear![0])} to ${moneyShort(range.$1.perYear![2])} a year, '
            'median ${moneyShort(range.$1.perYear![1])}, from ${commas(range.$1.perYearN)} with a value and dates.',
      if ((range?.$1 ?? here)?.monthsMedian != null) 'Typical length: ${(range?.$1 ?? here)!.monthsMedian} months.',
    ].join(' ');

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Expanded(child: Semantics(header: true, child: Text(t.isPro ? 'Past awards like this' : 'Who won before', style: t.display(t.isPro ? 20 : 22)))),
        Text('NAICS ${v.naics}', style: t.mono(12, color: t.muted)),
      ]),
      const SizedBox(height: 4),
      Text(
        v.demo
            ? 'Made-up demo awards, shaped like USAspending.gov records. Real data uses USAspending.gov and SAM.gov award notices.'
            : 'Same industry code in $stateName${officeState ? ' (the office\'s state: the notice names no place)' : ''}, last 3 years. '
                'USAspending.gov and SAM.gov award notices.',
        style: t.body(13, color: t.muted),
      ),
      const SizedBox(height: 10),
      if (inc != null) ...[
        AmberNote(
          inc.end != null && today != null && inc.end!.isBefore(today!)
              ? 'Similar work nearby ended ${dateShort(inc.end)}, ${inc.end!.year}: ${niceName(inc.who)} had a contract'
                  '${inc.agency.isEmpty ? '' : ' with ${niceName(inc.agency)}'}${inc.miles == null ? '' : ', ${inc.miles} mi from here'}'
                  '${inc.what.isEmpty ? '.' : ': "${inc.what.toLowerCase()}".'}'
                  '${inc.perYear != null ? ' About ${moneyShort(inc.perYear!)} a year.' : ''}'
                  ' This notice may be its replacement.'
              : 'Similar work running nearby: ${niceName(inc.who)} has a contract'
                  '${inc.agency.isEmpty ? '' : ' with ${niceName(inc.agency)}'}'
                  '${inc.miles == null ? '' : ', ${inc.miles} mi from here'}, through ${dateShort(inc.end)}, ${inc.end?.year ?? ''}'
                  '${inc.what.isEmpty ? '.' : ': "${inc.what.toLowerCase()}".'}'
                  '${inc.perYear != null ? ' About ${moneyShort(inc.perYear!)} a year.' : ''}'
                  ' If this notice replaces it, they may bid again.',
          icon: Icons.history,
          action: inc.url.isEmpty ? null : 'See it',
          onAction: inc.url.isEmpty ? null : () => _open(context, inc.url),
        ),
        const SizedBox(height: 10),
      ],
      SkinCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
            label: summaryText,
            excludeSemantics: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!looked)
                Text(notLooked, style: t.body(15, weight: FontWeight.w600))
              else
                Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 8, children: [
                  Text(commas(count), style: t.isPro ? t.mono(26, weight: FontWeight.w600, color: t.ink) : t.display(30)),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('awards in $stateName since $since', style: t.body(14, color: t.muted)),
                  ),
                ]),
              if (range != null) ...[
                const SizedBox(height: 8),
                Text(
                  '${range.$2 ? 'Nationwide, a' : 'A'} year\'s worth, middle half: ${moneyShort(range.$1.perYear![0])} to ${moneyShort(range.$1.perYear![2])} '
                  '(median ${moneyShort(range.$1.perYear![1])})',
                  style: t.body(15, weight: FontWeight.w600),
                ),
                Text(
                  'From ${commas(range.$1.perYearN)} awards with a value and dates'
                  '${range.$1.monthsMedian == null ? '' : '. Typical length ${range.$1.monthsMedian} months'}.'
                  '${range.$2 ? fewHere : ''}',
                  style: t.body(13, color: t.muted),
                ),
              ],
            ]),
          ),
          if (here != null && here.recent.isNotEmpty) ...[
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: Text(t.isPro ? 'MOST RECENT' : 'Most recent', style: t.isPro ? t.label(size: 11) : t.body(13, weight: FontWeight.w700)),
            ),
            const SizedBox(height: 2),
            for (final (i, a) in here.recent.indexed) row(a, first: i == 0),
          ],
          if ((here?.partial ?? false) || (v.nationwide?.partial ?? false))
            Padding(padding: const EdgeInsets.only(top: 8), child: AmberNote('Some award records couldn\'t be reached when this data was built, so the numbers may be low.')),
          const SizedBox(height: 8),
        ]),
      ),
      const SizedBox(height: 8),
      Text(
        'Public records, not a price suggestion. A year\'s worth uses the full value with options when reported, '
        'else what\'s been paid so far. You decide, price and submit.',
        style: t.body(12.5, color: t.muted),
      ),
    ]);
  }
}
