import 'package:flutter/material.dart';

/// Top ambient pastel wash presets matching `docs/design.md` §2.2.
enum AmbientWash {
  green,
  yellow,
  peach,
  blue,
  sage,
  lavender,
}

/// Complete design tokens for BodyTrace Minimalist Sticker Journal (v2).
@immutable
class BodyTraceTokens extends ThemeExtension<BodyTraceTokens> {
  const BodyTraceTokens({
    required this.canvas,
    required this.card,
    required this.pill,
    required this.pillMuted,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.inkMuted,
    required this.inkOnDark,
    required this.charcoal,
    required this.sage,
    required this.sageSoft,
    required this.honey,
    required this.peach,
    required this.blue,
    required this.lavender,
    required this.coral,
    required this.hairline,
  });

  final Color canvas;
  final Color card;
  final Color pill;
  final Color pillMuted;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color inkMuted;
  final Color inkOnDark;
  final Color charcoal;
  final Color sage;
  final Color sageSoft;
  final Color honey;
  final Color peach;
  final Color blue;
  final Color lavender;
  final Color coral;
  final Color hairline;

  /// Soft pastel coral tint for swipe-to-delete capsules and destructive pills.
  Color get coralSoft => Color.lerp(card, coral, 0.13)!;

  /// Soft pastel blue tint for AI / reference badges.
  Color get blueSoft => Color.lerp(card, blue, 0.14)!;

  /// Soft pastel honey tint for warm tags and breakfast highlights.
  Color get honeySoft => Color.lerp(card, honey, 0.22)!;

  /// Soft pastel peach tint for dinner tags and warm slot headers.
  Color get peachSoft => Color.lerp(card, peach, 0.14)!;

  /// Soft pastel lavender tint for bedtime highlights.
  Color get lavenderSoft => Color.lerp(card, lavender, 0.14)!;

  /// Warm amber accent blending honey and peach for breakfast supplements.
  Color get amber => Color.lerp(honey, peach, 0.42)!;

  /// Soft warm amber tint for breakfast supplement badges.
  Color get amberSoft => Color.lerp(card, amber, 0.18)!;

  /// Clear warm muted grey for missed habit dots (distinct from pill surface).
  Color get habitMissed => Color.lerp(pillMuted, inkMuted, 0.18)!;

  /// Legible warm coral highlight inside dark charcoal overlays.
  Color get coralOnDark => Color.lerp(coral, inkOnDark, 0.42)!;

  /// Deep warm bronze ink legible on warm parchment/gold membership strips.
  Color get proGoldInk => Color.lerp(inkPrimary, honey, 0.24)!;

  /// Muted warm bronze secondary ink on parchment/gold membership strips.
  Color get proGoldMutedInk => Color.lerp(inkSecondary, honey, 0.22)!;

  /// Rich warm gold accent for stars and membership highlights.
  Color get proGoldAccent => Color.lerp(honey, const Color(0xFF9E6B18), 0.38)!;

  /// Unified semantic colors for macronutrients and calorie goal feedback.
  Color get macroCarbs => honey;
  Color get macroProtein => sage;
  Color get macroFat => peach;
  Color get calorieOver => coral;
  Color get calorieInRange => sage;

  /// Ambient pastel wash corresponding to a meal slot.
  AmbientWash mealAmbientWash(String mealType) => switch (mealType) {
    'breakfast' => AmbientWash.yellow,
    'lunch' => AmbientWash.green,
    'dinner' => AmbientWash.peach,
    _ => AmbientWash.lavender,
  };

  /// Subtle pastel accent color corresponding to a meal slot.
  Color mealAccent(String mealType) => switch (mealType) {
    'breakfast' => honey,
    'lunch' => sage,
    'dinner' => peach,
    _ => lavender,
  };

  /// Soft pastel capsule fill corresponding to a meal slot.
  Color mealSoft(String mealType) => switch (mealType) {
    'breakfast' => honeySoft,
    'lunch' => sageSoft,
    'dinner' => peachSoft,
    _ => lavenderSoft,
  };

  static const BodyTraceTokens light = BodyTraceTokens(
    canvas: Color(0xFFF9F8F6),
    card: Color(0xFFFFFFFF),
    pill: Color(0xFFF3F1ED),
    pillMuted: Color(0xFFEAE9E6),
    inkPrimary: Color(0xFF262422),
    inkSecondary: Color(0xFF6B6760),
    inkMuted: Color(0xFFA29E97),
    inkOnDark: Color(0xFFFFFFFF),
    charcoal: Color(0xFF1E1D1B),
    sage: Color(0xFF689E54),
    sageSoft: Color(0xFFEEF6E6),
    honey: Color(0xFFE5C272),
    peach: Color(0xFFD97E5C),
    blue: Color(0xFF5A8FB8),
    lavender: Color(0xFF8B79C2),
    coral: Color(0xFFC85A4E),
    hairline: Color(0xFFF1EFEA),
  );

  static const double pagePaddingH = 20;
  static const double sectionGap = 14;
  static const double cardRadius = 24;
  static const double tipsRadius = 22;
  static const double miniCardRadius = 20;

  static const List<BoxShadow> airyCardShadow = [
    BoxShadow(
      color: Color(0x0F2E2921),
      blurRadius: 24,
      spreadRadius: -10,
      offset: Offset(0, 8),
    ),
  ];

