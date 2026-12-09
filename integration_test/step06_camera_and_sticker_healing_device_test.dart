import 'dart:io' show Directory, Platform;

import 'package:bodytrace_flutter/core/media/meal_photo_preparer.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_io.dart';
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
import 'package:camera/camera.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:uuid/uuid.dart';

const _p0 = '11111111-1111-4111-8111-111111111100';
const _p1 = '11111111-1111-4111-8111-111111111101';
const _p2 = '11111111-1111-4111-8111-111111111102';

class _Step06MockPhotoApi extends BodyTraceApiClient {
  _Step06MockPhotoApi() : super(baseUrl: 'https://www.aigcwe.com');

  final activeIds = <String>[_p0, _p1, _p2];
  final deletedIds = <String>[];
  int uploadedSeq = 0;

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
                'url': 'https://www.aigcwe.com/test/${activeIds[i]}.jpg',
                'thumbUrl':
                    'https://www.aigcwe.com/test/${activeIds[i]}-thumb.jpg',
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
    if (method == 'POST') {
      uploadedSeq++;
      final id = const Uuid().v4();
      activeIds.add(id);
      final form = data as FormData;
      final date = form.fields.firstWhere((e) => e.key == 'date').value;
      final mealType = form.fields.firstWhere((e) => e.key == 'mealType').value;
      return Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 201,
        data: {
          'photo': {
            'id': id,
            'date': date,
            'mealType': mealType,
            'url': 'https://www.aigcwe.com/test/$id.jpg',
            'thumbUrl': 'https://www.aigcwe.com/test/$id-thumb.jpg',
            'width': 800,
            'height': 600,
            'position': activeIds.length - 1,
          },
        },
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
    if (path == '/api/v1/workouts') {
      final date = (queryParameters?['date'] ?? '').toString();
      return {
        'date': date,
        'exercises': const <Map<String, dynamic>>[],
        'dayLogs': const <Map<String, dynamic>>[],
        'weekReview': {
          'weekStart': (queryParameters?['weekStart'] ?? date).toString(),
          'weekEnd': date,
          'trainedDays': 0,
          'totalSets': 0,
          'totalVolumeKg': 0,
          'entries': const <Map<String, dynamic>>[],
        },
      };
    }
    return <String, dynamic>{};
  }
}

