import 'dart:ui' show lerpDouble;

import '../ui.dart';

/// For the few symbols the text fonts lack (→ ▲ ▼ ▇ ✓): a bundled subset, so they draw the same
/// offline (the web build would otherwise fetch a fallback font, or show a box).
const kFontFallback = <String>['Symbols Fallback'];

/// The two looks. Same data, same screens. Pro is the default.
enum Skin { pro, fun }

extension SkinName on Skin {
  String get label => this == Skin.pro ? 'Pro' : 'Fun';
}

/// Every color, font, radius and shadow a widget may use, from design/tokens.json.
/// Widgets read these through `context.t`; they never hard-code hex values.
@immutable
class SkinTokens extends ThemeExtension<SkinTokens> {
  const SkinTokens({
    required this.skin,
    required this.bg,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.line,
    required this.primary,
    required this.onPrimary,
    required this.primaryTint,
    required this.accent,
    required this.accentDark,
    required this.accentTint,
    required this.good,
    required this.goodTint,
    required this.warn,
    required this.warnTint,
    required this.pencil,
    required this.manila,
    required this.manilaInk,
    required this.formLine,
    required this.onNavy,
    required this.lemon,
    required this.coral,
    required this.blue,
    required this.mint,
    required this.violet,
    required this.pink,
    required this.displayFont,
    required this.bodyFont,
    required this.monoFont,
    required this.handFont,
    required this.cardRadius,
    required this.buttonRadius,
    required this.chipRadius,
    required this.fieldRadius,
    required this.borderWidth,
    required this.mapBins,
  });

  final Skin skin;
  final Color bg;
  final Color surface;
  final Color ink;
  final Color muted;
  final Color line;

  /// Navy (Pro) or ink (Fun): headings, primary buttons, selected states.
  final Color primary;
  final Color onPrimary;
  final Color primaryTint;

  /// Gold (Pro) or lemon (Fun).
  final Color accent;
  final Color accentDark;
  final Color accentTint;
  final Color good;
  final Color goodTint;

  /// Warnings and status. Never red.
  final Color warn;
  final Color warnTint;

  /// Ember's red pencil. Pro only, and only for Ember's marks.
  final Color pencil;
  final Color manila;
  final Color manilaInk;
  final Color formLine;
  final Color onNavy;

  // Fun palette (Pro maps these to its own quiet equivalents).
  final Color lemon;
  final Color coral;
  final Color blue;
  final Color mint;
  final Color violet;
  final Color pink;

  final String displayFont;
  final String bodyFont;
  final String monoFont;
  final String handFont;

  final double cardRadius;
  final double buttonRadius;
  final double chipRadius;
  final double fieldRadius;

  /// 1px hairlines (Pro) or 2.5px ink outlines (Fun).
  final double borderWidth;

  /// Five map bins, low to high: (fill, text).
  final List<(Color, Color)> mapBins;

  bool get isPro => skin == Skin.pro;
  bool get isFun => skin == Skin.fun;

  /// The card's outline color.
  Color get outline => isFun ? ink : line;

