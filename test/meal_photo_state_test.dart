import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_io.dart';
import 'package:bodytrace_flutter/core/models/auth_models.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/native/sticker_cutout_service.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

const _date = '2026-12-03';
final _jpeg = Uint8List.fromList([255, 216, 255, 217]);
final _png = Uint8List.fromList([137, 80, 78, 71]);

class _Api extends BodyTraceApiClient {
  _Api() : super(baseUrl: 'https://test.example');
  final verbs = <String>[];
  final requestIds = <String>[];
  final files = <List<int>>[];
  final photos = <String, Map<String, dynamic>>{};
  final List<dynamic> lookups = [];
  String sessionUser = 'tester';
  int? uploadError;
  bool commitBeforeError = false;
  bool malformedPost = false;
  int? deleteError;
  bool loseDeleteResponse = false;
  final deletedPaths = <String>[];
  bool failSummary = false;
  Completer<void>? lookupGate;
  Completer<void>? postGate;
  Completer<void>? clearGate;
  int? clearError;
  bool malformedClear = false;
  final clearStarted = Completer<void>();
  final lookupStarted = Completer<void>();
  final postStarted = Completer<void>();

  Map<String, dynamic> summary(String date) => {
    'date': date,
    'totals': {'calories': 80},
    'byMeal': [
      for (final meal in MealType.values)
        {
          'mealType': meal.apiValue,
          'entries': [
            if (meal == MealType.lunch)
              {
                'id': 'existing-entry',
                'name': '米饭',
                'calories': 80,
                'date': date,
                'mealType': 'lunch',
              },
          ],
          'photos': photos.values
              .where((p) => p['date'] == date && p['mealType'] == meal.apiValue)
              .toList(),
        },
    ],
  };

  Map<String, dynamic> photo({String date = _date, String meal = 'lunch'}) => {
    'id': const Uuid().v4(),
    'date': date,
    'mealType': meal,
    'url': 'https://example.test/img',
    'thumbUrl': 'https://example.test/thumb',
    'width': 320,
    'height': 280,
    'position': photos.length,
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
    verbs.add(method);
    expect(cancelToken, isNotNull);
    dynamic response;
    int status = 200;
    switch (method) {
      case 'GET':
        expect(timeout, const Duration(seconds: 15));
        if (!lookupStarted.isCompleted) lookupStarted.complete();
        if (lookupGate != null) await lookupGate!.future;
        final id = queryParameters!['requestId'] as String;
        response = lookups.isEmpty
            ? {'photo': photos[id]}
            : lookups.removeAt(0);
        if (response is Exception) throw response;
      case 'POST':
        expect(timeout, const Duration(seconds: 60));
        final form = data as FormData;
        final fields = Map.fromEntries(form.fields);
        expect(fields.keys.toSet(), {'date', 'mealType', 'requestId'});
        final id = fields['requestId']!;
        requestIds.add(id);
        final multipart = form.files.single;
        expect(multipart.key, 'file');
        expect(multipart.value.contentType.toString(), 'image/jpeg');
        files.add(
          await multipart.value.finalize().expand((chunk) => chunk).toList(),
        );
        if (!postStarted.isCompleted) postStarted.complete();
        if (postGate != null) await postGate!.future;
        if (uploadError == null || commitBeforeError) {
          status = photos.containsKey(id) ? 200 : 201;
          photos.putIfAbsent(
            id,
            () => photo(date: fields['date']!, meal: fields['mealType']!),
          );
        }
        if (uploadError case final code?) {
          throw ApiException(
            statusCode: code,
            message: code == 503 ? '照片功能尚未配置' : '上游错误',
          );
        }
        response = malformedPost ? {} : {'photo': photos[id]};
      case 'DELETE':
        deletedPaths.add(path);
        if (deleteError case final code?) {
          throw ApiException(statusCode: code, message: '删除失败');
        }
        final before = photos.length;
        photos.removeWhere((_, p) => path.endsWith('/${p['id']}'));
        if (photos.length == before) {
          throw const ApiException(statusCode: 404, message: '餐照不存在');
        }
        if (loseDeleteResponse) throw const ApiException(message: '连接中断');
        response = {'ok': true};
    }
    return Response(
      data: response,
      statusCode: status,
      requestOptions: RequestOptions(path: path),
    );
  }

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final date = queryParameters?['date'] as String? ?? _date;
    return switch (path) {
      '/api/auth/get-session' => {
        'user': {'id': sessionUser, 'name': '测试'},
      },
      '/api/v1/summary' =>
        failSummary ? throw const ApiException(message: '刷新失败') : summary(date),
      '/api/v1/supplements' => {'date': date, 'today': _date},
      '/api/v1/measurements' => {'today': _date},
      '/api/v1/profile' => {'profile': <String, dynamic>{}},
      '/api/v1/goals' => {'goals': <String, dynamic>{}},
      '/api/v1/meals/recent' => {'meals': []},
      '/api/v1/foods/recents' => {'foods': []},
      _ => throw StateError(path),
    };
  }

  @override
  Future<dynamic> delete(String path, {Object? data}) async {
    expect(path, '/api/v1/records');
    if (!clearStarted.isCompleted) clearStarted.complete();
    if (clearGate != null) await clearGate!.future;
    if (clearError case final code?) {
      throw ApiException(statusCode: code, message: '清空被拒绝');
    }
    if (malformedClear) return {};
    photos.clear();
    return {'ok': true, 'cleared': <String, dynamic>{}};
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    expect(path, '/api/auth/sign-out');
    return {'ok': true};
  }
}

