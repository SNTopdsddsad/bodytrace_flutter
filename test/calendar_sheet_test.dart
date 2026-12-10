import 'dart:async';

import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/theme/bodytrace_tokens.dart';
import 'package:bodytrace_flutter/core/widgets/bodytrace_calendar_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 用于测试控制器日历记录日期查询与缓存失效逻辑的轻量桩 API。
class _StubCalendarApi extends BodyTraceApiClient {
  _StubCalendarApi({required this.today})
    : super(baseUrl: 'https://www.aigcwe.com');

  final String today;
  int trendsCallCount = 0;
  int allMeasurementsCallCount = 0;
  bool failTrends = false;
  bool failAllMeasurements = false;
  Set<String> serverMealRecordedDates = <String>{};
  List<Map<String, dynamic>> serverAllMeasurements = <Map<String, dynamic>>[];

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
          'set-auth-token': ['cal-live-token'],
        }),
        data: {
          'token': 'cal-live-token',
          'user': {
            'id': 'user-cal',
            'name': '日历测试用户',
            'phoneNumber': '+8613800138099',
            'phoneNumberVerified': true,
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
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async => getCancellable(path, queryParameters: queryParameters);

  @override
  Future<dynamic> getCancellable(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    if (path == '/api/v1/trends') {
      trendsCallCount++;
      if (failTrends) {
        throw const ApiException(message: '趋势服务暂时不可用', statusCode: 503);
      }
      final days = (queryParameters?['days'] as int?) ?? 180;
      return {
        'days': days,
        'trends': [
          for (final date in serverMealRecordedDates)
            {
              'date': date,
              'calories': 1200,
              'protein': 80,
              'carbs': 120,
              'fat': 40,
              'hasMealEntries': true,
              'goalCalories': 1900,
            },
        ],
      };
    }
    if (path == '/api/v1/measurements') {
      final range = (queryParameters?['range'] as String?) ?? '30';
      if (range == 'all') {
        allMeasurementsCallCount++;
        if (failAllMeasurements) {
          throw const ApiException(message: '测量服务暂时不可用', statusCode: 503);
        }
        return {
          'range': 'all',
          'today': today,
          'entries': serverAllMeasurements,
          'targetWeightKg': 58.0,
        };
      }
      return {
        'range': range,
        'today': today,
        'entries': <dynamic>[],
        'targetWeightKg': 58.0,
      };
    }
    if (path == '/api/v1/summary') {
      return {
        'date': (queryParameters?['date'] as String?) ?? today,
        'totals': {'calories': 0, 'protein': 0, 'carbs': 0, 'fat': 0},
        'goals': {'calories': 1900, 'protein': 130, 'carbs': 185, 'fat': 55},
        'byMeal': <dynamic>[],
      };
    }
    if (path == '/api/v1/supplements') {
      return {
        'date': (queryParameters?['date'] as String?) ?? today,
        'today': today,
        'supplements': <dynamic>[],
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
      return {
        'profile': {
          'gender': 'female',
          'heightCm': 166.0,
          'weightKg': 60.0,
          'targetWeightKg': 56.0,
        },
      };
    }
    if (path == '/api/v1/meals/recent') return {'meals': <dynamic>[]};
    if (path == '/api/v1/foods' || path == '/api/v1/foods/recents') {
      return {'foods': <dynamic>[]};
    }
    return {'ok': true};
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('方案 B 粉彩氛围底部日历抽屉（BodyTraceCalendarSheet）', () {
    testWidgets('全中文网格、有记录圆点、未来日期禁用与预览后炭黑确认按钮完整闭环', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      String? pickedResult;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    pickedResult = await pickPastBizDate(
                      ctx,
                      initialDate: '2026-12-10',
                      today: '2026-12-10',
                      wash: AmbientWash.green,
                      recordedDates: const {'2026-12-10', '2026-12-08'},
                      recordedLabel: '有饮食记录',
                      confirmVerb: '查看',
                    );
                  },
                  child: const Text('打开日历'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开日历'));
      await tester.pumpAndSettle();

      // 彻底替换原生 Material DatePickerDialog，使用自定义手账底部抽屉。
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(find.byKey(const ValueKey('bodytrace-calendar-sheet')), findsOneWidget);

      // 全中文星期表头（周一至周日）与中文年月标题。
      for (final wk in const ['一', '二', '三', '四', '五', '六', '日']) {
        expect(find.text(wk), findsOneWidget);
      }
      expect(find.text('2026年12月'), findsOneWidget);
      expect(find.text('12月10日 · 周四'), findsOneWidget);
      expect(find.text('当日有记录'), findsOneWidget);
      expect(find.text('有饮食记录'), findsOneWidget);

      // 有记录圆点仅在有记录的日期上渲染。
      expect(find.byKey(const ValueKey('calendar-dot-2026-12-10')), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-dot-2026-12-08')), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-dot-2026-12-07')), findsNothing);

      // 点击未来日期（12月12日）必须无效，不改变预览标题与确认文案。
      await tester.tap(find.byKey(const ValueKey('calendar-day-2026-12-12')));
      await tester.pumpAndSettle();
      expect(find.text('12月10日 · 周四'), findsOneWidget);
      expect(find.text('查看 12月10日'), findsOneWidget);

      // 点击无记录的历史日期（12月7日）预览切换为「3 天前」「当日暂无记录」，出现「回今天」。
      await tester.tap(find.byKey(const ValueKey('calendar-day-2026-12-07')));
      await tester.pumpAndSettle();
      expect(find.text('12月7日 · 周一'), findsOneWidget);
      expect(find.text('3 天前'), findsOneWidget);
      expect(find.text('当日暂无记录'), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-jump-today')), findsOneWidget);

      // 点击有记录的历史日期（12月8日）预览显示「2 天前」「当日有记录」与「前天」。
      await tester.tap(find.byKey(const ValueKey('calendar-day-2026-12-08')));
      await tester.pumpAndSettle();
      expect(find.text('12月8日 · 周二'), findsOneWidget);
      expect(find.text('前天'), findsOneWidget);
      expect(find.text('当日有记录'), findsOneWidget);
      expect(find.text('查看 12月8日'), findsOneWidget);

      // 点底部炭黑确认按钮收起并返回选中业务日期。
      await tester.tap(find.byKey(const ValueKey('calendar-confirm-button')));
      await tester.pumpAndSettle();
      expect(pickedResult, '2026-12-08');
      expect(tester.takeException(), isNull);
    });

    testWidgets('支持异步补齐历史有记录圆点、年月网格跨年快选与「回今天」跳转', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 667);
      addTearDown(tester.view.reset);

      final loaderCompleter = Completer<Set<String>>();
      String? pickedResult;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    pickedResult = await pickPastBizDate(
                      ctx,
                      initialDate: '2026-12-09',
                      today: '2026-12-10',
                      wash: AmbientWash.peach,
                      recordedDates: const {'2026-12-10'},
                      loadRecordedDates: () => loaderCompleter.future,
                      recordedLabel: '有体脂率记录',
                      confirmVerb: '确认',
                    );
                  },
                  child: const Text('打开暗夜日历'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开暗夜日历'));
      await tester.pumpAndSettle();

      // 异步记录未返回前显示柔和同步中，且不影响用户操作。
      expect(find.text('同步记录中…'), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-dot-2026-12-09')), findsNothing);

      // 异步补齐返回：当前日立即亮起圆点与「当日有记录」。
      loaderCompleter.complete(const {'2026-12-09', '2025-11-05'});
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('calendar-dot-2026-12-09')), findsOneWidget);
      expect(find.text('当日有记录'), findsOneWidget);

      // 打开年月快选，切到 2025 年 11 月，选择 2025-11-05。
      await tester.tap(find.byKey(const ValueKey('calendar-month-year-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('calendar-ym-picker')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('calendar-year-2025')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('calendar-month-2025-11')));
      await tester.pumpAndSettle();

      expect(find.text('2025年11月'), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-dot-2025-11-05')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('calendar-day-2025-11-05')));
      await tester.pumpAndSettle();
      expect(find.text('2025年11月5日 · 周三'), findsOneWidget);
      expect(find.text('确认 2025年11月5日'), findsOneWidget);

      // 点击「回今天」应一键切回 2026 年 12 月并选中今天，再确认返回。
      await tester.tap(find.byKey(const ValueKey('calendar-jump-today')));
      await tester.pumpAndSettle();
      expect(find.text('2026年12月'), findsOneWidget);
      expect(find.text('12月10日 · 周四'), findsOneWidget);
      expect(find.text('今天'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('calendar-confirm-button')));
      await tester.pumpAndSettle();
      expect(pickedResult, '2026-12-10');
      expect(tester.takeException(), isNull);
    });

    testWidgets('关闭按钮返回 null，且异常的异步 loader 静默降级不抛错', (tester) async {
      String? pickedResult = 'unchanged';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    pickedResult = await pickPastBizDate(
                      ctx,
                      initialDate: '2026-12-20', // 误传未来日期自动钳位到 today
                      today: '2026-12-10',
                      wash: AmbientWash.yellow,
                      recordedDates: const {'2026-12-08'},
                      loadRecordedDates: () => Future<Set<String>>.error(
                        Exception('network down'),
                      ),
                    );
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      // 未来初始日期自动钳位到 today，且首帧记录圆点保留。
      expect(find.text('12月10日 · 周四'), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-dot-2026-12-08')), findsOneWidget);
      expect(find.text('当日暂无记录'), findsOneWidget);

      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(pickedResult, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('控制器日历有记录日期查询、缓存与会话清场隔离', () {
    test('演示模式与在线模式下饮食及身体指标记录日期缓存命中、降级与登出清场', () async {
      final today = BizDate.today();
      final d5 = BizDate.shift(today, -5);
      final d45 = BizDate.shift(today, -45);

      final api = _StubCalendarApi(today: today)
        ..serverMealRecordedDates = {d5, d45}
        ..serverAllMeasurements = [
          {
            'id': 'm-w-1',
            'kind': 'weight',
            'date': d45,
            'value': '62.50',
            'version': 1,
            'createdAt': '${d45}T00:00:00.000Z',
            'updatedAt': '${d45}T00:00:00.000Z',
          },
          {
            'id': 'm-bf-1',
            'kind': 'bodyFat',
            'date': d5,
            'value': '21.40',
            'version': 1,
            'createdAt': '${d5}T00:00:00.000Z',
            'updatedAt': '${d5}T00:00:00.000Z',
          },
        ];

      final ctrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        prefs: AppPreferences(null),
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        autoBootstrap: false,
      );
      addTearDown(ctrl.dispose);

      // 1. 演示模式直接读取本地演示日，零网络请求。
      ctrl.enterDemoMode();
      final demoMeals = await ctrl.loadRecordedMealDates();
      expect(demoMeals, contains(today));
      expect(api.trendsCallCount, 0);
      final demoWeights = await ctrl.loadRecordedMeasurementDates(
        MeasurementKind.weight,
      );
      expect(demoWeights, isNotEmpty);
      expect(api.allMeasurementsCallCount, 0);

      // 2. 登录在线态后加载 180 天饮食记录并命中缓存。
      await ctrl.signInWithPhoneOtp(phone: '+8613800138099', code: '123456');
      final liveMeals1 = await ctrl.loadRecordedMealDates();
      expect(liveMeals1, containsAll([d5, d45]));
      expect(api.trendsCallCount, 1);

      final liveMeals2 = await ctrl.loadRecordedMealDates();
      expect(liveMeals2, containsAll([d5, d45]));
      expect(api.trendsCallCount, 1);

      // 3. 在线加载全量身体指标并按 kind 隔离缓存（二次读取不同 kind 复用同一份全量缓存）。
      final weightDates = await ctrl.loadRecordedMeasurementDates(
        MeasurementKind.weight,
      );
      final fatDates = await ctrl.loadRecordedMeasurementDates(
        MeasurementKind.bodyFat,
      );
      expect(weightDates, contains(d45));
      expect(weightDates, isNot(contains(d5)));
      expect(fatDates, contains(d5));
      expect(fatDates, isNot(contains(d45)));
      expect(api.allMeasurementsCallCount, 1);

      // 4. 登出后必须彻底清空日历记录缓存，绝不跨会话泄露旧账号日期。
      await ctrl.signOut();
      expect(ctrl.peekRecordedMealDates(), isEmpty);
      expect(ctrl.peekRecordedMeasurementDates(MeasurementKind.weight), isEmpty);

      // 5. 再次登录遇网络异常时静默降级返回空集而不抛异常。
      api.failTrends = true;
      api.failAllMeasurements = true;
      await ctrl.signInWithPhoneOtp(phone: '+8613800138099', code: '123456');
      expect(await ctrl.loadRecordedMealDates(), isEmpty);
      expect(
        await ctrl.loadRecordedMeasurementDates(MeasurementKind.weight),
        isEmpty,
      );
    });
  });
}
