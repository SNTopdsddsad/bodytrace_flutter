import 'package:bodytrace_flutter/core/ai/deepseek_config.dart';
import 'package:bodytrace_flutter/core/cache/local_snapshot_cache.dart';
import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/models/measurement_models.dart';
import 'package:bodytrace_flutter/core/models/trend_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/core/theme/bodytrace_tokens.dart';
import 'package:bodytrace_flutter/core/widgets/journal_form_widgets.dart';
import 'package:bodytrace_flutter/features/body/body_screen.dart';
import 'package:bodytrace_flutter/features/profile/profile_screen.dart';
import 'package:bodytrace_flutter/features/shell/app_shell.dart';
import 'package:bodytrace_flutter/features/trends/diet_trends_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Step08MeasurementApi extends BodyTraceApiClient {
  _Step08MeasurementApi({required this.today})
    : super(baseUrl: 'https://api.example.test');

  final String today;
  final List<Map<String, dynamic>> serverEntries = [];
  final List<String> createRequestIds = [];
  bool failNextCreate = false;

  @override
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/api/auth/get-session') {
      return {
        'user': {'id': 'u-step08', 'name': '体验测试用户'},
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
      return {
        'profile': const {
          'gender': 'female',
          'heightCm': 166.0,
          'weightKg': 75.0,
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
        'logs': const <dynamic>[],
        'weekSummary': const {
          'trainedDays': 0,
          'totalSets': 0,
          'totalVolumeKg': 0,
          'prCount': 0,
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
      final weightEntries = sorted.where((e) => e['kind'] == 'weight').toList();
      final latestW = weightEntries.firstOrNull;
      final previousW = weightEntries.length > 1 ? weightEntries[1] : null;
      return {
        'range': range,
        'entries': visible,
        'latest': {
          'weight': latestW,
          'bodyFat': null,
          'bloodPressure': null,
        },
        'previous': {
          'weight': previousW,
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
      if (failNextCreate) {
        failNextCreate = false;
        throw StateError('raw socket broken pipe');
      }
      final m = Map<String, dynamic>.from(
        body['measurement'] as Map<String, dynamic>,
      );
      final created = <String, dynamic>{
        'id': 'm-${serverEntries.length + 1}',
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
  test('BodyTraceTokens 宏量与热量语义色彩令牌以及 formatUserError 脱敏规则一致', () {
    const tokens = BodyTraceTokens.light;
    expect(tokens.macroCarbs, tokens.honey);
    expect(tokens.macroProtein, tokens.sage);
    expect(tokens.macroFat, tokens.peach);
    expect(tokens.calorieOver, tokens.coral);
    expect(tokens.calorieInRange, tokens.sage);

    expect(
      formatUserError(
        const ApiException(statusCode: 500, message: '服务端繁忙'),
      ),
      '服务端繁忙',
    );
    expect(
      formatUserError(const FormatException('请输入合法克数')),
      '请输入合法克数',
    );
    expect(formatUserError(AiError('密钥无效')), '密钥无效');
    expect(
      formatUserError(
        StateError('ApiException(500, internal trace)'),
        fallback: '保存失败，请稍后重试。',
      ),
      '保存失败，请稍后重试。',
    );
  });

  testWidgets('趋势页支持 90 天左右箭头逐日查看、下拉刷新、50 kcal 不算达标且历史变目标无偏差', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final today = BizDate.today();
    var fetchCount = 0;
    final ctrl = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      stickerCache: StickerCacheStore.memory(),
      snapshotCache: LocalSnapshotCache.memory(),
      autoBootstrap: false,
    )..enterDemoMode();

    List<TrendPoint> build90Points() {
      return [
        for (var i = -89; i <= 0; i++)
          () {
            final d = BizDate.shift(today, i);
            if (i == -2) {
              // 历史日旧目标 1600 kcal，吃 1800 kcal -> 应判定为超出当日历史目标 200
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
              // 只喝一杯 50 kcal 美式 -> 不应计入达标天数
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
              // 今日目标 2000 kcal，摄入 1850 kcal -> 处于 70%–100% 区间，计入达标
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
    }

    final container = ProviderContainer(
      overrides: [
        bodyTraceControllerProvider.overrideWith((_) => ctrl),
        dietTrendsProvider.overrideWith((ref, query) async {
          fetchCount++;
          return DietTrendsResponse(query.$1, build90Points());
        }),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const DietTrendsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fetchCount, 1);

    // 切换到 90天 视图
    await tester.tap(find.text('90天'));
    await tester.pumpAndSettle();
    expect(fetchCount, 2);

    // 3 天有记录（1800/1600=112.5% 超标、50/2000=2.5% 过低、1850/2000=92.5% 达标），仅 1 天达标！
    expect(find.textContaining('已记录 3/90 天 · 达标 1 天'), findsOneWidget);

    // 默认选中最后有记录的今日（1,850 kcal -> 达标 · 余量 150）
    expect(find.text('1,850'), findsOneWidget);
    expect(find.text('达标 · 余量 150'), findsOneWidget);

    // 点「前一天」箭头 -> 切换到 -1 日（50 kcal -> 余量 1,950，不带达标徽章）
    await tester.tap(find.byKey(const ValueKey('trend-prev-day')));
    await tester.pumpAndSettle();
    expect(find.text('50'), findsOneWidget);
    expect(find.text('余量 1,950'), findsOneWidget);
    expect(find.textContaining('达标 · 余量'), findsNothing);

    // 再点「前一天」箭头 -> 切换到 -2 日（历史目标 1,600 kcal，吃 1,800 kcal，超出目标 200）
    await tester.tap(find.byKey(const ValueKey('trend-prev-day')));
    await tester.pumpAndSettle();
    expect(find.text('1,800'), findsOneWidget);
    expect(find.text('/ 1,600 kcal'), findsOneWidget);
    expect(find.text('超出目标 200'), findsOneWidget);

    // 点「后一天」箭头 -> 回到 -1 日
    await tester.tap(find.byKey(const ValueKey('trend-next-day')));
    await tester.pumpAndSettle();
    expect(find.text('50'), findsOneWidget);

    // 下拉刷新触发重新拉取
    await tester.fling(find.byType(ListView), const Offset(0, 320), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(fetchCount, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('我的页仅 1 条体重或未向新目标移动时不显示 80%+ 虚假进度条，多条真实推进按起点计算', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final today = BizDate.today();
    final api = _Step08MeasurementApi(today: today)
      ..serverEntries.add({
        'id': 'w-only-1',
        'kind': 'weight',
        'date': today,
        'value': '75.00',
        'version': 1,
      });
    final store = MemoryKeyValueStore();
    await store.write(StorageKeys.authToken, 'step08-token');
    final ctrl = BodyTraceController(
      secureStore: store,
      prefs: AppPreferences(null),
      apiClient: api,
      stickerCache: StickerCacheStore.memory(),
      snapshotCache: LocalSnapshotCache.memory(),
      autoBootstrap: false,
    );
    await ctrl.bootstrap();

    final container = ProviderContainer(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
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

    // 每日热量目标卡片有 3 条营养素丝线；底部体重卡因只有 1 条记录，不渲染第 4 条虚假进度条！
    expect(find.byType(AnimatedFractionallySizedBox), findsNWidgets(3));
    expect(
      find.text('当前 75.0 → 目标 70.0 · 距目标 5.0 kg'),
      findsOneWidget,
    );

    // 新增一条向目标推进到一半的记录（起点 75.0 -> 最新 72.5，目标 70.0 => 真实进度 50%）
    api.serverEntries.add({
      'id': 'w-start',
      'kind': 'weight',
      'date': BizDate.shift(today, -14),
      'value': '75.00',
      'version': 1,
    });
    api.serverEntries[0] = {
      'id': 'w-now',
      'kind': 'weight',
      'date': today,
      'value': '72.50',
      'version': 1,
    };
    await ctrl.refreshAll();
    await tester.pumpAndSettle();

    final bars = tester
        .widgetList<AnimatedFractionallySizedBox>(
          find.byType(AnimatedFractionallySizedBox),
        )
        .toList();
    expect(bars, hasLength(4));
    expect(bars.last.widthFactor, closeTo(0.5, 0.001));

    // 当历史起点位于默认 30 天窗口之外（例如 60 天前，仅出现在 previousWeight）时，仍能跨窗口识别起点并展示 50% 进度
    api.serverEntries[1] = {
      'id': 'w-start-60d-ago',
      'kind': 'weight',
      'date': BizDate.shift(today, -60),
      'value': '75.00',
      'version': 1,
    };
    await ctrl.refreshAll();
    await tester.pumpAndSettle();

    expect(ctrl.state.measurements!.entries, hasLength(1));
    expect(ctrl.state.measurements!.previousWeight?.id, 'w-start-60d-ago');
    final crossRangeBars = tester
        .widgetList<AnimatedFractionallySizedBox>(
          find.byType(AnimatedFractionallySizedBox),
        )
        .toList();
    expect(crossRangeBars, hasLength(4));
    expect(crossRangeBars.last.widthFactor, closeTo(0.5, 0.001));
  });

  testWidgets('身体变化支持查看 90 天前历史记录，且新建测量异常脱敏保留弹层并复用 requestId', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final today = BizDate.today();
    final oldDate = BizDate.shift(today, -150);
    final api = _Step08MeasurementApi(today: today)
      ..serverEntries.add({
        'id': 'w-old-150',
        'kind': 'weight',
        'date': oldDate,
        'value': '78.40',
        'note': '五个月前档案',
        'version': 1,
      });
    final store = MemoryKeyValueStore();
    await store.write(StorageKeys.authToken, 'step08-token');
    final ctrl = BodyTraceController(
      secureStore: store,
      prefs: AppPreferences(null),
      apiClient: api,
      stickerCache: StickerCacheStore.memory(),
      snapshotCache: LocalSnapshotCache.memory(),
      autoBootstrap: false,
    );
    await ctrl.bootstrap();

    final container = ProviderContainer(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: BodyScreen(
              selectedKind: MeasurementKind.weight,
              onKindChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 默认 30 天范围内看不到 150 天前的记录，点击底部「查看全部历史」即可拉出
    expect(find.textContaining('五个月前档案'), findsNothing);
    final viewAllBtn = find.text('查看全部历史');
    await tester.scrollUntilVisible(
      viewAllBtn,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(viewAllBtn);
    await tester.pumpAndSettle();
    expect(ctrl.state.measurementRange, 'all');
    expect(find.textContaining('五个月前档案'), findsWidgets);

    // 滚回顶部点「+ 记一笔」，首次提交模拟底层异常：不泄露 StateError，弹层保留输入，重试复用同一 requestId
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();

    await tester.tap(find.text('+ 记一笔'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '74.20');

    api.failNextCreate = true;
    await tester.tap(find.text('保存记录'));
    await tester.pumpAndSettle();

    // 弹层未关闭，错误信息已脱敏（不含 broken pipe / StateError）
    expect(find.text('保存记录'), findsOneWidget);
    expect(find.text('保存失败，请稍后重试。'), findsOneWidget);
    expect(find.textContaining('StateError'), findsNothing);
    expect(api.createRequestIds, hasLength(1));

    // 直接再次点击「保存记录」重试 -> 携带同一个 requestId 成功保存并关闭弹层
    await tester.tap(find.text('保存记录'));
    await tester.pumpAndSettle();
    expect(find.text('保存记录'), findsNothing);
    expect(api.createRequestIds, hasLength(2));
    expect(api.createRequestIds[1], api.createRequestIds[0]);
    expect(ctrl.state.measurements!.latestWeight?.value, '74.20');
  });

  testWidgets('统一悬浮 Toast 在一级 Tab 页自动避让底部悬浮 Dock', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final ctrl = BodyTraceController(
      secureStore: MemoryKeyValueStore(),
      stickerCache: StickerCacheStore.memory(),
      snapshotCache: LocalSnapshotCache.memory(),
      autoBootstrap: false,
    )..enterDemoMode();

    final container = ProviderContainer(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => ctrl)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AppShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('补剂'));
    await tester.pumpAndSettle();

    final innerContext = tester.element(find.text('每日补剂').first);
    showBodyTraceToast(innerContext, '补剂操作提示测试', isError: true);
    await tester.pumpAndSettle();

    final captureButton = find.byIcon(Icons.add_rounded).last;
    expect(find.text('补剂操作提示测试'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byType(SnackBar)).dy,
      lessThan(tester.getTopLeft(captureButton).dy),
    );
  });
}
