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
    this.brightness = Brightness.light,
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

  final Brightness brightness;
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

  bool get isDark => brightness == Brightness.dark;

  /// Soft pastel coral tint for swipe-to-delete capsules and destructive pills.
  Color get coralSoft => Color.lerp(card, coral, isDark ? 0.18 : 0.13)!;

  /// Soft pastel blue tint for AI / reference badges.
  Color get blueSoft => Color.lerp(card, blue, isDark ? 0.18 : 0.14)!;

  /// Soft pastel honey tint for warm tags and breakfast highlights.
  Color get honeySoft => Color.lerp(card, honey, isDark ? 0.18 : 0.22)!;

  /// Soft pastel peach tint for dinner tags and warm slot headers.
  Color get peachSoft => Color.lerp(card, peach, isDark ? 0.18 : 0.14)!;

  /// Soft pastel lavender tint for bedtime highlights.
  Color get lavenderSoft => Color.lerp(card, lavender, isDark ? 0.18 : 0.14)!;

  /// Warm amber accent blending honey and peach for breakfast supplements.
  Color get amber => Color.lerp(honey, peach, 0.42)!;

  /// Soft warm amber tint for breakfast supplement badges.
  Color get amberSoft => Color.lerp(card, amber, 0.18)!;

  /// Clear warm muted grey for missed habit dots (distinct from pill surface).
  Color get habitMissed => Color.lerp(pillMuted, inkMuted, 0.18)!;

  /// Legible warm coral highlight inside primary [charcoal] capsules/overlays.
  Color get coralOnDark => isDark
      ? const Color(0xFFB34438)
      : Color.lerp(coral, inkOnDark, 0.42)!;

  /// Legible warm honey accent inside primary [charcoal] capsules/timers.
  Color get honeyOnCharcoal => isDark ? const Color(0xFF8C5B0B) : honey;

  /// Legible sage accent inside primary [charcoal] capsules/timers.
  Color get sageOnCharcoal => isDark ? const Color(0xFF3E722E) : sage;

  /// 炭黑选中胶囊/圆形内可用的高对比蜜桃强调色。
  Color get peachOnCharcoal => isDark ? const Color(0xFFA84F30) : peach;

  /// 炭黑选中胶囊/圆形内可用的高对比雾蓝强调色。
  Color get blueOnCharcoal => isDark ? const Color(0xFF2F618A) : blue;

  /// 炭黑选中胶囊/圆形内可用的高对比薰衣草强调色。
  Color get lavenderOnCharcoal => isDark ? const Color(0xFF5A498F) : lavender;

  /// 根据场景氛围 [AmbientWash] 解析对应的主题强调色（用于日历记录圆点与今日高亮）。
  Color washAccent(AmbientWash wash) => switch (wash) {
    AmbientWash.green || AmbientWash.sage => sage,
    AmbientWash.yellow => honey,
    AmbientWash.peach => peach,
    AmbientWash.blue => blue,
    AmbientWash.lavender => lavender,
  };

  /// 根据场景氛围 [AmbientWash] 解析对应的极淡粉彩柔底色（用于今日圆底与微胶囊）。
  Color washSoft(AmbientWash wash) => switch (wash) {
    AmbientWash.green || AmbientWash.sage => sageSoft,
    AmbientWash.yellow => honeySoft,
    AmbientWash.peach => peachSoft,
    AmbientWash.blue => blueSoft,
    AmbientWash.lavender => lavenderSoft,
  };

  /// 根据场景氛围 [AmbientWash] 解析深炭黑选中圆内部的高对比圆点色。
  Color washOnCharcoal(AmbientWash wash) => switch (wash) {
    AmbientWash.green || AmbientWash.sage => sageOnCharcoal,
    AmbientWash.yellow => honeyOnCharcoal,
    AmbientWash.peach => peachOnCharcoal,
    AmbientWash.blue => blueOnCharcoal,
    AmbientWash.lavender => lavenderOnCharcoal,
  };

  /// Elevated inner pill surface inside light-active segmented tracks.
  Color get elevatedPill => isDark ? pillMuted : card;

  /// Always-dark warm modal scrim (never inverted in dark mode).
  Color get scrim => const Color(0xFF141312);

  /// Crisp light overlay ink over live photographic camera pixels.
  Color get cameraOverlayInk => const Color(0xFFFFFFFF);

  /// Frosted floating dock surface with gentle separation on dark canvas.
  Color get dockSurface => isDark
      ? Color.lerp(card, pill, 0.45)!.withValues(alpha: 0.92)
      : card.withValues(alpha: 0.90);

  /// Default subtle four-point sparkle tint around stickers.
  Color get stickerSparkle =>
      isDark ? honey.withValues(alpha: 0.46) : const Color(0x66B8AA93);

  /// Deep warm bronze ink legible on warm parchment/gold membership strips.
  Color get proGoldInk => Color.lerp(inkPrimary, honey, 0.24)!;

  /// Muted warm bronze secondary ink on parchment/gold membership strips.
  Color get proGoldMutedInk => Color.lerp(inkSecondary, honey, 0.22)!;

  /// Rich warm gold accent for stars and membership highlights.
  Color get proGoldAccent => isDark
      ? Color.lerp(honey, inkPrimary, 0.10)!
      : Color.lerp(honey, const Color(0xFF9E6B18), 0.38)!;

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
    brightness: Brightness.light,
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

  /// Warm charcoal paper night-journal theme adhering to `docs/design.md`.
  static const BodyTraceTokens dark = BodyTraceTokens(
    brightness: Brightness.dark,
    canvas: Color(0xFF141312),
    card: Color(0xFF1E1C1A),
    pill: Color(0xFF2A2724),
    pillMuted: Color(0xFF35312D),
    inkPrimary: Color(0xFFF2EFEA),
    inkSecondary: Color(0xFFAEA8A0),
    inkMuted: Color(0xFF8A847C),
    inkOnDark: Color(0xFF1A1917),
    charcoal: Color(0xFFF2EFEA),
    sage: Color(0xFF82B96D),
    sageSoft: Color(0xFF222E1F),
    honey: Color(0xFFEBC878),
    peach: Color(0xFFE79272),
    blue: Color(0xFF78ACD4),
    lavender: Color(0xFFA998DC),
    coral: Color(0xFFE0766A),
    hairline: Color(0xFF2D2A27),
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

  static const List<BoxShadow> darkAiryCardShadow = [
    BoxShadow(
      color: Color(0x47000000),
      blurRadius: 24,
      spreadRadius: -10,
      offset: Offset(0, 10),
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

  static const List<BoxShadow> darkFloatingDockShadow = [
    BoxShadow(
      color: Color(0x5C000000),
      blurRadius: 28,
      spreadRadius: -6,
      offset: Offset(0, 12),
    ),
  ];

  static const List<BoxShadow> activePillShadow = [
    BoxShadow(
      color: Color(0x14262422),
      blurRadius: 8,
      offset: Offset(0, 2),
    ),
  ];

  static const List<BoxShadow> darkActivePillShadow = [
    BoxShadow(
      color: Color(0x42000000),
      blurRadius: 10,
      offset: Offset(0, 2),
    ),
  ];

  List<BoxShadow> get cardShadow =>
      isDark ? darkAiryCardShadow : airyCardShadow;

  List<BoxShadow> get dockShadow =>
      isDark ? darkFloatingDockShadow : floatingDockShadow;

  List<BoxShadow> get pillShadow =>
      isDark ? darkActivePillShadow : activePillShadow;

  List<BoxShadow> get fabShadow => isDark
      ? const [
          BoxShadow(
            color: Color(0x52000000),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x331E1D1B),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ];

  LinearGradient ambientGradient(AmbientWash wash) {
    final (Color top, Color mid) = isDark
        ? switch (wash) {
            AmbientWash.green => (
              const Color(0xFF1B261B),
              const Color(0xFF171D17),
            ),
            AmbientWash.yellow => (
              const Color(0xFF282216),
              const Color(0xFF1D1A14),
            ),
            AmbientWash.peach => (
              const Color(0xFF291D19),
              const Color(0xFF1E1815),
            ),
            AmbientWash.blue => (
              const Color(0xFF18222B),
              const Color(0xFF161A1E),
            ),
            AmbientWash.sage => (
              const Color(0xFF1A241A),
              const Color(0xFF171C17),
            ),
            AmbientWash.lavender => (
              const Color(0xFF221D2B),
              const Color(0xFF1B181F),
            ),
          }
        : switch (wash) {
            AmbientWash.green => (
              const Color(0xFFEAF6DE),
              const Color(0xFFF4F9EE),
            ),
            AmbientWash.yellow => (
              const Color(0xFFFFF2CF),
              const Color(0xFFFDF8EA),
            ),
            AmbientWash.peach => (
              const Color(0xFFFDE8DC),
              const Color(0xFFFDF4EE),
            ),
            AmbientWash.blue => (
              const Color(0xFFE8F3FB),
              const Color(0xFFF4F8FB),
            ),
            AmbientWash.sage => (
              const Color(0xFFE8F4E7),
              const Color(0xFFF3F8F2),
            ),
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

  /// 底部手账风弹层（如全局日历抽屉）专用的顶部极淡粉彩氛围晕染，自然融回 [card] 纸面底色。
  LinearGradient sheetWashGradient(AmbientWash wash) {
    final (Color top, Color mid) = isDark
        ? switch (wash) {
            AmbientWash.green => (
              const Color(0xFF233022),
              const Color(0xFF20251F),
            ),
            AmbientWash.yellow => (
              const Color(0xFF2F2719),
              const Color(0xFF242019),
            ),
            AmbientWash.peach => (
              const Color(0xFF30221C),
              const Color(0xFF251E1B),
            ),
            AmbientWash.blue => (
              const Color(0xFF1E2933),
              const Color(0xFF1E2226),
            ),
            AmbientWash.sage => (
              const Color(0xFF212D21),
              const Color(0xFF1F241F),
            ),
            AmbientWash.lavender => (
              const Color(0xFF282233),
              const Color(0xFF221F26),
            ),
          }
        : switch (wash) {
            AmbientWash.green => (
              const Color(0xFFEFF8E7),
              const Color(0xFFF8FCF4),
            ),
            AmbientWash.yellow => (
              const Color(0xFFFFF6DC),
              const Color(0xFFFEFBF2),
            ),
            AmbientWash.peach => (
              const Color(0xFFFDEFE7),
              const Color(0xFFFEF7F3),
            ),
            AmbientWash.blue => (
              const Color(0xFFEDF5FC),
              const Color(0xFFF6FAFD),
            ),
            AmbientWash.sage => (
              const Color(0xFFECF6EB),
              const Color(0xFFF6FAF5),
            ),
            AmbientWash.lavender => (
              const Color(0xFFF3EFFB),
              const Color(0xFFF9F7FD),
            ),
          };
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const [0.0, 0.34, 0.68, 1.0],
      colors: [top, mid, card, card],
    );
  }

  Color _mealTint(String mealType) => isDark
      ? switch (mealType) {
          'breakfast' => const Color(0xFF2C261B),
          'lunch' => const Color(0xFF212A1F),
          'dinner' => const Color(0xFF2D221D),
          _ => const Color(0xFF26222E),
        }
      : switch (mealType) {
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

  /// Diagonal top-left pastel tint fading into the card surface for unified
  /// meal pouch cards on Screen 01.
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
    colors: [
      Color.lerp(card, lavender, isDark ? 0.12 : 0.08)!,
      card,
      card,
    ],
  );

  /// Warm parchment-gold bookmark gradient for the BodyTrace Pro strip.
  LinearGradient get proBookmarkGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: const [0.0, 0.52, 1.0],
    colors: isDark
        ? [
            Color.lerp(card, honey, 0.15)!,
            Color.lerp(card, honey, 0.24)!,
            Color.lerp(Color.lerp(card, honey, 0.26)!, peach, 0.12)!,
          ]
        : [
            Color.lerp(card, honey, 0.22)!,
            Color.lerp(card, honey, 0.36)!,
            Color.lerp(Color.lerp(card, honey, 0.40)!, peach, 0.12)!,
          ],
  );

  @override
  BodyTraceTokens copyWith({
    Brightness? brightness,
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
      brightness: brightness ?? this.brightness,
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
      brightness: t < 0.5 ? brightness : other.brightness,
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
  BodyTraceTokens get tokens {
    final ext = Theme.of(this).extension<BodyTraceTokens>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? BodyTraceTokens.dark
        : BodyTraceTokens.light;
  }
}
