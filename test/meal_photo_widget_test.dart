import 'dart:async';
import 'dart:typed_data';

import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/meal_photo_preparer.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/auth_models.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/capture/meal_photo_camera.dart';
import 'package:bodytrace_flutter/features/journal/meal_photo_card.dart';
import 'package:bodytrace_flutter/features/journal/meal_photo_image.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ProviderContainer> _open(
  WidgetTester tester,
  BodyTraceController controller, {
  Widget home = const AppShell(),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [bodyTraceControllerProvider.overrideWith((_) => controller)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: AppTheme.light(), home: home),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

class _PhotoApi extends BodyTraceApiClient {
  _PhotoApi() : super(baseUrl: 'https://example.test');
  final methods = <String>[];
  bool online = false;
  @override
  Future<Response<dynamic>> photoRequest(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    required Duration timeout,
  }) async {
    methods.add(method);
    if (!online) {
      throw const ApiException(message: '核对服务暂时不可用', statusCode: 502);
    }
    return Response(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {'photo': null},
    );
  }
}

class _SamplePreparer extends MealPhotoPreparer {
  int count = 0;
  @override
  Future<Uint8List> prepare(Uint8List bytes) async {
    count++;
    return bytes;
  }
}

class _LiveController extends BodyTraceController {
  _LiveController(_PhotoApi api)
    : super(
        secureStore: MemoryKeyValueStore(),
        autoBootstrap: false,
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
      ) {
    state = state.copyWith(
      mode: AppSessionMode.live,
      user: const AuthUser(id: 'me', name: '测试'),
    );
    setCount(0);
  }
  void setCount(int count) {
    state = state.copyWith(
      summary: DailySummary.fromJson({
        'date': state.selectedDate,
        'byMeal': [
          {
            'mealType': 'lunch',
            'photos': [
              for (int i = 0; i < count; i++)
                {
                  'id': 'p$i',
                  'date': state.selectedDate,
                  'mealType': 'lunch',
                  'url': 'https://example.test/p$i',
                  'thumbUrl': 'https://example.test/p$i',
                },
            ],
          },
        ],
      }),
    );
  }

  MealGroup seedLocalOriginal(Uint8List jpeg) {
    setCount(1);
    state = state.copyWith(demoPhotoBytes: {'p0': jpeg});
    return state.summary!.byMeal.single;
  }
}

class _PermissionCamera extends CameraPlatform {
  final requests = <Completer<int>>[];

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'back',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 0,
    ),
  ];

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();

  @override
  Future<int> createCameraWithSettings(
    CameraDescription camera,
    MediaSettings? settings,
  ) {
    final request = Completer<int>();
    requests.add(request);
    return request.future;
  }

  @override
  Future<void> dispose(int cameraId) async {}
}

