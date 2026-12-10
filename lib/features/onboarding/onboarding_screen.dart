import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import 'widgets/onboarding_calendar_stage.dart';
import 'widgets/onboarding_card_fan_stage.dart';
import 'widgets/onboarding_gravity_box_stage.dart';
import 'widgets/onboarding_sticker_burst_stage.dart';

/// BodyTrace 首次进入四页互动式贴纸引导页（同时支持从登录页与设置页重看）。
///
/// 借鉴经典贴纸手账引导节奏：第 1 页斜拼贴纸卡片、第 2 页交互月历与模式开关、
/// 第 3 页重力掉落堆叠盒、第 4 页贴纸爆发定格，并融入 BodyTrace 饮食/补剂/身体/饭搭子特色。
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.isReplay = false});

  /// 是否从登录页或设置页重看引导；为 `true` 时顶部展示「关闭」且完成返回原页面。
  final bool isReplay;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _pageCount = 4;

  final PageController _pageController = PageController();
  int _page = 0;

  static const List<_OnboardingPageCopy> _pages = [
    _OnboardingPageCopy(
      wash: AmbientWash.green,
      title: '把每一天贴进生活口袋',
      subtitle: '早餐、午餐、晚餐、补剂、身体……',
    ),
    _OnboardingPageCopy(
      wash: AmbientWash.yellow,
      title: '食光贴纸月历',
      subtitle: '这个月吃了什么、练了什么，一眼看完',
    ),
    _OnboardingPageCopy(
      wash: AmbientWash.peach,
      title: '有趣的日常堆叠',
      subtitle: '每一餐、每次打卡落下来，堆成你的生活轨迹',
    ),
    _OnboardingPageCopy(
      wash: AmbientWash.lavender,
      title: '一拍即贴，轻盈记录',
      subtitle: 'AI 估算营养、追踪身体变化，还能拉上饭搭子一起打卡',
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _finishOnboarding() async {
    HapticFeedback.lightImpact();
    if (widget.isReplay) {
      if (mounted) Navigator.of(context).maybePop();
      return;
    }
    await ref.read(bodyTraceControllerProvider.notifier).completeOnboarding();
  }

  Future<void> _enterDemoFromOnboarding() async {
    HapticFeedback.lightImpact();
    final notifier = ref.read(bodyTraceControllerProvider.notifier);
    await notifier.completeOnboarding();
    notifier.enterDemoMode();
  }

  void _handlePrimaryPressed() {
    if (_page < _pageCount - 1) {
      // 翻页触觉反馈统一由 onPageChanged 触发，避免点击「继续」重复震动。
      _pageController.nextPage(
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    unawaited(_finishOnboarding());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final current = _pages[_page];
    final isLastPage = _page == _pageCount - 1;

    return AmbientScaffold(
      wash: current.wash,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            children: [
              // 顶部轻操作栏：首次引导前 3 页提供「跳过」，重看模式提供「关闭」。
              SizedBox(
                height: 44,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (widget.isReplay)
                        TextButton(
                          key: const Key('onboarding-replay-close-button'),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            Navigator.of(context).maybePop();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: tokens.inkSecondary,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: const Text(
                            '关闭',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        )
                      else if (!isLastPage)
                        TextButton(
                          key: const Key('onboarding-skip-button'),
                          onPressed: () => unawaited(_finishOnboarding()),
                          style: TextButton.styleFrom(
                            foregroundColor: tokens.inkSecondary,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: const Text(
                            '跳过',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  key: const Key('onboarding-page-view'),
                  controller: _pageController,
                  itemCount: _pageCount,
                  onPageChanged: (index) {
                    if (index != _page) {
                      HapticFeedback.selectionClick();
                    }
                    setState(() => _page = index);
                  },
                  itemBuilder: (context, index) {
                    final spec = _pages[index];
                    final isActive = _page == index;
                    final stage = switch (index) {
                      0 => OnboardingCardFanStage(isActive: isActive),
                      1 => OnboardingCalendarStage(isActive: isActive),
                      2 => OnboardingGravityBoxStage(isActive: isActive),
                      _ => OnboardingStickerBurstStage(isActive: isActive),
                    };
                    return _OnboardingPageContent(
                      stage: stage,
                      title: spec.title,
                      subtitle: spec.subtitle,
                    );
                  },
                ),
              ),
              // 底部固定指示器、主按钮与演示模式快捷入口（高度稳定不跳动）。
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < _pageCount; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: _page == i ? 18 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: _page == i
                                  ? tokens.charcoal
                                  : tokens.inkMuted.withValues(alpha: 0.32),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton(
                        key: const Key('onboarding-primary-button'),
                        onPressed: _handlePrimaryPressed,
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.charcoal,
                          foregroundColor: tokens.inkOnDark,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: Text(
                          isLastPage
                              ? (widget.isReplay ? '回到手账' : '开始记录')
                              : '继续',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 42,
                      child: AnimatedOpacity(
                        opacity: (!widget.isReplay && isLastPage) ? 1 : 0,
                        duration: const Duration(milliseconds: 220),
                        child: IgnorePointer(
                          ignoring: widget.isReplay || !isLastPage,
                          child: Center(
                            child: TextButton.icon(
                              key: const Key('onboarding-demo-button'),
                              onPressed: () =>
                                  unawaited(_enterDemoFromOnboarding()),
                              style: TextButton.styleFrom(
                                foregroundColor: tokens.inkSecondary,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 6,
                                ),
                              ),
                              icon: const Icon(
                                Icons.auto_awesome_rounded,
                                size: 15,
                              ),
                              label: const Text(
                                '先用贴纸演示数据逛逛',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardingPageCopy {
  const _OnboardingPageCopy({
    required this.wash,
    required this.title,
    required this.subtitle,
  });

  final AmbientWash wash;
  final String title;
  final String subtitle;
}

class _OnboardingPageContent extends StatelessWidget {
  const _OnboardingPageContent({
    required this.stage,
    required this.title,
    required this.subtitle,
  });

  final Widget stage;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 预留底部标题区约 100pt，确保小屏（如 375x667）舞台自动等比收敛零溢出。
        final availableStageHeight = (constraints.maxHeight - 108).clamp(
          160.0,
          360.0,
        );
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: availableStageHeight),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: stage,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: tokens.inkSecondary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
