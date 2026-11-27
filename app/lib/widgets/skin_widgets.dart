import 'dart:math' as math;

import '../theme/skin.dart';
import '../ui.dart';

/// The 44px minimum touch target.
const kTap = 44.0;

bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Pro: white card, hairline, soft lift, 10px corners.
/// Fun: thick ink outline, hard offset shadow, 22px corners; presses down on tap.
class SkinCard extends StatefulWidget {
  const SkinCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.onTap,
    this.radius,
    this.shadow = 4,
    this.semanticLabel,
    this.clip = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final double? radius;

  /// Fun hard-shadow offset.
  final double shadow;
  final String? semanticLabel;
  final bool clip;

  @override
  State<SkinCard> createState() => _SkinCardState();
}

class _SkinCardState extends State<SkinCard> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final r = BorderRadius.circular(widget.radius ?? t.cardRadius);
    final pressed = _down && t.isFun && !reduceMotion(context);
    final shadow = t.isFun ? (pressed ? widget.shadow / 2 : widget.shadow) : 4.0;
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      transform: Matrix4.translationValues(pressed ? 2 : 0, pressed ? 2 : 0, 0),
      decoration: BoxDecoration(
        color: widget.color ?? t.surface,
        borderRadius: r,
        border: Border.all(color: t.outline, width: t.borderWidth),
        boxShadow: t.shadow(shadow),
      ),
      clipBehavior: widget.clip ? Clip.antiAlias : Clip.none,
      child: Padding(padding: widget.padding, child: widget.child),
    );
    if (widget.onTap == null) {
      return widget.semanticLabel == null ? box : Semantics(label: widget.semanticLabel, child: box);
    }
    return Semantics(
      button: true,
      container: true,
      label: widget.semanticLabel,
      onTap: widget.onTap,
      excludeSemantics: widget.semanticLabel != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: MouseRegion(cursor: SystemMouseCursors.click, child: box),
      ),
    );
  }
}

enum ButtonKind { primary, secondary, quiet }

/// Pro: navy, 8px corners. Fun: ink pill with a lemon hard shadow.
class SkinButton extends StatefulWidget {
  const SkinButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.trailing = Icons.arrow_forward,
    this.kind = ButtonKind.primary,
    this.expand = false,
    this.busy = false,
    this.height,
    this.color,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final IconData? trailing;
  final ButtonKind kind;
  final bool expand;
  final bool busy;
  final double? height;
  final Color? color;

  @override
  State<SkinButton> createState() => _SkinButtonState();
}

