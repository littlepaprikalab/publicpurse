import 'dart:math' as math;

import '../models/notice.dart';
import '../models/profile.dart';
import '../services/insights.dart';
import '../theme/skin.dart';
import '../ui.dart';
import 'format.dart';
import 'pencil.dart';
import 'skin_widgets.dart';

IconData categoryIcon(String c) => switch (c) {
      'Custodial' => Icons.cleaning_services_outlined,
      'Grounds' => Icons.eco_outlined,
      'HVAC repair' => Icons.ac_unit,
      'Pest control' => Icons.pest_control_outlined,
      'Security guards' => Icons.shield_outlined,
      'Waste and recycling' => Icons.recycling,
      'Construction and renovation' => Icons.construction,
      'Plumbing and electrical' => Icons.plumbing,
      'Roofing and painting' => Icons.roofing,
      'Engineering and architecture' => Icons.architecture,
      'Office supplies and furniture' => Icons.inventory_2_outlined,
      'Tools and hardware' => Icons.handyman_outlined,
      'Uniforms and clothing' => Icons.checkroom,
      'Vehicles and parts' => Icons.directions_car_outlined,
      'Fuel and energy' => Icons.local_gas_station_outlined,
      'Software and IT services' => Icons.code,
      'Computers and electronics' => Icons.computer,
      'IT help desk' => Icons.support_agent,
      'Telecom and networking' => Icons.cell_tower,
      'Medical supplies' => Icons.medical_services_outlined,
      'Medical and health services' => Icons.local_hospital_outlined,
      'Lab equipment and supplies' => Icons.biotech_outlined,
      'Aircraft and ship parts' => Icons.flight,
      'Defense equipment' => Icons.security,
      'Consulting and research' => Icons.lightbulb_outline,
      'Training and education' => Icons.school_outlined,
      'Translation and interpreting' => Icons.translate,
      'Printing and media' => Icons.print_outlined,
      'Environmental services' => Icons.water_drop_outlined,
      'Moving and storage' => Icons.local_shipping_outlined,
      'Food service' => Icons.restaurant,
      'Laundry and linens' => Icons.local_laundry_service_outlined,
      'Travel and lodging' => Icons.hotel_outlined,
      'Real estate and leasing' => Icons.apartment,
      _ => Icons.help_outline,
    };

/// Fun's rotating tile colors.
List<Color> funColors(SkinTokens t) => [t.blue, t.mint, t.pink, t.lemon, t.violet, t.coral, t.surface];

/// Newcomer score as five dots (Pro) or pips (Fun).
class NewcomerDots extends StatelessWidget {
  const NewcomerDots({super.key, required this.score, this.size = 9});
  final int score;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Semantics(
      label: 'Newcomer fit $score of 5',
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < 5; i++)
          Container(
            width: size,
            height: size,
            margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(
              color: i < score ? (t.isPro ? t.primary : t.mint) : Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(color: t.isPro ? t.primary : t.ink, width: t.isFun ? 1.5 : 1.2),
            ),
          ),
      ]),
    );
  }
}

/// The second line under a notice: "San Antonio, TX · Sources sought · site visit Dec 3".
String noticeSubline(Notice n, {Profile? profile, bool stage = true, bool clearance = true}) {
  final parts = <String>[
    if (n.place.isNotEmpty) n.placeShown,
    if (stage && n.stageLabel.isNotEmpty) n.stageLabel,
    if (clearance && n.needsClearance) 'clearance needed',
    if (n.siteVisit != null) 'site visit ${dateShort(n.siteVisit)}',
  ];
  final miles = profile == null ? null : distanceTo(n, profile);
  if (miles != null && miles >= 3 && parts.isNotEmpty) parts[0] = '${parts[0]} · ${miles.round()} mi';
  return parts.join(' · ');
}

