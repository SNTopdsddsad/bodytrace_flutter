import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/widgets/ambient_scaffold.dart';
import 'package:bodytrace_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('AiryCard hosts ListTile and SwitchListTile without assertion', (
    tester,
  ) async {
    var tapped = false;
    var enabled = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AiryCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    title: const Text('示例食物'),
                    onTap: () => setState(() => tapped = true),
                  ),
                  SwitchListTile(
                    title: const Text('同时存入我的食物库'),
                    value: enabled,
                    onChanged: (v) => setState(() => enabled = v),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('示例食物'));
    await tester.tap(find.text('同时存入我的食物库'));
    await tester.pumpAndSettle();

    expect(tapped, isTrue);
    expect(enabled, isTrue);
    expect(tester.takeException(), isNull);
  });

  test('syncTodayIfChanged advances selectedDate only when viewing prior today', () async {
    final controller = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      stickerCache: StickerCacheStore.memory(),
      autoBootstrap: false,
    );
    addTearDown(controller.dispose);

    controller.enterDemoMode();
    final initialToday = controller.state.today;
    final tomorrow = BizDate.shift(initialToday, 1);

    await controller.syncTodayIfChanged(nowToday: tomorrow);
    expect(controller.state.today, tomorrow);
    expect(controller.state.selectedDate, tomorrow);
    expect(controller.state.summary?.date, tomorrow);

    // Viewing an older date keeps selectedDate intact while updating today.
    final earlier = BizDate.shift(tomorrow, -2);
    await controller.selectDate(earlier);
    final dayAfter = BizDate.shift(tomorrow, 1);
    await controller.syncTodayIfChanged(nowToday: dayAfter);
    expect(controller.state.today, dayAfter);
    expect(controller.state.selectedDate, earlier);
  });

  testWidgets('tapping blank area unfocuses active text field', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      StorageKeys.onboardingSeen: '1',
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyTraceControllerProvider.overrideWith(
            (_) => BodyTraceController(
              secureStore: MemoryKeyValueStore(),
              stickerCache: StickerCacheStore.memory(),
            ),
          ),
        ],
        child: const BodyTraceApp(),
      ),
    );
    await tester.pumpAndSettle();

    final phoneField = find.byType(TextField).first;
    await tester.tap(phoneField);
    await tester.pump();
    final phoneFocus = tester
        .widget<EditableText>(find.byType(EditableText).first)
        .focusNode;
    expect(phoneFocus.hasFocus, isTrue);

    // Tap non-interactive header text above the card to dismiss keyboard.
    await tester.tap(find.text('BodyTrace'));
    await tester.pump();
    expect(phoneFocus.hasFocus, isFalse);
  });
}