class _SkinButtonState extends State<SkinButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final enabled = widget.onPressed != null && !widget.busy;
    final primary = widget.kind == ButtonKind.primary;
    final quiet = widget.kind == ButtonKind.quiet;
    final bg = widget.color ?? (primary ? t.primary : t.surface);
    final fg = primary ? t.onColor(bg) : t.ink;
    final h = widget.height ?? (t.isFun ? 56.0 : 48.0);
    final pressed = _down && t.isFun && !reduceMotion(context);
    final arrowColor = t.isFun && primary ? t.lemon : fg;

    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.busy)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: fg)),
          )
        else if (widget.icon != null)
          Padding(padding: const EdgeInsets.only(right: 8), child: Icon(widget.icon, size: 18, color: fg)),
        Flexible(
          child: Text(
            widget.label,
            textAlign: TextAlign.center,
            style: t.isFun
                ? t.display(quiet ? 16 : 18, weight: FontWeight.w700, color: fg)
                : t.body(15, weight: FontWeight.w600, color: fg, height: 1.2),
          ),
        ),
        if (widget.trailing != null && !quiet && !widget.busy)
          Padding(padding: const EdgeInsets.only(left: 10), child: Icon(widget.trailing, size: 20, color: arrowColor)),
      ],
    );

    if (quiet) {
      return Semantics(
        button: true,
        container: true,
        enabled: enabled,
        child: InkWell(
          onTap: enabled ? widget.onPressed : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kTap),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: DefaultTextStyle.merge(
                style: const TextStyle(decoration: TextDecoration.underline),
                child: Text(
                  widget.label,
                  style: (t.isFun ? t.display(16, weight: FontWeight.w700) : t.body(15, weight: FontWeight.w600, color: t.primary))
                      .copyWith(decoration: TextDecoration.underline, decorationThickness: 1.5),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final shadow = t.isFun
        ? [BoxShadow(color: primary ? t.lemon : t.ink, offset: Offset(pressed ? 2 : 5, pressed ? 2 : 5))]
        : const <BoxShadow>[];
    return Semantics(
      button: true,
      container: true,
      enabled: enabled,
      label: widget.busy ? '${widget.label}, working' : null,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: enabled ? widget.onPressed : null,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            transform: Matrix4.translationValues(pressed ? 3 : 0, pressed ? 3 : 0, 0),
            constraints: BoxConstraints(minHeight: h),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: enabled ? bg : bg.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(t.buttonRadius),
              border: primary && t.isPro ? null : Border.all(color: t.isFun ? t.ink : t.primary, width: t.isFun ? t.borderWidth : 1.5),
              boxShadow: shadow,
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// Fun only: a short uppercase label, slightly rotated. Pro gets an amber/navy tag.
class Sticker extends StatelessWidget {
  const Sticker(this.text, {super.key, this.color, this.angle = -4, this.size = 13});
  final String text;
  final Color? color;

  /// Degrees, -6 to 6.
  final double angle;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    if (t.isPro) {
      return Tag(text);
    }
    final bg = color ?? t.lemon;
    return Transform.rotate(
      angle: angle.clamp(-6, 6) * math.pi / 180,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: t.ink, width: t.borderWidth),
          boxShadow: [BoxShadow(color: t.ink, offset: const Offset(2, 2))],
        ),
        // Capitals are for looks; a screen reader gets the words as written.
        child: Text(text.toUpperCase(), semanticsLabel: text, style: t.display(size, weight: FontWeight.w800, color: t.onColor(bg)).copyWith(letterSpacing: 0.5)),
      ),
    );
  }
}

/// Pro: a small square-cornered tag (navy, gold or amber).
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.tone = TagTone.navy, this.mono = false});
  final String text;
  final TagTone tone;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final (bg, fg) = switch (tone) {
      TagTone.navy => (t.primaryTint, t.primary),
      TagTone.gold => (t.accentTint, t.accentDark),
      TagTone.amber => (t.warnTint, t.warn),
      TagTone.green => (t.goodTint, t.good),
    };
    if (t.isFun) {
      final c = switch (tone) { TagTone.amber => t.lemon, TagTone.green => t.mint, TagTone.gold => t.lemon, TagTone.navy => t.surface };
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(999), border: Border.all(color: t.ink, width: 2)),
        child: Text(text, style: t.body(12, weight: FontWeight.w700, color: t.ink)),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(t.chipRadius)),
      child: Text(
        mono ? text.toUpperCase() : text,
        style: mono ? t.mono(11, weight: FontWeight.w600, color: fg).copyWith(letterSpacing: 0.8) : t.body(12, weight: FontWeight.w600, color: fg),
      ),
    );
  }
}

enum TagTone { navy, gold, amber, green }

/// "01 What you do" (Pro) or a bold heading (Fun).
class NumberedHeading extends StatelessWidget {
  const NumberedHeading(this.number, this.text, {super.key, this.trailing});
  final int number;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    // The heading is the number and title only. A button inside a heading's node
    // (Settings' "Edit") makes the web build drop the heading role.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            container: true,
            child: Row(children: [
              if (t.isPro) ...[
                Text(number.toString().padLeft(2, '0'), style: t.mono(13, color: t.accentDark)),
                const SizedBox(width: 10),
              ],
              Expanded(child: Text(text, style: t.isPro ? t.display(22) : t.display(24, weight: FontWeight.w800))),
            ]),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// "BY THE NUMBERS" style label.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Semantics(header: true, child: Text(t.isPro ? text.toUpperCase() : text, style: t.isPro ? t.label(color: color) : t.display(20)));
  }
}

