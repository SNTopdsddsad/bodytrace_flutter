import 'dart:io' show File, Platform, ProcessInfo;
import 'dart:ui' as ui;

import 'package:bodytrace_flutter/core/media/meal_photo_preparer.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/native/sticker_cutout_service.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/repositories/bodytrace_repository.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

const _write = bool.fromEnvironment('BODYTRACE_E2E_WRITE');
const _largeFixture = bool.fromEnvironment('BODYTRACE_E2E_LARGE_FIXTURE');
const _server = 'https://www.aigcwe.com';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('切片 B · 餐照原图、端侧贴纸与丢包核对', (tester) async {
    final previousPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message?.startsWith('[BodyTrace-API]') != true) {
        previousPrint(message, wrapWidth: wrapWidth);
      }
    };
    addTearDown(() => debugPrint = previousPrint);
    final source = await rootBundle.load('assets/demo_photos/coffee.jpg');
    final jpeg = await const MealPhotoPreparer().prepare(
      source.buffer.asUint8List(),
    );
    expect(jpeg.take(2), [0xff, 0xd8]);
    binding.reportData = {'writeEnabled': _write};
    final sticker = await _measureCutouts(binding, tester, jpeg);
    binding.reportData!['stickerPixels'] = await _checkStickerPixels(sticker);
    if (_largeFixture) {
      binding.reportData!['largeFixture'] = await _checkLargeFixture();
    }
    if (!_write) return;

    final dio = Dio();
    final api = BodyTraceApiClient(baseUrl: _server, dio: dio);
    final repo = BodyTraceRepository(api);
    final container = ProviderContainer(
      overrides: [
        bodyTraceControllerProvider.overrideWith(
          (ref) => BodyTraceController(
            secureStore: ref.read(secureStoreProvider),
            apiClient: api,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    BodyTraceState snapshot() => container.read(bodyTraceControllerProvider);
    final controller = container.read(bodyTraceControllerProvider.notifier);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const BodyTraceApp(),
      ),
    );
    final clock = Stopwatch()..start();
    while (snapshot().mode == AppSessionMode.booting || snapshot().busy) {
      if (clock.elapsed > const Duration(seconds: 60)) fail('等待本机验收账号超时。');
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(snapshot().baseUrl, _server);
    expect(snapshot().mode, AppSessionMode.live, reason: '需要手机上的专用测试账号');
    final date = snapshot().selectedDate;
    final type = MealType.values.firstWhere(
      (t) => snapshot().remainingPhotoCapacity(date, t) > 0,
    );
    final slot = controller.capturePhotoSlot(type);
    final draft = MealPhotoDraft(jpeg: jpeg, stickerPng: sticker);
    int checks = 0, posts = 0;
    String? savedId;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/api/v1/meal-photos') {
            if (options.method == 'GET' &&
                options.queryParameters['requestId'] == draft.requestId) {
              checks++;
            }
            if (options.method == 'POST') {
              final form = options.data as FormData;
              expect(
                form.fields.map((x) => x.key),
                unorderedEquals(['date', 'mealType', 'requestId']),
              );
              expect(form.files.single.key, 'file');
              expect(form.files.single.value.length, jpeg.length);
              posts++;
            }
          }
          handler.next(options);
        },
        onResponse: (response, handler) {
          if (response.requestOptions.method == 'POST' &&
              response.requestOptions.path == '/api/v1/meal-photos') {
            savedId = response.data['photo']['id'] as String;
            return handler.reject(
              DioException(
                requestOptions: response.requestOptions,
                type: DioExceptionType.receiveTimeout,
              ),
            );
          }
          handler.next(response);
        },
      ),
    );
    try {
      final batch = await controller.uploadMealPhotos(slot, [draft]);
      expect(batch.saved, 1, reason: batch.message);
      expect(posts, 1);
      expect(checks, 2);
      final photo = (await repo.checkMealPhotoByRequestId(draft.requestId))!;
      expect(photo.id, savedId);
      final fresh = await repo.getSummary(date);
      expect(
        fresh.byMeal
            .where((g) => g.mealType == type)
            .single
            .photos
            .where((p) => p.id == photo.id),
        hasLength(1),
      );
      expect(await controller.readMealSticker(photo.id), sticker);
      await controller.deleteMealPhoto(photo);
      expect(await controller.readMealSticker(photo.id), isNull);
      final after = await repo.getSummary(date);
      expect(
        after.byMeal.expand((g) => g.photos).any((p) => p.id == photo.id),
        isFalse,
      );
      savedId = null;
      binding.reportData!.addAll({
        'postCount': posts,
        'verifiedWithGet': true,
        'testPhotoDeleted': true,
      });
    } finally {
      if (savedId != null) {
        try {
          await repo.deleteMealPhoto(savedId!);
        } on ApiException catch (error) {
          if (!error.isNotFound) rethrow;
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 6)));
}

