import 'package:flutter/material.dart';

import 'bodytrace_tokens.dart';

class AppTheme {
  const AppTheme._();

  static const List<FontFeature> tabularNums = [FontFeature.tabularFigures()];

  static ThemeData light() {
    const tokens = BodyTraceTokens.light;
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: tokens.canvas,
      colorScheme: ColorScheme.light(
        primary: tokens.charcoal,
        onPrimary: tokens.inkOnDark,
        secondary: tokens.sage,
        onSecondary: tokens.inkOnDark,
        surface: tokens.card,
        onSurface: tokens.inkPrimary,
        error: tokens.coral,
        onError: tokens.inkOnDark,
      ),
      extensions: const [tokens],
    );

    final iosTransition = base.pageTransitionsTheme.builders[TargetPlatform.iOS]!;
    return base.copyWith(
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: iosTransition,
          TargetPlatform.android: iosTransition,
          TargetPlatform.macOS: iosTransition,
          TargetPlatform.windows: const FadeUpwardsPageTransitionsBuilder(),
        },
      ),
      dividerTheme: DividerThemeData(
        color: tokens.hairline,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: tokens.charcoal,
          foregroundColor: tokens.inkOnDark,
          disabledBackgroundColor: tokens.pillMuted,
          disabledForegroundColor: tokens.inkMuted,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          minimumSize: const Size(0, 46),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: tokens.charcoal,
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      textTheme: base.textTheme.copyWith(
        headlineMedium: TextStyle(
          fontSize: 22,
          height: 1.25,
          fontWeight: FontWeight.w700,
          color: tokens.inkPrimary,
          letterSpacing: -0.3,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: tokens.inkPrimary,
          letterSpacing: -0.2,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: tokens.inkPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          height: 1.45,
          fontWeight: FontWeight.w500,
          color: tokens.inkPrimary,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          height: 1.55,
          fontWeight: FontWeight.w400,
          color: tokens.inkSecondary,
        ),
        labelSmall: TextStyle(
          fontSize: 11,
          height: 1.35,
          fontWeight: FontWeight.w400,
          color: tokens.inkMuted,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.pill,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 13,
        ),
        border: UnderlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: UnderlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(
            color: tokens.charcoal.withValues(alpha: 0.22),
            width: 1.2,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(
            color: tokens.coral.withValues(alpha: 0.65),
            width: 1.2,
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(
            color: tokens.coral,
            width: 1.2,
          ),
        ),
        labelStyle: TextStyle(
          color: tokens.inkMuted,
          fontSize: 13.5,
          fontWeight: FontWeight.w400,
        ),
        floatingLabelStyle: TextStyle(
          color: tokens.inkSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        hintStyle: TextStyle(
          color: tokens.inkMuted,
          fontSize: 14,
          fontWeight: FontWeight.w400,
        ),
        errorStyle: TextStyle(
          color: tokens.coral,
          fontSize: 11.5,
          height: 1.35,
        ),
      ),
    );
  }
}

/// Consistent iOS-style bouncy physics on touch platforms.
class BodyTraceScrollBehavior extends ScrollBehavior {
  const BodyTraceScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  }
}
