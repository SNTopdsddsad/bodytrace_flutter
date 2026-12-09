import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bodytrace_flutter/core/ai/deepseek_config.dart';
import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/legal/legal_documents.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/models/profile_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_models.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_provider.dart';
import 'package:bodytrace_flutter/core/notifications/supplement_reminder_service.dart';
import 'package:bodytrace_flutter/core/repositories/bodytrace_repository.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/auth/login_screen.dart';
import 'package:bodytrace_flutter/features/legal/legal_document_screen.dart';
import 'package:bodytrace_flutter/features/profile/profile_screen.dart';
import 'package:bodytrace_flutter/features/profile/profile_settings_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this.handler);

  final Future<ResponseBody> Function(
    RequestOptions options,
    Future<void>? cancelFuture,
  ) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options, cancelFuture);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(
  Object body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      ...?headers,
    },
  );
}

class _StubLegalDio with DioMixin implements Dio {
  _StubLegalDio(this._onGet) {
    options = BaseOptions();
  }

  final Future<dynamic> Function(String path) _onGet;
  int getCalls = 0;

  @override
  Future<Response<T>> get<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) async {
    getCalls++;
    final payload = await _onGet(path);
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: payload as T,
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeNotificationGateway implements LocalNotificationGateway {
  _FakeNotificationGateway()
    : currentPermission = ReminderPermissionStatus.granted;

  ReminderPermissionStatus currentPermission;
  int cancelAllCalls = 0;
  final Map<int, ScheduledSupplementNotification> scheduled = {};

  @override
  bool get isSupported => true;

  @override
  Future<void> initialize({
    required void Function(String? payload) onNotificationTap,
  }) async {}

  @override
  Future<String?> getLaunchPayload() async => null;

  @override
  Future<ReminderPermissionStatus> checkPermission({
    required bool previouslyPrompted,
  }) async =>
      currentPermission;

  @override
  Future<bool> requestPermission() async {
    currentPermission = ReminderPermissionStatus.granted;
    return true;
  }

  @override
  Future<bool> openSystemSettings() async => true;

  @override
  Future<Set<int>> pendingIds() async => Set<int>.of(scheduled.keys);

  @override
  Future<void> schedule(ScheduledSupplementNotification notification) async {
    scheduled[notification.id] = notification;
  }

  @override
  Future<void> cancel(int id) async {
    scheduled.remove(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    scheduled.clear();
  }
}

class _StubStep02Api extends BodyTraceApiClient {
  _StubStep02Api({
    this.deletionRestoredAt,
    this.failAccountDelete = false,
    this.failNextProfileGet = false,
  }) : super(baseUrl: 'https://www.aigcwe.com');

  static const String userId = 'user-step02';
  static const String userName = '林小禾';
  static const String phoneNumber = '+8613800138000';
  static const String email = 'phone+13800138000@phone.bodytrace.invalid';

  String? deletionRestoredAt;
  bool failAccountDelete;
  bool failNextProfileGet;
  int deleteAccountCalls = 0;
  String? lastDeleteBearerToken;
  final List<Map<String, dynamic>> putProfileBodies = [];

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final today = BizDate.today();
    if (path == '/api/auth/get-session') {
      return {
        'user': {
          'id': userId,
          'name': userName,
          'phoneNumber': phoneNumber,
          'phoneNumberVerified': true,
          'email': email,
        },
      };
    }
    if (path == '/api/v1/summary') {
      final date = (queryParameters?['date'] as String?) ?? today;
      return {
        'date': date,
        'totals': {'calories': 320, 'protein': 25, 'carbs': 30, 'fat': 10},
        'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55},
        'byMeal': [
          {
            'mealType': 'lunch',
            'label': '午餐',
            'entries': [
              {
                'id': 'meal-1',
                'date': date,
                'mealType': 'lunch',
                'name': '鸡胸肉沙拉',
                'grams': 220,
                'calories': 320,
                'protein': 25,
                'carbs': 30,
                'fat': 10,
              },
            ],
            'photos': <dynamic>[],
          },
        ],
      };
    }
    if (path == '/api/v1/measurements') {
      return {
        'range': '30',
        'today': today,
        'entries': [
          {
            'id': 'meas-1',
            'kind': 'weight',
            'date': today,
            'time': '08:00',
            'value': '61.50',
            'version': 1,
          },
        ],
        'latestWeight': {
          'id': 'meas-1',
          'kind': 'weight',
          'date': today,
          'time': '08:00',
          'value': '61.50',
          'version': 1,
        },
        'targetWeightKg': 58.0,
      };
    }
    if (path == '/api/v1/supplements') {
      final date = (queryParameters?['date'] as String?) ?? today;
      return {
        'date': date,
        'today': today,
        'supplements': [
          {
            'id': 'supp-omega',
            'name': '深海鱼油',
            'defaultQuantity': 2,
            'unit': '粒',
            'mode': 'scheduled',
            'status': 'active',
            'schedule': [
              {'slot': 'lunch', 'quantity': 2},
            ],
          },
        ],
        'intakes': <dynamic>[],
        'windowIntakes': <dynamic>[],
        'recentDays': <dynamic>[],
      };
    }
    if (path == '/api/v1/goals') {
      return {
        'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55},
      };
    }
    if (path == '/api/v1/profile') {
      if (failNextProfileGet) {
        failNextProfileGet = false;
        throw const ApiException(message: '网络抖动，档案加载失败。', statusCode: 503);
      }
      return {
        'profile': {
          'gender': 'female',
          'heightCm': 166.0,
          'weightKg': 61.5,
          'targetWeightKg': 58.0,
          'deletionRestoredAt': deletionRestoredAt,
        },
      };
    }
    if (path == '/api/v1/meals/recent') {
      return {'meals': <dynamic>[]};
    }
    if (path == '/api/v1/foods' || path == '/api/v1/foods/recents') {
      return {'foods': <dynamic>[]};
    }
    return {'ok': true};
  }

  @override
  Future<Response<dynamic>> postWithResponse(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/phone-number/verify') {
      return Response<dynamic>(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        headers: Headers.fromMap({
          'set-auth-token': ['live-restored-token-123'],
        }),
        data: {
          'token': 'live-restored-token-123',
          'user': {
            'id': userId,
            'name': userName,
            'phoneNumber': phoneNumber,
            'phoneNumberVerified': true,
            'email': email,
          },
        },
      );
    }
    return Response<dynamic>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {'ok': true},
    );
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    return {'ok': true};
  }

  @override
  Future<dynamic> put(String path, {Object? data}) async {
    final map = Map<String, dynamic>.from(data as Map);
    if (path == '/api/v1/profile') {
      putProfileBodies.add(map);
      return {
        'profile': {
          ...map,
          'weightKg': 61.5,
          'deletionRestoredAt': deletionRestoredAt,
        },
      };
    }
    return {'ok': true};
  }

  @override
  Future<dynamic> delete(String path, {Object? data}) async {
    if (path == '/api/v1/account') {
      deleteAccountCalls++;
      lastDeleteBearerToken = bearerToken;
      if (failAccountDelete) {
        throw const ApiException(
          message: '注销服务暂时不可用，请稍后重试。',
          statusCode: 503,
        );
      }
      return {
        'ok': true,
        'graceDays': 7,
        'deletionRequestedAt': '2026-12-09T14:00:00.000Z',
        'effectiveAt': '2026-12-16T14:00:00.000Z',
      };
    }
    return {'ok': true};
  }
}