/// A toggle chip. Pro: navy fill with a check when on. Fun: colored pill with a check.
class SkinChip extends StatelessWidget {
  const SkinChip({super.key, required this.label, required this.selected, required this.onTap, this.funColor});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? funColor;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final on = t.isFun ? (funColor ?? t.blue) : t.primary;
    final fg = selected ? t.onColor(on) : t.ink;
    return Semantics(
      button: true,
      container: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            constraints: const BoxConstraints(minHeight: kTap),
            padding: EdgeInsets.symmetric(horizontal: t.isFun ? 18 : 14, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? on : t.surface,
              borderRadius: BorderRadius.circular(t.chipRadius),
              border: Border.all(color: t.isFun ? t.ink : (selected ? on : t.line), width: t.isFun ? t.borderWidth : 1),
              boxShadow: t.isFun && selected ? [BoxShadow(color: t.ink, offset: const Offset(3, 3))] : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(Icons.check, size: 18, color: fg)),
                Flexible(
                  child: Text(label,
                      style: t.isFun ? t.body(16, weight: FontWeight.w700, color: fg) : t.body(15, weight: FontWeight.w600, color: fg)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A row of mutually exclusive options ("25 mi | 50 mi | 100 mi", "Texas | All states").
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.options, required this.value, required this.onChanged, this.expand = false, this.funSelected, this.compact = false});
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool expand;

  /// Smaller padding and type, for four options in one row.
  final bool compact;
  final Color? funSelected;

  TextStyle _style(SkinTokens t, bool sel) =>
      t.isFun ? t.display(compact ? 14 : 16, weight: FontWeight.w700) : t.body(compact ? 14 : 15, weight: sel ? FontWeight.w700 : FontWeight.w500);

  @override
  Widget build(BuildContext context) {
    if (!largeText(context)) return _control(context, fill: expand, vertical: false);
    // Large text: fill the width with equal cells whose labels wrap; and when a label's longest
    // word can't fit its cell ("Real snapshot", "Across US"), one option per line instead.
    return LayoutBuilder(builder: (context, box) {
      final t = context.t;
      final cellWidth = box.maxWidth / options.length - (compact ? 12 : 32) - (t.isFun ? 10 : 2);
      final fits = options.every((o) => wordsFit(context, o.$2, _style(t, true), cellWidth));
      return _control(context, fill: true, vertical: !fits);
    });
  }

  Widget _control(BuildContext context, {required bool fill, required bool vertical}) {
    final t = context.t;
    final children = <Widget>[];
    for (var i = 0; i < options.length; i++) {
      final (v, label) = options[i];
      final sel = v == value;
      final bg = sel ? (t.isFun ? (funSelected ?? t.ink) : t.primary) : Colors.transparent;
      final divider = BorderSide(color: t.primary);
      final cell = Semantics(
        button: true,
        container: true,
        selected: sel,
        child: GestureDetector(
          onTap: () => onChanged(v),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              constraints: const BoxConstraints(minHeight: kTap),
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 16, vertical: vertical ? 6 : 0),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: t.isFun ? BorderRadius.circular(999) : null,
                border: t.isPro && i > 0 ? (vertical ? Border(top: divider) : Border(left: divider)) : null,
              ),
              child: Text(label,
                  textAlign: TextAlign.center,
                  maxLines: compact && !vertical ? 2 : null,
                  style: _style(t, sel).copyWith(color: sel ? t.onColor(bg == Colors.transparent ? t.surface : bg) : t.ink)),
            ),
          ),
        ),
      );
      children.add(fill && !vertical ? Expanded(child: cell) : cell);
    }
    return Container(
      padding: t.isFun ? const EdgeInsets.all(5) : EdgeInsets.zero,
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(t.isFun ? (vertical ? 26 : 999) : t.buttonRadius),
        border: Border.all(color: t.isFun ? t.ink : t.primary, width: t.isFun ? t.borderWidth : 1.2),
        boxShadow: t.isFun ? [BoxShadow(color: t.ink, offset: const Offset(4, 4))] : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: vertical
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)
          : IntrinsicHeight(child: Row(mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min, children: children)),
    );
  }
}

