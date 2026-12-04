import 'dart:convert';
import 'dart:io' show Platform, ProcessInfo;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bodytrace_flutter/core/media/meal_photo_preparer.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/native/sticker_cutout_service.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/main.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _dumpStickerBase64 = bool.fromEnvironment('DUMP_STICKER_B64');

Future<void> main() async {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  var eligible = false;
  if (!kIsWeb && Platform.isIOS) {
    const channel = MethodChannel(StickerCutoutService.channelName);
    final device = await channel.invokeMapMethod<String, dynamic>('deviceInfo');
    eligible = device!['isSimulator'] == false &&
        (device['systemMajorVersion'] as int) >= 17;
  }

  testWidgets('Phase 3B · iOS 真机 Vision 抠图、白墙降级与安全区巡检', (tester) async {
    binding.reportData = <String, dynamic>{};
    const cutout = StickerCutoutService();
    expect(await cutout.isSupported(), isTrue, reason: 'iOS 17+ 真机必须支持 Vision 抠图');

    // 1. 实测 demo 咖啡照 10 连抠图：验证引擎、单张耗时 <= 1.5s、内存稳定与圆形纯白描边像素质量
    final source = await rootBundle.load('assets/demo_photos/coffee.jpg');
    final coffeeJpeg = await const MealPhotoPreparer().prepare(
      source.buffer.asUint8List(),
    );
    expect(coffeeJpeg.take(2), [0xff, 0xd8]);

    final rssBefore = ProcessInfo.currentRss;
    final durations = <int>[];
    final rssSamples = <int>[];
    late Uint8List stickerPng;
    double? lastRatio;

    for (var i = 0; i < 10; i++) {
      final res = await cutout.generateDieCutSticker(coffeeJpeg);
      expect(res.status, 'ok', reason: '第 ${i + 1} 次抠图失败: ${res.message}');
      expect(res.engine, 'ios_vision');
      expect(res.durationMs, lessThanOrEqualTo(1500), reason: '单张耗时应 <= 1500ms');
      expect(res.foregroundRatio, inInclusiveRange(0.03, 0.94));
      expect(res.pngBytes, isNotNull);
      durations.add(res.durationMs);
      rssSamples.add(ProcessInfo.currentRss);
      stickerPng = res.pngBytes!;
      lastRatio = res.foregroundRatio;
    }

    final pixelStats = await _inspectSticker(stickerPng);
    final rssDeltaMb = (rssSamples.last - rssSamples.first) / (1024 * 1024);

    // 2. 纯色白墙降级验收（AC-02）
    final whiteWallJpeg = await _createSolidWhiteJpeg(400, 400);
    final whiteRes = await cutout.generateDieCutSticker(whiteWallJpeg);
    expect(whiteRes.engine, 'ios_vision');
    expect(whiteRes.status, 'no_subject', reason: '纯色白墙必须触发 no_subject 降级');
    expect(whiteRes.pngBytes, isNull);

    // 3. 竖拍/横拍（含 EXIF Orientation=6 旋转 JPEG）方向一致性验收
    final orientedJpeg = _injectExifOrientation(_stripToMinimalJpeg(coffeeJpeg), 6);
    final preparedOriented = await const MealPhotoPreparer().prepare(orientedJpeg);
    final origSize = await _decodeSize(coffeeJpeg);
    final rotSize = await _decodeSize(preparedOriented);
    expect(
      rotSize.width,
      origSize.height,
      reason: 'EXIF Orientation=6 经 MealPhotoPreparer 处理后宽高应正确互换',
    );
    expect(rotSize.height, origSize.width);
    final rotSticker = await cutout.generateDieCutSticker(preparedOriented);
    expect(rotSticker.status, 'ok', reason: rotSticker.message);
    expect(rotSticker.engine, 'ios_vision');

    // 4. 真机 UI 异形屏安全区、无溢出、键盘点击空白收起与全模块导航巡检（AC-05）
    // 注：不覆写 FlutterError.onError，flutter_test 会自动对任何 RenderFlex overflow 或框架异常判失败。
    binding.reportData!.addAll({
      'engine': 'ios_vision',
      'durationsMs': durations,
      'maxDurationMs': durations.reduce((a, b) => a > b ? a : b),
      'avgDurationMs':
          (durations.reduce((a, b) => a + b) / durations.length).round(),
      'foregroundRatio': lastRatio,
      'pixelStats': pixelStats,
      'rssBeforeMb': (rssBefore / (1024 * 1024)).toStringAsFixed(1),
      'rssAfter1stMb': (rssSamples.first / (1024 * 1024)).toStringAsFixed(1),
      'rssAfter10thMb': (rssSamples.last / (1024 * 1024)).toStringAsFixed(1),
      'rssDelta1to10Mb': rssDeltaMb.toStringAsFixed(2),
      'whiteWallStatus': whiteRes.status,
      'exifOrientation6RotatedSize': '${rotSize.width}x${rotSize.height}',
    });
    if (_dumpStickerBase64) {
      binding.reportData!['stickerPngBase64'] = base64Encode(stickerPng);
    }

    SharedPreferences.setMockInitialValues(<String, Object>{});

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

    final mq = MediaQuery.of(tester.element(find.byType(BodyTraceApp)));

    // 登录页点击空白收起焦点
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    final phoneFocus = tester
        .widget<EditableText>(find.byType(EditableText).first)
        .focusNode;
    expect(phoneFocus.hasFocus, isTrue);
    await tester.tap(find.text('BodyTrace'));
    await tester.pump();
    expect(phoneFocus.hasFocus, isFalse);

    // 进入演示模式巡检 4 大主 Tab 及核心二级页
    await tester.tap(find.text('先用贴纸演示数据逛逛'));
    await tester.pumpAndSettle();
    expect(find.text('今日食光'), findsOneWidget);

    // 进入饮食趋势并测试左边缘右滑返回
    await tester.tap(find.text('趋势'));
    await tester.pumpAndSettle();
    expect(find.text('营养趋势'), findsOneWidget);
    await tester.dragFrom(
      Offset(4, mq.size.height / 2),
      Offset(mq.size.width * 0.75, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('今日食光'), findsOneWidget);

    await tester.tap(find.text('鲜肉生煎包'));
    await tester.pumpAndSettle();
    expect(find.text('tips'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('补剂'));
    await tester.pumpAndSettle();
    expect(find.text('每日补剂'), findsWidgets);

    await tester.tap(find.text('身体'));
    await tester.pumpAndSettle();
    expect(find.text('身体变化'), findsOneWidget);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('每日热量目标（基础目标）'), findsOneWidget);

    await tester.tap(find.text('档案与设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的食物库'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.tap(find.text('力量训练'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    binding.reportData!.addAll({
      'deviceLogicalSize':
          '${mq.size.width.toStringAsFixed(0)}x${mq.size.height.toStringAsFixed(0)}',
      'safeAreaTop': mq.padding.top,
      'safeAreaBottom': mq.padding.bottom,
      'uiSmokePassed': true,
    });
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !eligible, timeout: const Timeout(Duration(minutes: 4)));
}

Future<Map<String, dynamic>> _inspectSticker(Uint8List png) async {
  expect(png.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  try {
    final w = image.width, h = image.height;
    expect(w, 512);
    expect(h, 512);
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
    int alpha(int x, int y) => data.getUint8((y * w + x) * 4 + 3);
    var minX = w, minY = h, maxX = -1, maxY = -1;
    var white = 0, antialiased = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final a = alpha(x, y);
        if (a == 0) continue;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
        final rgba = data.getUint32((y * w + x) * 4);
        if (rgba == 0xffffffff) white++;
        if (a < 255 &&
            rgba >> 8 == 0xffffff &&
            x > 0 &&
            x < w - 1 &&
            y > 0 &&
            y < h - 1 &&
            (alpha(x - 1, y) == 0 ||
                alpha(x + 1, y) == 0 ||
                alpha(x, y - 1) == 0 ||
                alpha(x, y + 1) == 0)) {
          antialiased++;
        }
      }
    }
    final margins = {
      'left': minX,
      'right': w - 1 - maxX,
      'top': minY,
      'bottom': h - 1 - maxY,
    };
    expect(margins.values, everyElement(greaterThanOrEqualTo(8)), reason: '四边应有充足透明留白');
    expect(white, greaterThan(500), reason: '纯白描边应清晰可见');
    expect(antialiased, greaterThan(50), reason: '白边外沿应具备平滑抗锯齿过渡');
    return {
      'size': '${w}x$h',
      'margins': margins,
      'opaqueWhitePixels': white,
      'antialiasedWhiteEdgePixels': antialiased,
    };
  } finally {
    image.dispose();
    codec.dispose();
  }
}

Future<Uint8List> _createSolidWhiteJpeg(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  try {
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!
        .buffer
        .asUint8List();
    return await const MealPhotoPreparer().prepare(png);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

Future<({int width, int height})> _decodeSize(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  try {
    return (width: image.width, height: image.height);
  } finally {
    image.dispose();
    codec.dispose();
  }
}

/// Strips existing APP1/EXIF segments so we can inject a deterministic Orientation tag.
Uint8List _stripToMinimalJpeg(Uint8List jpeg) {
  if (jpeg.length < 4 || jpeg[0] != 0xff || jpeg[1] != 0xd8) return jpeg;
  final out = BytesBuilder()..add([0xff, 0xd8]);
  var i = 2;
  while (i + 3 < jpeg.length && jpeg[i] == 0xff) {
    final marker = jpeg[i + 1];
    if (marker == 0xda) {
      out.add(jpeg.sublist(i));
      return out.toBytes();
    }
    final segLen = (jpeg[i + 2] << 8) | jpeg[i + 3];
    if (marker != 0xe1) {
      out.add(jpeg.sublist(i, i + 2 + segLen));
    }
    i += 2 + segLen;
  }
  return jpeg;
}

/// Inserts a minimal big-endian TIFF EXIF APP1 segment with Orientation = [orientation].
Uint8List _injectExifOrientation(Uint8List jpeg, int orientation) {
  final exif = BytesBuilder()
    ..add([0xff, 0xe1])
    ..add([0x00, 0x22]) // segment length = 34 (2 + 6 + 8 + 2 + 12 + 4)
    ..add(ascii.encode('Exif\x00\x00'))
    ..add(ascii.encode('MM')) // big-endian TIFF
    ..add([0x00, 0x2a])
    ..add([0x00, 0x00, 0x00, 0x08]) // IFD0 offset = 8
    ..add([0x00, 0x01]) // 1 entry
    ..add([0x01, 0x12]) // Tag 0x0112 = Orientation
    ..add([0x00, 0x03]) // Type SHORT
    ..add([0x00, 0x00, 0x00, 0x01]) // Count = 1
    ..add([0x00, orientation, 0x00, 0x00]) // Value
    ..add([0x00, 0x00, 0x00, 0x00]); // Next IFD = 0
  final out = BytesBuilder()
    ..add([0xff, 0xd8])
    ..add(exif.toBytes())
    ..add(jpeg.sublist(2));
  return out.toBytes();
}
