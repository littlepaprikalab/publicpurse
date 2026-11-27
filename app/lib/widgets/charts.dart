import 'dart:math' as math;

import '../models/notice.dart';
import '../models/profile.dart';
import '../services/insights.dart';
import '../theme/skin.dart';
import '../ui.dart';
import 'format.dart';
import 'pencil.dart';
import 'skin_widgets.dart';
export '../models/states.dart' show kStateNames;

/// Small deterministic jitter so dots with the same values don't hide each other.
double _jitter(String id, int salt) {
  var h = 17 + salt;
  for (final c in id.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return (h % 1000) / 1000 - 0.5;
}

// ---------------------------------------------------------------- sweet spot

class SweetSpotChart extends StatelessWidget {
  const SweetSpotChart({super.key, required this.spot, required this.onTap, this.height = 300});
  final SweetSpot spot;
  final void Function(Notice) onTap;
  final double height;

  static const _xTicks = [(0, 'today'), (7, '1 wk'), (14, '2 wks'), (30, '1 mo'), (50, '7 wks+')];

  /// The axis words that fit: on a narrow chart (a 320 px phone) or with larger text, "today",
  /// "1 wk" and "2 wks" would print over each other, so a word that would overlap the one
  /// before it is left out. The chart's label states the scale either way.
  List<(int, String)> _shownTicks(BuildContext context, double Function(num) x) {
    final t = context.t;
    final scaler = MediaQuery.textScalerOf(context);
    final shown = <(int, String)>[];
    var lastRight = double.negativeInfinity;
    for (final (d, l) in _xTicks) {
      final tp = TextPainter(text: TextSpan(text: l, style: styleAsDrawn(context, t.body(12))), textDirection: TextDirection.ltr, textScaler: scaler)..layout();
      final left = x(d) - (d == 0 ? 0 : 16);
      if (left >= lastRight + 6) {
        shown.add((d, l));
        lastRight = left + tp.width;
      }
      tp.dispose();
    }
    return shown;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final top = spot.top3.map((n) => n.id).toList();
    final label =
        'Best bets chart: ${spot.points.length} notices by days left and how easy they are to win. '
        '${spot.inSpot} in the sweet spot (at least 2 weeks left, newcomer score 4 or 5). '
        '${top.isEmpty ? 'No top picks.' : 'Top picks: ${spot.top3.asMap().entries.map((e) => '${e.key + 1}, ${e.value.summary}').join('; ')}.'}';
    // Its own stop: the label states the numbers; each dot stays a button.
    // A picture with fixed geometry: its words scale up to 130%, no further, so they don't
    // collide at large text. The same facts are in its label, the legend and Top 3 below.
    return Semantics(
      container: true,
      label: label,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            const left = 52.0, right = 10.0, topPad = 12.0, bottom = 30.0;
            final plotW = w - left - right, plotH = height - topPad - bottom;
            double x(num days) => left + plotW * (days / kChartMaxDays);
            double y(num score) => topPad + plotH * ((5 - score) / 4);

            // Top 3 markers: spread apart horizontally so each number stays readable.
            final topPos = <String, Offset>{};
            for (final id in top) {
              final p = spot.points.firstWhere((q) => q.notice.id == id);
              var c = Offset(x(p.days), y(p.score));
              for (var k = 0; k < 6 && topPos.values.any((o) => (o - c).distance < 32); k++) {
                c = c.translate(c.dx + 34 > left + plotW ? -34 : 34, 0);
              }
              topPos[id] = c;
            }
            final dots = <Widget>[];
            final sorted = [...spot.points]
              ..sort((a, b) {
                final ra = top.contains(a.notice.id) ? 2 : (a.inSpot ? 1 : 0), rb = top.contains(b.notice.id) ? 2 : (b.inSpot ? 1 : 0);
                return ra - rb;
              });
            for (final p in sorted) {
              final rank = top.indexOf(p.notice.id);
              final jx = rank >= 0 ? 0 : _jitter(p.notice.id, 1) * 2.4;
              final jy = rank >= 0 ? 0 : _jitter(p.notice.id, 2) * 0.5;
              final r = rank >= 0 ? 15.0 : [5.0, 7.5, 10.5][p.size];
              final cx = rank >= 0 ? topPos[p.notice.id]!.dx : x((p.days + jx).clamp(0, kChartMaxDays));
              final cy = rank >= 0 ? topPos[p.notice.id]!.dy : y((p.score + jy).clamp(1, 5));
              final Color fill;
              final Color? stroke;
              if (rank >= 0) {
                fill = t.isPro ? t.accent : t.ink;
                stroke = t.isPro ? t.primary : t.ink;
              } else if (p.inSpot) {
                fill = t.isPro ? t.primary : t.coral;
                stroke = t.isFun ? t.ink : null;
              } else {
                fill = t.isPro ? const Color(0xFFC3CDD9) : const Color(0xFFD8CCB8);
                stroke = null;
              }
              dots.add(
                Positioned(
                  left: cx - r,
                  top: cy - r,
                  child: Semantics(
                    button: true,
                    container: true,
                    onTap: () => onTap(p.notice),
                    label:
                        '${rank >= 0 ? 'Pick ${rank + 1}: ' : ''}${p.notice.summary}, ${p.days >= kChartMaxDays ? '$kChartMaxDays or more days' : daysLeftText(p.days)} left, newcomer score ${p.score}',
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: () => onTap(p.notice),
                      child: Container(
                        width: r * 2,
                        height: r * 2,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: fill,
                          shape: BoxShape.circle,
                          border: stroke == null ? null : Border.all(color: stroke, width: rank >= 0 ? 2.5 : 1.5),
                        ),
                        child: rank >= 0
                            ? Text(
                                '${rank + 1}',
                                style: t.body(14, weight: FontWeight.w800, color: t.isPro ? t.primary : t.lemon),
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              );
            }

            final zoneL = x(kSweetSpotDays) - 6, zoneT = y(5) - 16, zoneR = x(kChartMaxDays) + 8, zoneB = y(4) + 16;
            // The top-3 cluster, for Ember's circle and note.
            Rect? cluster;
            for (final c in topPos.values) {
              final r = Rect.fromCircle(center: c, radius: 18);
              cluster = cluster == null ? r : cluster.expandToInclude(r);
            }

            return SizedBox(
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // grid lines and labels
                  for (var s = 1; s <= 5; s++)
                    Positioned(
                      left: left,
                      right: right,
                      top: y(s),
                      child: Container(height: 1, color: t.isPro ? t.line : const Color(0xFFE8DCC8)),
                    ),
                  // Axis words are for the eye; the chart's label says it all.
                  Positioned(
                    left: 0,
                    top: y(5) - 9,
                    child: ExcludeSemantics(
                      child: Text(
                        'easy',
                        style: t.body(13, weight: FontWeight.w600, color: t.muted),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: y(1) - 9,
                    child: ExcludeSemantics(
                      child: Text(
                        'hard',
                        style: t.body(13, weight: FontWeight.w600, color: t.muted),
                      ),
                    ),
                  ),
                  for (final (d, l) in _shownTicks(context, x))
                    Positioned(
                      left: x(d) - (d == 0 ? 0 : 16),
                      top: height - bottom + 10,
                      child: ExcludeSemantics(child: Text(l, style: t.body(12, color: t.muted))),
                    ),
                  // sweet spot zone
                  Positioned(
                    left: zoneL,
                    top: zoneT,
                    width: zoneR - zoneL,
                    height: zoneB - zoneT,
                    child: CustomPaint(
                      painter: _DashedRect(
                        color: t.isPro ? t.accentDark : t.ink,
                        fill: t.isPro ? t.accentTint : t.mint,
                        radius: t.isPro ? 10 : 14,
                        width: t.isPro ? 1.2 : 2.5,
                      ),
                    ),
                  ),
                  Positioned(
                    right: right + 6,
                    top: zoneB - 26,
                    child: ExcludeSemantics(
                      child: t.isPro
                          ? Text('SWEET SPOT', style: t.label(color: t.accentDark, size: 11))
                          : Sticker('Sweet spot', color: t.lemon, angle: -4, size: 11),
                    ),
                  ),
                  ...dots,
                  if (cluster != null && t.isPro) ...[
                    Positioned(
                      left: cluster.left - 4,
                      top: cluster.top - 4,
                      width: cluster.width + 8,
                      height: cluster.height + 8,
                      child: const IgnorePointer(child: PencilCircle(padX: 6, padY: 8, child: SizedBox.expand())),
                    ),
                    Positioned(
                      left: (cluster.center.dx + 10).clamp(0, w - 130),
                      top: math.min(zoneB + 8, height - bottom - 52),
                      child: const IgnorePointer(child: HandNote('start with\nthese 3', size: 22, angle: -4)),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DashedRect extends CustomPainter {
  _DashedRect({required this.color, required this.fill, required this.radius, required this.width});
  final Color color;
  final Color fill;
  final double radius;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    canvas.drawRRect(rr, Paint()..color = fill);
    final path = Path()..addRRect(rr);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, math.min(d + 5, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRect old) => old.color != color || old.fill != fill;
}

// ---------------------------------------------------------------- deadlines by week

/// A week bin as words: "this week", "next week", "Dec 10–16", "Dec 31 or later".
String weekName(WeekBin b, DateTime today) {
  if (b.from == 0) return 'this week';
  if (b.from == 7) return 'next week';
  final a = addDays(today, b.from);
  if (b.to < 0) return '${dateShort(a)} or later';
  final z = addDays(today, b.to);
  return '${dateShort(a)}–${a.month == z.month ? z.day : dateShort(z)}';
}

class WeekBarsChart extends StatelessWidget {
  const WeekBarsChart({super.key, required this.bins, required this.today, this.height = 240, this.markNext = true, this.onTapBin});
  final List<WeekBin> bins;
  final DateTime today;
  final double height;
  final bool markNext;

  /// Makes each bar with notices a button (the whole column, so it's a big target).
  final void Function(WeekBin bin)? onTapBin;

  /// The count over a bar. Three digits ("123") can be wider than a narrow bar at large
  /// text, so the number shrinks to fit rather than break across lines.
  static Widget _count(int n, SkinTokens t) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text('$n', style: t.isPro ? t.body(15, weight: FontWeight.w700) : t.display(18)));

  String _label(WeekBin b) {
    if (b.from == 0) return 'This\nweek';
    if (b.from == 7) return 'Next\nweek';
    if (b.to < 0) return 'Later';
    final a = addDays(today, b.from), z = addDays(today, b.to);
    return '${dateShort(a)}–\n${a.month == z.month ? z.day : dateShort(z)}';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final max = bins.fold<int>(1, (m, b) => math.max(m, b.count));
    final label =
        'Deadlines by week: ${bins.map((b) => '${_label(b).replaceAll('\n', ' ')} ${b.count}').join(', ')}. '
        'This week is too soon to prepare.';
    final next = bins.length > 1 ? bins[1] : null;
    final noteRoom = markNext && t.isPro && next != null && next.count > 0 ? 52.0 : 0.0;
    // Room for larger text: the two-line week labels and the count above each bar. Zero at the default size.
    final scaler = MediaQuery.textScalerOf(context);
    double grow(double size, double lines) => math.max(0, scaler.scale(size) - size) * lines;
    final countGrow = grow(t.isPro ? 15 : 18, 1.4);
    final labelStyle = t.body(12, color: t.muted, height: 1.25);
    // The picture is read as one summary; with [onTapBin], each week is also a button.
    final tap = onTapBin;
    return Semantics(
      label: label,
      container: true,
      excludeSemantics: tap == null,
      child: LayoutBuilder(builder: (context, box) {
        // The week labels take two lines at the default size. On a narrow phone or with larger
        // text they can take more, so measure them at this width and make room (none by default).
        var labelH = 0.0;
        for (final b in bins) {
          final tp = TextPainter(text: TextSpan(text: _label(b), style: styleAsDrawn(context, labelStyle)), textDirection: TextDirection.ltr, textScaler: scaler)
            ..layout(maxWidth: box.maxWidth / bins.length);
          labelH = math.max(labelH, tp.height);
          tp.dispose();
        }
        final labelGrow = math.max(0.0, labelH - 12 * 1.25 * 2);
        return SizedBox(
          height: height + noteRoom + countGrow + labelGrow,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (noteRoom > 0)
                ExcludeSemantics(child: LayoutBuilder(
                  builder: (context, c) {
                    final colW = c.maxWidth / bins.length;
                    final barTop = noteRoom + countGrow + (height - 140) * (1 - next!.count / max) + 36;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: colW * 1.55,
                          top: math.max(0, barTop - 64),
                          child: const HandNote('start on these', size: 21, angle: -3),
                        ),
                        Positioned(
                          left: colW * 1.25,
                          top: math.max(18, barTop - 40),
                          child: const PencilArrow(size: Size(18, 30), down: true),
                        ),
                      ],
                    );
                  },
                )),
              ExcludeSemantics(child: Padding(
                padding: EdgeInsets.only(top: noteRoom),
                child: Column(
                  children: [
                    SizedBox(
                      height: height - 56 + countGrow,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final b in bins)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    if (b.from == 7 && markNext && b.count > 0)
                                      PencilCircle(
                                        padX: 8,
                                        padY: 8,
                                        child: _count(b.count, t),
                                      )
                                    else
                                      _count(b.count, t),
                                    const SizedBox(height: 8),
                                    Container(
                                      height: math.max(4, (height - 140) * b.count / max),
                                      decoration: BoxDecoration(
                                        color: b.tooSoon
                                            ? (t.isPro ? const Color(0xFFB7C2CF) : const Color(0xFFD8CCB8))
                                            : (t.isPro ? t.primary : t.blue),
                                        borderRadius: t.isFun ? const BorderRadius.vertical(top: Radius.circular(10)) : null,
                                        border: t.isFun ? Border.all(color: t.ink, width: 2) : null,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Container(height: 1.5, color: t.isPro ? t.primary : t.ink),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (final b in bins)
                          Expanded(
                            child: Text(
                              _label(b),
                              textAlign: TextAlign.center,
                              style: labelStyle,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              )),
              if (tap != null)
                Positioned(
                  left: 0,
                  right: 0,
                  top: noteRoom,
                  bottom: 0,
                  child: Row(
                    children: [
                      for (final b in bins)
                        Expanded(
                          child: b.count == 0
                              ? const SizedBox.expand()
                              : Semantics(
                                  button: true,
                                  excludeSemantics: true,
                                  label: 'Due ${weekName(b, today)}: ${b.count} ${b.count == 1 ? 'notice' : 'notices'}'
                                      '${b.tooSoon ? ', too soon to prepare' : ''}. Opens the list.',
                                  child: Material(
                                    type: MaterialType.transparency,
                                    child: InkWell(
                                      onTap: () => tap(b),
                                      borderRadius: BorderRadius.circular(t.isFun ? 10 : 2),
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      }),
    );
  }
}

// ---------------------------------------------------------------- near you

class _Town {
  _Town(this.name, this.lat, this.lon);
  final String name;
  final double lat;
  final double lon;
  int count = 0;
  double miles = 0;
}

/// Real positions around the business at 2.4 px per mile, with a dashed ring at the radius.
class NearMap extends StatelessWidget {
  const NearMap({super.key, required this.notices, required this.profile, required this.radiusMi, this.height = 300});
  final List<Notice> notices;
  final Profile profile;
  final int radiusMi;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    if (!profile.hasPlace) {
      return const AmberNote('Add your city in Settings → Your business to see distances.');
    }
    final towns = <String, _Town>{};
    for (final n in notices.where(knownPlace)) {
      // A town is a city in its state (Springfield, IL is not Springfield, GA); its miles
      // are measured to the dot drawn for it.
      final key = n.city.isEmpty ? '${n.lat},${n.lon}' : '${n.city.toLowerCase()}|${n.state}';
      final town = towns.putIfAbsent(
          key, () => _Town(n.city.isEmpty ? 'Unnamed' : n.city, n.lat!, n.lon!)..miles = milesBetween(profile.lat!, profile.lon!, n.lat!, n.lon!));
      town.count++;
    }
    final all = towns.values.toList()..sort((a, b) => a.miles.compareTo(b.miles));
    final inside = all.where((x) => x.miles <= radiusMi).fold<int>(0, (a, x) => a + x.count);
    // Only towns near the ring go on the map; farther ones are in the list below.
    final list = all.where((x) => x.miles <= radiusMi * 1.8).toList();
    final label =
        'Map of ${profile.city} and nearby notices: $inside within $radiusMi miles. '
        '${all.take(8).map((x) => '${x.name} ${x.count}, ${x.miles.round()} miles').join('; ')}.';
    // 2.4 px/mi at 50 mi; scale so the ring always fits the box.
    final scale = math.min(2.4, (height / 2 - 24) / radiusMi);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: t.isPro ? const Color(0xFFEFF2F6) : t.surface,
          borderRadius: BorderRadius.circular(t.isPro ? 6 : 16),
        ),
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(painter: _NearPainter(t, list, scale, radiusMi, profile.lat!, profile.lon!), size: Size.infinite),
      ),
    );
  }
}

class _NearPainter extends CustomPainter {
  _NearPainter(this.t, this.towns, this.scale, this.radiusMi, this.homeLat, this.homeLon);
  final SkinTokens t;
  final List<_Town> towns;
  final double scale;
  final int radiusMi;
  final double homeLat;
  final double homeLon;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final cosLat = math.cos(homeLat * math.pi / 180);
    Offset pos(_Town x) {
      // Equirectangular is fine at this scale.
      final dx = (x.lon - homeLon) * 69.17 * cosLat * scale;
      final dy = -(x.lat - homeLat) * 69.0 * scale;
      final p = c + Offset(dx, dy);
      return Offset(p.dx.clamp(16, size.width - 16), p.dy.clamp(16, size.height - 16));
    }

    final ringR = radiusMi * scale;
    canvas.drawCircle(c, ringR, Paint()..color = t.isPro ? const Color(0xFFE3E8EF) : t.mint.withValues(alpha: 0.25));
    final ring = Path()..addOval(Rect.fromCircle(center: c, radius: ringR));
    final dash = Paint()
      ..color = t.isPro ? t.primary : t.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final m in ring.computeMetrics()) {
      for (double d = 0; d < m.length; d += 12) {
        canvas.drawPath(m.extractPath(d, d + 7), dash);
      }
    }
    _text(canvas, '$radiusMi mi', c + Offset(ringR * 0.62, ringR * 0.72), 13, FontWeight.w700, t.isPro ? t.primary : t.ink);

    final spoke = Paint()
      ..color = t.isPro ? const Color(0xFFC3CDD9) : t.ink.withValues(alpha: 0.3)
      ..strokeWidth = 3;
    for (final x in towns.where((x) => x.miles >= 3)) {
      canvas.drawLine(c, pos(x), spoke);
    }
    final maxCount = towns.fold<int>(1, (m, x) => math.max(m, x.count));
    final labels = <Rect>[];
    // Biggest towns get their labels first; a label that would overlap is skipped.
    final byCount = [...towns]..sort((a, b) => a.miles < 3 ? -1 : b.miles < 3 ? 1 : b.count - a.count);
    final labelOk = <_Town>{};
    for (final x in byCount) {
      final p = x.miles < 3 ? c : pos(x);
      final r = 7 + 12 * math.sqrt(x.count / maxCount);
      final w = (x.name.length + 3) * 7.6;
      final rect = Rect.fromLTWH(p.dx + r + 4, p.dy - 10, w, 20);
      if (rect.right > size.width + 4 || labels.any((o) => o.overlaps(rect))) continue;
      labels.add(rect);
      labelOk.add(x);
    }
    for (final x in towns.reversed) {
      final p = x.miles < 3 ? c : pos(x);
      final inside = x.miles <= radiusMi;
      final r = 7 + 12 * math.sqrt(x.count / maxCount);
      final fill = inside ? (t.isPro ? t.primary : t.coral) : (t.isPro ? const Color(0xFFAEB9C7) : const Color(0xFFD8CCB8));
      canvas.drawCircle(p, r, Paint()..color = fill);
      if (t.isFun) {
        canvas.drawCircle(
          p,
          r,
          Paint()
            ..color = t.ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      if (labelOk.contains(x)) _text(canvas, '${x.name} ${x.count}', p + Offset(r + 4, -9), 14, FontWeight.w700, t.ink, halo: true);
    }
    // The business itself.
    canvas.drawCircle(c, 7, Paint()..color = t.isPro ? t.accent : t.lemon);
    canvas.drawCircle(c, 4, Paint()..color = t.surface);
  }

  void _text(Canvas canvas, String s, Offset at, double size, FontWeight w, Color color, {bool halo = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: t.bodyFont,
          fontSize: size,
          fontWeight: w,
          color: color,
          shadows: halo ? [Shadow(color: t.surface, blurRadius: 3)] : null,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_NearPainter old) => old.towns != towns || old.radiusMi != radiusMi || old.t != t;
}

// ---------------------------------------------------------------- tile map

const kStateTiles = {
  'AK': (0, 0),
  'ME': (10, 0),
  'WI': (5, 1),
  'VT': (9, 1),
  'NH': (10, 1),
  'WA': (0, 2),
  'ID': (1, 2),
  'MT': (2, 2),
  'ND': (3, 2),
  'MN': (4, 2),
  'IL': (5, 2),
  'MI': (6, 2),
  'NY': (8, 2),
  'MA': (9, 2),
  'OR': (0, 3),
  'NV': (1, 3),
  'WY': (2, 3),
  'SD': (3, 3),
  'IA': (4, 3),
  'IN': (5, 3),
  'OH': (6, 3),
  'PA': (7, 3),
  'NJ': (8, 3),
  'CT': (9, 3),
  'RI': (10, 3),
  'CA': (0, 4),
  'UT': (1, 4),
  'CO': (2, 4),
  'NE': (3, 4),
  'MO': (4, 4),
  'KY': (5, 4),
  'WV': (6, 4),
  'VA': (7, 4),
  'MD': (8, 4),
  'DE': (9, 4),
  'AZ': (1, 5),
  'NM': (2, 5),
  'KS': (3, 5),
  'AR': (4, 5),
  'TN': (5, 5),
  'NC': (6, 5),
  'SC': (7, 5),
  'DC': (8, 5),
  'OK': (3, 6),
  'LA': (4, 6),
  'MS': (5, 6),
  'AL': (6, 6),
  'GA': (7, 6),
  'HI': (0, 7),
  'TX': (3, 7),
  'FL': (8, 7),
};

class TileMap extends StatelessWidget {
  const TileMap({super.key, required this.counts, required this.home, required this.title, this.onTapState});
  final Map<String, int> counts;
  final String home;
  final String title;
  final void Function(String state)? onTapState;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final max = counts.values.fold<int>(0, math.max);
    final th = mapThresholds(max);
    final legend = mapLegend(th);
    final top = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final label =
        '$title by state: ${top.take(6).map((e) => '${e.key} ${e.value}').join(', ')}'
        '${top.length > 6 ? ', and fewer elsewhere' : ''}. Your state, $home, is ringed.';
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              const gap = 3.0;
              final cell = (c.maxWidth - gap * 10) / 11;
              return SizedBox(
                height: cell * 8 + gap * 7,
                child: Stack(
                  children: [
                    for (final e in kStateTiles.entries)
                      Positioned(
                        left: e.value.$1 * (cell + gap),
                        top: e.value.$2 * (cell + gap),
                        width: cell,
                        height: cell,
                        child: GestureDetector(
                          onTap: onTapState == null ? null : () => onTapState!(e.key),
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: t.mapBins[mapBin(counts[e.key] ?? 0, th)].$1,
                              borderRadius: BorderRadius.circular(t.isPro ? 2 : 6),
                              border: e.key == home
                                  ? Border.all(color: t.isPro ? t.accent : t.coral, width: 3)
                                  : (t.isFun ? Border.all(color: t.ink, width: 1.5) : null),
                            ),
                            // Shrinks to fit its tile at large text instead of breaking ("A|K").
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                e.key,
                                style: t.body(11, weight: FontWeight.w700, color: t.mapBins[mapBin(counts[e.key] ?? 0, th)].$2),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              for (var i = 0; i < 5; i++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: t.mapBins[i].$1,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(color: t.isFun ? t.ink : t.line),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(legend[i], style: t.body(13, color: t.muted)),
                  ],
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: t.isPro ? t.accent : t.coral, width: 2.5),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text('your state', style: t.body(13, color: t.muted)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Texas ▇▇▇▇▇▇ 128" rows, plain containers.
class BarRows extends StatelessWidget {
  const BarRows({super.key, required this.rows, this.semanticsTitle = '', this.onTapRow, this.tapHint});
  final List<(String, int)> rows;
  final String semanticsTitle;

  /// Makes each row a button, at least [kTap] tall.
  final void Function(int index)? onTapRow;

  /// What tapping a row does, for screen readers. Default: "Opens the list."
  final String Function(int index)? tapHint;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final max = rows.fold<int>(1, (m, r) => math.max(m, r.$2));
    final tap = onTapRow;
    Widget row(int i) {
      final content = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 110,
              child: Text(
                rows[i].$1,
                style: t.body(16, weight: FontWeight.w500),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              child: Container(
                height: t.isFun ? 16 : 10,
                decoration: BoxDecoration(
                  color: t.isPro ? t.primaryTint : t.bg,
                  borderRadius: BorderRadius.circular(t.isFun ? 99 : 0),
                  border: t.isFun ? Border.all(color: t.ink, width: 1.5) : null,
                ),
                alignment: Alignment.centerLeft,
                clipBehavior: Clip.antiAlias,
                child: FractionallySizedBox(
                  widthFactor: rows[i].$2 / max,
                  child: Container(color: t.isPro ? t.primary : [t.blue, t.coral, t.mint, t.violet, t.pink][i % 5]),
                ),
              ),
            ),
            SizedBox(
              width: 48,
              child: Text(
                commas(rows[i].$2),
                textAlign: TextAlign.right,
                style: t.isPro ? t.body(16, weight: FontWeight.w600) : t.display(17),
              ),
            ),
          ],
        ),
      );
      if (tap == null) return content;
      return Semantics(
        button: true,
        excludeSemantics: true,
        label: '${rows[i].$1}: ${commas(rows[i].$2)}. ${tapHint?.call(i) ?? 'Opens the list.'}',
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => tap(i),
            child: ConstrainedBox(constraints: const BoxConstraints(minHeight: kTap), child: content),
          ),
        ),
      );
    }

    final card = SkinCard(
      padding: EdgeInsets.zero,
      clip: tap != null,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Container(height: t.isFun ? 2 : 1, color: t.isFun ? t.ink : t.line),
            row(i),
          ],
        ],
      ),
    );
    if (tap != null) return Semantics(container: true, label: semanticsTitle, child: card);
    return Semantics(
      label: '$semanticsTitle ${rows.map((r) => '${r.$1} ${r.$2}').join(', ')}',
      excludeSemantics: true,
      child: card,
    );
  }
}