/// True when the reader's text size is above 115%. Rows laid out for one line (a big number
/// beside its caption, a title beside a button) stack instead, so nothing runs off the screen.
/// At the default size this is false, so those layouts are unchanged.
///
/// Judged on body text (14), not on a big size: Android (14 and up) grows large type much
/// less than small type, so at its 200% setting a 14 pt label nearly doubles while 100 pt
/// text doesn't grow at all. The rows that need to stack are full of body-sized text.
bool largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(14) > 14 * 1.15;

/// True with large text or on a narrow phone (under 360 px wide): rows that only just fit on
/// a normal phone (a title beside a sticker and a button, two buttons side by side) stack.
bool tightRow(BuildContext context) => largeText(context) || MediaQuery.sizeOf(context).width < 360;

/// Where a line may break: at spaces, and after a hyphen between letters ("Women-|owned").
/// Not after a hyphen before a digit ("30,461-31,984" stays one piece, as it does on screen).
final _space = RegExp(r'\s+|(?<=[A-Za-z]-)(?=[A-Za-z])');

/// [style] as a Text here draws it: merged into the inherited default style (Material's
/// adds letter spacing) and bold when the reader turned on bold text. Measure with this,
/// or a word that "fits" by a pixel breaks anyway.
TextStyle styleAsDrawn(BuildContext context, TextStyle style) {
  var s = style.inherit ? DefaultTextStyle.of(context).style.merge(style) : style;
  if (MediaQuery.boldTextOf(context)) s = s.merge(const TextStyle(fontWeight: FontWeight.bold));
  return s;
}

/// How wide the longest word of [text] is in [style] at the reader's text size: a word wider
/// than its space breaks in the middle ("Custod-ial"), so layouts use this to stack in time.
/// A hyphenated word counts as its parts ("Women-" and "owned"), since a line breaks there.
/// [asText]: the style is resolved as a Text widget would (see [styleAsDrawn]); a painter
/// that draws [style] as given passes false.
double longestWordWidth(BuildContext context, String text, TextStyle style, {bool asText = true}) {
  final scaler = MediaQuery.textScalerOf(context);
  final drawn = asText ? styleAsDrawn(context, style) : style;
  var widest = 0.0;
  for (final word in text.split(_space)) {
    if (word.isEmpty) continue;
    final tp = TextPainter(text: TextSpan(text: word, style: drawn), textDirection: TextDirection.ltr, textScaler: scaler)..layout();
    if (tp.width > widest) widest = tp.width;
    tp.dispose();
  }
  return widest;
}

/// How wide [text] is on one line, as a Text draws it at the reader's text size.
double textWidth(BuildContext context, String text, TextStyle style) {
  final tp = TextPainter(text: TextSpan(text: text, style: styleAsDrawn(context, style)), textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context))
    ..layout();
  final w = tp.width;
  tp.dispose();
  return w;
}

/// Whether every word of [text] fits on a line [maxWidth] wide at the reader's text size.
/// Short words pass without measuring (no letter is wider than 1.2 em), so this is cheap
/// for the usual case; a long word is measured.
bool wordsFit(BuildContext context, String text, TextStyle style, double maxWidth, {bool asText = true}) {
  if (!maxWidth.isFinite) return true;
  final drawn = asText ? styleAsDrawn(context, style) : style;
  final scaler = MediaQuery.textScalerOf(context);
  final em = scaler.scale(drawn.fontSize ?? 14) * 1.2 + (drawn.letterSpacing ?? 0);
  for (final word in text.split(_space)) {
    if (word.length * em <= maxWidth) continue; // can't be too wide: no need to measure
    final tp = TextPainter(text: TextSpan(text: word, style: drawn), textDirection: TextDirection.ltr, textScaler: scaler)..layout();
    final w = tp.width;
    tp.dispose();
    // Half a pixel to spare: a word exactly as wide as its line can still wrap.
    if (w > maxWidth - 0.5) return false;
  }
  return true;
}

