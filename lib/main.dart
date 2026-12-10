import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/buddy/buddy_provider.dart';
import 'core/network/secure_store.dart';
import 'core/notifications/supplement_reminder_provider.dart';
import 'core/state/app_state.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets_bridge/widget_sync_provider.dart';
import 'features/auth/login_screen.dart';
import 'features/onboarding/boot_splash_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/shell/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
  final prefs = await AppPreferences.create();
  runApp(
    ProviderScope(
      overrides: [appPreferencesProvider.overrideWithValue(prefs)],
      child: const BodyTraceApp(),
    ),
  );
}

enum _RootStage { booting, onboarding, login, shell }

/// BodyTrace 应用根组件，统一挂载主题、会话模式切换以及本地通知与桌面小组件生命周期观察者。
class BodyTraceApp extends ConsumerWidget {
  const BodyTraceApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stage = ref.watch(
      bodyTraceControllerProvider.select(
        (state) => switch (state.mode) {
          AppSessionMode.booting => _RootStage.booting,
          AppSessionMode.demo || AppSessionMode.live => _RootStage.shell,
          AppSessionMode.signedOut =>
            (!state.onboardingCompleted &&
                    !state.hasSavedSession &&
                    state.errorMessage == null)
                ? _RootStage.onboarding
                : _RootStage.login,
        },
      ),
    );
    final themeMode = ref.watch(
      bodyTraceControllerProvider.select((state) => state.themeMode),
    );
    // 跨会话保活本地补剂提醒、WidgetKit 桌面小组件与饭搭子推送同步观察者（仅订阅稳定作用域键，零多余重绘）。
    ref.watch(supplementReminderControllerProvider.select((s) => s.scopeId));
    ref.watch(widgetSyncControllerProvider.select((s) => s.scopeKey));
    ref.watch(buddyControllerProvider.select((s) => s.scopeKey));

    // 仅在登录态与未登录态间重建路由栈，让启动过渡屏 -> 引导页 -> 登录页保留顺滑淡入过渡。
    final navBoundaryKey = ValueKey(
      stage == _RootStage.shell ? 'authenticated-shell' : 'pre-auth-flow',
    );

    return MaterialApp(
      // Drop pushed details and open forms when their account leaves the app.
      key: navBoundaryKey,
      title: 'BodyTrace',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      scrollBehavior: const BodyTraceScrollBehavior(),
      builder: (context, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child ?? const SizedBox.shrink(),
      ),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 340),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: switch (stage) {
          _RootStage.booting => const BootSplashScreen(
            key: ValueKey('root-booting'),
          ),
          _RootStage.onboarding => const OnboardingScreen(
            key: ValueKey('root-onboarding'),
          ),
          _RootStage.login => const LoginScreen(key: ValueKey('root-login')),
          _RootStage.shell => const AppShell(key: ValueKey('root-shell')),
        },
      ),
    );
  }
}
