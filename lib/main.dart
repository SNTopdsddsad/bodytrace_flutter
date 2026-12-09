import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/network/secure_store.dart';
import 'core/notifications/supplement_reminder_provider.dart';
import 'core/state/app_state.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/bodytrace_tokens.dart';
import 'core/widgets/ambient_scaffold.dart';
import 'core/widgets/sticker_hero.dart';
import 'features/auth/login_screen.dart';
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

class BodyTraceApp extends ConsumerWidget {
  const BodyTraceApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(
      bodyTraceControllerProvider.select((state) => state.mode),
    );
    final themeMode = ref.watch(
      bodyTraceControllerProvider.select((state) => state.themeMode),
    );
    // Keep supplement reminder lifecycle observer alive across session changes.
    ref.watch(supplementReminderControllerProvider.select((s) => s.scopeId));

    return MaterialApp(
      // Drop pushed details and open forms when their account leaves the app.
      key: ValueKey(mode),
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
      home: switch (mode) {
        AppSessionMode.booting => const _BootSplash(),
        AppSessionMode.signedOut => const LoginScreen(),
        AppSessionMode.demo || AppSessionMode.live => const AppShell(),
      },
    );
  }
}

class _BootSplash extends StatelessWidget {
  const _BootSplash();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AmbientScaffold(
      wash: AmbientWash.green,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const StickerHero(
              assetPath: StickerAssets.bun,
              size: 96,
              showSparkles: false,
            ),
            const SizedBox(height: 14),
            Text(
              'BodyTrace',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: tokens.inkPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