/// The text scaler that keeps every word of [text] whole on a line [maxWidth] wide. Null
/// (the reader's own) when the longest word fits, as it does almost always. When it
/// doesn't ("Telecommunications" in a title at large text on a small phone), a scaler just
/// small enough for that word: big type can go down to body size at the reader's setting,
/// body-sized text by at most 15%. Past that the word breaks, as it would anyway.
TextScaler? wholeWordScaler(BuildContext context, String text, TextStyle style, double maxWidth, {bool asText = true}) {
  if (!maxWidth.isFinite || maxWidth <= 0 || wordsFit(context, text, style, maxWidth, asText: asText)) return null;
  final drawn = asText ? styleAsDrawn(context, style) : style;
  final scaler = MediaQuery.textScalerOf(context);
  final size = drawn.fontSize ?? 14;
  final shown = scaler.scale(size);
  final word = longestWordWidth(context, text, drawn, asText: false);
  final floor = math.min(scaler.scale(16), shown * 0.85);
  return TextScaler.linear(math.max(floor, shown * maxWidth / word * 0.98) / size);
}

/// A Text whose words stay whole (see [wholeWordScaler]): for titles and values that can
/// hold a long word from a real notice. It measures its line with a LayoutBuilder, so it
/// can't sit under IntrinsicHeight or IntrinsicWidth.
class WholeWords extends StatelessWidget {
  const WholeWords(this.text, {super.key, required this.style, this.maxLines, this.overflow, this.textAlign});
  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => Text(
          text,
          style: style,
          maxLines: maxLines,
          overflow: overflow,
          textAlign: textAlign,
          textScaler: wholeWordScaler(context, text, style, box.maxWidth),
        ),
      );
}

/// A 44px square (Pro) or round (Fun) icon button: back, alerts, edit.
class SquareIconButton extends StatelessWidget {
  const SquareIconButton({super.key, required this.icon, required this.onTap, required this.label, this.badge = 0, this.size = 44});
  final IconData icon;
  final VoidCallback onTap;
  final String label;
  final int badge;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final s = t.isFun ? size + 6 : size;
    return Semantics(
      button: true,
      container: true,
      label: badge > 0 ? '$label, $badge new' : label,
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: s,
                height: s,
                decoration: BoxDecoration(
                  color: t.surface,
                  shape: t.isFun ? BoxShape.circle : BoxShape.rectangle,
                  borderRadius: t.isFun ? null : BorderRadius.circular(8),
                  border: Border.all(color: t.isFun ? t.ink : t.line, width: t.isFun ? t.borderWidth : 1),
                  boxShadow: t.isFun ? [BoxShadow(color: t.ink, offset: const Offset(3, 3))] : null,
                ),
                child: ExcludeSemantics(child: Icon(icon, size: 22, color: t.isFun ? t.ink : t.primary)),
              ),
              if (badge > 0)
                Positioned(
                  top: -6,
                  right: -6,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: t.isFun ? t.coral : t.accent,
                      borderRadius: BorderRadius.circular(10),
                      border: t.isFun ? Border.all(color: t.ink, width: 2) : null,
                    ),
                    child: ExcludeSemantics(child: Text('$badge', style: t.body(11, weight: FontWeight.w700, color: t.isFun ? t.ink : t.primary))),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A header for pushed screens: back button, small label, title, optional trailing.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({super.key, required this.title, this.kicker, this.trailing, this.onBack, this.bottom});
  final String title;
  final String? kicker;
  final Widget? trailing;
  final VoidCallback? onBack;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final canPop = onBack != null || Navigator.of(context).canPop();
    final titleStyle = t.isPro ? t.display(28) : t.display(34);
    // Large text or a narrow phone: the count, sticker or buttons stay beside the title when both
    // fit on one line, and go under it when they don't (instead of squeezing the title mid-word).
    final checkFit = trailing != null && tightRow(context);
    final back = SquareIconButton(
      icon: Icons.chevron_left,
      label: 'Back',
      onTap: onBack ?? () => Navigator.of(context).maybePop(),
    );
    return Container(
      color: t.isPro ? t.surface : t.bg,
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 12, 20, bottom == null ? 14 : 0),
      decoration: null,
      child: LayoutBuilder(builder: (context, box) {
        // When the title's longest word can't fit beside the back button, the button goes above it.
        final backAbove = canPop && !wordsFit(context, title, titleStyle, box.maxWidth - 58);
        final titleColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (kicker != null && t.isPro)
              Text(kicker!.toUpperCase(), style: t.mono(11, color: t.muted).copyWith(letterSpacing: 1.2), maxLines: 1, overflow: TextOverflow.ellipsis),
            // Whole words: beside a count or sticker, a long word ("Engineering") would break.
            Semantics(
              header: true,
              child: WholeWords(title, style: titleStyle, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (backAbove) ...[Align(alignment: Alignment.centerLeft, child: back), const SizedBox(height: 10)],
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (canPop && !backAbove) ...[
                  back,
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: checkFit
                      ? OverflowBar(alignment: MainAxisAlignment.spaceBetween, spacing: 10, overflowSpacing: 8, children: [titleColumn, trailing!])
                      : titleColumn,
                ),
                if (trailing != null && !checkFit) ...[const SizedBox(width: 10), trailing!],
              ],
            ),
            ?bottom,
          ],
        );
      }),
    );
  }
}