  static const pro = SkinTokens(
    skin: Skin.pro,
    bg: Color(0xFFF3F5F8),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF14202E),
    muted: Color(0xFF4D5A6A),
    line: Color(0xFFD6DDE6),
    primary: Color(0xFF0E2A47),
    onPrimary: Color(0xFFFFFFFF),
    primaryTint: Color(0xFFE7EDF5),
    accent: Color(0xFFD6AE45),
    accentDark: Color(0xFF7D5C0F),
    accentTint: Color(0xFFF8EFD6),
    good: Color(0xFF17694A),
    goodTint: Color(0xFFE5F3EC),
    warn: Color(0xFF8A4B00),
    warnTint: Color(0xFFFFF1DC),
    pencil: Color(0xFFB8321A),
    manila: Color(0xFFEAD7A4),
    manilaInk: Color(0xFF6B4E0C),
    formLine: Color(0xFF9AA8BA),
    onNavy: Color(0xFFBFCADB),
    lemon: Color(0xFFF8EFD6),
    coral: Color(0xFFFFF1DC),
    blue: Color(0xFFE7EDF5),
    mint: Color(0xFFE5F3EC),
    violet: Color(0xFFE7EDF5),
    pink: Color(0xFFF8EFD6),
    displayFont: 'Source Serif 4',
    bodyFont: 'Public Sans',
    monoFont: 'IBM Plex Mono',
    handFont: 'Caveat',
    cardRadius: 10,
    buttonRadius: 8,
    chipRadius: 6,
    fieldRadius: 0,
    borderWidth: 1,
    mapBins: [
      (Color(0xFFEEF2F7), Color(0xFF14202E)),
      (Color(0xFFC9D5E5), Color(0xFF14202E)),
      (Color(0xFF8FA6C4), Color(0xFF14202E)),
      (Color(0xFF3F5F8A), Color(0xFFFFFFFF)),
      (Color(0xFF0E2A47), Color(0xFFFFFFFF)),
    ],
  );

  static const fun = SkinTokens(
    skin: Skin.fun,
    bg: Color(0xFFFFF4E0),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF141414),
    muted: Color(0xFF5A5249),
    line: Color(0xFF141414),
    primary: Color(0xFF141414),
    onPrimary: Color(0xFFFFFFFF),
    primaryTint: Color(0xFFFFF4E0),
    accent: Color(0xFFFFDD33),
    accentDark: Color(0xFF141414),
    accentTint: Color(0xFFFFF4E0),
    good: Color(0xFF141414),
    goodTint: Color(0xFF2FD9A0),
    warn: Color(0xFF141414),
    warnTint: Color(0xFFFFDD33),
    pencil: Color(0xFF141414),
    manila: Color(0xFFFFDD33),
    manilaInk: Color(0xFF141414),
    formLine: Color(0xFF141414),
    onNavy: Color(0xFFFFFFFF),
    lemon: Color(0xFFFFDD33),
    coral: Color(0xFFFF6A3D),
    blue: Color(0xFF3D5AFE),
    mint: Color(0xFF2FD9A0),
    violet: Color(0xFFA06CFF),
    pink: Color(0xFFFF9BD6),
    displayFont: 'Bricolage Grotesque',
    bodyFont: 'DM Sans',
    monoFont: 'DM Sans',
    handFont: 'Bricolage Grotesque',
    cardRadius: 22,
    buttonRadius: 999,
    chipRadius: 999,
    fieldRadius: 999,
    borderWidth: 2.5,
    mapBins: [
      (Color(0xFFFFFFFF), Color(0xFF141414)),
      (Color(0xFFD5DCFF), Color(0xFF141414)),
      (Color(0xFF9AAAFF), Color(0xFF141414)),
      (Color(0xFF3D5AFE), Color(0xFFFFFFFF)),
      (Color(0xFF141414), Color(0xFFFFFFFF)),
    ],
  );

  static SkinTokens of(Skin s) => s == Skin.pro ? pro : fun;

  /// White text only on blue and ink in Fun; ink on everything else.
  Color onColor(Color c) {
    if (isFun) return (c == blue || c == ink) ? const Color(0xFFFFFFFF) : ink;
    return c.computeLuminance() < 0.35 ? const Color(0xFFFFFFFF) : ink;
  }

  /// Card shadow: a soft lift (Pro) or a hard ink offset (Fun).
  List<BoxShadow> shadow([double size = 4]) => isFun
      ? [BoxShadow(color: ink, offset: Offset(size, size))]
      : const [
          BoxShadow(color: Color(0x0F0E2A47), offset: Offset(0, 1), blurRadius: 2),
          BoxShadow(color: Color(0x120E2A47), offset: Offset(0, 10), blurRadius: 28),
        ];

  // ----- text styles -----

  TextStyle display(double size, {FontWeight? weight, Color? color, double? height, FontStyle? style}) => TextStyle(
        fontFamily: displayFont,
        fontFamilyFallback: kFontFallback,
        fontSize: size,
        fontWeight: weight ?? (isFun ? FontWeight.w800 : FontWeight.w700),
        fontStyle: style,
        color: color ?? (isFun ? ink : primary),
        height: height ?? 1.12,
        letterSpacing: isFun ? -0.02 * size : -0.01 * size,
      );

  TextStyle body(double size, {FontWeight? weight, Color? color, double? height, FontStyle? style}) => TextStyle(
        fontFamily: bodyFont,
        fontFamilyFallback: kFontFallback,
        fontSize: size,
        fontWeight: weight ?? FontWeight.w400,
        fontStyle: style,
        color: color ?? ink,
        height: height ?? 1.4,
      );

  TextStyle mono(double size, {FontWeight? weight, Color? color}) => TextStyle(
        fontFamily: monoFont,
        fontFamilyFallback: kFontFallback,
        fontSize: size,
        fontWeight: weight ?? FontWeight.w400,
        color: color ?? ink,
        height: 1.3,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// Ember's handwriting (Pro). 18px or larger, short, one or two per screen.
  TextStyle hand(double size, {Color? color}) => TextStyle(
        fontFamily: handFont,
        fontFamilyFallback: kFontFallback,
        fontSize: size < 18 ? 18 : size,
        fontWeight: FontWeight.w700,
        color: color ?? pencil,
        height: 1.05,
      );

  /// Small caps-style section label ("TODAY'S LEAD").
  TextStyle label({Color? color, double size = 11}) => TextStyle(
        fontFamily: bodyFont,
        fontFamilyFallback: kFontFallback,
        fontSize: size,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.12 * size,
        color: color ?? muted,
        height: 1.3,
      );

  @override
  SkinTokens copyWith() => this;

  @override
  SkinTokens lerp(SkinTokens? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    final snap = t < 0.5 ? this : other;
    return SkinTokens(
      skin: snap.skin,
      bg: c(bg, other.bg),
      surface: c(surface, other.surface),
      ink: c(ink, other.ink),
      muted: c(muted, other.muted),
      line: c(line, other.line),
      primary: c(primary, other.primary),
      onPrimary: c(onPrimary, other.onPrimary),
      primaryTint: c(primaryTint, other.primaryTint),
      accent: c(accent, other.accent),
      accentDark: c(accentDark, other.accentDark),
      accentTint: c(accentTint, other.accentTint),
      good: c(good, other.good),
      goodTint: c(goodTint, other.goodTint),
      warn: c(warn, other.warn),
      warnTint: c(warnTint, other.warnTint),
      pencil: c(pencil, other.pencil),
      manila: c(manila, other.manila),
      manilaInk: c(manilaInk, other.manilaInk),
      formLine: c(formLine, other.formLine),
      onNavy: c(onNavy, other.onNavy),
      lemon: c(lemon, other.lemon),
      coral: c(coral, other.coral),
      blue: c(blue, other.blue),
      mint: c(mint, other.mint),
      violet: c(violet, other.violet),
      pink: c(pink, other.pink),
      displayFont: snap.displayFont,
      bodyFont: snap.bodyFont,
      monoFont: snap.monoFont,
      handFont: snap.handFont,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t)!,
      buttonRadius: lerpDouble(buttonRadius, other.buttonRadius, t)!,
      chipRadius: lerpDouble(chipRadius, other.chipRadius, t)!,
      fieldRadius: lerpDouble(fieldRadius, other.fieldRadius, t)!,
      borderWidth: lerpDouble(borderWidth, other.borderWidth, t)!,
      mapBins: snap.mapBins,
    );
  }
}

