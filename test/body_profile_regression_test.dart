import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/models/profile_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/body/body_screen.dart';
import 'package:bodytrace_flutter/features/profile/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _ProfileController extends BodyTraceController {
  _ProfileController()
    : super(secureStore: MemoryKeyValueStore(), autoBootstrap: false);

  bool failSave = false;

  @override
  Future<void> saveProfile(UserProfile nextProfile) async {
    if (failSave) throw const ApiException(message: '保存暂时不可用');
    await super.saveProfile(nextProfile);
  }
}

Future<ProviderContainer> _show(
  WidgetTester tester,
  BodyTraceController controller,
  Widget screen,
) async {
  final container = ProviderContainer(
    overrides: [bodyTraceControllerProvider.overrideWith((ref) => controller)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: screen),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('切换服务端前可取消，确认后才清除会话和本机密钥', (tester) async {
    final store = MemoryKeyValueStore();
    final controller = BodyTraceController(
      secureStore: store,
      prefs: AppPreferences(null),
      stickerCache: StickerCacheStore.memory(),
      autoBootstrap: false,
    )..enterDemoMode();
    await store.write(StorageKeys.deepSeekConfig, 'saved-key');
    final container = await _show(tester, controller, const ProfileScreen());
    BodyTraceState state() => container.read(bodyTraceControllerProvider);
    final initialUrl = state().baseUrl;
    const newUrl = 'https://other.example';
    await tester.tap(find.text('档案与设置'));
    await tester.pumpAndSettle();

    Future<void> editUrl(String url) async {
      final setting = find.text('BodyTrace 服务端地址');
      await tester.ensureVisible(setting);
      await tester.tap(setting);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), url);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
    }

    await editUrl('$initialUrl/api');
    expect(state().baseUrl, '$initialUrl/api');
    expect(state().isAuthenticated, isTrue);
    await editUrl(newUrl);
    expect(find.textContaining('待核对餐照的本地原图'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(state().baseUrl, '$initialUrl/api');
    expect(state().isAuthenticated, isTrue);
    expect(await store.read(StorageKeys.deepSeekConfig), 'saved-key');

    await editUrl(newUrl);
    await tester.tap(find.text('确认切换'));
    await tester.pumpAndSettle();
    expect(state().baseUrl, newUrl);
    expect(state().isAuthenticated, isFalse);
    expect(await store.read(StorageKeys.deepSeekConfig), isNull);
  });

  for (final kind in [MeasurementKind.weight, MeasurementKind.bodyFat]) {
    testWidgets('${kind.label}空值不可保存，录入后支持编辑与删除撤销', (tester) async {
      final controller = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        stickerCache: StickerCacheStore.memory(),
        autoBootstrap: false,
      )..enterDemoMode();
      await controller.clearAllRecords();
      final container = await _show(
        tester,
        controller,
        BodyScreen(selectedKind: kind, onKindChanged: (_) {}),
      );
      List<MeasurementEntry> entries() => container
          .read(bodyTraceControllerProvider)
          .measurements!
          .entriesFor(kind);

      // 1. Open precision entry sheet when empty -> empty submit rejected.
      final entryBtn = find.text('精准录入');
      await tester.ensureVisible(entryBtn);
      await tester.tap(entryBtn);
      await tester.pumpAndSettle();
      final field = find.byType(TextField).first;
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      await tester.tap(find.text('保存记录'));
      await tester.pumpAndSettle();
      expect(entries(), isEmpty);

      // 2. Fill real measurement and save.
      await tester.enterText(field, '42.50');
      await tester.tap(find.text('保存记录'));
      await tester.pumpAndSettle();
      expect(entries().single.value, '42.50');
      expect(entries().single.version, 1);

      // 3. Edit today's record via 「修改今日」 -> updates in-place with version+1.
      final editBtn = find.text('修改今日');
      await tester.ensureVisible(editBtn);
      await tester.tap(editBtn);
      await tester.pumpAndSettle();
      final editField = find.byType(TextField).first;
      await tester.enterText(editField, '42.80');
      await tester.tap(find.text('保存修改'));
      await tester.pumpAndSettle();
      expect(entries().length, 1);
      expect(entries().single.value, '42.80');
      expect(entries().single.version, 2);

      // 4. Staged delete shows Undo capsule and restores cleanly on tap.
      final deleteBtn = find.byTooltip('删除这条记录');
      await tester.ensureVisible(deleteBtn);
      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();
      expect(entries(), isEmpty);
      expect(find.text('撤销'), findsOneWidget);
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(entries().single.value, '42.80');
    });
  }

  testWidgets('身体口袋切换指标、量程切换与目标体重调整联动', (tester) async {
    final controller = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      stickerCache: StickerCacheStore.memory(),
      autoBootstrap: false,
    )..enterDemoMode();
    var currentKind = MeasurementKind.weight;
    final container = await _show(
      tester,
      controller,
      StatefulBuilder(
        builder: (context, setState) => BodyScreen(
          selectedKind: currentKind,
          onKindChanged: (k) => setState(() => currentKind = k),
        ),
      ),
    );

    // All three metrics visible simultaneously in the multi-metric pocket.
    expect(find.text('体重'), findsOneWidget);
    expect(find.text('体脂率'), findsOneWidget);
    expect(find.text('血压'), findsOneWidget);
    expect(find.text('力量训练'), findsOneWidget);

    // Switch chart range to 7天 and back to 90天.
    await tester.tap(find.text('7天'));
    await tester.pumpAndSettle();
    expect(container.read(bodyTraceControllerProvider).measurementRange, '7');
    await tester.tap(find.text('90天'));
    await tester.pumpAndSettle();
    expect(container.read(bodyTraceControllerProvider).measurementRange, '90');

    // Tap target weight to open inline target weight sheet & update.
    await tester.tap(find.textContaining('目标 65.0 kg'));
    await tester.pumpAndSettle();
    final targetField = find.byType(TextField).first;
    await tester.enterText(targetField, '63.5');
    await tester.tap(find.text('保存目标'));
    await tester.pumpAndSettle();
    expect(
      container.read(bodyTraceControllerProvider).profile.targetWeightKg,
      63.5,
    );

    // Switch to BP via Bento Pocket card.
    await tester.tap(find.text('血压'));
    await tester.pumpAndSettle();
    expect(currentKind, MeasurementKind.bloodPressure);
    expect(find.text('记晨间血压'), findsOneWidget);
    expect(find.text('记夜间血压'), findsOneWidget);
  });

  testWidgets('空白血压不能保存，填写实测值后再记录', (tester) async {
    final controller = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      stickerCache: StickerCacheStore.memory(),
      autoBootstrap: false,
    )..enterDemoMode();
    await controller.clearAllRecords();
    final container = await _show(
      tester,
      controller,
      BodyScreen(
        selectedKind: MeasurementKind.bloodPressure,
        onKindChanged: (_) {},
      ),
    );
    final morning = find.text('记晨间血压');
    await tester.ensureVisible(morning);
    await tester.tap(morning);
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.at(0)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(fields.at(1)).controller!.text, isEmpty);
    final save = find.text('保存记录');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      container.read(bodyTraceControllerProvider).measurements!.entries,
      isEmpty,
    );
    await tester.enterText(fields.at(0), '118');
    await tester.enterText(fields.at(1), '76');
    await tester.tap(save);
    await tester.pumpAndSettle();
    final entry = container
        .read(bodyTraceControllerProvider)
        .measurements!
        .entries
        .single;
    expect(
      (entry.systolic, entry.diastolic, entry.period),
      (118, 76, BpPeriod.morning),
    );
  });

  testWidgets('资料校验和保存失败时保留输入，显式留空允许清除', (tester) async {
    final controller = _ProfileController()..enterDemoMode();
    final container = await _show(tester, controller, const ProfileScreen());
    UserProfile profile() =>
        container.read(bodyTraceControllerProvider).profile;
    final previous = profile();
    final edit = find.text('编辑');
    final save = find.text('保存资料');
    final fields = find.byType(TextFormField);
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    for (final (height, target) in [
      ('无效', 'NaN'),
      ('Infinity', '19.9'),
      ('49.9', '500.1'),
      ('280.1', '无效'),
    ]) {
      await tester.enterText(fields.at(0), height);
      await tester.enterText(fields.at(1), target);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('请输入 50–280 的数值'), findsOneWidget);
      expect(find.text('请输入 20–500 的数值'), findsOneWidget);
      expect(profile(), same(previous));
    }
    await tester.enterText(fields.at(0), '280');
    await tester.enterText(fields.at(1), '20');
    controller.failSave = true;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('保存暂时不可用'), findsOneWidget);
    expect(profile(), same(previous));
    controller.failSave = false;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(save, findsNothing);
    expect(profile().heightCm, 280);
    expect(profile().targetWeightKg, 20);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(0), ' ');
    await tester.enterText(fields.at(1), '');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(profile().heightCm, isNull);
    expect(profile().targetWeightKg, isNull);
  });
}
