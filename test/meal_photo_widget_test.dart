import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/meal_photo_preparer.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/auth_models.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/native/sticker_cutout_service.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/widgets/journal_form_widgets.dart';
import 'package:bodytrace_flutter/features/capture/meal_photo_camera.dart';
import 'package:bodytrace_flutter/features/journal/meal_photo_card.dart';
import 'package:bodytrace_flutter/features/journal/meal_photo_image.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:camera/camera.dart' show CameraPreview, XFile;
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show DeviceOrientation, MethodChannel, rootBundle;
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

class _InteractiveCameraPlatform extends CameraPlatform {
  final _events = StreamController<CameraEvent>.broadcast();
  final focusPoints = <math.Point<double>?>[];
  final exposurePoints = <math.Point<double>?>[];
  final flashModes = <FlashMode>[];
  final createdCameras = <CameraDescription>[];
  int _nextId = 1;

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'back',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
    ),
    CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 270,
    ),
  ];

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      Stream<DeviceOrientationChangedEvent>.value(
        const DeviceOrientationChangedEvent(DeviceOrientation.portraitUp),
      );

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings? mediaSettings,
  ) async {
    createdCameras.add(cameraDescription);
    return _nextId++;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    Future<void>.microtask(() {
      if (!_events.isClosed) {
        _events.add(
          CameraInitializedEvent(
            cameraId,
            1920,
            1080,
            ExposureMode.auto,
            true,
            FocusMode.auto,
            true,
          ),
        );
      }
    });
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      _events.stream.whereType<CameraInitializedEvent>().where(
        (e) => e.cameraId == cameraId,
      );

  @override
  Stream<CameraResolutionChangedEvent> onCameraResolutionChanged(
    int cameraId,
  ) => _events.stream.whereType<CameraResolutionChangedEvent>().where(
    (e) => e.cameraId == cameraId,
  );

  @override
  Stream<CameraClosingEvent> onCameraClosing(int cameraId) =>
      _events.stream.whereType<CameraClosingEvent>().where(
        (e) => e.cameraId == cameraId,
      );

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      _events.stream.whereType<CameraErrorEvent>().where(
        (e) => e.cameraId == cameraId,
      );

  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async {
    flashModes.add(mode);
  }

  @override
  Future<void> setFocusMode(int cameraId, FocusMode mode) async {}

  @override
  Future<void> setFocusPoint(int cameraId, math.Point<double>? point) async {
    focusPoints.add(point);
  }

  @override
  Future<void> setExposureMode(int cameraId, ExposureMode mode) async {}

  @override
  Future<void> setExposurePoint(int cameraId, math.Point<double>? point) async {
    exposurePoints.add(point);
  }

  @override
  Widget buildPreview(int cameraId) =>
      Container(key: ValueKey('preview_$cameraId'));

  @override
  Future<void> dispose(int cameraId) async {}
}

extension _WhereTypeStream<T> on Stream<T> {
  Stream<R> whereType<R>() => where((event) => event is R).cast<R>();
}

class _DeleteReadyPhotoApi extends _PhotoApi {
  final activeIds = <String>['p0', 'p1', 'p2'];
  final deletedIds = <String>[];

  Map<String, dynamic> summaryJson(String date) => {
    'date': date,
    'byMeal': [
      if (activeIds.isNotEmpty)
        {
          'mealType': 'lunch',
          'photos': [
            for (var i = 0; i < activeIds.length; i++)
              {
                'id': activeIds[i],
                'date': date,
                'mealType': 'lunch',
                'url': 'https://example.test/${activeIds[i]}.jpg',
                'thumbUrl': 'https://example.test/${activeIds[i]}-thumb.webp',
                'width': 800,
                'height': 600,
                'position': i,
              },
          ],
        },
    ],
  };

