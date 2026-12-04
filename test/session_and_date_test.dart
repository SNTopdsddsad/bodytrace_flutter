import 'dart:async';

import 'package:bodytrace_flutter/core/config/app_config.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late BodyTraceController controller;
  late BodyTraceApiClient api;
  late MemoryKeyValueStore store;
  late AppPreferences prefs;
  late Dio dio;
  late String today;
  late FutureOr<Map<String, dynamic>> Function(RequestOptions) reply;

  setUp(() {
    today = BizDate.today();
    dio = Dio();
    store = MemoryKeyValueStore();
    prefs = AppPreferences(null);
    api = BodyTraceApiClient(baseUrl: AppConfig.defaultBaseUrl(), dio: dio);
    reply = (request) {
      final date = request.queryParameters['date'];
      return switch (request.path) {
        '/api/auth/sign-in/email' => {
          'token': 'test-session',
          'user': {'id': 'first', 'name': '甲'},
        },
        '/api/v1/summary' || '/api/v1/supplements' => {'date': date},
        '/api/v1/profile' => {
          'profile': {'heightCm': 171},
        },
        '/api/v1/goals' => {
          'goals': {'calories': 2100},
        },
        '/api/v1/measurements' => {'today': today},
        '/api/v1/meals/recent' => {'meals': []},
        _ => throw StateError('Unexpected request: ${request.path}'),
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
    controller = BodyTraceController(
      secureStore: store,
      prefs: prefs,
      apiClient: api,
      autoBootstrap: false,
    );
    addTearDown(controller.dispose);
    addTearDown(() => dio.close(force: true));
  });

  Future<void> login() =>
      controller.signInWithEmail(email: 'sample', password: 'test');
  Future<Map<String, dynamic>> reject(
    RequestOptions request,
    int status,
  ) async {
    throw DioException.badResponse(
      statusCode: status,
      requestOptions: request,
      response: Response(requestOptions: request, statusCode: status),
    );
  }

  test(
    'an invalid saved address is discarded without restoring its credentials',
    () async {
      await prefs.setString(StorageKeys.apiBaseUrl, 'old-server');
      await store.write(StorageKeys.authToken, 'local-test');
      await controller.bootstrap();
      expect(controller.state.mode, AppSessionMode.signedOut);
      expect(controller.state.baseUrl, AppConfig.defaultBaseUrl());
      expect(prefs.getString(StorageKeys.apiBaseUrl), isNull);
      expect(api.bearerToken, isNull);
      expect(await store.read(StorageKeys.authToken), isNull);
    },
  );

  test(
    'changing origin clears credentials and account data, including on restart',
    () async {
      await login();
      final origin = controller.state.baseUrl;
      await controller.updateBaseUrl('$origin/');
      expect(controller.state.mode, AppSessionMode.live);
      await expectLater(
        controller.updateBaseUrl('localhost'),
        throwsA(isA<ApiException>()),
      );
      expect(controller.state.baseUrl, origin);
      await controller.updateBaseUrl('https://local.example');
      expect(controller.state.mode, AppSessionMode.signedOut);
      expect(controller.state.summary, isNull);
      expect(api.bearerToken, isNull);
      expect(await store.read(StorageKeys.authToken), isNull);
      expect(prefs.getString(StorageKeys.apiBaseUrl), 'https://local.example');
      final restarted = BodyTraceController(
        secureStore: store,
        prefs: prefs,
        apiClient: api,
        autoBootstrap: false,
      );
      addTearDown(restarted.dispose);
      await restarted.bootstrap();
      expect(restarted.state.mode, AppSessionMode.signedOut);
      expect(restarted.state.baseUrl, 'https://local.example');
    },
  );

  test(
    'expired account and its late refresh cannot populate the next account',
    () async {
      await login();
      expect(controller.state.profile.heightCm, 171);
      final normalReply = reply;
      final started = Completer<void>();
      final lateSummary = Completer<Map<String, dynamic>>();
      reply = (r) {
        if (r.path == '/api/v1/summary') {
          started.complete();
          return lateSummary.future;
        }
        return normalReply(r);
      };
      final staleRefresh = controller.refreshAll();
      await started.future;
      reply = (r) => reject(r, 401);
      await expectLater(
        api.get('/api/v1/profile'),
        throwsA(isA<ApiException>()),
      );
      expect(controller.state.mode, AppSessionMode.signedOut);
      expect(controller.state.measurements, isNull);
      expect(controller.state.supplements, isNull);
      expect(controller.state.profile.heightCm, isNull);
      expect(await store.read(StorageKeys.authToken), isNull);
      reply = (r) {
        if (r.path == '/api/auth/sign-in/email') {
          return {
            'token': 'second-session',
            'user': {'id': 'second', 'name': '乙'},
          };
        }
        return r.path == '/api/v1/profile' ? reject(r, 503) : normalReply(r);
      };
      await login();
      lateSummary.complete({
        'date': today,
        'totals': {'calories': 999},
      });
      await staleRefresh;
      expect(controller.state.user?.id, 'second');
      expect(controller.state.mode, AppSessionMode.live);
      expect(controller.state.summary, isNull);
      expect(controller.state.profile.heightCm, isNull);
      expect(controller.state.goals.calories, 2000);
    },
  );

  test('设备已跨日，刷新失败时仍拒绝写入服务端的未来日期', () async {
    final deviceToday = today;
    today = BizDate.shift(deviceToday, -1);
    await login();
    reply = (r) => reject(r, 503);

    await controller.syncTodayIfChanged(nowToday: deviceToday);
    expect(controller.state.today, today);
    expect(controller.state.selectedDate, deviceToday);
    await expectLater(
      controller.logQuickSnapshotMeal(
        mealType: MealType.lunch,
        name: '豆浆',
        grams: 100,
        caloriesPer100g: 45,
        proteinPer100g: 3,
        carbsPer100g: 2,
        fatPer100g: 1,
      ),
      throwsA(
        isA<ApiException>().having((e) => e.message, 'message', contains('未来日期')),
      ),
    );
  });

  test(
    'switching days clears old data and ignores a late earlier response',
    () async {
      await login();
      final normalReply = reply;
      final yesterday = BizDate.shift(today, -1);
      final oldDay = Completer<Map<String, dynamic>>();
      reply = (r) =>
          r.path == '/api/v1/summary' && r.queryParameters['date'] == yesterday
          ? oldDay.future
          : normalReply(r);
      final oldLoad = controller.selectDate(yesterday);
      expect(controller.state.summary, isNull);
      expect(controller.state.supplements, isNull);
      await controller.selectDate(today);
      oldDay.complete({'date': yesterday});
      await oldLoad;
      expect(controller.state.summary?.date, today);
      expect(controller.state.supplements?.date, today);
      reply = (r) =>
          r.path == '/api/v1/summary' ? reject(r, 503) : normalReply(r);
      await controller.selectDate(yesterday);
      expect(controller.state.selectedDate, yesterday);
      expect(controller.state.busy, isFalse);
      expect(controller.state.summary, isNull);
      expect(controller.state.errorMessage, isNotEmpty);
    },
  );
}
