import 'i18n.dart';
import 'package:flutter/material.dart';

/// Five design directions for the same two screens.
enum Variant { darkPro, lightMinimal, glass, brutal, editorial }

class VTheme {
  final Variant variant;
  final String label;
  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color accent;
  final Color text;
  final Color muted;
  final Color border;
  final double radius;
  final double borderWidth;
  final bool uppercaseHeadings;
  final bool serifish;
  final int gridColumns;
  final double gridSpacing;
  final double tileAspect;
  final bool dock;
  final bool glass;

  VTheme({
    required this.variant,
    required this.label,
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.accent,
    required this.text,
    required this.muted,
    required this.border,
    required this.radius,
    required this.borderWidth,
    required this.uppercaseHeadings,
    required this.serifish,
    required this.gridColumns,
    required this.gridSpacing,
    required this.tileAspect,
    required this.dock,
    required this.glass,
  });
}

final List<VTheme> kVariants = <VTheme>[
  VTheme(
    variant: Variant.darkPro,
    label: tr('Dark pro'),
    bg: Color(0xFF0B0B0C),
    surface: Color(0xFF141416),
    surfaceAlt: Color(0xFF1C1C1F),
    accent: Color(0xFFC6F24E),
    text: Color(0xFFF2F2F2),
    muted: Color(0xFF8A8A8E),
    border: Color(0xFF232326),
    radius: 6,
    borderWidth: 0,
    uppercaseHeadings: true,
    serifish: false,
    gridColumns: 3,
    gridSpacing: 6,
    tileAspect: 0.86,
    dock: true,
    glass: false,
  ),
  VTheme(
    variant: Variant.lightMinimal,
    label: tr('Light minimal'),
    bg: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF7F7F7),
    accent: Color(0xFF111111),
    text: Color(0xFF111111),
    muted: Color(0xFF9A9A9A),
    border: Color(0xFFECECEC),
    radius: 16,
    borderWidth: 1,
    uppercaseHeadings: false,
    serifish: false,
    gridColumns: 2,
    gridSpacing: 18,
    tileAspect: 0.78,
    dock: false,
    glass: false,
  ),
  VTheme(
    variant: Variant.glass,
    label: tr('Glass'),
    bg: Color(0xFF2A0F45),
    surface: Color(0x1AFFFFFF),
    surfaceAlt: Color(0x14FFFFFF),
    accent: Color(0xFFFFD1F5),
    text: Color(0xFFFFFFFF),
    muted: Color(0xCCFFFFFF),
    border: Color(0x40FFFFFF),
    radius: 22,
    borderWidth: 1,
    uppercaseHeadings: false,
    serifish: false,
    gridColumns: 2,
    gridSpacing: 12,
    tileAspect: 0.9,
    dock: true,
    glass: true,
  ),
  VTheme(
    variant: Variant.brutal,
    label: tr('Neo-brutalist'),
    bg: Color(0xFFFFE94A),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFF4AD4FF),
    accent: Color(0xFFFF2E6B),
    text: Color(0xFF000000),
    muted: Color(0xFF000000),
    border: Color(0xFF000000),
    radius: 0,
    borderWidth: 3,
    uppercaseHeadings: true,
    serifish: false,
    gridColumns: 2,
    gridSpacing: 14,
    tileAspect: 0.8,
    dock: true,
    glass: false,
  ),
  VTheme(
    variant: Variant.editorial,
    label: tr('Warm editorial'),
    bg: Color(0xFFF6F1E7),
    surface: Color(0xFFFFFDF8),
    surfaceAlt: Color(0xFFEDE4D3),
    accent: Color(0xFF8C3B2E),
    text: Color(0xFF2A2118),
    muted: Color(0xFF8A7A66),
    border: Color(0xFFE2D7C3),
    radius: 20,
    borderWidth: 0,
    uppercaseHeadings: false,
    serifish: true,
    gridColumns: 2,
    gridSpacing: 16,
    tileAspect: 0.72,
    dock: false,
    glass: false,
  ),
];

VTheme themeFor(Variant v) => kVariants.firstWhere((VTheme t) => t.variant == v);

TextStyle headingStyle(VTheme t, {double size = 22}) {
  return TextStyle(
    fontSize: size,
    height: 1.1,
    fontWeight: t.variant == Variant.brutal ? FontWeight.w900 : FontWeight.w600,
    color: t.text,
    letterSpacing: isArabic ? 0 : (t.uppercaseHeadings ? 1.6 : (t.serifish ? -0.4 : 0)),
    fontStyle: t.serifish ? FontStyle.italic : FontStyle.normal,
  );
}

TextStyle labelStyle(VTheme t, {double size = 12, bool muted = false}) {
  return TextStyle(
    fontSize: size,
    color: muted ? t.muted : t.text,
    fontWeight: t.variant == Variant.brutal ? FontWeight.w700 : FontWeight.w500,
    letterSpacing: isArabic ? 0 : (t.uppercaseHeadings ? 1.2 : 0),
  );
}

BoxDecoration cardDecoration(VTheme t, {bool selected = false}) {
  return BoxDecoration(
    color: t.variant == Variant.brutal
        ? (selected ? t.accent : t.surface)
        : t.surface,
    borderRadius: BorderRadius.circular(t.radius),
    border: t.borderWidth == 0
        ? (selected
            ? Border.all(color: t.accent, width: 2)
            : (t.variant == Variant.glass ? Border.all(color: t.border) : null))
        : Border.all(color: t.border, width: t.borderWidth),
    boxShadow: t.variant == Variant.brutal
        ? const <BoxShadow>[
            BoxShadow(color: Color(0xFF000000), offset: Offset(4, 4), blurRadius: 0)
          ]
        : null,
  );
}

/// Purple-pink gradient behind the glass variant.
const BoxDecoration kGlassBackdrop = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[Color(0xFF3B0B5A), Color(0xFF7A1E6B), Color(0xFFFF7EB6)],
  ),
);

/// The design variant currently selected in the shell, so secondary screens
/// (collection browsers, dataset details) use the same look as home.
VTheme currentTheme = kVariants[0];