void main() {
  for (final resumeFirst in [true, false]) {
    testWidgets('权限拒绝在恢复前后均只请求一次（先恢复：$resumeFirst）', (tester) async {
      final camera = _PermissionCamera();
      final previous = CameraPlatform.instance;
      CameraPlatform.instance = camera;
      addTearDown(() => CameraPlatform.instance = previous);
      final lifecycle = tester.binding.handleAppLifecycleStateChanged;
      lifecycle(AppLifecycleState.resumed);
      await _open(
        tester,
        _LiveController(_PhotoApi()),
        home: Scaffold(
          body: MealPhotoCamera(
            mealType: MealType.lunch,
            onMealChanged: (_) {},
            onFinished: (_, _) {},
          ),
        ),
      );
      lifecycle(AppLifecycleState.inactive);
      if (resumeFirst) lifecycle(AppLifecycleState.resumed);
      camera.requests.single.completeError(
        CameraException('CameraAccessDenied', null),
      );
      await tester.pump();
      if (!resumeFirst) lifecycle(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(camera.requests, hasLength(1));
      expect(find.textContaining('未获得相机权限'), findsOneWidget);

      lifecycle(AppLifecycleState.paused);
      lifecycle(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(camera.requests, hasLength(2));
      camera.requests.last.completeError(
        CameraException('CameraAccessDenied', null),
      );
      await tester.pumpAndSettle();
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('已有食物但尚无餐照时，可从原餐次直接补拍第一张', (tester) async {
    final controller = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      stickerCache: StickerCacheStore.memory(),
      autoBootstrap: false,
    )..enterDemoMode();
    final container = await _open(tester, controller);
    final capture = find.byWidgetPredicate(
      (w) => w is MealPhotoCapturePill && w.group.mealType == MealType.breakfast,
    );
    expect(
      find.descendant(of: capture, matching: find.text('拍餐照')),
      findsOneWidget,
    );
    await _tap(tester, capture);
    final date = container.read(bodyTraceControllerProvider).selectedDate;
    expect(find.text('$date · 早餐 · 已拍 0 / 6 张'), findsOneWidget);
  });

  testWidgets('查看器重建贴纸后，返回日记即可看到新的缩略图', (tester) async {
    final controller = _LiveController(_PhotoApi())..enterDemoMode();
    final jpeg = Uint8List.sublistView(
      await rootBundle.load('assets/demo_photos/coffee.jpg'),
    );
    final png = Uint8List.sublistView(
      await rootBundle.load('assets/demo_photos/coffee_sticker.png'),
    );
    final group = controller.seedLocalOriginal(jpeg);
    const channel = MethodChannel('com.bodytrace/sticker_cutout');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'isSupported'
          ? {'supported': true}
          : {'status': 'ok', 'pngBytes': png},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _open(
      tester,
      controller,
      home: Scaffold(
        body: MealPhotoCard(date: group.photos.first.date, group: group),
      ),
    );
    expect(
      tester.widget<MealPhotoImage>(find.byType(MealPhotoImage)).sticker,
      isNull,
    );
    await _tap(tester, find.byKey(const ValueKey('p0')));
    await _tap(tester, find.text('查看贴纸'));
    await _tap(tester, find.byTooltip('返回'));
    expect(
      tester.widget<MealPhotoImage>(find.byType(MealPhotoImage)).sticker,
      png,
    );
  });

  testWidgets('四张已有餐照时，四张相册选择只处理两张，一次确认后不重复提交', (tester) async {
    final controller = _LiveController(_PhotoApi())
      ..enterDemoMode()
      ..setCount(4);
    final jpeg = Uint8List.sublistView(
      await rootBundle.load('assets/demo_photos/coffee.jpg'),
    );
    final preparer = _SamplePreparer();
    final results = <MealPhotoBatchResult>[];
    final container = await _open(
      tester,
      controller,
      home: Scaffold(
        body: MealPhotoCamera(
          mealType: MealType.lunch,
          onMealChanged: (_) {},
          onFinished: (_, result) => results.add(result),
          pickGallery: () async => [
            for (var i = 0; i < 4; i++)
              XFile.fromData(jpeg, name: 'coffee-$i.jpg'),
          ],
          preparer: preparer,
        ),
      ),
    );
    await _tap(tester, find.byTooltip('相册'));
    await _tap(tester, find.text('从设备相册选择'));
    expect(preparer.count, 2);
    expect(find.text('这一餐还可以添加 2 张照片'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    await _tap(tester, find.byTooltip('下一张'));
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.text('贴进午餐'));
    await tester.tap(find.text('贴进午餐'));
    await tester.pumpAndSettle();
    final state = container.read(bodyTraceControllerProvider);
    expect(results.single.saved, 2);
    expect(state.demoPhotoBytes.keys.toSet().length, 2);
    expect(state.remainingPhotoCapacity(state.selectedDate, MealType.lunch), 0);
    expect(find.textContaining('已满 6/6 张'), findsOneWidget);
  });

  testWidgets('跨日恢复后可以把预览中的餐照贴回原日期', (tester) async {
    final controller = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      stickerCache: StickerCacheStore.memory(),
      autoBootstrap: false,
    )..enterDemoMode();
    final yesterday = BizDate.shift(BizDate.today(), -1);
    await controller.syncTodayIfChanged(nowToday: yesterday);
    final container = await _open(tester, controller);
    await _tap(tester, find.byIcon(Icons.add_rounded).last);
    await _tap(tester, find.widgetWithText(ChoiceChip, '午餐'));
    await _tap(tester, find.byTooltip('拍照'));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(container.read(bodyTraceControllerProvider).today, BizDate.today());
    expect(find.text('已选择 1 张 · $yesterday 午餐'), findsOneWidget);
    await _tap(tester, find.text('贴进午餐'));
    final summary = container.read(bodyTraceControllerProvider).summary!;
    final lunch = summary.byMeal.singleWhere((g) => g.mealType == MealType.lunch);
    expect(lunch.photos.single.date, yesterday);
  });

  testWidgets('历史日记模拟拍照、重拍、相册确认、顺手记营养、查看与删除', (tester) async {
    final controller = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      autoBootstrap: false,
      stickerCache: StickerCacheStore.memory(),
    )..enterDemoMode();
    final date = BizDate.shift(BizDate.today(), -4);
    await controller.selectDate(date);
    final container = await _open(tester, controller);
    BodyTraceState state() => container.read(bodyTraceControllerProvider);
    await _tap(tester, find.byIcon(Icons.add_rounded).last);
    await _tap(tester, find.widgetWithText(ChoiceChip, '午餐'));
    expect(find.text('$date · 午餐 · 已拍 0 / 6 张'), findsOneWidget);

    await _tap(tester, find.byTooltip('拍照'));
    expect(find.text('已选择 1 张 · $date 午餐'), findsOneWidget);
    await _tap(tester, find.text('重拍'));
    expect(state().demoPhotoBytes, isEmpty);
    await _tap(tester, find.byTooltip('相册'));
    await _tap(tester, find.text('选用咖啡示例'));
    await _tap(tester, find.text('原图餐照'));
    expect(find.text('贴纸效果'), findsOneWidget);
    await _tap(tester, find.text('贴进午餐'));
    expect(
      state().summary!.byMeal
          .where((g) => g.mealType == MealType.lunch)
          .single
          .photos
          .single
          .date,
      date,
    );
    expect(state().summary!.allEntries, isEmpty);
    expect(state().demoPhotoBytes.length, 1);
    await _tap(tester, find.text('顺手记营养'));
    expect(find.text('发送估算'), findsOneWidget);
    expect(find.text('${BizDate.displayMonthDay(date)} · 午餐'), findsOneWidget);
    await _tap(tester, find.byTooltip('关闭'));
    final thumb = find.byKey(ValueKey(state().demoPhotoBytes.keys.single));
    await Scrollable.ensureVisible(tester.element(thumb), alignment: 0.45);
    await tester.pumpAndSettle();
    await tester.tap(thumb);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await _tap(tester, find.text('查看贴纸'));
    expect(find.text('查看原图'), findsOneWidget);
    await _tap(tester, find.byTooltip('删除餐照'));
    expect(find.text('删除照片不影响已记录的食物营养。'), findsOneWidget);
    await _tap(tester, find.text('取消'));
    expect(state().demoPhotoBytes.length, 1);
    await _tap(tester, find.byTooltip('删除餐照'));
    await _tap(tester, find.text('删除'));
    expect(state().demoPhotoBytes, isEmpty);
    expect(state().remainingPhotoCapacity(date, MealType.lunch), 6);
    expect(tester.takeException(), isNull);
  });

  testWidgets('查看器可以在原图和贴纸模式横滑同餐次照片，并双指放大原图', (tester) async {
    final controller = _LiveController(_PhotoApi())..setCount(2);
    await _open(tester, controller);
    final thumb = find.byKey(const ValueKey('p0'));
    await Scrollable.ensureVisible(tester.element(thumb), alignment: 0.45);
    await _tap(tester, thumb);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await _tap(tester, find.text('查看贴纸'));
    await tester.fling(find.byType(PageView), const Offset(300, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);

    await _tap(tester, find.text('查看原图'));
    final viewer = find.byType(InteractiveViewer).hitTestable();
    final photo = find.descendant(
      of: viewer,
      matching: find.byKey(const ValueKey('p0')),
    );
    double photoScale() => tester
        .renderObject(photo)
        .getTransformTo(tester.renderObject(viewer))
        .getMaxScaleOnAxis();
    expect(photoScale(), closeTo(1, 0.001));

    final center = tester.getCenter(viewer);
    final upper = await tester.startGesture(
      center - const Offset(0, 30),
      pointer: 1,
    );
    final lower = await tester.startGesture(
      center + const Offset(0, 30),
      pointer: 2,
    );
    for (final distance in [55.0, 85.0]) {
      await upper.moveTo(center - Offset(0, distance));
      await lower.moveTo(center + Offset(0, distance));
      await tester.pump();
    }
    await upper.up();
    await lower.up();
    await tester.pumpAndSettle();
    expect(photoScale(), greaterThan(1));
    expect(find.text('1 / 2'), findsOneWidget);
  });

  testWidgets('连续补拍和打开查看器时，旧的顺手记营养提示会收起', (tester) async {
    final controller = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      stickerCache: StickerCacheStore.memory(),
      autoBootstrap: false,
    )..enterDemoMode();
    final container = await _open(tester, controller);
    final open = find.byWidgetPredicate(
      (w) => w is MealPhotoCapturePill && w.group.mealType == MealType.breakfast,
    );
    for (var count = 1; count <= 2; count++) {
      await _tap(tester, open);
      expect(find.text('顺手记营养'), findsNothing);
      await _tap(tester, find.byTooltip('拍照'));
      await _tap(tester, find.text('贴进早餐'));
      expect(find.text('顺手记营养'), findsOneWidget);
      expect(
        container.read(bodyTraceControllerProvider).demoPhotoBytes.length,
        count,
      );
    }
    final photoId = container
        .read(bodyTraceControllerProvider)
        .demoPhotoBytes
        .keys
        .first;
    await _tap(tester, find.byKey(ValueKey(photoId)));
    expect(find.text('顺手记营养'), findsNothing);
    await _tap(tester, find.text('查看贴纸'));
    expect(find.text('查看原图'), findsOneWidget);
  });

  testWidgets('空餐次首张失败仍有核对卡；满额可查原编号，零次重传', (tester) async {
    final api = _PhotoApi();
    final controller = _LiveController(api);
    final container = await _open(tester, controller);
    final slot = controller.capturePhotoSlot(MealType.lunch);
    await controller.uploadMealPhotos(slot, [
      MealPhotoDraft(jpeg: Uint8List.fromList([1])),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('口袋还是空的'), findsNothing);
    expect(find.text('午餐'), findsOneWidget);
    expect(find.text('餐照待核对'), findsOneWidget);
    expect(find.text('重试核对'), findsOneWidget);
    expect(find.text('放弃'), findsOneWidget);
    controller.setCount(6);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '已满 6/6 张'))
          .onPressed,
      isNull,
    );
    api.online = true;
    await _tap(tester, find.text('重试核对'));
    expect(api.methods, ['GET', 'GET']);
    await _tap(tester, find.text('放弃'));
    await _tap(tester, find.text('确认放弃'));
    expect(container.read(bodyTraceControllerProvider).pendingPhotos, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