void _configureIphoneViewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
}

Future<void> _scrollToAndTap(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Step 02 · 默认隐藏未上线 Pro 筹备占位入口', () {
    testWidgets('默认构建下我的页与设置页均隐藏 Pro 筹备中横条，显式传入非 preview 档位可正常渲染', (
      tester,
    ) async {
      _configureIphoneViewport(tester);
      expect(AppConfig.enableProPreview, isFalse);

      final controller = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        prefs: AppPreferences(null),
        autoBootstrap: false,
      )..enterDemoMode();

      final container = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => controller),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: ProfileScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('筹备中'), findsNothing);
      expect(find.textContaining('BodyTrace Pro'), findsNothing);

      // 进入设置与账号页，验证 Pro 筹备中卡片项同样隐藏，且演示模式下不展示注销账号入口。
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();

      expect(find.text('设置与账号'), findsOneWidget);
      expect(find.textContaining('筹备中'), findsNothing);
      expect(find.text('BodyTrace Pro 会员计划'), findsNothing);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-privacy-tile')),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('settings-delete-account-tile')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('settings-privacy-tile')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings-terms-tile')),
        findsOneWidget,
      );

      // 显式指定非 preview 档位（如 Phase 3C 开放后 free / active）仍可正常渲染。
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            key: const ValueKey('pro-free-app'),
            theme: AppTheme.light(),
            home: const Scaffold(
              body: ProfileScreen(proTier: ProfileProTier.free),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('加入 BodyTrace Pro 手账计划'), findsOneWidget);
    });
  });

  group('Step 02 · 登录页与设置页《隐私政策》《用户协议》（离线兜底 + 云端动态覆盖）', () {
    test('LegalDocuments 契约、DELETE /api/v1/account HTTP 头与 UserProfile PUT 只读字段排除', () async {
      const profile = UserProfile(
        gender: 'female',
        heightCm: 165,
        weightKg: 58.2,
        targetWeightKg: 54.0,
        deletionRestoredAt: '2026-12-09T14:00:00.000Z',
      );
      final putJson = profile.toPutJson();
      expect(putJson, {
        'gender': 'female',
        'heightCm': 165.0,
        'targetWeightKg': 54.0,
      });
      expect(putJson.containsKey('weightKg'), isFalse);
      expect(putJson.containsKey('deletionRestoredAt'), isFalse);
      expect(
        profile.copyWith(targetWeightKg: 53.5).deletionRestoredAt,
        '2026-12-09T14:00:00.000Z',
      );

      expect(
        LegalDocuments.tryParseApiPayload({'privacy': {}}, LegalDocType.privacy),
        isNull,
      );

      // 验证真实 BodyTraceApiClient 调用 DELETE /api/v1/account 携带 Bearer 且绝不伪造 Origin 头
      RequestOptions? capturedOptions;
      final dio = Dio(
        BaseOptions(
          baseUrl: 'https://www.aigcwe.com',
          headers: {'Origin': 'https://evil.example.test'},
        ),
      );
      dio.httpClientAdapter = _FakeHttpClientAdapter((options, _) async {
        capturedOptions = options;
        return _jsonResponse({
          'ok': true,
          'graceDays': 7,
          'deletionRequestedAt': '2026-12-09T14:00:00.000Z',
          'effectiveAt': '2026-12-16T14:00:00.000Z',
        });
      });
      final api = BodyTraceApiClient(
        baseUrl: 'https://www.aigcwe.com',
        dio: dio,
      )..setBearerToken('mobile-bearer-xyz');
      final repo = BodyTraceRepository(api);
      final res = await repo.requestAccountDeletion();
      expect(res.graceDays, 7);
      expect(res.effectiveAt, '2026-12-16T14:00:00.000Z');
      expect(capturedOptions, isNotNull);
      expect(capturedOptions!.method, 'DELETE');
      expect(capturedOptions!.uri.path, '/api/v1/account');
      expect(
        capturedOptions!.headers['Authorization'],
        'Bearer mobile-bearer-xyz',
      );
      expect(capturedOptions!.headers.containsKey('Origin'), isFalse);
      expect(capturedOptions!.headers.containsKey('origin'), isFalse);
    });

    testWidgets('登录页合规链接在离线失败时零白屏展示本机内置隐私政策与用户协议', (tester) async {
      _configureIphoneViewport(tester);
      final offlineDio = _StubLegalDio((path) async {
        throw DioException.connectionError(
          requestOptions: RequestOptions(path: path),
          reason: 'offline',
        );
      });

      final controller = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        prefs: AppPreferences(null),
        autoBootstrap: false,
      );
      final container = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => controller),
          legalDioOverrideProvider.overrideWithValue(offlineDio),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('登录即表示阅读并同意'), findsOneWidget);

      // 1. 打开《隐私政策》（离线兜底）
      await _scrollToAndTap(
        tester,
        find.byKey(const ValueKey('login-privacy-link')),
      );
      expect(find.text('本机内置'), findsOneWidget);
      expect(find.text('BodyTrace 隐私政策'), findsOneWidget);
      expect(find.textContaining('xuwudi404@outlook.com'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('legal-back-button')));
      await tester.pumpAndSettle();

      // 2. 打开《用户协议》（离线兜底，滚动查看 7 天冷静期章节）
      await _scrollToAndTap(
        tester,
        find.byKey(const ValueKey('login-terms-link')),
      );
      expect(find.text('本机内置'), findsOneWidget);
      expect(find.text('BodyTrace 用户协议'), findsOneWidget);
      while (find.textContaining('冷静期').evaluate().isEmpty) {
        await tester.drag(find.byType(ListView), const Offset(0, -420));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('冷静期'), findsWidgets);
    });

    testWidgets('设置与账号页点击隐私政策与用户协议可拉取 /api/v1/legal 云端动态文本', (
      tester,
    ) async {
      _configureIphoneViewport(tester);
      final cloudDio = _StubLegalDio((path) async {
        expect(path, endsWith('/api/v1/legal'));
        return {
          'updatedAt': '2026-12-10',
          'operatorName': 'BodyTrace（aigcwe.com）',
          'contactEmail': 'xuwudi404@outlook.com',
          'privacy': {
            'title': 'BodyTrace 隐私政策（云端修订版）',
            'effectiveDate': '2026-12-09',
            'updatedAt': '2026-12-10',
            'sections': [
              {
                'heading': '一、云端动态同步条款',
                'paragraphs': ['本机 BYOK AI API Key 仅保存在设备安全存储中，绝不上传服务端。'],
              },
            ],
          },
          'terms': {
            'title': 'BodyTrace 用户协议（云端修订版）',
            'effectiveDate': '2026-12-09',
            'updatedAt': '2026-12-10',
            'sections': [
              {
                'heading': '一、7 天冷静期与非医疗声明',
                'paragraphs': ['申请注销后享有 7 天冷静期，营养与热量数据仅供日常健康参考。'],
              },
            ],
          },
        };
      });

      final controller = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        prefs: AppPreferences(null),
        autoBootstrap: false,
      )..enterDemoMode();
      final container = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => controller),
          legalDioOverrideProvider.overrideWithValue(cloudDio),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ProfileSettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-privacy-tile')),
      );
      expect(find.text('云端同步'), findsOneWidget);
      expect(find.text('BodyTrace 隐私政策（云端修订版）'), findsOneWidget);
      expect(
        find.text('本机 BYOK AI API Key 仅保存在设备安全存储中，绝不上传服务端。'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('legal-back-button')));
      await tester.pumpAndSettle();

      await _scrollToAndTap(
        tester,
        find.byKey(const ValueKey('settings-terms-tile')),
      );
      expect(find.text('云端同步'), findsOneWidget);
      expect(find.text('BodyTrace 用户协议（云端修订版）'), findsOneWidget);
      expect(find.text('申请注销后享有 7 天冷静期，营养与热量数据仅供日常健康参考。'), findsOneWidget);
      expect(cloudDio.getCalls, 2);
    });

    testWidgets(
      'LegalDocumentScreen 真实 Dio 适配器：不泄露 Authorization 头，支持 didUpdateWidget 与 dispose 取消',
      (tester) async {
        _configureIphoneViewport(tester);
        final capturedRequests = <RequestOptions>[];
        final pendingCompleters = <Completer<ResponseBody>>[];
        var cancelledCount = 0;

        final realDio = Dio();
        realDio.httpClientAdapter = _FakeHttpClientAdapter((
          options,
          cancelFuture,
        ) {
          capturedRequests.add(options);
          final completer = Completer<ResponseBody>();
          pendingCompleters.add(completer);
          cancelFuture?.then((_) {
            cancelledCount++;
            if (!completer.isCompleted) {
              completer.completeError(
                DioException.requestCancelled(
                  requestOptions: options,
                  reason: 'disposed_or_updated',
                ),
              );
            }
          });
          return completer.future;
        });

        final secureStore = MemoryKeyValueStore();
        await secureStore.write(StorageKeys.authToken, 'secret-token');
        final api = _StubStep02Api();
        final controller = BodyTraceController(
          secureStore: secureStore,
          prefs: AppPreferences(null),
          apiClient: api,
          stickerCache: StickerCacheStore.memory(),
          snapshotCache: LocalSnapshotCache.memory(),
          autoBootstrap: false,
        );
        final container = ProviderContainer(
          overrides: [
            bodyTraceControllerProvider.overrideWith((_) => controller),
          ],
        );
        addTearDown(container.dispose);
        await controller.bootstrap();

        // 1. 挂载 privacy，请求尚在途中时 didUpdateWidget 切为 terms -> 旧请求被取消
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: LegalDocumentScreen(
                docType: LegalDocType.privacy,
                dioOverride: realDio,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 20));
        expect(capturedRequests, hasLength(1));
        expect(
          capturedRequests.first.headers.containsKey('Authorization'),
          isFalse,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: LegalDocumentScreen(
                docType: LegalDocType.terms,
                dioOverride: realDio,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 20));
        expect(cancelledCount, 1);
        expect(capturedRequests, hasLength(2));

        // 2. 请求仍在途中时卸载组件 -> CancelToken 立即取消且后续完成不触发 setState 报错
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 20));
        expect(cancelledCount, 2);
      },
    );
  });

  group('Step 02 · 7 天冷静期两步勾选注销流程与冷静期重登自动恢复', () {
    testWidgets(
      '两步勾选注销调用 DELETE /api/v1/account，清空令牌/AI Key/贴纸/离线快照/本地提醒并退回登录页',
      (tester) async {
        _configureIphoneViewport(tester);
        final api = _StubStep02Api();
        final secureStore = MemoryKeyValueStore();
        final stickerCache = StickerCacheStore.memory();
        final snapshotCache = LocalSnapshotCache.memory();
        final reminderGateway = _FakeNotificationGateway();
        final prefs = AppPreferences(null);

        await secureStore.write(StorageKeys.authToken, 'live-session-token');
        await secureStore.write(
          StorageKeys.deepSeekConfig,
          DeepSeekConfig(
            userId: _StubStep02Api.userId,
            apiKey: 'sk-user-secret-key',
          ).encode(),
        );

        final controller = BodyTraceController(
          secureStore: secureStore,
          prefs: prefs,
          apiClient: api,
          stickerCache: stickerCache,
          snapshotCache: snapshotCache,
          autoBootstrap: false,
        );

        final container = ProviderContainer(
          overrides: [
            bodyTraceControllerProvider.overrideWith((_) => controller),
            localNotificationGatewayProvider.overrideWithValue(reminderGateway),
            reminderAppPreferencesProvider.overrideWithValue(prefs),
            reminderClockProvider.overrideWithValue(
              () => DateTime.utc(2026, 12, 9, 1, 0),
            ),
          ],
        );
        addTearDown(container.dispose);

        await controller.bootstrap();
        await controller.flushSnapshotQueueForTest();

        expect(controller.state.mode, AppSessionMode.live);
        expect(controller.state.deepSeekKeyConfigured, isTrue);

        // 预置贴纸缓存与待核对餐照缓存、离线快照以及已开启的本地补剂提醒
        final owner = controller.photoOwner!;
        await stickerCache.writeSticker(
          owner,
          'photo-1',
          Uint8List.fromList([1, 2, 3, 4]),
        );
        await stickerCache.writePending(
          owner,
          (
            requestId: 'req-1',
            date: controller.state.today,
            mealType: MealType.lunch,
          ),
          Uint8List.fromList([5, 6, 7, 8]),
        );
        expect(
          await snapshotCache.readLatestForOrigin('https://www.aigcwe.com'),
          isNotNull,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const BodyTraceApp(),
          ),
        );
        await tester.pumpAndSettle();

        // 开启补剂本地提醒，确认系统闹钟已排期
        final reminderCtrl = container.read(
          supplementReminderControllerProvider.notifier,
        );
        await reminderCtrl.flushQueueForTest();
        final enabled = await reminderCtrl.setMasterEnabled(true);
        expect(enabled, isTrue);
        expect(reminderGateway.scheduled, isNotEmpty);

        // 切到「我的」页 -> 点击右上角「设置」
        await tester.tap(find.text('我的'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('设置'));
        await tester.pumpAndSettle();

        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('settings-delete-account-tile')),
        );

        // 弹层渲染三项冷静期规则，展示脱敏手机号且绝不泄露 .invalid 占位邮箱
        expect(find.text('进入 7 天注销冷静期'), findsOneWidget);
        expect(find.textContaining('138****8000'), findsOneWidget);
        expect(find.textContaining('.invalid'), findsNothing);

        // 第一步：未勾选前确认按钮处于禁用态，点击不会触发 DELETE /api/v1/account
        final confirmBtnFinder = find.byKey(
          const ValueKey('account-delete-confirm-btn'),
        );
        final beforeCheckBtn = tester.widget<TextButton>(confirmBtnFinder);
        expect(beforeCheckBtn.onPressed, isNull);
        await tester.tap(confirmBtnFinder, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(api.deleteAccountCalls, 0);

        // 第二步：勾选已知晓规则 -> 确认按钮激活 -> 提交注销
        await tester.tap(
          find.byKey(const ValueKey('account-delete-ack-checkbox')),
        );
        await tester.pumpAndSettle();
        final afterCheckBtn = tester.widget<TextButton>(confirmBtnFinder);
        expect(afterCheckBtn.onPressed, isNotNull);

        await tester.tap(confirmBtnFinder);
        await tester.pumpAndSettle();
        await reminderCtrl.flushQueueForTest();

        // 验证 DELETE /api/v1/account 已携带当前会话令牌发起
        expect(api.deleteAccountCalls, 1);
        expect(api.lastDeleteBearerToken, 'live-session-token');

        // 验证本机敏感凭证、贴纸缓存、离线快照与本地提醒全部清除
        expect(await secureStore.read(StorageKeys.authToken), isNull);
        expect(await secureStore.read(StorageKeys.deepSeekConfig), isNull);
        expect(await stickerCache.readSticker(owner, 'photo-1'), isNull);
        expect(await stickerCache.listPending(owner), isEmpty);
        expect(
          await snapshotCache.readLatestForOrigin('https://www.aigcwe.com'),
          isNull,
        );
        expect(reminderGateway.cancelAllCalls, greaterThanOrEqualTo(1));
        expect(reminderGateway.scheduled, isEmpty);

        // 验证已切回登录页并展示 7 天冷静期提示文案
        expect(controller.state.mode, AppSessionMode.signedOut);
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(
          find.text('注销申请已提交：7 天内不登录将正式注销，期间重新登录可自动恢复账号。'),
          findsOneWidget,
        );
      },
    );

    test(
      'DELETE /api/v1/account 503 失败且会话仍有效时：无损回滚待撤销饮食/指标记录并保留本机密钥',
      () async {
        final api = _StubStep02Api(failAccountDelete: true);
        final secureStore = MemoryKeyValueStore();
        await secureStore.write(StorageKeys.authToken, 'keep-alive-token');
        await secureStore.write(
          StorageKeys.deepSeekConfig,
          DeepSeekConfig(
            userId: _StubStep02Api.userId,
            apiKey: 'sk-keep-alive',
          ).encode(),
        );

        final controller = BodyTraceController(
          secureStore: secureStore,
          prefs: AppPreferences(null),
          apiClient: api,
          stickerCache: StickerCacheStore.memory(),
          snapshotCache: LocalSnapshotCache.memory(),
          mealDeleteUndoWindow: const Duration(minutes: 5),
          autoBootstrap: false,
        );
        addTearDown(controller.dispose);

        await controller.bootstrap();
        expect(controller.state.mode, AppSessionMode.live);

        // 构造待撤销的饮食与体重记录，确保申请注销失败后本地条目无损回滚、不与服务端失步
        final meal = controller.state.summary!.byMeal.first.entries.single;
        final weight = controller.state.measurements!.entries.single;
        expect(controller.stageDeleteMealEntry(meal), isTrue);
        expect(controller.stageDeleteMeasurement(weight), isTrue);
        expect(controller.state.summary!.byMeal.first.entries, isEmpty);
        expect(controller.state.measurements!.entries, isEmpty);

        await expectLater(
          controller.requestAccountDeletion(),
          throwsA(isA<ApiException>()),
        );

        expect(controller.state.mode, AppSessionMode.live);
        expect(controller.state.pendingMealDeletion, isNull);
        expect(controller.state.pendingMeasurementDeletion, isNull);
        expect(
          controller.state.summary!.byMeal.first.entries.single.id,
          'meal-1',
        );
        expect(controller.state.measurements!.entries.single.id, 'meas-1');
        expect(
          await secureStore.read(StorageKeys.authToken),
          'keep-alive-token',
        );
        expect(await secureStore.read(StorageKeys.deepSeekConfig), isNotNull);
      },
    );

    test(
      '真实 BodyTraceApiClient：DELETE /api/v1/account 超时后复核会话已吊销及 401 重试均彻底清理 pending 餐照并展示冷静期文案',
      () async {
        final today = BizDate.today();

        Future<void> verifyReconciledDeletion({
          required bool simulate401Retry,
        }) async {
          var sessionRevokedOnServer = simulate401Retry;
          final dio = Dio(BaseOptions(baseUrl: 'https://www.aigcwe.com'));
          dio.httpClientAdapter = _FakeHttpClientAdapter((options, _) async {
            final path = options.uri.path;
            final method = options.method.toUpperCase();
            if (method == 'GET' && path == '/api/auth/get-session') {
              if (sessionRevokedOnServer) {
                return _jsonResponse({'session': null, 'user': null});
              }
              return _jsonResponse({
                'user': {
                  'id': 'u-reconcile',
                  'name': '林小禾',
                  'phoneNumber': '+8613800138000',
                  'phoneNumberVerified': true,
                },
              });
            }
            if (method == 'DELETE' && path == '/api/v1/account') {
              if (simulate401Retry) {
                return _jsonResponse(
                  {'error': 'Unauthorized'},
                  statusCode: 401,
                );
              }
              // 服务端已提交注销并吊销会话，但响应在网络传输中超时丢失
              sessionRevokedOnServer = true;
              throw DioException.receiveTimeout(
                timeout: const Duration(seconds: 20),
                requestOptions: options,
              );
            }
            if (method == 'GET' && path == '/api/v1/summary') {
              return _jsonResponse({
                'date': today,
                'totals': {'calories': 0, 'protein': 0, 'carbs': 0, 'fat': 0},
                'goals': {
                  'calories': 1900,
                  'protein': 130,
                  'carbs': 185,
                  'fat': 55,
                },
                'byMeal': <dynamic>[],
              });
            }
            if (method == 'GET' && path == '/api/v1/measurements') {
              return _jsonResponse({
                'range': '30',
                'today': today,
                'entries': <dynamic>[],
              });
            }
            if (method == 'GET' && path == '/api/v1/supplements') {
              return _jsonResponse({
                'date': today,
                'today': today,
                'supplements': <dynamic>[],
                'intakes': <dynamic>[],
                'windowIntakes': <dynamic>[],
                'recentDays': <dynamic>[],
              });
            }
            if (method == 'GET' && path == '/api/v1/goals') {
              return _jsonResponse({
                'goals': {
                  'calories': 1900,
                  'protein': 130,
                  'carbs': 185,
                  'fat': 55,
                },
              });
            }
            if (method == 'GET' && path == '/api/v1/profile') {
              return _jsonResponse({
                'profile': {
                  'gender': 'female',
                  'heightCm': 165.0,
                  'targetWeightKg': 55.0,
                },
              });
            }
            return _jsonResponse({'meals': <dynamic>[], 'foods': <dynamic>[]});
          });

          final secureStore = MemoryKeyValueStore();
          final stickerCache = StickerCacheStore.memory();
          final snapshotCache = LocalSnapshotCache.memory();
          await secureStore.write(StorageKeys.authToken, 'reconcile-token');
          await secureStore.write(
            StorageKeys.deepSeekConfig,
            DeepSeekConfig(
              userId: 'u-reconcile',
              apiKey: 'sk-reconcile',
            ).encode(),
          );

          // 若模拟 401 重试，启动时先让 get-session 正常登录，随后置为服务端已吊销
          sessionRevokedOnServer = false;
          final controller = BodyTraceController(
            secureStore: secureStore,
            prefs: AppPreferences(null),
            apiClient: BodyTraceApiClient(
              baseUrl: 'https://www.aigcwe.com',
              dio: dio,
            ),
            stickerCache: stickerCache,
            snapshotCache: snapshotCache,
            autoBootstrap: false,
          );
          addTearDown(controller.dispose);

          await controller.bootstrap();
          await controller.flushSnapshotQueueForTest();
          expect(controller.state.mode, AppSessionMode.live);

          final owner = controller.photoOwner!;
          await stickerCache.writePending(
            owner,
            (requestId: 'req-raw', date: today, mealType: MealType.dinner),
            Uint8List.fromList([9, 8, 7]),
          );
          await stickerCache.writeSticker(
            owner,
            'photo-2',
            Uint8List.fromList([1, 2, 3]),
          );
          sessionRevokedOnServer = simulate401Retry;

          final res = await controller.requestAccountDeletion();
          expect(res.graceDays, 7);
          expect(controller.state.mode, AppSessionMode.signedOut);
          expect(
            controller.state.errorMessage,
            '注销申请已提交：7 天内不登录将正式注销，期间重新登录可自动恢复账号。',
          );
          expect(await secureStore.read(StorageKeys.authToken), isNull);
          expect(await secureStore.read(StorageKeys.deepSeekConfig), isNull);
          expect(await stickerCache.listPending(owner), isEmpty);
          expect(await stickerCache.readSticker(owner, 'photo-2'), isNull);
          expect(
            await snapshotCache.readLatestForOrigin('https://www.aigcwe.com'),
            isNull,
          );
        }

        await verifyReconciledDeletion(simulate401Retry: false);
        await verifyReconciledDeletion(simulate401Retry: true);
      },
    );

    testWidgets(
      '7 天冷静期内重新登录（含弱网首刷失败补发）仅消费一次欢迎恢复提示，refreshAll 与 bootstrap 重启绝不重复弹窗',
      (tester) async {
        _configureIphoneViewport(tester);
        final fixedNow = DateTime.utc(2026, 12, 11, 10, 5, 0);
        const restoredIso = '2026-12-11T10:04:42.000Z';
        // 首次登录时故意让第一次 GET /api/v1/profile 因弱网失败，验证后续重试刷新仍能补发恢复提示
        final api = _StubStep02Api(
          deletionRestoredAt: restoredIso,
          failNextProfileGet: true,
        );
        final secureStore = MemoryKeyValueStore();
        final prefs = AppPreferences(null);
        final controller = BodyTraceController(
          secureStore: secureStore,
          prefs: prefs,
          apiClient: api,
          stickerCache: StickerCacheStore.memory(),
          snapshotCache: LocalSnapshotCache.memory(),
          nowUtc: () => fixedNow,
          autoBootstrap: false,
        );
        final container = ProviderContainer(
          overrides: [
            bodyTraceControllerProvider.overrideWith((_) => controller),
            localNotificationGatewayProvider.overrideWithValue(
              _FakeNotificationGateway(),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const BodyTraceApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(LoginScreen), findsOneWidget);

        // 1. 弱网下登录：首刷 profile 失败，尚无恢复提示
        await controller.signInWithPhoneOtp(
          phone: '+8613800138000',
          code: '123456',
        );
        await tester.pump();
        expect(find.byType(AppShell), findsOneWidget);
        expect(find.text('欢迎回来，已自动撤销注销申请'), findsNothing);

        // 2. 网络恢复后触发 refreshAll() -> 补发欢迎恢复提示一次
        await controller.refreshAll();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('欢迎回来，已自动撤销注销申请'), findsOneWidget);
        expect(controller.state.accountRestoredNotice, isNull);

        // 等待 Toast 入场动画结束并走完 3 秒展示计时器自然退场
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.text('欢迎回来，已自动撤销注销申请'), findsNothing);

        // 3. 10 分钟窗口内再次下拉刷新 refreshAll() -> 绝不重复弹出
        await controller.refreshAll();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('欢迎回来，已自动撤销注销申请'), findsNothing);
        expect(controller.state.accountRestoredNotice, isNull);

        // 4. 10 分钟窗口内模拟冷启动 bootstrap()（复用同一 prefs）-> 绝不重复弹出
        final restartedController = BodyTraceController(
          secureStore: secureStore,
          prefs: prefs,
          apiClient: api,
          stickerCache: StickerCacheStore.memory(),
          snapshotCache: LocalSnapshotCache.memory(),
          nowUtc: () => fixedNow,
          autoBootstrap: false,
        );
        addTearDown(restartedController.dispose);
        await restartedController.bootstrap();
        expect(restartedController.state.mode, AppSessionMode.live);
        expect(restartedController.state.accountRestoredNotice, isNull);

        // 5. 顺带验证恢复后编辑个人资料 PUT /api/v1/profile 不回传 weightKg 与 deletionRestoredAt
        await controller.saveProfile(
          controller.state.profile.copyWith(targetWeightKg: 57.5),
        );
        expect(api.putProfileBodies, hasLength(1));
        expect(api.putProfileBodies.single, {
          'gender': 'female',
          'heightCm': 166.0,
          'targetWeightKg': 57.5,
        });

        // 6. 超过 10 分钟窗口的历史 deletionRestoredAt 不会误报
        expect(
          BodyTraceController.isRecentAccountRestoration(
            '2026-12-09T10:00:00.000Z',
            nowUtc: fixedNow,
          ),
          isFalse,
        );
      },
    );
  });
}
