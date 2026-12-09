import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/bodytrace_tokens.dart';

/// Base screen canvas with the signature v2 top pastel ambient wash fading
/// smoothly into the paper canvas background (warm milk-white in light mode,
/// deep charcoal paper in dark mode).
class AmbientScaffold extends StatelessWidget {
  const AmbientScaffold({
    super.key,
    required this.wash,
    required this.body,
    this.bottomOverlay,
    this.safeBottom = true,
  });

  final AmbientWash wash;
  final Widget body;
  final Widget? bottomOverlay;
  final bool safeBottom;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final overlayStyle = tokens.isDark
        ? SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: tokens.canvas,
            systemNavigationBarIconBrightness: Brightness.light,
          )
        : SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: tokens.canvas,
            systemNavigationBarIconBrightness: Brightness.dark,
          );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        backgroundColor: tokens.canvas,
        extendBody: bottomOverlay != null,
        bottomNavigationBar: bottomOverlay == null
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [bottomOverlay!],
              ),
        body: Stack(
          children: [
            Positioned.fill(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  gradient: tokens.ambientGradient(wash),
                ),
              ),
            ),
            SafeArea(
              bottom: safeBottom,
              child: body,
            ),
          ],
        ),
      ),
    );
  }
}

/// Borderless floating card (`24pt` radius + diffused warm shadow).
class AiryCard extends StatelessWidget {
  const AiryCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = BodyTraceTokens.cardRadius,
    this.gradient,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Gradient? gradient;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final content = Padding(padding: padding, child: child);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: gradient == null ? tokens.card : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: tokens.cardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? content
            : InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(radius),
                child: content,
              ),
      ),
    );
  }
}