extension SkinContext on BuildContext {
  SkinTokens get t => Theme.of(this).extension<SkinTokens>() ?? SkinTokens.pro;
}

/// The Material theme around the tokens, so stock widgets (text fields,
/// dialogs, snack bars) match the skin too.
ThemeData buildTheme(Skin skin) {
  final t = SkinTokens.of(skin);
  final scheme = ColorScheme.fromSeed(
    seedColor: t.primary,
    primary: t.primary,
    onPrimary: t.onPrimary,
    surface: t.surface,
    onSurface: t.ink,
    error: t.warn,
    onError: t.isFun ? t.ink : const Color(0xFFFFFFFF),
    errorContainer: t.warnTint,
    onErrorContainer: t.warn,
  );
  final border = t.isFun
      ? OutlineInputBorder(
          borderRadius: BorderRadius.circular(28),
          borderSide: BorderSide(color: t.ink, width: t.borderWidth),
        )
      : OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: t.formLine),
        );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.bg,
    fontFamily: t.bodyFont,
    fontFamilyFallback: kFontFallback,
    textTheme: Typography.blackMountainView.apply(fontFamily: t.bodyFont, bodyColor: t.ink, displayColor: t.ink),
    extensions: [t],
    splashFactory: InkSparkle.constantTurbulenceSeedSplashFactory,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.surface,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: t.primary, width: t.isFun ? 3 : 2)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      hintStyle: t.body(15, color: t.muted),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: t.primary,
      contentTextStyle: t.body(14, color: t.onPrimary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.isFun ? 18 : 8)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(t.cardRadius),
        side: t.isFun ? BorderSide(color: t.ink, width: t.borderWidth) : BorderSide.none,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: t.surface, modalBackgroundColor: t.surface),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.primary),
    textSelectionTheme: TextSelectionThemeData(cursorColor: t.primary),
  );
}
