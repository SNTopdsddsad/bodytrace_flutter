import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/meal_gallery.dart';
import 'package:bodytrace_flutter/core/media/meal_photo_preparer.dart';
import 'package:bodytrace_flutter/core/media/meal_photo_source_io.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/capture/meal_photo_camera.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SystemPicker extends ImagePicker {
  final opened = Completer<void>();
  final selection = Completer<List<XFile>>();
  List<XFile> lost = [];

  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) {
    opened.complete();
    return selection.future;
  }

  @override
  Future<LostDataResponse> retrieveLostData() async {
    final files = lost;
    lost = [];
    return LostDataResponse(files: files);
  }
}

class _JpegPreparer extends MealPhotoPreparer {
  @override
  Future<Uint8List> prepare(Uint8List source) async => source;
}

class _RecoveredGallery extends MealGallery {
  _RecoveredGallery(this.batch);
  final RecoveredMealGallery batch;
  @override
  Future<RecoveredMealGallery?> recover(String owner, String today) async =>
      batch;
}

BodyTraceController _demo() => BodyTraceController(
  secureStore: MemoryKeyValueStore(),
  stickerCache: StickerCacheStore.memory(),
  autoBootstrap: false,
)..enterDemoMode();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final sameAccount in [true, false]) {
    test('系统回收选图后按原日期、餐次和账号恢复一次，账号一致 $sameAccount', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = _demo();
      addTearDown(controller.dispose);
      final today = BizDate.today();
      final date = BizDate.shift(today, -2);
      await controller.selectDate(date);
      final slot = controller.capturePhotoSlot(MealType.snack);
      final picker = _SystemPicker();
      final pending = MealGallery(picker: picker, android: true).pick(slot);
      await picker.opened.future;
      picker.lost = [XFile('one.jpg'), XFile('two.jpg')];
      final restarted = MealGallery(picker: picker, android: true);
      final account = sameAccount ? slot.owner : 'different-server-and-user';
      final batch = await restarted.recover(account, today);
      if (sameAccount) {
        expect(batch!.date, date);
        expect(batch.mealType, MealType.snack);
        expect(batch.takeFiles().map((f) => f.path), ['one.jpg', 'two.jpg']);
        expect(batch.takeFiles(), isEmpty);
      } else {
        expect(batch, isNull);
      }
      expect(await restarted.recover(slot.owner, today), isNull);
      picker.selection.complete([]);
      await pending;
    });
  }

  test('仅删除系统插件在应用临时目录生成的副本，保留相册原件和待传文件', () async {
    final sandbox = await Directory.systemTemp.createTemp('bodytrace-picker-');
    addTearDown(() => sandbox.delete(recursive: true));
    final cache = await Directory('${sandbox.path}/cache').create();
    const uuid = '70fea86c-0d15-45e2-a0c0-02bc326d0792';
    Future<File> sample(String relative) async {
      final file = File('${sandbox.path}/$relative');
      await file.create(recursive: true);
      return file;
    }

    final gallery = await sample('cache/$uuid/lunch.png');
    final camera = await sample('cache/CAP659170.jpg');
    final appleGallery = await sample('cache/image_picker_abc.jpg');
    final appleCamera = await sample('cache/camera/pictures/CAP_$uuid.jpg');
    final original = await sample('DCIM/lunch.png');
    final pending = await sample('cache/pending_uploads/me/$uuid.jpg');
    final other = await sample('cache/other.png');
    final all = [
      gallery,
      camera,
      appleGallery,
      appleCamera,
      original,
      pending,
      other,
    ].map((f) => XFile(f.path)).toList();
    await removePickerCopies(cache, all, android: true);
    expect(await gallery.exists(), isFalse);
    expect(await gallery.parent.exists(), isFalse);
    expect(await camera.exists(), isFalse);
    expect(await appleCamera.exists(), isTrue);
    await removePickerCopies(cache, all, android: false);
    expect(await appleGallery.exists(), isFalse);
    expect(await appleCamera.exists(), isFalse);
    for (final file in [original, pending, other]) {
      expect(await file.exists(), isTrue);
    }
  });

  testWidgets('恢复的真实选图在原餐次进入预览，等待手动确认', (tester) async {
    final controller = _demo();
    final date = BizDate.shift(BizDate.today(), -2);
    await controller.selectDate(date);
    final bytes = Uint8List.sublistView(
      await rootBundle.load('assets/demo_photos/coffee.jpg'),
    );
    final recovered = RecoveredMealGallery(date, MealType.snack, [
      XFile.fromData(bytes),
    ]);
    final container = ProviderContainer(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => controller)],
    );
    addTearDown(container.dispose);
    var saved = false;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: MealPhotoCamera(
              mealType: MealType.snack,
              recoveredGallery: recovered,
              preparer: _JpegPreparer(),
              pickGallery: () => throw StateError('恢复时不应再次打开相册'),
              onMealChanged: (_) {},
              onFinished: (_, _) => saved = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已选择 1 张 · $date 加餐'), findsOneWidget);
    expect(saved, isFalse);
    expect(container.read(bodyTraceControllerProvider).demoPhotoBytes, isEmpty);
    expect(recovered.count, 0);
    final submit = find.text('贴进加餐');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(saved, isTrue);
    expect(
      container.read(bodyTraceControllerProvider).demoPhotoBytes.length,
      1,
    );
  });

  testWidgets('首页等待用户确认再切回历史餐次，坏图回到可选图状态', (tester) async {
    final controller = _demo();
    final today = BizDate.today();
    final date = BizDate.shift(today, -3);
    final batch = RecoveredMealGallery(date, MealType.snack, [
      XFile.fromData(Uint8List(0)),
    ]);
    final container = ProviderContainer(
      overrides: [
        bodyTraceControllerProvider.overrideWith((_) => controller),
        mealGalleryProvider.overrideWithValue(_RecoveredGallery(batch)),
      ],
    );
    addTearDown(container.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: const AppShell()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已找回 1 张选图 · $date 加餐'), findsOneWidget);
    expect(container.read(bodyTraceControllerProvider).selectedDate, today);
    await tester.tap(find.text('继续预览'));
    await tester.pumpAndSettle();
    expect(container.read(bodyTraceControllerProvider).selectedDate, date);
    expect(find.text('照片为空，请重新选图。'), findsOneWidget);
    expect(find.byTooltip('相册'), findsOneWidget);
    expect(container.read(bodyTraceControllerProvider).demoPhotoBytes, isEmpty);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('继续预览'), findsNothing);
  });
}
