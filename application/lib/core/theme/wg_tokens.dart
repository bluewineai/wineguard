import 'package:flutter/widgets.dart';

/// Unified design-system tokens bridging the Wineguard landing page
/// (`#2D2D2D` charcoal shell, `#EFF3FF` cool ink, `#C65D24` burnt copper CTA,
/// `BricolageGrotesque`, `DMSans`) with high-contrast Obsidian inspection wells
/// (`#09090B` / `#111113`, `#27272A`, `JetBrainsMono`) and telemetry accents.
abstract final class WgColors {
  static const Color canvas = Color(0xFF09090B);
  static const Color shellCanvas = Color(0xFF202020);
  static const Color shellCharcoal = Color(0xFF2D2D2D);
  static const Color surface = Color(0xFF111113);
  static const Color surfaceDeep = Color(0xFF0D0D10);
  static const Color surfaceHover = Color(0xFF18181B);
  static const Color surfaceSelected = Color(0xFF222226);

  static const Color border = Color(0xFF27272A);
  static const Color borderStrong = Color(0xFF3F3F46);

  static const Color textPrimary = Color(0xFFEFF3FF);
  static const Color textSecondary = Color(0xFFA1A1AA);
  static const Color textMuted = Color(0xFF71717A);

  /// Burnt copper primary brand accent matching landing-page Figma CTA & gradient.
  static const Color brand = Color(0xFFC65D24);
  static const Color brandHover = Color(0xFFD96F34);
  static const Color brandGlow = Color(0xFFFF823E);
  static const Color brandSubtle = Color(0x28C65D24);
  static const Color brandBorder = Color(0x66C65D24);
  static const Color brandSoftText = Color(0xFFF1B28E);

  /// Semantic status, diff, chart, and branch ref accents.
  static const Color green = Color(0xFF22C55E);
  static const Color greenBg = Color(0x1F22C55E);
  static const Color greenBorder = Color(0x4D22C55E);

  static const Color amber = Color(0xFFF59E0B);
  static const Color amberBg = Color(0x1FF59E0B);
  static const Color amberBorder = Color(0x4DF59E0B);

  static const Color red = Color(0xFFEF4444);
  static const Color redBg = Color(0x1FEF4444);
  static const Color redBorder = Color(0x4DEF4444);

  static const Color cyan = Color(0xFF06B6D4);
  static const Color cyanBg = Color(0x1F06B6D4);
  static const Color cyanBorder = Color(0x4D06B6D4);
}

abstract final class WgSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

abstract final class WgRadius {
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 12;
  static const double pill = 999;
}

/// Typographic styles matching the website (`BricolageGrotesque` headings,
/// `DMSans` UI copy, `JetBrainsMono` tabular figures).
abstract final class WgText {
  static const String displayFamily = 'BricolageGrotesque';
  static const String sansFamily = 'DMSans';
  static const String monoFamily = 'JetBrainsMono';
  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static TextStyle display({
    double size = 20,
    FontWeight weight = FontWeight.w500,
    Color color = WgColors.textPrimary,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: displayFamily,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height ?? 1.2,
      letterSpacing: letterSpacing ?? -0.4,
      decoration: TextDecoration.none,
    );
  }

  static TextStyle sans({
    double size = 13,
    FontWeight weight = FontWeight.w400,
    Color color = WgColors.textPrimary,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: sansFamily,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height ?? 1.4,
      letterSpacing: letterSpacing,
      decoration: TextDecoration.none,
    );
  }

  static TextStyle mono({
    double size = 12,
    FontWeight weight = FontWeight.w400,
    Color color = WgColors.textPrimary,
    double? height,
  }) {
    return TextStyle(
      fontFamily: monoFamily,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height ?? 1.45,
      fontFeatures: tabular,
      decoration: TextDecoration.none,
    );
  }

  static final TextStyle pageTitle = display(
    size: 20,
    weight: FontWeight.w500,
    letterSpacing: -0.5,
  );

  static final TextStyle sectionTitle = display(
    size: 14,
    weight: FontWeight.w500,
    letterSpacing: -0.2,
  );

  static final TextStyle kpiValue = display(
    size: 26,
    weight: FontWeight.w600,
    letterSpacing: -0.8,
  );

  static final TextStyle label = sans(
    size: 12,
    weight: FontWeight.w500,
    color: WgColors.textSecondary,
  );

  static final TextStyle muted = sans(
    size: 11.5,
    weight: FontWeight.w400,
    color: WgColors.textMuted,
  );

  static final TextStyle code = mono(
    size: 12,
    color: WgColors.textPrimary,
  );

  static final TextStyle codeMuted = mono(
    size: 11.5,
    color: WgColors.textMuted,
  );
}
