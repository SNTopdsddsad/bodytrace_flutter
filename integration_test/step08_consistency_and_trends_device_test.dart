import 'dart:async';
import 'dart:io' show Platform;

import 'package:bodytrace_flutter/core/ai/deepseek_config.dart';
import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/models/trend_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/theme/bodytrace_tokens.dart';
import 'package:bodytrace_flutter/core/widgets/journal_form_widgets.dart';
import 'package:bodytrace_flutter/features/body/body_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/features/trends/diet_trends_screen.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

class _Step08DeviceApi extends BodyTraceApiClient {
  _Step08DeviceApi({required this.today})
    : super(baseUrl: 'https://api.example.test');

  final String today;
  final List<Map<String, dynamic>> serverEntries = [];
  final List<String> createRequestIds = [];
  Completer<void>? holdNextCreate;
  bool failNextCreateWithRawError = false;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/get-session') {
      return {
        'user': {'id': 'u-step08-device', 'name': '真机巡检账号'},
      };
    }
    if (path == '/api/v1/summary') {
      return {
        'date': queryParameters?['date'] ?? today,
        'byMeal': const <dynamic>[],
        'totals': const {'calories': 0, 'protein': 0, 'carbs': 0, 'fat': 0},
        'goals': const {
          'calories': 2000,
          'protein': 125,
          'carbs': 250,
          'fat': 55,
        },
      };
    }
    if (path == '/api/v1/supplements') {
      return {
        'date': queryParameters?['date'] ?? today,
        'today': today,
        'supplements': const <dynamic>[],
        'intakes': const <dynamic>[],
        'recentDays': const <dynamic>[],
      };
    }
    if (path == '/api/v1/goals') {
      return {
        'goals': const {
          'calories': 2000,
          'protein': 125,
          'carbs': 250,
          'fat': 55,
        },
      };
    }
    if (path == '/api/v1/profile') {
      final sortedW = [...serverEntries.where((e) => e['kind'] == 'weight')]
        ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
      final latestKg = sortedW.isEmpty
          ? 75.0
          : double.tryParse(sortedW.first['value'].toString()) ?? 75.0;
      return {
        'profile': {
          'gender': 'female',
          'heightCm': 166.0,
          'weightKg': latestKg,
          'targetWeightKg': 70.0,
        },
      };
    }
    if (path == '/api/v1/meals/recent') {
      return {'meals': const <dynamic>[]};
    }
    if (path == '/api/v1/foods') {
      return {'foods': const <dynamic>[]};
    }
    if (path == '/api/v1/workouts') {
      return {
        'date': queryParameters?['date'] ?? today,
        'today': today,
        'exercises': const <dynamic>[],
        'dayLogs': const <dynamic>[],
        'weekReview': {
          'weekStart': today,
          'weekEnd': today,
          'trainedDays': 0,
          'totalSets': 0,
          'totalVolumeKg': 0,
          'entries': const <dynamic>[],
        },
      };
    }
    if (path == '/api/v1/measurements') {
      final range = (queryParameters?['range'] ?? '30').toString();
      final days = switch (range) {
        '7' => 7,
        '30' => 30,
        '90' => 90,
        _ => null,
      };
      final cutoff = days == null ? null : BizDate.shift(today, -(days - 1));
      final sorted = [...serverEntries]
        ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
      final visible = cutoff == null
          ? sorted
          : sorted
                .where((e) => (e['date'] as String).compareTo(cutoff) >= 0)
                .toList();
      final weights = sorted.where((e) => e['kind'] == 'weight').toList();
      return {
        'range': range,
        'entries': visible,
        'latest': {
          'weight': weights.firstOrNull,
          'bodyFat': null,
          'bloodPressure': null,
        },
        'previous': {
          'weight': weights.length > 1 ? weights[1] : null,
          'bodyFat': null,
          'bloodPressure': null,
        },
        'targetWeightKg': 70.0,
        'legacyWeightKg': null,
        'today': today,
        'timeZone': 'Asia/Shanghai',
      };
    }
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/v1/measurements') {
      final body = data! as Map<String, dynamic>;
      createRequestIds.add(body['requestId'] as String);
      final gate = holdNextCreate;
      if (gate != null) {
        holdNextCreate = null;
        await gate.future;
      }
      if (failNextCreateWithRawError) {
        failNextCreateWithRawError = false;
        throw StateError('raw socket broken pipe');
      }
      final m = Map<String, dynamic>.from(
        body['measurement'] as Map<String, dynamic>,
      );
      final created = <String, dynamic>{
        'id': 'm-dev-${serverEntries.length + 1}',
        ...m,
        'version': 1,
      };
      serverEntries.insert(0, created);
      return {'entry': created};
    }
    return <String, dynamic>{};
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Step 08 · 真机视觉/异常一致性、90天营养趋势、全部身体历史与真实体重进度实测',
    (tester) async {
      expect(
        !kIsWeb && (Platform.isIOS || Platform.isAndroid),
        isTrue,
        reason: '本用例需在 iOS 或 Android 真机运行',
      );
      binding.reportData = <String, dynamic>{
        'platform': Platform.operatingSystem,
      };

      // 1. 语义令牌与异常脱敏基线
      const tokens = BodyTraceTokens.light;
      expect(tokens.macroCarbs, tokens.honey);
      expect(tokens.macroProtein, tokens.sage);
      expect(tokens.macroFat, tokens.peach);
      expect(tokens.calorieOver, tokens.coral);
      expect(tokens.calorieInRange, tokens.sage);
      expect(
        formatUserError(
          StateError('DioException [connection error]'),
          fallback: '网络开小差了，请稍后重试。',
        ),
        '网络开小差了，请稍后重试。',
      );
      expect(formatUserError(AiError('密钥无效')), '密钥无效');

      // 2. 真机安全区、悬浮 Toast 避让 Dock 与无框底部确认弹层（零 AlertDialog）
      final demoCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        autoBootstrap: false,
      )..enterDemoMode();

      final demoScope = ProviderContainer(
        overrides: [bodyTraceControllerProvider.overrideWith((_) => demoCtrl)],
      );
      addTearDown(demoScope.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: demoScope,
          child: MaterialApp(
            theme: AppTheme.light(),
            debugShowCheckedModeBanner: false,
            home: const AppShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final mq = MediaQuery.of(tester.element(find.byType(AppShell)));
      binding.reportData!['screenSize'] =
          '${mq.size.width.toStringAsFixed(0)}x${mq.size.height.toStringAsFixed(0)}';
      binding.reportData!['safeArea'] =
          'top=${mq.padding.top},bottom=${mq.padding.bottom}';

      await tester.tap(find.text('补剂'));
      await tester.pumpAndSettle();

      final innerCtx = tester.element(find.text('每日补剂').first);
      showBodyTraceToast(innerCtx, '真机悬浮提示避让 Dock 实测', isError: true);
      await tester.pumpAndSettle();

      final dockCaptureBtn = find.byIcon(Icons.add_rounded).last;
      final snackBottom = tester.getBottomLeft(find.byType(SnackBar)).dy;
      final dockTop = tester.getTopLeft(dockCaptureBtn).dy;
      expect(
        snackBottom,
        lessThan(dockTop),
        reason: '真机悬浮 Toast ($snackBottom) 必须位于底部 Dock 按钮 ($dockTop) 之上',
      );
      ScaffoldMessenger.of(innerCtx).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      bool? confirmResult;
      unawaited(
        showBodyTraceConfirmSheet(
          innerCtx,
          title: '删除测试确认',
          description: '真机底部圆角确认弹层替代原生 AlertDialog。',
          confirmLabel: '确认删除',
          cancelLabel: '先保留',
          destructive: true,
        ).then((v) => confirmResult = v),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('删除测试确认'), findsOneWidget);
      await tester.tap(find.text('先保留'));
      await tester.pumpAndSettle();
      expect(confirmResult, isFalse);

      // 3. 真机营养趋势页：90 天左右箭头步进、70%–100% 达标判定、历史分段目标与下拉刷新
      final today = BizDate.today();
      var trendLoads = 0;
      List<TrendPoint> build90Points() => [
        for (var i = -89; i <= 0; i++)
          () {
            final d = BizDate.shift(today, i);
            if (i == -2) {
              return TrendPoint(
                d,
                const MacroTotals(
                  calories: 1800,
                  protein: 110,
                  carbs: 200,
                  fat: 60,
                ),
                true,
                1600,
              );
            }
            if (i == -1) {
              return TrendPoint(
                d,
                const MacroTotals(
                  calories: 50,
                  protein: 1,
                  carbs: 8,
                  fat: 1,
                ),
                true,
                2000,
              );
            }
            if (i == 0) {
              return TrendPoint(
                d,
                const MacroTotals(
                  calories: 1850,
                  protein: 130,
                  carbs: 210,
                  fat: 54,
                ),
                true,
                2000,
              );
            }
            return TrendPoint(d, MacroTotals.zero, false, 2000);
          }(),
      ];

      final trendCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        autoBootstrap: false,
      )..enterDemoMode();

      final trendScope = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => trendCtrl),
          dietTrendsProvider.overrideWith((ref, query) async {
            trendLoads++;
            return DietTrendsResponse(query.$1, build90Points());
          }),
        ],
      );
      addTearDown(trendScope.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: trendScope,
          child: MaterialApp(
            theme: AppTheme.light(),
            debugShowCheckedModeBanner: false,
            home: const DietTrendsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(trendLoads, 1);

      await tester.tap(find.text('90天'));
      await tester.pumpAndSettle();
      expect(trendLoads, 2);
      expect(find.textContaining('已记录 3/90 天 · 达标 1 天'), findsOneWidget);
      expect(find.text('1,850'), findsOneWidget);
      expect(find.text('达标 · 余量 150'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trend-prev-day')));
      await tester.pumpAndSettle();
      expect(find.text('50'), findsOneWidget);
      expect(find.text('余量 1,950'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trend-prev-day')));
      await tester.pumpAndSettle();
      expect(find.text('1,800'), findsOneWidget);
      expect(find.text('/ 1,600 kcal'), findsOneWidget);
      expect(find.text('超出目标 200'), findsOneWidget);

      await tester.fling(find.byType(ListView), const Offset(0, 320), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(trendLoads, 3);

      // 4. 真机我的页真实进度 & 身体变化 range=all + 写入飞行锁定 + 幂等 requestId 重放
      final api = _Step08DeviceApi(today: today)
        ..serverEntries.add({
          'id': 'w-single',
          'kind': 'weight',
          'date': today,
          'value': '75.00',
          'version': 1,
        });
      final liveMockStore = MemoryKeyValueStore();
      await liveMockStore.write(StorageKeys.authToken, 'device-step08-token');
      final liveCtrl = BodyTraceController(
        secureStore: liveMockStore,
        prefs: AppPreferences(null),
        apiClient: api,
        stickerCache: StickerCacheStore.memory(),
        snapshotCache: LocalSnapshotCache.memory(),
        autoBootstrap: false,
      );
      await liveCtrl.bootstrap();

      final liveScope = ProviderContainer(
        overrides: [bodyTraceControllerProvider.overrideWith((_) => liveCtrl)],
      );
      addTearDown(liveScope.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: liveScope,
          child: MaterialApp(
            theme: AppTheme.light(),
            debugShowCheckedModeBanner: false,
            home: const AppShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 切到「我的」：仅 1 条体重记录时不渲染虚假 80%+ 进度条
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.byType(AnimatedFractionallySizedBox), findsNWidgets(3));
      expect(find.text('当前 75.0 → 目标 70.0 · 距目标 5.0 kg'), findsOneWidget);

      // 补充 150 天前历史起点（在默认 30 天 entries 窗口外，仅通过 previousWeight 暴露）并将今日更新为 72.5
      api.serverEntries
        ..clear()
        ..addAll([
          {
            'id': 'w-now',
            'kind': 'weight',
            'date': today,
            'value': '72.50',
            'version': 1,
          },
          {
            'id': 'w-150d-ago',
            'kind': 'weight',
            'date': BizDate.shift(today, -150),
            'value': '75.00',
            'note': '五个月前真机档案',
            'version': 1,
          },
        ]);
      await liveCtrl.refreshAll();
      await tester.pumpAndSettle();

      final progressBars = tester
          .widgetList<AnimatedFractionallySizedBox>(
            find.byType(AnimatedFractionallySizedBox),
          )
          .toList();
      expect(progressBars, hasLength(4));
      expect(progressBars.last.widthFactor, closeTo(0.5, 0.001));

      // 切到「身体」：点底部「查看全部历史」拉出 150 天前档案
      await tester.tap(find.text('身体'));
      await tester.pumpAndSettle();
      expect(find.textContaining('五个月前真机档案'), findsNothing);

      final bodyScrollable = find
          .descendant(
            of: find.byType(BodyScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      final viewAllBtn = find.text('查看全部历史');
      await tester.scrollUntilVisible(
        viewAllBtn,
        180,
        scrollable: bodyScrollable,
      );
      await Scrollable.ensureVisible(
        tester.element(viewAllBtn),
        alignment: 0.45,
      );
      await tester.pumpAndSettle();
      await tester.tap(viewAllBtn);
      await tester.pumpAndSettle();
      expect(liveCtrl.state.measurementRange, 'all');
      expect(find.textContaining('五个月前真机档案'), findsWidgets);

      // 滚回顶部打开「+ 记一笔」测试飞行锁定、异常脱敏与 requestId 幂等重放
      tester.state<ScrollableState>(bodyScrollable).position.jumpTo(0);
      await tester.pumpAndSettle();

      await tester.tap(find.text('+ 记一笔'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '71.80');

      final gate = Completer<void>();
      api.holdNextCreate = gate;
      api.failNextCreateWithRawError = true;
      await tester.tap(find.text('保存记录'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 请求飞行中：按钮显示「保存中…」，右上角关闭按钮被锁定，弹层不可被误关
      expect(find.text('保存中…'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(find.text('保存中…'), findsOneWidget);

      // 放行请求并触发底层原始异常：脱敏提示且保留弹层
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('保存记录'), findsOneWidget);
      expect(find.text('保存失败，请稍后重试。'), findsOneWidget);
      expect(find.textContaining('StateError'), findsNothing);
      expect(api.createRequestIds, hasLength(1));

      // 直接重试：复用完全一致的 requestId 成功保存并收起弹层
      await tester.tap(find.text('保存记录'));
      await tester.pumpAndSettle();
      expect(find.text('保存记录'), findsNothing);
      expect(api.createRequestIds, hasLength(2));
      expect(api.createRequestIds[1], api.createRequestIds[0]);
      expect(liveCtrl.state.measurements!.latestWeight?.value, '71.80');
      expect(tester.takeException(), isNull);

      binding.reportData!['step08DevicePassed'] = true;
      binding.reportData!['replayedRequestId'] = api.createRequestIds.last;
    },
  );
}