  static const List<BoxShadow> floatingDockShadow = [
    BoxShadow(
      color: Color(0x1F211F1C),
      blurRadius: 26,
      spreadRadius: -8,
      offset: Offset(0, 10),
    ),
  ];

  static const List<BoxShadow> activePillShadow = [
    BoxShadow(
      color: Color(0x14262422),
      blurRadius: 8,
      offset: Offset(0, 2),
    ),
  ];

  LinearGradient ambientGradient(AmbientWash wash) {
    final (Color top, Color mid) = switch (wash) {
      AmbientWash.green => (const Color(0xFFEAF6DE), const Color(0xFFF4F9EE)),
      AmbientWash.yellow => (const Color(0xFFFFF2CF), const Color(0xFFFDF8EA)),
      AmbientWash.peach => (const Color(0xFFFDE8DC), const Color(0xFFFDF4EE)),
      AmbientWash.blue => (const Color(0xFFE8F3FB), const Color(0xFFF4F8FB)),
      AmbientWash.sage => (const Color(0xFFE8F4E7), const Color(0xFFF3F8F2)),
      AmbientWash.lavender => (
        const Color(0xFFEFEAFA),
        const Color(0xFFF6F4FB),
      ),
    };
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const [0.0, 0.28, 0.56, 1.0],
      colors: [top, mid, canvas, canvas],
    );
  }

  Color _mealTint(String mealType) => switch (mealType) {
    'breakfast' => const Color(0xFFFFF7E2),
    'lunch' => const Color(0xFFEFF8E7),
    'dinner' => const Color(0xFFFDEFE7),
    _ => const Color(0xFFF3F0FA),
  };

  LinearGradient mealStripGradient(String mealType) {
    final left = _mealTint(mealType);
    return LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      stops: const [0.0, 0.62, 1.0],
      colors: [left, card, card],
    );
  }

  /// Diagonal top-left pastel tint fading into pure white for unified meal
  /// pouch cards on Screen 01.
  LinearGradient mealPouchGradient(String mealType) {
    final topLeft = _mealTint(mealType);
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      stops: const [0.0, 0.42, 0.78],
      colors: [topLeft, Color.lerp(topLeft, card, 0.62)!, card],
    );
  }

  /// Soft lavender-tinted header surface for the Profile Passport identity card.
  LinearGradient get passportHeaderGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: const [0.0, 0.56, 1.0],
    colors: [Color.lerp(card, lavender, 0.08)!, card, card],
  );

  /// Warm parchment-gold bookmark gradient for the BodyTrace Pro strip.
  LinearGradient get proBookmarkGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: const [0.0, 0.52, 1.0],
    colors: [
      Color.lerp(card, honey, 0.22)!,
      Color.lerp(card, honey, 0.36)!,
      Color.lerp(Color.lerp(card, honey, 0.40)!, peach, 0.12)!,
    ],
  );

  @override
  BodyTraceTokens copyWith({
    Color? canvas,
    Color? card,
    Color? pill,
    Color? pillMuted,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? inkMuted,
    Color? inkOnDark,
    Color? charcoal,
    Color? sage,
    Color? sageSoft,
    Color? honey,
    Color? peach,
    Color? blue,
    Color? lavender,
    Color? coral,
    Color? hairline,
  }) {
    return BodyTraceTokens(
      canvas: canvas ?? this.canvas,
      card: card ?? this.card,
      pill: pill ?? this.pill,
      pillMuted: pillMuted ?? this.pillMuted,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      inkOnDark: inkOnDark ?? this.inkOnDark,
      charcoal: charcoal ?? this.charcoal,
      sage: sage ?? this.sage,
      sageSoft: sageSoft ?? this.sageSoft,
      honey: honey ?? this.honey,
      peach: peach ?? this.peach,
      blue: blue ?? this.blue,
      lavender: lavender ?? this.lavender,
      coral: coral ?? this.coral,
      hairline: hairline ?? this.hairline,
    );
  }

  @override
  BodyTraceTokens lerp(ThemeExtension<BodyTraceTokens>? other, double t) {
    if (other is! BodyTraceTokens) return this;
    return BodyTraceTokens(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      card: Color.lerp(card, other.card, t)!,
      pill: Color.lerp(pill, other.pill, t)!,
      pillMuted: Color.lerp(pillMuted, other.pillMuted, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      inkOnDark: Color.lerp(inkOnDark, other.inkOnDark, t)!,
      charcoal: Color.lerp(charcoal, other.charcoal, t)!,
      sage: Color.lerp(sage, other.sage, t)!,
      sageSoft: Color.lerp(sageSoft, other.sageSoft, t)!,
      honey: Color.lerp(honey, other.honey, t)!,
      peach: Color.lerp(peach, other.peach, t)!,
      blue: Color.lerp(blue, other.blue, t)!,
      lavender: Color.lerp(lavender, other.lavender, t)!,
      coral: Color.lerp(coral, other.coral, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
    );
  }
}

extension BodyTraceTokensX on BuildContext {
  BodyTraceTokens get tokens =>
      Theme.of(this).extension<BodyTraceTokens>() ?? BodyTraceTokens.light;
}