  @override
  Future<Response<dynamic>> photoRequest(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    required Duration timeout,
  }) async {
    methods.add('$method $path');
    if (method == 'DELETE') {
      final id = path.split('/').last;
      deletedIds.add(id);
      activeIds.remove(id);
      return Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: {'ok': true},
      );
    }
    return Response(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {'photo': null},
    );
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    if (path == '/api/v1/summary') {
      final date = (queryParameters?['date'] ?? '').toString();
      return summaryJson(date);
    }
    return {};
  }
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

  testWidgets(
    '真机相机铺满无灰边，支持预热、点击对焦测光、闪光灯三态切换与前后镜头切换',
    (tester) async {
      StickerCutoutService.resetWarmStateForTesting();
      addTearDown(StickerCutoutService.resetWarmStateForTesting);
      final camera = _InteractiveCameraPlatform();
      final previous = CameraPlatform.instance;
      CameraPlatform.instance = camera;
      addTearDown(() => CameraPlatform.instance = previous);

      var warmUpCalled = 0;
      const channel = MethodChannel('com.bodytrace/sticker_cutout');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'warmUp') {
          warmUpCalled++;
          return {'status': 'ok', 'engine': 'android_onnx_u2netp'};
        }
        return {'supported': true};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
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

      expect(warmUpCalled, 1);
      expect(camera.createdCameras.single.lensDirection, CameraLensDirection.back);

      // Viewfinder wraps CameraPreview inside FittedBox(fit: BoxFit.cover) to eliminate gray bars.
      final coverBox = find.ancestor(
        of: find.byType(CameraPreview),
        matching: find.byWidgetPredicate(
          (w) => w is FittedBox && w.fit == BoxFit.cover,
        ),
      );
      expect(coverBox, findsOneWidget);

      // Tap center of viewfinder -> triggers focus + exposure + focus ring indicator.
      await tester.tap(find.byKey(const ValueKey('camera_viewfinder_tap_area')));
      await tester.pump();
      expect(find.byKey(const ValueKey('camera_focus_ring')), findsOneWidget);
      expect(camera.focusPoints, hasLength(1));
      expect(camera.focusPoints.single!.x, closeTo(0.5, 0.01));
      expect(camera.focusPoints.single!.y, closeTo(0.5, 0.01));
      expect(camera.exposurePoints, hasLength(1));
      expect(camera.exposurePoints.single!.x, closeTo(0.5, 0.01));
      expect(camera.exposurePoints.single!.y, closeTo(0.5, 0.01));

      // Focus ring auto-dismisses cleanly after 900ms with no leaked timers.
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('camera_focus_ring')), findsNothing);

      // Cycle flash mode: 闪光关 -> 自动 -> 常亮 -> 闪光关
      expect(find.text('闪光关'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('camera_flash_toggle')));
      expect(find.text('自动'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('camera_flash_toggle')));
      expect(find.text('常亮'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('camera_flash_toggle')));
      expect(find.text('闪光关'), findsOneWidget);
      expect(
        camera.flashModes.sublist(camera.flashModes.length - 3),
        [FlashMode.auto, FlashMode.torch, FlashMode.off],
      );

      // Switch to front lens -> hides flash toggle on front camera.
      await _tap(tester, find.byKey(const ValueKey('camera_lens_toggle')));
      expect(camera.createdCameras.last.lensDirection, CameraLensDirection.front);
      expect(find.byKey(const ValueKey('camera_flash_toggle')), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('相册多选 3 张后可单删中间第 2 张，最终仅上传剩余 2 张', (tester) async {
    final controller = _LiveController(_PhotoApi())..enterDemoMode();
    final p1 = Uint8List.sublistView(
      await rootBundle.load('assets/demo_photos/coffee.jpg'),
    );
    final p2 = Uint8List.fromList([...p1, 2]);
    final p3 = Uint8List.fromList([...p1, 3, 4]);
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
            XFile.fromData(p1, name: '1.jpg'),
            XFile.fromData(p2, name: '2.jpg'),
            XFile.fromData(p3, name: '3.jpg'),
          ],
          preparer: _SamplePreparer(),
        ),
      ),
    );

    await _tap(tester, find.byTooltip('相册'));
    await _tap(tester, find.text('从设备相册选择'));
    expect(find.text('1 / 3'), findsOneWidget);

    // Navigate to middle photo #2 and delete only that draft.
    await _tap(tester, find.byTooltip('下一张'));
    expect(find.text('2 / 3'), findsOneWidget);
    await _tap(tester, find.byTooltip('移除当前张'));

    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.textContaining('已选择 2 张'), findsOneWidget);

    await _tap(tester, find.text('贴进午餐'));
    expect(results.single.saved, 2);
    final savedLengths = container
        .read(bodyTraceControllerProvider)
        .demoPhotoBytes
        .values
        .map((bytes) => bytes.length)
        .toSet();
    expect(savedLengths, {p1.length, p3.length});
    expect(savedLengths, isNot(contains(p2.length)));
  });

  testWidgets(
    '清空贴纸缓存后首页自动恢复白边贴纸；大图页 3 张删第 2 张留在查看器，删空才退页',
    (tester) async {
      final png = Uint8List.sublistView(
        await rootBundle.load('assets/demo_photos/coffee_sticker.png'),
      );
      const channel = MethodChannel('com.bodytrace/sticker_cutout');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isSupported') {
          return {'supported': true, 'engine': 'ios_vision'};
        }
        return {'status': 'ok', 'engine': 'ios_vision', 'pngBytes': png};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final api = _DeleteReadyPhotoApi();
      final controller = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        stickerSourceFetcher: (_) async => Uint8List.fromList([1, 2, 3]),
        autoBootstrap: false,
      );
      final today = controller.state.selectedDate;
      controller.state = controller.state.copyWith(
        mode: AppSessionMode.live,
        user: const AuthUser(id: 'u-step06', name: '测试'),
        summary: DailySummary.fromJson(api.summaryJson(today)),
      );

      await _open(
        tester,
        controller,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              final s = ref.watch(bodyTraceControllerProvider);
              final group =
                  s.summary?.byMeal.firstOrNull ??
                  const MealGroup(
                    mealType: MealType.lunch,
                    label: '午餐',
                    entries: [],
                    photos: [],
                  );
              return Center(child: MealPhotoHeroSlot(group: group));
            },
          ),
        ),
      );

      // Home MealPhotoHeroSlot automatically healed local stickers after cache miss!
      final healedImages = tester
          .widgetList<MealPhotoImage>(find.byType(MealPhotoImage))
          .toList();
      expect(healedImages, isNotEmpty);
      expect(healedImages.every((w) => w.sticker != null), isTrue);

      // Tap MealPhotoHeroSlot -> opens _MealPhotoViewer with 3 photos.
      await _tap(tester, find.byType(MealPhotoHeroSlot));
      expect(find.text('1 / 3'), findsOneWidget);

      // Swipe to photo #2 (p1) and delete it via BodyTraceSheetFrame.
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 900);
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);

      await _tap(tester, find.byTooltip('删除餐照'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(BodyTraceSheetFrame), findsOneWidget);
      expect(find.text('删除照片不影响已记录的食物营养。'), findsOneWidget);

      await _tap(tester, find.text('删除'));

      // Stays in viewer showing 2 / 2 instead of popping!
      expect(api.deletedIds, ['p1']);
      expect(find.text('午餐餐照'), findsOneWidget);
      expect(find.text('2 / 2'), findsOneWidget);

      // Delete remaining p2 -> stays in viewer showing 1 / 1.
      await _tap(tester, find.byTooltip('删除餐照'));
      await _tap(tester, find.text('删除'));
      expect(find.text('1 / 1'), findsOneWidget);

      // Delete final photo p0 -> automatically pops back out of viewer!
      await _tap(tester, find.byTooltip('删除餐照'));
      await _tap(tester, find.text('删除'));
      expect(find.text('午餐餐照'), findsNothing);
      expect(find.byType(MealPhotoHeroSlot), findsOneWidget);
    },
  );
}