Future<Map<String, int>> _checkLargeFixture() async {
  expect(Platform.isAndroid, isTrue, reason: '大图样本从 Android 应用专属外部目录读取');
  final directory = await getExternalStorageDirectory();
  expect(directory, isNotNull);
  final file = File.fromUri(directory!.uri.resolve('slice-b-large-input.png'));
  final source = await file.readAsBytes();
  expect(source.length, greaterThan(10 * 1024 * 1024));
  expect(source.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
  final header = ByteData.sublistView(source, 16, 24);
  final jpeg = await const MealPhotoPreparer().prepare(source);
  expect(jpeg.take(3), [0xff, 0xd8, 0xff]);
  expect(jpeg.length, lessThanOrEqualTo(MealPhotoPreparer.maxBytes));
  final decoder = await ui.instantiateImageCodec(jpeg);
  try {
    final image = (await decoder.getNextFrame()).image;
    try {
      expect(image.width, inInclusiveRange(1, MealPhotoPreparer.maxEdge));
      expect(image.height, inInclusiveRange(1, MealPhotoPreparer.maxEdge));
      return {
        'inputBytes': source.length,
        'pngWidth': header.getUint32(0),
        'pngHeight': header.getUint32(4),
        'jpegBytes': jpeg.length,
        'decodedWidth': image.width,
        'decodedHeight': image.height,
      };
    } finally {
      image.dispose();
    }
  } finally {
    decoder.dispose();
  }
}

Future<Uint8List> _measureCutouts(
  IntegrationTestWidgetsFlutterBinding binding,
  WidgetTester tester,
  Uint8List jpeg,
) async {
  final dispatcher = ui.PlatformDispatcher.instance;
  final refreshHz = dispatcher.views.first.display.refreshRate;
  final budgetUs = (1000000 / (refreshHz > 0 ? refreshHz : 60)).round();
  final originalPolicy = binding.framePolicy;
  final frames = <ui.FrameTiming>[];
  final callback = frames.addAll;
  int currentFrame() => dispatcher.frameData.frameNumber;

  // 引擎分批回报 FrameTiming。等待越过标记帧后按帧号筛选，排除安装页面与收尾的帧。
  Future<void> waitForTimingAfter(int marker) async {
    final clock = Stopwatch()..start();
    while (frames.isEmpty || frames.last.frameNumber <= marker) {
      if (clock.elapsed > const Duration(seconds: 6)) {
        fail('设备未回报标记帧 $marker 之后的 Flutter FrameTiming，无法评价动画流畅度。');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  binding.addTimingsCallback(callback);
  try {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
    );
    await waitForTimingAfter(currentFrame());
    final rssBefore = ProcessInfo.currentRss;
    final rssAfterEach = <int>[];
    final durations = <int>[];
    final firstExcluded = currentFrame();
    late Uint8List sticker;
    for (var i = 0; i < 10; i++) {
      final result = await const StickerCutoutService().generateDieCutSticker(
        jpeg,
      );
      expect(result.status, 'ok', reason: result.message);
      expect(result.engine, anyOf('android_onnx_u2netp', 'ios_vision'));
      expect(result.foregroundRatio, inInclusiveRange(0.03, 0.94));
      durations.add(result.durationMs);
      sticker = result.pngBytes!;
      rssAfterEach.add(ProcessInfo.currentRss);
    }
    final lastIncluded = currentFrame();
    await waitForTimingAfter(lastIncluded);
    final measured = frames
        .where(
          (f) => f.frameNumber > firstExcluded && f.frameNumber <= lastIncluded,
        )
        .toList();
    expect(measured.length, greaterThan(1), reason: '连续抠图期间必须收到可比较的动画帧样本');
    final gaps = [
      for (var i = 1; i < measured.length; i++)
        measured[i].timestampInMicroseconds(ui.FramePhase.vsyncStart) -
            measured[i - 1].timestampInMicroseconds(ui.FramePhase.vsyncStart),
    ];
    binding.reportData!.addAll({
      'cutoutDurationMs': durations,
      'flutterFrames': {
        'buildMode': kReleaseMode
            ? 'release'
            : (kProfileMode ? 'profile' : 'debug'),
        'displayRefreshHz': refreshHz,
        'budgetSource': refreshHz > 0 ? 'display' : '60Hz-fallback',
        'frameBudgetUs': budgetUs,
        'count': measured.length,
        'build': _phaseStats([
          for (final f in measured) f.buildDuration.inMicroseconds,
        ], budgetUs),
        'raster': _phaseStats([
          for (final f in measured) f.rasterDuration.inMicroseconds,
        ], budgetUs),
        'buildOrRasterOverBudget': measured
            .where(
              (f) =>
                  f.buildDuration.inMicroseconds > budgetUs ||
                  f.rasterDuration.inMicroseconds > budgetUs,
            )
            .length,
        'maxVsyncGapUs': gaps.reduce((a, b) => a > b ? a : b),
        'vsyncGapsOverOneAndAHalfBudgets': gaps
            .where((g) => g > 1.5 * budgetUs)
            .length,
      },
      'processRssBytes': {
        'beforeModel': rssBefore,
        'afterFirstInference': rssAfterEach.first,
        'afterEachInference': rssAfterEach,
        'finalMinusAfterFirst': rssAfterEach.last - rssAfterEach.first,
      },
    });
    return sticker;
  } finally {
    binding.removeTimingsCallback(callback);
    binding.framePolicy = originalPolicy;
    await tester.pumpWidget(const SizedBox.shrink());
  }
}

Map<String, int> _phaseStats(List<int> microseconds, int budgetUs) {
  microseconds.sort();
  return {
    'p95Us': microseconds[(microseconds.length * 0.95).ceil() - 1],
    'maxUs': microseconds.last,
    'overBudget': microseconds.where((value) => value > budgetUs).length,
  };
}

Future<Map<String, dynamic>> _checkStickerPixels(Uint8List sticker) async {
  expect(sticker.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
  final decoder = await ui.instantiateImageCodec(sticker);
  final image = (await decoder.getNextFrame()).image;
  try {
    final width = image.width, height = image.height;
    expect(width, lessThanOrEqualTo(512));
    expect(height, lessThanOrEqualTo(512));
    final pixels = (await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    ))!;
    int alpha(int x, int y) => pixels.getUint8((y * width + x) * 4 + 3);
    var minX = width, minY = height, maxX = -1, maxY = -1;
    var white = 0, antialiasedEdge = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final a = alpha(x, y);
        if (a == 0) continue;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
        final rgba = pixels.getUint32((y * width + x) * 4);
        if (rgba == 0xffffffff) white++;
        if (a < 255 &&
            rgba >> 8 == 0xffffff &&
            x > 0 &&
            x < width - 1 &&
            y > 0 &&
            y < height - 1 &&
            (alpha(x - 1, y) == 0 ||
                alpha(x + 1, y) == 0 ||
                alpha(x, y - 1) == 0 ||
                alpha(x, y + 1) == 0)) {
          antialiasedEdge++;
        }
      }
    }
    final margins = {
      'left': minX,
      'right': width - 1 - maxX,
      'top': minY,
      'bottom': height - 1 - maxY,
    };
    expect(
      margins.values,
      everyElement(greaterThan(0)),
      reason: '四边均应保留完整透明像素带',
    );
    expect(white, greaterThan(200), reason: '纯白描边应可见');
    expect(antialiasedEdge, greaterThan(0), reason: '透明背景与白边之间应有半透明白色过渡');
    return {
      'width': width,
      'height': height,
      'clearMarginPx': margins,
      'opaqueWhitePixels': white,
      'outerPartialWhitePixels': antialiasedEdge,
    };
  } finally {
    image.dispose();
    decoder.dispose();
  }
}
