import 'dart:async';
import 'dart:io';

import 'package:bodytrace_flutter/core/ai/deepseek_config.dart';
import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/cache/local_snapshot_cache_io.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/auth_models.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/models/profile_models.dart';
import 'package:bodytrace_flutter/core/models/supplement_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LocalSnapshotCache 存储、脱敏与账号隔离', () {
    test('内置 SHA-256 严格匹配标准测试向量', () {
      expect(
        sha256Hex(''),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        sha256Hex('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      // 56-byte input crosses the 55-byte single-block padding boundary (2 blocks).
      expect(
        sha256Hex('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
      // UTF-8 multi-byte characters hash deterministically to 64 hex chars.
      expect(sha256Hex('用户-林小禾').length, 64);
      expect(
        sha256Hex('https://www.aigcwe.com|user-1'),
        isNot(sha256Hex('https://www.aigcwe.com|user-2')),
      );
      expect(
        snapshotScopeHash('https://www.aigcwe.com/', 'u1'),
        snapshotScopeHash('https://www.aigcwe.com', 'u1'),
      );
    });

    for (final disk in [false, true]) {
      test('${disk ? "磁盘" : "内存"}快照按账号隔离，剥离带签名餐照 URL，并仅保留近 7 天', () async {
        Directory? tempDir;
        if (disk) {
          tempDir = await Directory.systemTemp.createTemp(
            'bodytrace_snapshot_test_',
          );
          addTearDown(() => tempDir!.delete(recursive: true));
        }
        final cache = disk
            ? DiskLocalSnapshotCache(supportDirectory: () async => tempDir!)
            : LocalSnapshotCache.memory();

        final today = BizDate.today();
        final summaries = <String, DailySummary>{};
        final supplements = <String, SupplementDashboard>{};
        for (var offset = 0; offset >= -9; offset--) {
          final date = BizDate.shift(today, offset);
          summaries[date] = DailySummary(
            date: date,
            totals: MacroTotals(
              calories: 1500 + offset.abs() * 10,
              protein: 110,
              carbs: 160,
              fat: 45,
            ),
            goals: const MacroTotals(
              calories: 1900,
              protein: 130,
              carbs: 185,
              fat: 55,
            ),
            byMeal: [
              MealGroup(
                mealType: MealType.lunch,
                label: '午餐',
                entries: [
                  MealEntry(
                    id: 'meal-$date',
                    date: date,
                    mealType: MealType.lunch,
                    name: '鸡胸肉沙拉',
                    grams: 220,
                    calories: 320,
                    protein: 36,
                    carbs: 18,
                    fat: 9,
                  ),
                ],
                photos: [
                  MealPhoto(
                    id: 'photo-$date',
                    date: date,
                    mealType: MealType.lunch,
                    url:
                        'https://cos.example.test/$date.jpg?q-signature=secret-url',
                    thumbUrl:
                        'https://cos.example.test/$date-thumb.jpg?q-signature=secret-thumb',
                    width: 800,
                    height: 800,
                    position: 0,
                  ),
                ],
              ),
            ],
          );
          supplements[date] = SupplementDashboard(
            date: date,
            today: today,
            supplements: const [
              SupplementItem(
                id: 'supp-1',
                name: '深海鱼油',
                defaultQuantity: 2,
                unit: '粒',
                mode: SupplementMode.scheduled,
                status: 'active',
                schedule: [
                  SupplementScheduleItem(
                    slot: SupplementSlot.lunch,
                    quantity: 2,
                  ),
                ],
              ),
            ],
            intakes: const [],
            windowIntakes: const [],
            recentDays: [
              SupplementRecentDay(
                date: date,
                planned: 1,
                completed: 1,
                taken: 1,
              ),
            ],
          );
        }

        final snapshotA = AccountSnapshot(
          origin: 'https://www.aigcwe.com',
          user: const AuthUser(
            id: 'user-a',
            name: '林小禾',
            phoneNumber: '+8613800138001',
            phoneNumberVerified: true,
          ),
          today: today,
          savedAtUtc: DateTime.now().toUtc().toIso8601String(),
          summariesByDate: summaries,
          supplementsByDate: supplements,
          goals: const DailyGoals(
            calories: 1850,
            protein: 135,
            carbs: 180,
            fat: 55,
          ),
          profile: const UserProfile(
            gender: 'female',
            heightCm: 168,
            weightKg: 66.2,
            targetWeightKg: 62.0,
          ),
          measurements: MeasurementDashboard(
            range: '30',
            entries: [
              MeasurementEntry(
                id: 'm-1',
                kind: MeasurementKind.weight,
                date: today,
                value: '66.20',
                version: 1,
              ),
            ],
            latestWeight: MeasurementEntry(
              id: 'm-1',
              kind: MeasurementKind.weight,
              date: today,
              value: '66.20',
              version: 1,
            ),
            latestBodyFat: null,
            latestBloodPressure: null,
            previousWeight: null,
            previousBodyFat: null,
            previousBloodPressure: null,
            targetWeightKg: 62.0,
            today: today,
          ),
          foods: const [
            FoodItem(
              id: 'food-1',
              name: '无糖豆浆',
              calories: 32,
              protein: 3.0,
              carbs: 1.5,
              fat: 1.6,
              isFavorite: true,
            ),
          ],
          foodsLoaded: true,
        );

        await cache.write('https://www.aigcwe.com', 'user-a', snapshotA);

        if (disk) {
          final hash = snapshotScopeHash('https://www.aigcwe.com', 'user-a');
          final file = File(
            '${tempDir!.path}/offline_snapshots/$hash/snapshot.json',
          );
          expect(await file.exists(), isTrue);
          final rawText = await file.readAsString();
          // Signed COS URLs must never be persisted.
          expect(rawText, isNot(contains('q-signature')));
          expect(rawText, isNot(contains('cos.example.test')));
        }

        final restored = await cache.readLatestForOrigin(
          'https://www.aigcwe.com/',
        );
        expect(restored, isNotNull);
        expect(restored!.user.id, 'user-a');
        expect(restored.profile.weightKg, 66.2);
        expect(restored.goals.calories, 1850);
        expect(restored.measurements?.latestWeight?.value, '66.20');
        expect(restored.foods.single.name, '无糖豆浆');
        expect(restored.foodsLoaded, isTrue);

        // At most 7 recent days retained; day -7/-8/-9 pruned.
        expect(restored.summariesByDate.length, 7);
        expect(restored.supplementsByDate.length, 7);
        expect(restored.summaryFor(today), isNotNull);
        expect(restored.summaryFor(BizDate.shift(today, -6)), isNotNull);
        expect(restored.summaryFor(BizDate.shift(today, -7)), isNull);

        // Photo metadata survives while remote signed URLs are stripped.
        final photo = restored.summaryFor(today)!.byMeal.single.photos.single;
        expect(photo.id, 'photo-$today');
        expect(photo.url, isEmpty);
        expect(photo.thumbUrl, isEmpty);

        // Different origin or different user cannot read user-a's snapshot.
        expect(
          await cache.readLatestForOrigin('https://other.example'),
          isNull,
        );
        expect(await cache.read('https://www.aigcwe.com', 'user-b'), isNull);

        // Corrupted JSON file safely degrades to null on disk.
        if (disk) {
          final hash = snapshotScopeHash('https://www.aigcwe.com', 'user-a');
          final file = File(
            '${tempDir!.path}/offline_snapshots/$hash/snapshot.json',
          );
          await file.writeAsString('{broken-json');
          expect(
            await cache.readLatestForOrigin('https://www.aigcwe.com'),
            isNull,
          );
        }

        await cache.clearAll();
        expect(
          await cache.readLatestForOrigin('https://www.aigcwe.com'),
          isNull,
        );
        if (disk) {
          expect(
            await Directory('${tempDir!.path}/offline_snapshots').exists(),
            isFalse,
          );
        }
      });
    }
  });

  group('弱网冷启动、切日缓存与安全清场', () {
    late Directory tempDir;
    late DiskLocalSnapshotCache snapshotCache;
    late MemoryKeyValueStore store;
    late AppPreferences prefs;
    late Dio dio;
    late BodyTraceApiClient api;
    late String today;
    late String yesterday;
    late FutureOr<Map<String, dynamic>?> Function(RequestOptions) reply;

    Map<String, dynamic> summaryPayload(
      String date, {
      required String mealName,
      required double calories,
      bool withPhoto = false,
    }) => {
      'date': date,
      'totals': {'calories': calories, 'protein': 42, 'carbs': 50, 'fat': 12},
      'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55},
      'byMeal': [
        {
          'mealType': 'lunch',
          'label': '午餐',
          'entries': [
            {
              'id': 'entry-$date',
              'date': date,
              'mealType': 'lunch',
              'name': mealName,
              'grams': 220,
              'calories': calories,
              'protein': 42,
              'carbs': 50,
              'fat': 12,
            },
          ],
          'photos': withPhoto
              ? [
                  {
                    'id': 'photo-$date',
                    'date': date,
                    'mealType': 'lunch',
                    'url': 'https://cos.example.test/p.jpg?q-signature=sig',
                    'thumbUrl':
                        'https://cos.example.test/t.jpg?q-signature=sig',
                    'width': 600,
                    'height': 600,
                    'position': 0,
                  },
                ]
              : <Map<String, dynamic>>[],
        },
      ],
    };

    DioException offlineError(RequestOptions request) => DioException(
      requestOptions: request,
      type: DioExceptionType.connectionError,
      message: 'Network unreachable',
    );

    DioException statusError(RequestOptions request, int status) =>
        DioException.badResponse(
          statusCode: status,
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: status),
        );

    BodyTraceController makeController() => BodyTraceController(
      secureStore: store,
      prefs: prefs,
      apiClient: api,
      stickerCache: StickerCacheStore.memory(),
      snapshotCache: snapshotCache,
      autoBootstrap: false,
    );

    setUp(() async {
      today = BizDate.today();
      yesterday = BizDate.shift(today, -1);
      tempDir = await Directory.systemTemp.createTemp(
        'bodytrace_offline_ctrl_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      snapshotCache = DiskLocalSnapshotCache(
        supportDirectory: () async => tempDir,
      );
      store = MemoryKeyValueStore();
      prefs = AppPreferences(null);
      dio = Dio();
      api = BodyTraceApiClient(baseUrl: AppConfig.defaultBaseUrl(), dio: dio);
      addTearDown(() => dio.close(force: true));

      reply = (request) {
        final date = request.queryParameters['date']?.toString() ?? today;
        return switch (request.path) {
          '/api/auth/sign-in/email' => {
            'token': 'tok-a',
            'user': {'id': 'user-a', 'name': '林小禾'},
          },
          '/api/auth/get-session' => {
            'user': {'id': 'user-a', 'name': '林小禾'},
          },
          '/api/auth/sign-out' => {'ok': true},
          '/api/v1/summary' => summaryPayload(
            date,
            mealName: date == today ? '鸡胸肉沙拉' : '昨日三文鱼',
            calories: date == today ? 420 : 510,
            withPhoto: date == today,
          ),
          '/api/v1/supplements' => {
            'date': date,
            'today': today,
            'supplements': [
              {
                'id': 's1',
                'name': '琥珀鱼油',
                'defaultQuantity': 2,
                'unit': '粒',
                'mode': 'scheduled',
                'status': 'active',
                'schedule': [
                  {'slot': 'lunch', 'quantity': 2},
                ],
              },
            ],
            'intakes': <Map<String, dynamic>>[],
            'windowIntakes': <Map<String, dynamic>>[],
            'recentDays': [
              {'date': date, 'planned': 1, 'completed': 0, 'taken': 0},
            ],
          },
          '/api/v1/goals' => {
            'goals': {
              'calories': 1900,
              'protein': 130,
              'carbs': 185,
              'fat': 55,
            },
          },
          '/api/v1/profile' => {
            'profile': {
              'gender': 'female',
              'heightCm': 168,
              'weightKg': 65.4,
              'targetWeightKg': 62.0,
            },
          },
          '/api/v1/measurements' => {
            'range': '30',
            'today': today,
            'entries': [
              {
                'id': 'w1',
                'kind': 'weight',
                'date': today,
                'value': '65.40',
                'version': 1,
              },
            ],
            'latest': {
              'weight': {
                'id': 'w1',
                'kind': 'weight',
                'date': today,
                'value': '65.40',
                'version': 1,
              },
            },
            'previous': <String, dynamic>{},
            'targetWeightKg': 62.0,
          },
          '/api/v1/foods' => {
            'foods': [
              {
                'id': 'f1',
                'name': '煎蛋',
                'calories': 155,
                'protein': 13,
                'carbs': 1,
                'fat': 11,
              },
            ],
          },
          '/api/v1/foods/recents' => {'foods': <Map<String, dynamic>>[]},
          '/api/v1/meals/recent' => {'meals': <Map<String, dynamic>>[]},
          '/api/v1/records' => {
            'ok': true,
            'cleared': {
              'mealEntries': 1,
              'measurements': 1,
              'mealPhotos': 1,
              'supplementIntakes': 0,
              'workoutLogs': 0,
            },
          },
          _ when request.method == 'DELETE' &&
              request.path.startsWith('/api/v1/meals/') => {'ok': true},
          _ => throw StateError('Unexpected path: ${request.path}'),
        };
      };

      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) async {
            try {
              final data = await reply(request);
              handler.resolve(
                Response(requestOptions: request, data: data, statusCode: 200),
              );
            } on DioException catch (error) {
              handler.reject(error);
            }
          },
        ),
      );
    });

    test('飞行模式冷启动已登录账号：秒开上次首页且不踢人，恢复网络后重连同步最新数据', () async {
      final first = makeController();
      addTearDown(first.dispose);
      await first.signInWithEmail(email: 'a@example.com', password: 'pw');
      await first.loadFoods();
      await first.flushSnapshotQueueForTest();

      // Restart in airplane mode: getSession blocks briefly then fails offline.
      final gate = Completer<void>();
      final onlineReply = reply;
      reply = (r) async {
        if (r.path == '/api/auth/get-session') {
          await gate.future;
        }
        throw offlineError(r);
      };

      final restarted = makeController();
      addTearDown(restarted.dispose);
      final bootFuture = restarted.bootstrap();

      // Wait until cached snapshot promotes state to live BEFORE network settles.
      while (restarted.state.mode != AppSessionMode.live) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(restarted.state.isOfflineCached, isTrue);
      expect(restarted.state.user?.id, 'user-a');
      expect(restarted.state.summary?.allEntries.single.name, '鸡胸肉沙拉');
      expect(restarted.state.summary?.byMeal.single.photos.single.url, isEmpty);
      expect(restarted.state.measurements?.latestWeight?.value, '65.40');
      expect(restarted.state.foods.single.name, '煎蛋');

      // Let offline error complete: must stay in live mode with token preserved.
      gate.complete();
      await bootFuture;
      expect(restarted.state.mode, AppSessionMode.live);
      expect(restarted.state.isOfflineCached, isTrue);
      expect(restarted.state.errorMessage, isNull);
      expect(await store.read(StorageKeys.authToken), 'tok-a');

      // Restore network with updated server meal & reconnect.
      reply = (r) {
        if (r.path == '/api/v1/summary') {
          return summaryPayload(today, mealName: '云端最新炙烤三文鱼', calories: 580);
        }
        return onlineReply(r);
      };
      final ok = await restarted.reconnectSession();
      expect(ok, isTrue);
      expect(restarted.state.mode, AppSessionMode.live);
      expect(restarted.state.isOfflineCached, isFalse);
      expect(restarted.state.summary?.allEntries.single.name, '云端最新炙烤三文鱼');
    });

    test('服务端返回 401：彻底清除本地 Token、AI Key 与离线快照文件并回到登录页', () async {
      final first = makeController();
      addTearDown(first.dispose);
      await first.signInWithEmail(email: 'a@example.com', password: 'pw');
      await first.setAiConfig(
        DeepSeekConfig(userId: 'user-a', apiKey: 'sk-test-key'),
      );
      await first.flushSnapshotQueueForTest();

      final snapshotsDir = Directory('${tempDir.path}/offline_snapshots');
      expect(await snapshotsDir.exists(), isTrue);

      reply = (r) => throw statusError(r, 401);
      final restarted = makeController();
      addTearDown(restarted.dispose);
      await restarted.bootstrap();

      expect(restarted.state.mode, AppSessionMode.signedOut);
      expect(restarted.state.isOfflineCached, isFalse);
      expect(restarted.state.hasSavedSession, isFalse);
      expect(await store.read(StorageKeys.authToken), isNull);
      expect(await store.read(StorageKeys.deepSeekConfig), isNull);
      expect(await snapshotsDir.exists(), isFalse);
    });

    test('服务端 get-session 返回 null：同样彻底清除 Token 与离线快照文件并回登录页', () async {
      final first = makeController();
      addTearDown(first.dispose);
      await first.signInWithEmail(email: 'a@example.com', password: 'pw');
      await first.flushSnapshotQueueForTest();

      final snapshotsDir = Directory('${tempDir.path}/offline_snapshots');
      expect(await snapshotsDir.exists(), isTrue);

      reply = (r) => r.path == '/api/auth/get-session' ? null : <String, dynamic>{};
      final restarted = makeController();
      addTearDown(restarted.dispose);
      await restarted.bootstrap();

      expect(restarted.state.mode, AppSessionMode.signedOut);
      expect(restarted.state.isOfflineCached, isFalse);
      expect(restarted.state.hasSavedSession, isFalse);
      expect(await store.read(StorageKeys.authToken), isNull);
      expect(await snapshotsDir.exists(), isFalse);
    });

    test('退出登录、切换账号、切换 origin 与清空记录后本地快照均无残留', () async {
      final snapshotsDir = Directory('${tempDir.path}/offline_snapshots');

      // 1) Sign out clears snapshot directory completely.
      final c1 = makeController();
      addTearDown(c1.dispose);
      await c1.signInWithEmail(email: 'a@example.com', password: 'pw');
      await c1.flushSnapshotQueueForTest();
      expect(await snapshotsDir.exists(), isTrue);
      await c1.signOut();
      expect(await snapshotsDir.exists(), isFalse);

      // 2) Switching account leaves zero files from account A.
      await c1.signInWithEmail(email: 'a@example.com', password: 'pw');
      await c1.flushSnapshotQueueForTest();
      final hashA = snapshotScopeHash(AppConfig.defaultBaseUrl(), 'user-a');
      expect(
        await Directory('${snapshotsDir.path}/$hashA').exists(),
        isTrue,
      );

      final baseReply = reply;
      reply = (r) {
        if (r.path == '/api/auth/sign-in/email') {
          return {
            'token': 'tok-b',
            'user': {'id': 'user-b', 'name': '陈小川'},
          };
        }
        return baseReply(r);
      };
      await c1.signInWithEmail(email: 'b@example.com', password: 'pw');
      await c1.flushSnapshotQueueForTest();
      final hashB = snapshotScopeHash(AppConfig.defaultBaseUrl(), 'user-b');
      expect(
        await Directory('${snapshotsDir.path}/$hashA').exists(),
        isFalse,
      );
      expect(
        await Directory('${snapshotsDir.path}/$hashB').exists(),
        isTrue,
      );

      // 3) Clearing all records immediately deletes account B's snapshot file.
      await c1.clearAllRecords();
      expect(
        await Directory('${snapshotsDir.path}/$hashB').exists(),
        isFalse,
      );

      // 4) Re-sync then switch server origin clears entire snapshot directory.
      await c1.refreshAll();
      expect(
        await Directory('${snapshotsDir.path}/$hashB').exists(),
        isTrue,
      );
      await c1.updateBaseUrl('https://staging.example.com');
      expect(await snapshotsDir.exists(), isFalse);
    });

    test('selectDate 切日命中缓存不白屏，断网时保留缓存并弹轻提示', () async {
      final ctrl = makeController();
      addTearDown(ctrl.dispose);
      await ctrl.signInWithEmail(email: 'a@example.com', password: 'pw');
      await ctrl.selectDate(yesterday);
      expect(ctrl.state.summary?.allEntries.single.name, '昨日三文鱼');
      await ctrl.selectDate(today);
      expect(ctrl.state.summary?.allEntries.single.name, '鸡胸肉沙拉');

      // Go offline and switch back to cached yesterday.
      final gate = Completer<void>();
      reply = (r) async {
        await gate.future;
        throw offlineError(r);
      };

      final loadYesterday = ctrl.selectDate(yesterday);
      // Cached yesterday is displayed immediately while busy refreshing.
      expect(ctrl.state.selectedDate, yesterday);
      expect(ctrl.state.busy, isTrue);
      expect(ctrl.state.summary?.date, yesterday);
      expect(ctrl.state.summary?.allEntries.single.name, '昨日三文鱼');
      expect(ctrl.state.supplements?.date, yesterday);

      gate.complete();
      await loadYesterday;
      // Offline failure keeps cached data intact and emits lightweight notice.
      expect(ctrl.state.busy, isFalse);
      expect(ctrl.state.summary?.allEntries.single.name, '昨日三文鱼');
      expect(ctrl.state.errorMessage, isNull);
      expect(ctrl.state.offlineNotice?.message, '暂时无法刷新最新数据');

      // Switching to an uncached date clears stale day data and shows error.
      final twoDaysAgo = BizDate.shift(today, -2);
      await ctrl.selectDate(twoDaysAgo);
      expect(ctrl.state.selectedDate, twoDaysAgo);
      expect(ctrl.state.summary, isNull);
      expect(ctrl.state.errorMessage, isNotEmpty);
    });

    test('bootstrap 后台校验挂起期间手动重连先成功，迟到旧超时不会把状态打回离线', () async {
      final first = makeController();
      addTearDown(first.dispose);
      await first.signInWithEmail(email: 'a@example.com', password: 'pw');
      await first.flushSnapshotQueueForTest();

      final onlineReply = reply;
      final staleGetSessionGate = Completer<void>();
      var getSessionCalls = 0;
      reply = (r) async {
        if (r.path == '/api/auth/get-session') {
          getSessionCalls++;
          if (getSessionCalls == 1) {
            await staleGetSessionGate.future;
            throw offlineError(r);
          }
        }
        return onlineReply(r);
      };

      final restarted = makeController();
      addTearDown(restarted.dispose);
      final bootFuture = restarted.bootstrap();
      while (restarted.state.mode != AppSessionMode.live) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(restarted.state.isOfflineCached, isTrue);

      // User manually retries and succeeds while the initial boot check is still hanging.
      final ok = await restarted.reconnectSession();
      expect(ok, isTrue);
      expect(restarted.state.isOfflineCached, isFalse);

      // Late failure from the superseded initial boot check must be ignored.
      staleGetSessionGate.complete();
      await bootFuture;
      expect(restarted.state.mode, AppSessionMode.live);
      expect(restarted.state.isOfflineCached, isFalse);
      expect(restarted.state.busy, isFalse);
    });

    test('左滑延迟删餐提交成功后快照同步更新，离线重启不会复活已删条目', () async {
      var deleted = false;
      final baseReply = reply;
      reply = (r) {
        if (r.method == 'DELETE' && r.path == '/api/v1/meals/entry-$today') {
          deleted = true;
          return {'ok': true};
        }
        if (r.path == '/api/v1/summary' && deleted) {
          return {
            'date': today,
            'totals': {'calories': 0, 'protein': 0, 'carbs': 0, 'fat': 0},
            'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55},
            'byMeal': [
              {
                'mealType': 'lunch',
                'label': '午餐',
                'entries': <Map<String, dynamic>>[],
                'photos': <Map<String, dynamic>>[],
              },
            ],
          };
        }
        return baseReply(r);
      };

      final ctrl = makeController();
      addTearDown(ctrl.dispose);
      await ctrl.signInWithEmail(email: 'a@example.com', password: 'pw');
      final entry = ctrl.state.summary!.allEntries.single;

      expect(ctrl.stageDeleteMealEntry(entry), isTrue);
      await ctrl.flushPendingMealDeletion();
      await ctrl.flushSnapshotQueueForTest();
      expect(ctrl.state.summary!.allEntries, isEmpty);

      // Cold start offline: deleted entry must NOT reappear from stale snapshot.
      reply = (r) => throw offlineError(r);
      final restarted = makeController();
      addTearDown(restarted.dispose);
      await restarted.bootstrap();
      expect(restarted.state.mode, AppSessionMode.live);
      expect(restarted.state.isOfflineCached, isTrue);
      expect(restarted.state.summary?.allEntries, isEmpty);
    });

    test('离线态下切日联网拉到新数据会同步更新内存快照，切走再切回不回退旧值', () async {
      final first = makeController();
      addTearDown(first.dispose);
      await first.signInWithEmail(email: 'a@example.com', password: 'pw');
      await first.selectDate(yesterday);
      await first.selectDate(today);
      await first.flushSnapshotQueueForTest();

      final onlineReply = reply;
      reply = (r) => throw offlineError(r);
      final restarted = makeController();
      addTearDown(restarted.dispose);
      await restarted.bootstrap();
      expect(restarted.state.isOfflineCached, isTrue);

      // Network recovers only when switching to yesterday.
      reply = (r) {
        if (r.path == '/api/v1/summary' && r.queryParameters['date'] == yesterday) {
          return summaryPayload(yesterday, mealName: '昨日云端新菜', calories: 640);
        }
        return onlineReply(r);
      };
      await restarted.selectDate(yesterday);
      expect(restarted.state.summary?.allEntries.single.name, '昨日云端新菜');

      // Go offline again, switch to today and back to yesterday: keeps updated meal.
      reply = (r) => throw offlineError(r);
      await restarted.selectDate(today);
      await restarted.selectDate(yesterday);
      expect(restarted.state.summary?.allEntries.single.name, '昨日云端新菜');
    });

    testWidgets('无快照冷启动断网停在登录页，展示重连卡片，恢复网络一键回到主页', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await store.write(StorageKeys.authToken, 'tok-a');
      final onlineReply = reply;
      reply = (r) => throw offlineError(r);

      final ctrl = BodyTraceController(
        secureStore: store,
        prefs: prefs,
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
          child: const BodyTraceApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('saved-session-reconnect-card')), findsOneWidget);
      expect(find.text('检测到上次登录会话'), findsOneWidget);
      expect(find.text('点击重试连接'), findsOneWidget);
      expect(await store.read(StorageKeys.authToken), 'tok-a');

      // Restore network and tap reconnect without re-entering phone/OTP.
      reply = onlineReply;
      await tester.tap(find.text('点击重试连接'));
      await tester.pumpAndSettle();

      expect(ctrl.state.mode, AppSessionMode.live);
      expect(ctrl.state.isOfflineCached, isFalse);
      expect(
        find.byKey(const ValueKey('journal-date-picker-trigger')),
        findsOneWidget,
      );
      expect(find.text('鸡胸肉沙拉'), findsOneWidget);
      expect(find.byKey(const Key('offline-cache-banner')), findsNothing);
    });

    testWidgets('飞行模式有快照秒开首页显示顶部离线胶囊条，恢复网络点击重试后消失', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Prime memory snapshot (including a meal photo whose COS URL gets stripped).
      final memCache = LocalSnapshotCache.memory();
      await tester.runAsync(() async {
        final primer = BodyTraceController(
          secureStore: store,
          prefs: prefs,
          apiClient: api,
          stickerCache: StickerCacheStore.memory(),
          snapshotCache: memCache,
          autoBootstrap: false,
        );
        await primer.signInWithEmail(email: 'a@example.com', password: 'pw');
        await primer.selectDate(yesterday);
        await primer.selectDate(today);
        await primer.flushSnapshotQueueForTest();
        primer.dispose();
      });

      // Cold start offline with cached snapshot.
      final onlineReply = reply;
      reply = (r) => throw offlineError(r);

      final ctrl = BodyTraceController(
        secureStore: store,
        prefs: prefs,
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: memCache,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
          child: const BodyTraceApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('offline-cache-banner')), findsOneWidget);
      expect(find.text('当前离线，展示上次同步内容'), findsOneWidget);
      expect(find.text('重试连接'), findsOneWidget);
      expect(find.text('鸡胸肉沙拉'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tapping Retry while still offline stays in offline mode with feedback.
      await tester.tap(find.text('重试连接'));
      await tester.pumpAndSettle();
      expect(ctrl.state.isOfflineCached, isTrue);
      expect(find.text('暂未连上服务器，已继续展示上次同步内容。'), findsOneWidget);

      // Switching to cached yesterday while offline keeps yesterday's data and shows notice.
      await tester.runAsync(() => ctrl.selectDate(yesterday));
      await tester.pumpAndSettle();
      expect(find.text('昨日三文鱼'), findsOneWidget);
      expect(find.text('暂时无法刷新最新数据'), findsOneWidget);

      // Restore network and tap Retry on the top pill banner.
      reply = (r) {
        if (r.path == '/api/v1/summary') {
          return summaryPayload(
            ctrl.state.selectedDate,
            mealName: '恢复联网新菜品',
            calories: 610,
          );
        }
        return onlineReply(r);
      };
      await tester.tap(find.text('重试连接'));
      await tester.pumpAndSettle();

      expect(ctrl.state.isOfflineCached, isFalse);
      expect(find.byKey(const Key('offline-cache-banner')), findsNothing);
      expect(find.text('恢复联网新菜品'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('跨日离线冷启动今日无缓存时显示温和引导，不崩溃且可回看昨日缓存', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final memCache = LocalSnapshotCache.memory();
      await store.write(StorageKeys.authToken, 'tok-a');
      await memCache.write(
        AppConfig.defaultBaseUrl(),
        'user-a',
        AccountSnapshot(
          origin: AppConfig.defaultBaseUrl(),
          user: const AuthUser(id: 'user-a', name: '林小禾'),
          today: yesterday,
          savedAtUtc: DateTime.now().toUtc().toIso8601String(),
          summariesByDate: {
            yesterday: DailySummary.fromJson(
              summaryPayload(yesterday, mealName: '昨日三文鱼', calories: 510),
            ),
          },
          goals: DailyGoals.defaults,
        ),
      );

      reply = (r) => throw offlineError(r);
      final ctrl = BodyTraceController(
        secureStore: store,
        prefs: prefs,
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: memCache,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
          child: const BodyTraceApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(ctrl.state.mode, AppSessionMode.live);
      expect(ctrl.state.isOfflineCached, isTrue);
      expect(find.byKey(const Key('offline-cache-banner')), findsOneWidget);
      expect(find.text('今日暂无离线缓存'), findsOneWidget);

      await tester.runAsync(() => ctrl.selectDate(yesterday));
      await tester.pumpAndSettle();
      expect(find.text('昨日三文鱼'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
