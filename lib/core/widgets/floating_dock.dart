import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/bodytrace_tokens.dart';

enum AppTab {
  journal('食光'),
  supplements('补剂'),
  body('身体'),
  profile('我的');

  const AppTab(this.label);
  final String label;
}

/// Floating frosted pill dock matching `v2 / Floating Dock` in `docs/design.md`.
class FloatingDock extends StatelessWidget {
  const FloatingDock({
    super.key,
    required this.currentTab,
    required this.onTabSelected,
    required this.onCapturePressed,
  });

  final AppTab currentTab;
  final ValueChanged<AppTab> onTabSelected;
  final VoidCallback onCapturePressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 18, 20, bottomInset > 0 ? bottomInset + 6 : 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.45, 1.0],
          colors: [
            tokens.canvas.withValues(alpha: 0),
            tokens.canvas.withValues(alpha: 0.92),
            tokens.canvas,
          ],
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            height: 58,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              boxShadow: BodyTraceTokens.floatingDockShadow,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  color: tokens.card.withValues(alpha: 0.90),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: _DockTabButton(
                          tab: AppTab.journal,
                          active: currentTab == AppTab.journal,
                          onTap: () => _select(AppTab.journal),
                        ),
                      ),
                      Expanded(
                        child: _DockTabButton(
                          tab: AppTab.supplements,
                          active: currentTab == AppTab.supplements,
                          onTap: () => _select(AppTab.supplements),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Semantics(
                          button: true,
                          label: '拍记或补记一餐',
                          child: InkWell(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              onCapturePressed();
                            },
                            customBorder: const CircleBorder(),
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: tokens.charcoal,
                                shape: BoxShape.circle,
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x331E1D1B),
                                    blurRadius: 12,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.add_rounded,
                                color: tokens.inkOnDark,
                                size: 24,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: _DockTabButton(
                          tab: AppTab.body,
                          active: currentTab == AppTab.body,
                          onTap: () => _select(AppTab.body),
                        ),
                      ),
                      Expanded(
                        child: _DockTabButton(
                          tab: AppTab.profile,
                          active: currentTab == AppTab.profile,
                          onTap: () => _select(AppTab.profile),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _select(AppTab tab) {
    if (tab != currentTab) {
      HapticFeedback.selectionClick();
      onTabSelected(tab);
    }
  }
}

class _DockTabButton extends StatelessWidget {
  const _DockTabButton({
    required this.tab,
    required this.active,
    required this.onTap,
  });

  final AppTab tab;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 46,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              tab.label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                color: active ? tokens.inkPrimary : tokens.inkMuted,
              ),
            ),
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: active ? 4 : 0,
              height: active ? 4 : 0,
              decoration: BoxDecoration(
                color: tokens.charcoal,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