/// Keeps each line, card and row below its own screen-reader stop. Without it,
/// Flutter merges everything in one list item into a single long stop, and one
/// `Semantics(header: true)` inside makes that whole stop read as a heading.
/// Group what belongs together with `MergeSemantics` (a label and its value).
class SeparateStops extends StatelessWidget {
  const SeparateStops({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(container: true, explicitChildNodes: true, child: child);
}

/// An amber message: warnings, errors, "check this". Never red.
class AmberNote extends StatelessWidget {
  const AmberNote(this.text, {super.key, this.action, this.onAction, this.icon = Icons.info_outline});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: t.isFun ? t.lemon : t.warnTint,
        borderRadius: BorderRadius.circular(t.isFun ? 16 : 6),
        border: t.isFun ? Border.all(color: t.ink, width: 2) : Border(left: BorderSide(color: t.warn, width: 3)),
      ),
      child: () {
        final message = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 18, color: t.warn)),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: t.body(14, color: t.warn, weight: FontWeight.w500))),
        ]);
        if (action == null || onAction == null) return message;
        final button = TextButton(
          onPressed: onAction,
          style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: t.warn),
          child: Text(action!, style: t.body(14, weight: FontWeight.w700, color: t.warn).copyWith(decoration: TextDecoration.underline)),
        );
        // A message beside a button only just fits a normal phone: stack when tight.
        if (tightRow(context)) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [message, Padding(padding: const EdgeInsets.only(left: 18), child: button)]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: message), button]);
      }(),
    );
  }
}

/// Skeleton rows in the layout's shape while the first load runs. No spinners.
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.rows = 6});
  final int rows;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: t.isFun ? t.surface : t.primaryTint,
            borderRadius: BorderRadius.circular(t.isFun ? 12 : 2),
            border: t.isFun ? Border.all(color: t.ink, width: 2) : null,
          ),
        );
    return Semantics(
      label: 'Loading notices',
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            bar(140, 12),
            bar(double.infinity, 44),
            bar(220, 14),
            const SizedBox(height: 12),
            for (var i = 0; i < rows; i++) bar(i.isEven ? double.infinity : 260, 18),
          ],
        ),
      ),
    );
  }
}

/// Keeps content at most 480 wide and centered on wide phones and web.
class MaxWidth extends StatelessWidget {
  const MaxWidth({super.key, required this.child, this.max = 480});
  final Widget child;
  final double max;

  @override
  Widget build(BuildContext context) =>
      Center(heightFactor: 1, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: max), child: child));
}

/// A hairline rule (Pro) or nothing (Fun).
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.strong = false, this.height = 1});
  final bool strong;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Container(height: strong ? 2 : height, color: strong ? t.primary : t.line);
  }
}