/// A ranked pick: "1  Quarterly floor strip and wax…  25 days / Dec 20".
class PickRow extends StatelessWidget {
  const PickRow({super.key, required this.rank, required this.notice, required this.today, required this.onTap, this.markDays = false});
  final int rank;
  final Notice notice;
  final DateTime today;
  final VoidCallback onTap;
  final bool markDays;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final d = notice.daysLeft(today);
    final daysStyle = t.isPro ? t.mono(17, weight: FontWeight.w600, color: t.primary) : t.display(16);
    final daysText = Text(d == null ? '—' : '$d  days', style: daysStyle);
    final sem = 'Pick $rank: ${notice.summary}. ${noticeSubline(notice)}. ${daysLeftText(d)} left, due ${dateShort(notice.due)}.';
    if (t.isFun) {
      final colors = [t.coral, t.lemon, t.mint];
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: SkinCard(
          onTap: onTap,
          semanticLabel: sem,
          child: ExcludeSemantics(
            child: LayoutBuilder(builder: (context, box) {
              final badge = Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: colors[(rank - 1) % 3], borderRadius: BorderRadius.circular(10), border: Border.all(color: t.ink, width: t.borderWidth)),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text('$rank', style: t.display(22))),
              );
              final titleStyle = t.display(17, weight: FontWeight.w700);
              final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                WholeWords(notice.summary, style: titleStyle, maxLines: 3, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text(notice.place, style: t.body(14, color: t.muted)),
              ]);
              final days = Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: t.lemon, borderRadius: BorderRadius.circular(10), border: Border.all(color: t.ink, width: 2)),
                child: Text(d == null ? '—' : '${d}d', style: t.display(15)),
              );
              // Rank and days on top, the title across the card, at large text or when a word of
              // the title is wider than the room between them (it broke mid-word).
              final daysW = textWidth(context, d == null ? '—' : '${d}d', t.display(15)) + 24;
              if (largeText(context) || !wordsFit(context, notice.summary, titleStyle, box.maxWidth - 66 - daysW)) {
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [badge, const Spacer(), days]),
                  const SizedBox(height: 10),
                  text,
                ]);
              }
              return Row(children: [badge, const SizedBox(width: 14), Expanded(child: text), const SizedBox(width: 8), days]);
            }),
          ),
        ),
      );
    }
    return Semantics(
      button: true,
      label: sem,
      container: true,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: LayoutBuilder(builder: (context, box) {
            final rankText = Text('$rank', style: t.display(30, color: t.accentDark));
            final titleStyle = t.body(17, weight: FontWeight.w600, height: 1.25);
            final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              WholeWords(notice.summary, style: titleStyle, maxLines: 3, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Text(noticeSubline(notice, clearance: false), style: t.body(14, color: t.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]);
            final due = Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              markDays ? PencilUnderline(child: daysText) : daysText,
              Text(dateShort(notice.due), style: t.body(13, color: t.muted)),
            ]);
            // Rank and days on top, the title across the row, at large text or when a word of
            // the title is wider than the room between them (it broke mid-word: "Quarter-ly").
            final dueW = math.max(textWidth(context, d == null ? '—' : '$d  days', daysStyle), textWidth(context, dateShort(notice.due), t.body(13)));
            if (largeText(context) || !wordsFit(context, notice.summary, titleStyle, box.maxWidth - 54 - dueW)) {
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [rankText, const Spacer(), due]),
                const SizedBox(height: 6),
                text,
              ]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 34, child: rankText),
              const SizedBox(width: 10),
              Expanded(child: text),
              const SizedBox(width: 10),
              due,
            ]);
          }),
        ),
      ),
    );
  }
}

/// A plain notice row for lists: summary, place and stage, due, newcomer fit, tags.
class NoticeRow extends StatelessWidget {
  const NoticeRow({super.key, required this.notice, required this.today, required this.onTap, this.profile, this.trailing});
  final Notice notice;
  final DateTime today;
  final VoidCallback onTap;
  final Profile? profile;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final n = notice;
    final d = n.daysLeft(today);
    final canBidIt = profile == null || canBid(n.setAside, profile!.certs);
    final sem = '${n.summary}. ${noticeSubline(n, profile: profile)}. Due ${dateShort(n.due)}, ${daysLeftText(d)} left. '
        '${n.scored ? 'Newcomer fit ${n.newcomerFriendly} of 5.' : ''}${canBidIt ? '' : ' Set aside for ${n.setAside}.'}';
    final body = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          WholeWords(n.summary, style: t.isPro ? t.body(16, weight: FontWeight.w600, height: 1.25) : t.display(16, weight: FontWeight.w700), maxLines: 3, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          Text(noticeSubline(n, profile: profile), style: t.body(13, color: t.muted), maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (n.scored) NewcomerDots(score: n.newcomerFriendly),
            if (!canBidIt) const Tag('Set-aside you don\'t hold', tone: TagTone.amber),
            if (n.amended) const Tag('Amended', tone: TagTone.gold),
            if (n.demo) const Tag('Made up', tone: TagTone.navy),
          ]),
        ]),
      ),
      const SizedBox(width: 10),
      trailing ??
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(dateShort(n.due), style: t.isPro ? t.mono(14, weight: FontWeight.w600, color: t.primary) : t.display(15)),
            Text(daysLeftText(d), style: t.body(12, color: d != null && d < kMinDaysToPrep ? t.warn : t.muted)),
          ]),
    ]);
    if (t.isFun) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SkinCard(onTap: onTap, semanticLabel: sem, padding: const EdgeInsets.all(14), child: ExcludeSemantics(child: body)),
      );
    }
    return Semantics(
      button: true,
      container: true,
      label: sem,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), child: body)),
    );
  }
}

/// Rows inside one Pro card with hairlines between, or Fun cards stacked.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    if (t.isFun) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    return SkinCard(
      padding: EdgeInsets.zero,
      clip: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) Container(height: 1, color: t.line), children[i]],
      ]),
    );
  }
}

/// "See all 128": after a short list, opens the whole list in the same order.
/// [icon] defaults to an arrow (it goes somewhere); pass expand_more to grow in place.
class SeeAll extends StatelessWidget {
  const SeeAll({super.key, required this.label, required this.onTap, this.icon = Icons.arrow_forward});
  final String label;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final color = t.isPro ? t.primary : t.ink;
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), padding: const EdgeInsets.symmetric(horizontal: 4)),
        onPressed: onTap,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: Text(
              label,
              style: t.isPro
                  ? t.body(15, weight: FontWeight.w600, color: color)
                  : t.body(15, weight: FontWeight.w700, color: color).copyWith(decoration: TextDecoration.underline),
            ),
          ),
          const SizedBox(width: 6),
          Icon(icon, size: 18, color: color),
        ]),
      ),
    );
  }
}