Future<void> main() async {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Step 06 · 真机相机对焦/闪光灯/切镜头、多选单删、端侧预热自愈与查看器留页实测',
    (tester) async {
      expect(
        !kIsWeb && (Platform.isIOS || Platform.isAndroid),
        isTrue,
        reason: '本用例需在 iOS 或 Android 真机上执行',
      );
      binding.reportData = <String, dynamic>{
        'platform': Platform.operatingSystem,
      };

      // 1. 验证端侧抠图原生 warmUp 通道与真实硬件抠图
      StickerCutoutService.resetWarmStateForTesting();
      const cutout = StickerCutoutService();
      expect(await cutout.isSupported(), isTrue, reason: '当前真机应支持离线贴纸抠图');
      expect(cutout.isEngineWarmed, isFalse);
      await cutout.warmUp();
      expect(cutout.isEngineWarmed, isTrue, reason: '原生 warmUp 应成功预热引擎');

      final rawCoffee = Uint8List.sublistView(
        await rootBundle.load('assets/demo_photos/coffee.jpg'),
      );
      final preparedCoffee = await const MealPhotoPreparer().prepare(rawCoffee);
      final cutoutResult = await cutout.generateDieCutSticker(preparedCoffee);
      expect(cutoutResult.status, 'ok', reason: cutoutResult.message);
      expect(cutoutResult.pngBytes, isNotNull);
      binding.reportData!['cutoutEngine'] = cutoutResult.engine;
      binding.reportData!['cutoutDurationMs'] = cutoutResult.durationMs;

      // 2. 创建沙盒隔离磁盘贴纸缓存目录（测试结束后自动删除，绝不污染真机日常账号数据）
      final tempDir = await Directory.systemTemp.createTemp(
        'bodytrace_step06_device_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final diskStickerStore = DiskStickerCacheStore(
        temporaryDirectory: () async => tempDir,
        supportDirectory: () async => tempDir,
      );

      // 3. 真机硬件摄像头实测：无灰边 BoxFit.cover、点击对焦/测光动效、闪光灯三态切换、镜头切换与多选 3 删 1
      final cameras = await availableCameras();
      binding.reportData!['hardwareCameraCount'] = cameras.length;

      final cameraApi = _Step06MockPhotoApi()..activeIds.clear();
      final cameraCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        apiClient: cameraApi,
        stickerCache: diskStickerStore,
        autoBootstrap: false,
      );
      final today = cameraCtrl.state.selectedDate;
      cameraCtrl.state = cameraCtrl.state.copyWith(
        mode: AppSessionMode.live,
        user: const AuthUser(id: 'step06_cam_user', name: '真机相机验收'),
        summary: DailySummary.fromJson(cameraApi.summaryJson(today)),
      );

      final cameraContainer = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => cameraCtrl),
        ],
      );
      addTearDown(cameraContainer.dispose);

      MealPhotoBatchResult? galleryUploadResult;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: cameraContainer,
          child: MaterialApp(
            theme: AppTheme.light(),
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SafeArea(
                child: MealPhotoCamera(
                  mealType: MealType.lunch,
                  onMealChanged: (_) {},
                  onFinished: (_, res) => galleryUploadResult = res,
                  pickGallery: () async => [
                    XFile.fromData(preparedCoffee, name: 'pick_1.jpg'),
                    XFile.fromData(preparedCoffee, name: 'pick_2.jpg'),
                    XFile.fromData(preparedCoffee, name: 'pick_3.jpg'),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      // 等待真机摄像头初始化（如首次弹系统相机授权框，最多等待 15 秒）
      final camClock = Stopwatch()..start();
      while (camClock.elapsed < const Duration(seconds: 15)) {
        await tester.pump(const Duration(milliseconds: 150));
        if (find.byType(CameraPreview).evaluate().isNotEmpty ||
            find.textContaining('未获得相机权限').evaluate().isNotEmpty) {
          break;
        }
      }

      final cameraAuthorized = find.byType(CameraPreview).evaluate().isNotEmpty;
      binding.reportData!['cameraAuthorized'] = cameraAuthorized;
      if (cameraAuthorized) {
        // 验证 CameraPreview 被 FittedBox(fit: BoxFit.cover) 包裹，消除留灰
        final coverFinder = find.ancestor(
          of: find.byType(CameraPreview),
          matching: find.byWidgetPredicate(
            (w) => w is FittedBox && w.fit == BoxFit.cover,
          ),
        );
        expect(coverFinder, findsOneWidget);

        // 真机点击取景框中心触发硬件对焦与测光 + 柔光圆环动效
        await tester.tap(
          find.byKey(const ValueKey('camera_viewfinder_tap_area')),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const ValueKey('camera_focus_ring')), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 1000));
        expect(find.byKey(const ValueKey('camera_focus_ring')), findsNothing);

        // 真机闪光灯三态切换（闪光关 -> 自动 -> 常亮 -> 闪光关）
        final flashToggle = find.byKey(const ValueKey('camera_flash_toggle'));
        if (flashToggle.evaluate().isNotEmpty) {
          expect(find.text('闪光关'), findsOneWidget);
          await tester.tap(flashToggle);
          await tester.pump(const Duration(milliseconds: 250));
          expect(find.text('自动'), findsOneWidget);

          await tester.tap(flashToggle);
          await tester.pump(const Duration(milliseconds: 250));
          expect(find.text('常亮'), findsOneWidget);

          await tester.tap(flashToggle);
          await tester.pump(const Duration(milliseconds: 250));
          expect(find.text('闪光关'), findsOneWidget);
          binding.reportData!['flashCycled'] = true;
        }

        // 真机前后镜头切换
        final lensToggle = find.byKey(const ValueKey('camera_lens_toggle'));
        if (lensToggle.evaluate().isNotEmpty) {
          await tester.tap(lensToggle);
          final switchClock = Stopwatch()..start();
          while (switchClock.elapsed < const Duration(seconds: 6)) {
            await tester.pump(const Duration(milliseconds: 150));
            if (find.byType(CameraPreview).evaluate().isNotEmpty) break;
          }
          expect(find.byType(CameraPreview), findsOneWidget);
          // 前置镜头隐藏闪光灯胶囊
          expect(
            find.byKey(const ValueKey('camera_flash_toggle')),
            findsNothing,
          );
          // 切回后置镜头
          await tester.tap(find.byKey(const ValueKey('camera_lens_toggle')));
          final backClock = Stopwatch()..start();
          while (backClock.elapsed < const Duration(seconds: 6)) {
            await tester.pump(const Duration(milliseconds: 150));
            if (find
                .byKey(const ValueKey('camera_flash_toggle'))
                .evaluate()
                .isNotEmpty) {
              break;
            }
          }
          binding.reportData!['lensSwitched'] = true;
        }
      }

      // 真机相册多选 3 张（每张均走真实端侧抠图） -> 移除中间第 2 张 -> 仅上传 2 张
      await tester.tap(find.byTooltip('相册'));
      final pickClock = Stopwatch()..start();
      while (pickClock.elapsed < const Duration(seconds: 15)) {
        await tester.pump(const Duration(milliseconds: 150));
        if (find.text('1 / 3').evaluate().isNotEmpty) break;
      }
      expect(find.text('1 / 3'), findsOneWidget);

      await tester.tap(find.byTooltip('下一张'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);

      await tester.tap(find.byTooltip('移除当前张'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.textContaining('已选择 2 张'), findsOneWidget);

      final saveBtn = find.text('贴进午餐');
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(galleryUploadResult?.saved, 2);
      expect(cameraApi.uploadedSeq, 2);
      binding.reportData!['multiSelectRemovedMiddleUploadedCount'] =
          galleryUploadResult?.saved;

      // 4. 首页贴纸跨设备自愈 + 大图页 3 张删第 2 张留页 & BodyTraceSheetFrame 实测
      final healDir = await Directory.systemTemp.createTemp(
        'bodytrace_step06_heal_',
      );
      addTearDown(() async {
        if (await healDir.exists()) {
          await healDir.delete(recursive: true);
        }
      });
      final healStickerStore = DiskStickerCacheStore(
        temporaryDirectory: () async => healDir,
        supportDirectory: () async => healDir,
      );
      final healApi = _Step06MockPhotoApi(); // 预置 p0, p1, p2 三张已上传餐照，本地无贴纸缓存
      final healCtrl = BodyTraceController(
        secureStore: MemoryKeyValueStore(),
        apiClient: healApi,
        stickerCache: healStickerStore,
        stickerSourceFetcher: (_) async => preparedCoffee,
        autoBootstrap: false,
      );
      healCtrl.state = healCtrl.state.copyWith(
        mode: AppSessionMode.live,
        user: const AuthUser(id: 'step06_heal_user', name: '跨机自愈验收'),
        summary: DailySummary.fromJson(healApi.summaryJson(today)),
      );

      final healContainer = ProviderContainer(
        overrides: [
          bodyTraceControllerProvider.overrideWith((_) => healCtrl),
        ],
      );
      addTearDown(healContainer.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: healContainer,
          child: MaterialApp(
            theme: AppTheme.light(),
            debugShowCheckedModeBanner: false,
            home: const AppShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('今日食光'), findsOneWidget);

      // 等待首页 MealPhotoHeroSlot 自动后台单并发调用真实原生抠图补齐贴纸并落盘刷新
      final healClock = Stopwatch()..start();
      var healedOnHome = false;
      while (healClock.elapsed < const Duration(seconds: 12)) {
        await tester.pump(const Duration(milliseconds: 150));
        final heroPhotos = tester
            .widgetList<MealPhotoImage>(
              find.descendant(
                of: find.byType(MealPhotoHeroSlot),
                matching: find.byType(MealPhotoImage),
              ),
            )
            .toList();
        if (heroPhotos.length == 2 &&
            heroPhotos.every((w) => w.sticker != null && w.sticker!.isNotEmpty)) {
          healedOnHome = true;
          break;
        }
      }
      expect(healedOnHome, isTrue, reason: '清空贴纸缓存后，首页应自动后台重抠恢复白边贴纸');
      expect(await healCtrl.readMealSticker(_p0), isNotNull);
      expect(await healCtrl.readMealSticker(_p1), isNotNull);
      binding.reportData!['homeStickerAutoHealed'] = true;

      // 点击首页餐次贴纸槽打开大图查看器（3 张）
      final heroSlot = find.byType(MealPhotoHeroSlot).first;
      await tester.ensureVisible(heroSlot);
      await tester.pumpAndSettle();
      await tester.tap(heroSlot);
      await tester.pumpAndSettle();
      expect(find.text('午餐餐照'), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);

      // 切换贴纸视图与原图视图
      await tester.tap(find.text('查看贴纸'));
      await tester.pumpAndSettle();
      expect(find.text('查看原图'), findsOneWidget);

      // 滑到第 2 张（p1）并删除 -> 弹出 BodyTraceSheetFrame（零 AlertDialog），删除后留在查看器展示 2 / 2
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 900);
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);

      await tester.tap(find.byTooltip('删除餐照'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(BodyTraceSheetFrame), findsOneWidget);
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      expect(healApi.deletedIds, [_p1]);
      expect(find.text('午餐餐照'), findsOneWidget);
      expect(find.text('2 / 2'), findsOneWidget);

      // 继续删除剩余 2 张：删完第 2 张仍留在查看器（1 / 1），删空最后 1 张自动退回今日食光
      await tester.tap(find.byTooltip('删除餐照'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.text('1 / 1'), findsOneWidget);

      await tester.tap(find.byTooltip('删除餐照'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.text('午餐餐照'), findsNothing);
      expect(find.text('今日食光'), findsOneWidget);
      binding.reportData!['viewerStayOnDeleteVerified'] = true;

      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
