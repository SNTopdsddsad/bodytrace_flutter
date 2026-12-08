import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bodytrace_flutter/core/media/meal_photo_preparer.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_io.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/native/sticker_cutout_service.dart';
import 'package:bodytrace_flutter/core/network/debug_log_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('预处理旋正 EXIF 6，小图原尺寸，超过 8 MiB 才降一次质量', () async {
    // A 30×10 JPEG stored horizontally, marked as rotated 90° clockwise.
    final source = base64Decode(
      '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAAAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAAKAB4DASIAAhEBAxEB/8QAFwABAQEBAAAAAAAAAAAAAAAAAAQHCP/EABsQAQAABwAAAAAAAAAAAAAAAAABAwUGNXSy/8QAFQEBAQAAAAAAAAAAAAAAAAAACQf/xAAbEQABBAMAAAAAAAAAAAAAAAAAAQIEBTVzsv/aAAwDAQACEQMRAD8A50QXDgKlrTeIr0Fw4Cpa03iKU0OWibGdIJ1dYyVrfypiIBqQjT//2Q==',
    );
    final qualities = <int>[];
    final preparer = MealPhotoPreparer(
      encodeJpeg: (png, width, height, quality) async {
        expect((width, height), (10, 30));
        qualities.add(quality);
        return quality == 85
            ? Uint8List(MealPhotoPreparer.maxBytes + 1)
            : Uint8List.fromList([42]);
      },
    );
    expect(await preparer.prepare(source), [42]);
    expect(qualities, [85, 72]);

    qualities.clear();
    final oversized = Uint8List(MealPhotoPreparer.maxBytes + 1);
    final stillTooLarge = MealPhotoPreparer(
      encodeJpeg: (png, width, height, quality) async {
        qualities.add(quality);
        return oversized;
      },
    );
    await expectLater(
      stillTooLarge.prepare(source),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          '错误提示',
          contains('仍超过 8 MiB'),
        ),
      ),
    );
    expect(qualities, [85, 72]);
  });

  test('长边缩至 1600，坏图在编码前报错', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff123456), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(2400, 1200);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    picture.dispose();
    image.dispose();
    final preparer = MealPhotoPreparer(
      encodeJpeg: (pixels, w, h, q) async {
        expect((w, h), (1600, 800));
        return Uint8List.fromList([1]);
      },
    );
    expect(await preparer.prepare(png!.buffer.asUint8List()), [1]);
    await expectLater(
      preparer.prepare(Uint8List.fromList([1, 2, 3])),
      throwsFormatException,
    );

    final visionQualities = <int>[];
    final visionPreparer = MealPhotoPreparer(
      encodeJpeg: (pixels, w, h, q) async {
        expect((w, h), (1024, 512));
        visionQualities.add(q);
        return Uint8List.fromList([7, 8]);
      },
    );
    expect(
      await visionPreparer.prepareForVision(png.buffer.asUint8List()),
      [7, 8],
    );
    expect(visionQualities, [75]);
  });

  for (final disk in [false, true]) {
    test('${disk ? "磁盘" : "内存"}缓存按账号隔离，独立保留待传字节和最近 150 张贴纸', () async {
      final directory = await Directory.systemTemp.createTemp(
        'bodytrace_photo_test_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = disk
          ? DiskStickerCacheStore(
              temporaryDirectory: () async => directory,
              supportDirectory: () async => directory,
            )
          : StickerCacheStore.memory();
      final bytes = Uint8List.fromList([4, 7]);
      const user = 'https://example.test/user';
      const key = (
        date: '2026-12-03',
        mealType: MealType.lunch,
        requestId: '5167444b-7960-4f96-8d09-fea82ba51908',
      );
      await store.writePending(user, key, bytes, sticker: bytes);
      await store.writePending('another', key, bytes);
      await store.writeSticker(user, 'old', bytes);
      // Give disk files distinct timestamps even on a coarse filesystem.
      if (disk) {
        final old =
            (await directory
                    .list(recursive: true)
                    .where((e) => e.path.endsWith('old.png'))
                    .first)
                as File;
        await old.setLastModified(DateTime.utc(2000));
      }
      for (var i = 0; i < StickerCacheStore.stickerLimit; i++) {
        await store.writeSticker(user, 's$i', bytes);
      }
      expect(await store.readSticker(user, 'old'), isNull);
      expect(await store.readSticker(user, 's0'), bytes);
      expect(await store.readSticker('another', 's0'), isNull);
      expect(await store.listPending(user), [key]);
      expect(await store.readPending(user, key), bytes);
      expect(await store.readPendingSticker(user, key), bytes);
      final read = (await store.readPending(user, key))!;
      read[0] = 99;
      expect(await store.readPending(user, key), bytes);
      await store.clearUser(user);
      expect(await store.readPending(user, key), isNull);
      expect(await store.listPending(user), isEmpty);
      expect(await store.readSticker(user, 's0'), isNull);
      expect(await store.readPending('another', key), bytes);
    });
  }

  test('原生通道读取引擎、PNG 和前景占比，降级时上传原图仍可用', () async {
    const channel = MethodChannel('test/bodytrace/cutout');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final service = StickerCutoutService(channel: channel);
    final png = Uint8List.fromList([1, 2, 3]);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isSupported') {
        return {'supported': true, 'engine': 'ios_vision'};
      }
      expect(call.arguments['paddingPx'], 16);
      return {
        'status': 'ok',
        'engine': 'ios_vision',
        'pngBytes': png,
        'durationMs': 345,
        'foregroundRatio': 0.32,
      };
    });
    expect(await service.isSupported(), isTrue);
    final result = await service.generateDieCutSticker(png);
    expect(
      (result.status, result.engine, result.durationMs, result.foregroundRatio),
      ('ok', 'ios_vision', 345, 0.32),
    );
    expect(result.pngBytes, png);
    messenger.setMockMethodCallHandler(channel, null);
    expect((await service.generateDieCutSticker(png)).status, 'unsupported');
  });

  test('日志可核对餐照 ID，隐藏原图与缩略图签名', () {
    final log = DebugLogStore.formatRedactedBody({
      'photo': {
        'id': 'p1',
        'url': 'https://example.test/a?q-signature=abc',
        'thumbUrl': 'https://example.test/b?q-signature=def',
      },
    });
    expect(log, contains('p1'));
    expect(log, isNot(contains('q-signature')));
  });
}