class _Controller extends BodyTraceController {
  _Controller(_Api api)
    : super(
        secureStore: MemoryKeyValueStore(),
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        autoBootstrap: false,
      ) {
    state = state.copyWith(
      mode: AppSessionMode.live,
      user: const AuthUser(id: 'tester', name: '测试'),
      selectedDate: _date,
      today: _date,
      summary: DailySummary.fromJson(api.summary(_date)),
    );
  }
  BodyTraceState get current => state;
  void fill(_Api api) => state = state.copyWith(
    summary: DailySummary.fromJson(api.summary(_date)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Api api;
  late _Controller ctrl;
  late MealPhotoSlot slot;
  late ProviderContainer container;
  setUp(() {
    api = _Api();
    container = ProviderContainer(
      overrides: [
        bodyTraceControllerProvider.overrideWith((_) => _Controller(api)),
      ],
    );
    ctrl = container.read(bodyTraceControllerProvider.notifier) as _Controller;
    slot = ctrl.capturePhotoSlot(MealType.lunch);
    addTearDown(container.dispose);
  });
  MealPhotoDraft draft() =>
      MealPhotoDraft(jpeg: Uint8List.fromList(_jpeg), stickerPng: _png);
  Future<MealPhotoBatchResult> upload() =>
      ctrl.uploadMealPhotos(slot, [draft()]);
  List<MealPhoto> visible() =>
      ctrl.current.summary!.byMeal.expand((g) => g.photos).toList();

  test('每张请求真实 multipart 原字节，成功按 ID 合并且保留食物与总营养', () async {
    expect((await upload()).saved, 1);
    expect(api.verbs, ['GET', 'POST']);
    expect(api.files.single, _jpeg);
    expect(Uuid.isValidUUID(fromString: api.requestIds.single), isTrue);
    final photo = visible().single;
    expect(await ctrl.readMealSticker(photo.id), _png);
    expect(ctrl.current.summary!.allEntries.single.name, '米饭');
    expect(ctrl.current.summary!.totals.calories, 80);
    expect(ctrl.current.pendingPhotos, isEmpty);
  });

  group('跨进程恢复', () {
    late Directory folder;
    setUp(() async {
      folder = await Directory.systemTemp.createTemp('meal-photo-restart-');
      addTearDown(() => folder.delete(recursive: true));
    });
    Future<BodyTraceController> start(String user) async {
      api.sessionUser = user;
      final credentials = MemoryKeyValueStore();
      await credentials.write(StorageKeys.authToken, 'test-only');
      final controller = BodyTraceController(
        autoBootstrap: false,
        secureStore: credentials,
        apiClient: api,
        prefs: AppPreferences(null),
        stickerCache: DiskStickerCacheStore(
          supportDirectory: () async => Directory('${folder.path}/support'),
          temporaryDirectory: () async => Directory('${folder.path}/temp'),
        ),
      );
      await controller.bootstrap();
      return controller;
    }

    for (final committed in [false, true]) {
      test('恢复原餐次待核对项，仅手动核对后复用原图与编号，已落库 $committed', () async {
        const date = '2026-11-30';
        final first = await start('tester');
        await first.selectDate(date);
        final original = draft();
        api.commitBeforeError = committed;
        api.uploadError = 502;
        api.lookups.addAll([
          {'photo': null},
          const ApiException(message: '核对暂时断网'),
        ]);
        final result = await first.uploadMealPhotos(
          first.capturePhotoSlot(MealType.snack),
          [original],
        );
        expect(result.saved, 0);
        first.dispose();

        final other = await start('another');
        expect(other.state.pendingPhotos, isEmpty);
        other.dispose();
        final restarted = await start('tester');
        final restored = restarted.state.pendingPhotos.single;
        expect(restored.requestId, original.requestId);
        expect(
          (restored.slot.date, restored.slot.mealType),
          (date, MealType.snack),
        );
        expect(api.verbs, ['GET', 'POST', 'GET']);
        await restarted.selectDate(date);
        api.uploadError = null;
        expect(
          (await restarted.retryMealPhotos(
            restarted.capturePhotoSlot(MealType.snack),
          )).saved,
          1,
        );
        expect(api.verbs, [
          'GET',
          'POST',
          'GET',
          'GET',
          if (!committed) 'POST',
        ]);
        expect(api.requestIds, everyElement(original.requestId));
        expect(api.files, everyElement(orderedEquals(_jpeg)));
        final id = api.photos.values.single['id'] as String;
        expect(await restarted.readMealSticker(id), _png);
        restarted.dispose();

        final completed = await start('tester');
        expect(completed.state.pendingPhotos, isEmpty);
        completed.dispose();
      });
    }
    for (final cancelledByUser in [false, true]) {
      test(
        '第一张 POST 时结束拍记，主动退出只保留已发出项，进程结束恢复整批。主动退出 $cancelledByUser',
        () async {
          final first = await start('tester');
          await first.selectDate(_date);
          final firstSlot = first.capturePhotoSlot(MealType.lunch);
          final originals = [draft(), draft(), draft()];
          api.postGate = Completer<void>();
          final batch = first.uploadMealPhotos(firstSlot, originals);
          await api.postStarted.future;
          if (cancelledByUser) {
            first.cancelMealPhotoUploads(firstSlot);
          } else {
            first.dispose();
          }
          api.postGate!.complete();
          await batch;
          if (cancelledByUser) first.dispose();
          final recovered = await start('tester');
          expect(api.requestIds, [originals.first.requestId]);
          final expected = cancelledByUser ? originals.take(1) : originals;
          expect(
            recovered.state.pendingPhotos.map((p) => p.requestId),
            unorderedEquals(expected.map((p) => p.requestId)),
          );
          await recovered.selectDate(_date);
          final slot = recovered.capturePhotoSlot(MealType.lunch);
          await recovered.discardPendingMealPhotos(slot);
          recovered.dispose();
          final abandoned = await start('tester');
          expect(abandoned.state.pendingPhotos, isEmpty);
          abandoned.dispose();
        },
      );
    }
  });

  test('首次 GET 缺字段或 DTO 无效均保留原项，本轮零 POST', () async {
    api.lookups.addAll([
      {},
      {
        'photo': {'id': 'bad'},
      },
      '<html>502</html>',
    ]);
    expect((await upload()).saved, 0);
    final id = ctrl.current.pendingPhotos.single.requestId;
    for (var i = 0; i < 2; i++) {
      expect((await ctrl.retryMealPhotos(slot)).saved, 0);
      expect(ctrl.current.pendingPhotos.single.requestId, id);
    }
    expect(api.verbs, ['GET', 'GET', 'GET']);
  });

  for (final malformed in [false, true]) {
    test('POST 结果未知，事后 GET 命中只绑定一次贴纸，无效成功回包 $malformed', () async {
      api.malformedPost = malformed;
      if (!malformed) {
        api.uploadError = 502;
        api.commitBeforeError = true;
      }
      expect((await upload()).saved, 1);
      expect(api.verbs, ['GET', 'POST', 'GET']);
      expect(await ctrl.readMealSticker(visible().single.id), _png);
      expect(ctrl.current.pendingPhotos, isEmpty);
    });
  }
  test('明确未查到后手动重试沿用原 UUID 和固定字节，新图受待核对项保护', () async {
    api.uploadError = 502;
    final first = draft();
    expect((await ctrl.uploadMealPhotos(slot, [first])).saved, 0);
    first.jpeg.fillRange(0, first.jpeg.length, 0);
    expect((await upload()).saved, 0);
    expect(api.verbs, ['GET', 'POST', 'GET']);
    api.uploadError = null;
    expect((await ctrl.retryMealPhotos(slot)).saved, 1);
    expect(api.requestIds, [first.requestId, first.requestId]);
    expect(api.files, [_jpeg, _jpeg]);
  });
  test('明确的业务 503 不补 GET；事后 GET 冲突或已删不会保留重传项', () async {
    api.uploadError = 503;
    expect((await upload()).message, contains('尚未配置'));
    expect(api.verbs, ['GET', 'POST']);
    api.uploadError = 502;
    api.lookups.addAll([
      {'photo': null},
      const ApiException(statusCode: 409, message: '已删除'),
    ]);
    expect((await ctrl.retryMealPhotos(slot)).message, contains('已删除'));
    expect(ctrl.current.pendingPhotos, isEmpty);
    expect(api.requestIds.toSet(), hasLength(1));
    api.lookups.add({'photo': api.photo(meal: 'breakfast')});
    expect((await upload()).message, contains('其他餐次'));
    expect(api.requestIds, hasLength(2));
  });
  test('满额时禁止新图，原编号仍先核对；显式 null 也不会向已满槽位 POST', () async {
    api.lookups.add(const ApiException(statusCode: 502, message: '核对失败'));
    await upload();
    final id = ctrl.current.pendingPhotos.single.requestId;
    for (var i = 0; i < 6; i++) {
      api.photos['other-$i'] = api.photo();
    }
    ctrl.fill(api);
    await ctrl.retryMealPhotos(slot);
    expect(api.verbs, ['GET', 'GET']);
    expect(ctrl.current.pendingPhotos.single.requestId, id);
    api.photos[id] = api.photos.remove('other-0')!;
    expect((await ctrl.retryMealPhotos(slot)).saved, 1);
    expect(api.verbs, ['GET', 'GET', 'GET']);
    expect(visible(), hasLength(6));
    await upload();
    expect(api.verbs, hasLength(3));
  });
  test('同餐并发只执行一批，取消已送达的 POST 后可凭原编号恢复', () async {
    api.postGate = Completer<void>();
    final batch = ctrl.uploadMealPhotos(slot, [draft(), draft()]);
    await api.postStarted.future;
    expect(ctrl.current.photosBusyFor(slot.date, slot.mealType), isTrue);
    expect((await upload()).saved, 0);
    ctrl.cancelMealPhotoUploads(slot);
    api.postGate!.complete();
    expect((await batch).saved, 0);
    expect(api.verbs, ['GET', 'POST']);
    expect(ctrl.current.pendingPhotos, hasLength(1));
    expect((await ctrl.retryMealPhotos(slot)).saved, 1);
    expect(api.verbs, ['GET', 'POST', 'GET']);
  });
  test('关闭首次核对中的拍记不会上传或留下未送出的照片', () async {
    api.lookupGate = Completer<void>();
    final batch = ctrl.uploadMealPhotos(slot, [draft(), draft()]);
    await api.lookupStarted.future;
    ctrl.cancelMealPhotoUploads(slot);
    api.lookupGate!.complete();
    expect((await batch).saved, 0);
    expect(ctrl.current.pendingPhotos, isEmpty);
    expect(api.verbs, ['GET']);
  });
  test('批量逐张处理，只核对未确认的一张，明确拒绝的项不会重传', () async {
    final first = draft(), second = draft(), rejected = draft();
    api.lookups.addAll([
      {'photo': null},
      const ApiException(message: '核对超时'),
      const ApiException(statusCode: 413, message: '文件过大'),
    ]);
    final result = await ctrl.uploadMealPhotos(slot, [first, second, rejected]);
    expect(result.saved, 1);
    expect(ctrl.current.pendingPhotos.single.requestId, second.requestId);
    expect(api.requestIds, [first.requestId]);
    expect((await ctrl.retryMealPhotos(slot)).saved, 1);
    expect(api.requestIds, [first.requestId, second.requestId]);
    expect(visible(), hasLength(2));
  });
  for (final logout in [false, true]) {
    test('GET 晚于清空或切账号，不发后续 POST、不恢复旧缓存，换账号 $logout', () async {
      api.lookupGate = Completer<void>();
      final batch = upload();
      await api.lookupStarted.future;
      if (logout) {
        await ctrl.signOut();
        ctrl.enterDemoMode();
      } else {
        await ctrl.clearAllRecords();
      }
      api.lookupGate!.complete();
      expect((await batch).saved, 0);
      expect(api.verbs, ['GET']);
      expect(ctrl.current.pendingPhotos, isEmpty);
      expect(ctrl.isPhotoSlotCurrent(slot), isFalse);
    });
  }
  test('确认上传但刷新失败不重排；同一照片重复删除 404 清本地卡片与缓存', () async {
    api.failSummary = true;
    expect((await upload()).saved, 1);
    final photo = visible().single;
    expect(ctrl.current.pendingPhotos, isEmpty);
    api.photos.clear();
    api.deleteError = 404;
    await ctrl.deleteMealPhoto(photo);
    expect(visible(), isEmpty);
    expect(await ctrl.readMealSticker(photo.id), isNull);
    expect(ctrl.current.summary!.allEntries.single.name, '米饭');
    expect(api.verbs, ['GET', 'POST', 'DELETE']);
  });
  test('删除回包丢失，按同一照片 ID 确认并清理卡片和贴纸', () async {
    await upload();
    final photo = visible().single;
    api.loseDeleteResponse = true;
    await ctrl.deleteMealPhoto(photo);
    expect(api.deletedPaths, List.filled(2, '/api/v1/meal-photos/${photo.id}'));
    expect(visible(), isEmpty);
    expect(await ctrl.readMealSticker(photo.id), isNull);
  });
  test('两次删除均未确认时保留原图与贴纸供手动重试', () async {
    await upload();
    final photo = visible().single;
    api.deleteError = 502;
    await expectLater(
      ctrl.deleteMealPhoto(photo),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          contains('待核对'),
        ),
      ),
    );
    expect(api.deletedPaths, hasLength(2));
    expect(visible().single.id, photo.id);
    expect(await ctrl.readMealSticker(photo.id), _png);
    api.deleteError = null;
    await ctrl.deleteMealPhoto(photo);
    expect(await ctrl.readMealSticker(photo.id), isNull);
  });
  test('日记先读取空缩略图，原编号核对写入贴纸后只刷新对应照片', () async {
    api.commitBeforeError = true;
    api.uploadError = 502;
    api.lookups.addAll([
      {'photo': null},
      const ApiException(statusCode: 502, message: '核对连接中断'),
    ]);
    expect((await upload()).saved, 0);
    await ctrl.refreshAll();
    final id = visible().single.id;
    container.listen(mealStickerProvider(id), (_, _) {});
    const otherId = 'another-photo';
    container.listen(mealStickerProvider(otherId), (_, _) {});
    final otherRead = container.read(mealStickerProvider(otherId).future);
    expect(await container.read(mealStickerProvider(id).future), isNull);
    expect((await ctrl.retryMealPhotos(slot)).saved, 1);
    await container.pump();
    expect(await container.read(mealStickerProvider(id).future), _png);
    expect(
      container.read(mealStickerProvider(otherId).future),
      same(otherRead),
    );
    expect(api.requestIds, hasLength(1));
  });
  test('日期 A→B→A 作废原选图；已送出的原编号仍能在 A 手动核对', () async {
    api.uploadError = 502;
    await upload();
    final id = ctrl.current.pendingPhotos.single.requestId;
    await ctrl.selectDate('2026-12-02');
    await ctrl.selectDate(slot.date);
    expect(ctrl.isPhotoSlotCurrent(slot), isFalse);
    final stale = await ctrl.uploadMealPhotos(slot, [draft()]);
    expect(stale.saved, 0);
    api.uploadError = null;
    final fresh = ctrl.capturePhotoSlot(slot.mealType);
    expect((await ctrl.retryMealPhotos(fresh)).saved, 1);
    expect(api.requestIds, [id, id]);
    expect(api.verbs, ['GET', 'POST', 'GET', 'GET', 'POST']);
  });
  for (final malformed in [false, true]) {
    test('清空阻挡新旧上传，清空失败保留已绑定贴纸，不复活待传项，回包异常 $malformed', () async {
      expect((await upload()).saved, 1);
      final photo = visible().single;
      api.uploadError = 503;
      await upload();
      expect(ctrl.current.pendingPhotos, hasLength(1));
      api.clearGate = Completer<void>();
      if (malformed) {
        api.malformedClear = true;
      } else {
        api.clearError = 403;
      }
      final clearing = ctrl.clearAllRecords();
      await api.clearStarted.future;
      expect(ctrl.current.photoClearing, isTrue);
      expect(ctrl.current.pendingPhotos, isEmpty);
      final newSlot = ctrl.capturePhotoSlot(slot.mealType);
      expect((await ctrl.uploadMealPhotos(newSlot, [draft()])).saved, 0);
      expect((await ctrl.retryMealPhotos(slot)).saved, 0);
      api.clearGate!.complete();
      await expectLater(
        clearing,
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            '清空说明',
            contains(malformed ? '待核对' : '被拒绝'),
          ),
        ),
      );
      expect(ctrl.current.photoClearing, isFalse);
      expect(ctrl.current.pendingPhotos, isEmpty);
      expect(await ctrl.readMealSticker(photo.id), _png);
      expect(visible().single.id, photo.id);
      expect(api.verbs, ['GET', 'POST', 'GET', 'POST']);
    });
  }
  test('重生成仅能写入仍在日记里的照片，已删除照片的晚回调无效', () async {
    await upload();
    final photo = visible().single;
    final png = Uint8List.fromList([1, 2, 3]);
    expect(await ctrl.saveRegeneratedSticker(photo, slot, png), isTrue);
    expect(await ctrl.readMealSticker(photo.id), png);
    await ctrl.deleteMealPhoto(photo);
    expect(await ctrl.saveRegeneratedSticker(photo, slot, png), isFalse);
    expect(await ctrl.readMealSticker(photo.id), isNull);
  });
  test('Demo 离线预览原图，切日期后仍保留，可以独立删除照片', () async {
    ctrl.enterDemoMode();
    final demo = ctrl.capturePhotoSlot(MealType.lunch);
    // A 3 × 2 JPEG keeps this regression independent of the platform asset loader.
    final image = base64Decode(
      '/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8U'
      'HRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgy'
      'IRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/'
      'wAARCAACAAMDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtR'
      'AAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2Jy'
      'ggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqD'
      'hIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi'
      '4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtR'
      'EAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRCh'
      'YkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6go'
      'OEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4u'
      'Pk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD5/ooooA//2Q==',
    );
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJ'
      'AAAADUlEQVR4nGP49evXfwAJzgPuHRVHmwAAAABJRU5ErkJggg==',
    );
    final result = await ctrl.uploadMealPhotos(demo, [
      MealPhotoDraft(jpeg: image, stickerPng: png),
    ]);
    expect(result.saved, 1, reason: result.message);
    final photo = visible().single;
    MealGroup lunch() => ctrl.current.summary!.byMeal.singleWhere(
      (group) => group.mealType == demo.mealType,
    );
    await ctrl.deleteMealEntry(lunch().entries.single.id);
    expect(lunch().entries, isEmpty);
    expect(lunch().photos.single.id, photo.id);
    expect((photo.width, photo.height), (3, 2));
    expect(ctrl.current.demoPhotoBytes[photo.id], image);
    final codec = await ui.instantiateImageCodec(
      (await ctrl.readMealSticker(photo.id))!,
    );
    try {
      final sticker = (await codec.getNextFrame()).image;
      try {
        expect((sticker.width, sticker.height), (1, 1));
      } finally {
        sticker.dispose();
      }
    } finally {
      codec.dispose();
    }
    await ctrl.selectDate('2026-01-01');
    await ctrl.selectDate(demo.date);
    expect(visible().single.id, photo.id);
    await ctrl.deleteMealPhoto(photo);
    expect(visible(), isEmpty);
    expect(ctrl.current.demoPhotoBytes, isEmpty);
    expect(api.verbs, isEmpty);
  });

  test('后台贴纸自愈队列：离线空 URL 不记失败，单并发顺序补抠，失败去重防死循环，登出清场', () async {
    const channel = MethodChannel('test/bodytrace/step06_regen');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final healedPng = Uint8List.fromList([77, 88, 99]);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isSupported') {
        return {'supported': true, 'engine': 'ios_vision'};
      }
      final input = call.arguments['bytes'] as Uint8List;
      if (input.single == 2) {
        return {'status': 'no_subject', 'engine': 'ios_vision'};
      }
      return {
        'status': 'ok',
        'engine': 'ios_vision',
        'pngBytes': healedPng,
      };
    });

    final downloadedUris = <String>[];
    var activeDownloads = 0;
    var maxConcurrentDownloads = 0;

    final lanApi = _Api();
    final regenContainer = ProviderContainer(
      overrides: [
        bodyTraceControllerProvider.overrideWith((_) {
          final c = BodyTraceController(
            secureStore: MemoryKeyValueStore(),
            apiClient: lanApi,
            stickerCache: StickerCacheStore.memory(),
            stickerCutout: const StickerCutoutService(channel: channel),
            debugHttpStickerRegenOverride: true,
            stickerSourceFetcher: (uri) async {
              downloadedUris.add(uri.toString());
              activeDownloads++;
              if (activeDownloads > maxConcurrentDownloads) {
                maxConcurrentDownloads = activeDownloads;
              }
              await Future<void>.delayed(const Duration(milliseconds: 10));
              activeDownloads--;
              if (uri.path.contains('p2')) return Uint8List.fromList([2]);
              return Uint8List.fromList([1]);
            },
            autoBootstrap: false,
          );
          c.state = c.state.copyWith(
            mode: AppSessionMode.live,
            baseUrl: 'http://192.168.1.10:3000',
            user: const AuthUser(id: 'u-regen', name: '自愈测试'),
            selectedDate: _date,
            today: _date,
            summary: DailySummary.fromJson({
              'date': _date,
              'byMeal': [
                {
                  'mealType': 'lunch',
                  'photos': [
                    {
                      'id': 'p1',
                      'date': _date,
                      'mealType': 'lunch',
                      'url': '',
                      'thumbUrl': '',
                    },
                  ],
                },
              ],
            }),
          );
          return c;
        }),
      ],
    );
    addTearDown(regenContainer.dispose);
    final regenCtrl = regenContainer.read(bodyTraceControllerProvider.notifier);

    // 1) Offline stripped snapshot (empty url & thumbUrl) skips without marking failed.
    final offlineP1 = regenContainer
        .read(bodyTraceControllerProvider)
        .summary!
        .byMeal
        .single
        .photos
        .single;
    regenCtrl.enqueueStickerRegeneration(offlineP1);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(downloadedUris, isEmpty);
    expect(regenCtrl.failedStickerRegenerationIds, isEmpty);

    // 2) Live summary arrives with 3 photos (same-origin debug HTTP + HTTPS + no_subject).
    regenCtrl.state = regenCtrl.state.copyWith(
      summary: DailySummary.fromJson({
        'date': _date,
        'byMeal': [
          {
            'mealType': 'lunch',
            'photos': [
              {
                'id': 'p1',
                'date': _date,
                'mealType': 'lunch',
                'url': 'http://192.168.1.10:3000/p1.jpg',
                'thumbUrl': 'http://192.168.1.10:3000/p1-thumb.webp',
              },
              {
                'id': 'p2',
                'date': _date,
                'mealType': 'lunch',
                'url': 'http://192.168.1.10:3000/p2.jpg',
                'thumbUrl': 'http://192.168.1.10:3000/p2-thumb.webp',
              },
              {
                'id': 'p3',
                'date': _date,
                'mealType': 'lunch',
                'url': 'https://cdn.example.test/p3.jpg',
                'thumbUrl': 'https://cdn.example.test/p3-thumb.webp',
              },
            ],
          },
        ],
      }),
    );

    regenContainer.listen(mealStickerProvider('p1'), (_, _) {});
    regenContainer.listen(mealStickerProvider('p3'), (_, _) {});
    expect(await regenContainer.read(mealStickerProvider('p1').future), isNull);

    final livePhotos = regenContainer
        .read(bodyTraceControllerProvider)
        .summary!
        .byMeal
        .single
        .photos;
    for (final p in livePhotos) {
      regenCtrl.enqueueStickerRegeneration(p);
      regenCtrl.enqueueStickerRegeneration(p);
    }

    await Future<void>.delayed(const Duration(milliseconds: 90));
    await regenContainer.pump();

    expect(maxConcurrentDownloads, 1);
    expect(downloadedUris, [
      'http://192.168.1.10:3000/p1-thumb.webp',
      'http://192.168.1.10:3000/p2-thumb.webp',
      'https://cdn.example.test/p3-thumb.webp',
    ]);
    expect(
      await regenContainer.read(mealStickerProvider('p1').future),
      healedPng,
    );
    expect(
      await regenContainer.read(mealStickerProvider('p3').future),
      healedPng,
    );
    expect(await regenCtrl.readMealSticker('p2'), isNull);
    expect(regenCtrl.failedStickerRegenerationIds, {'p2'});

    // 3) Re-enqueuing failed p2 does not trigger another download loop.
    regenCtrl.enqueueStickerRegeneration(livePhotos[1]);
    await Future<void>.delayed(const Duration(milliseconds: 25));
    expect(downloadedUris, hasLength(3));

    // 4) Signing out clears session failure dedup & local sticker cache.
    await regenCtrl.signOut();
    expect(regenCtrl.failedStickerRegenerationIds, isEmpty);
  });
}
