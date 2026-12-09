import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../models/meal_models.dart';
import '../models/measurement_models.dart';
import '../models/profile_models.dart';
export '../models/profile_models.dart' show AccountDeletionResult;
import '../models/supplement_models.dart';
import '../models/trend_models.dart';
import '../models/workout_models.dart';
import '../domain/workout_helper.dart';
import '../network/api_client.dart';

/// Complete HTTP repository strictly aligned with `docs/BodyTrace_API_Reference.md`.
class BodyTraceRepository {
  BodyTraceRepository(this._api, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final BodyTraceApiClient _api;
  final Uuid _uuid;

  static const int supplementBatchChunkSize = 30;

  String newRequestId() => _uuid.v4();

  // ---------------------------------------------------------------------------
  // Summary, Meals & Photos
  // ---------------------------------------------------------------------------

  Future<DailySummary> getSummary(String date) async {
    final data = await _api.get(
      '/api/v1/summary',
      queryParameters: {'date': date},
    );
    return DailySummary.fromJson(_asMap(data));
  }

  Future<MealEntry> createMealFromFood({
    required String date,
    required MealType mealType,
    required String foodId,
    required double grams,
  }) async {
    final data = await _api.post(
      '/api/v1/meals',
      data: {
        'date': date,
        'mealType': mealType.apiValue,
        'foodId': foodId,
        'grams': grams,
      },
    );
    return MealEntry.fromJson(_asMap(_asMap(data)['entry']));
  }

  /// Mode 2 one-off snapshot logging (e.g., eating out / AI draft) using per-100g values.
  Future<MealEntry> createMealSnapshot({
    required String date,
    required MealType mealType,
    required String name,
    required double grams,
    required double caloriesPer100g,
    double proteinPer100g = 0,
    double carbsPer100g = 0,
    double fatPer100g = 0,
  }) async {
    final data = await _api.post(
      '/api/v1/meals',
      data: {
        'date': date,
        'mealType': mealType.apiValue,
        'foodId': null,
        'name': name.trim(),
        'grams': grams,
        'calories': caloriesPer100g,
        'protein': proteinPer100g,
        'carbs': carbsPer100g,
        'fat': fatPer100g,
      },
    );
    return MealEntry.fromJson(_asMap(_asMap(data)['entry']));
  }

  Future<MealEntry> updateMealGrams({
    required String entryId,
    required double grams,
  }) async {
    final data = await _api.patch(
      '/api/v1/meals/$entryId',
      data: {'grams': grams},
    );
    return MealEntry.fromJson(_asMap(_asMap(data)['entry']));
  }

  Future<void> deleteMeal(String entryId) async {
    await _api.delete('/api/v1/meals/$entryId');
  }

  /// Atomically clears all food entries and active meal photos for one meal
  /// using the optimistic `version` returned by `GET /api/v1/summary`.
  Future<ClearedMealResult> clearMeal({
    required String date,
    required MealType mealType,
    required String version,
  }) async {
    final data = await _api.delete(
      '/api/v1/meals',
      data: {
        'date': date,
        'mealType': mealType.apiValue,
        'version': version,
      },
    );
    return ClearedMealResult.fromJson(_asMap(_asMap(data)['cleared']));
  }

  Future<List<RecentMealSummary>> getRecentMeals({
    required String date,
    int days = 14,
    MealType? mealType,
  }) async {
    final data = await _api.get(
      '/api/v1/meals/recent',
      queryParameters: {
        'date': date,
        'days': days,
        if (mealType != null) 'mealType': mealType.apiValue,
      },
    );
    final raw = (_asMap(data)['meals'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(RecentMealSummary.fromJson)
        .toList();
  }

  Future<List<MealEntry>> copyMeal({
    required String date,
    required MealType mealType,
    required String sourceDate,
    required MealType sourceMealType,
    String? requestId,
  }) async {
    final data = await _api.post(
      '/api/v1/meals/copy',
      data: {
        'requestId': requestId ?? newRequestId(),
        'date': date,
        'mealType': mealType.apiValue,
        'sourceDate': sourceDate,
        'sourceMealType': sourceMealType.apiValue,
      },
    );
    final raw = (_asMap(data)['entries'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(MealEntry.fromJson)
        .toList();
  }

  /// Uploads a single meal photo (`1 B - 8 MiB`).
  ///
  /// Strictly omits any top-level `type` field and attaches a stable UUID
  /// `requestId` for idempotent retry.
  Future<MealPhoto> uploadMealPhoto({
    required String date,
    required MealType mealType,
    required String requestId,
    required List<int> bytes,
    required String filename,
    String mimeSubtype = 'jpeg',
    CancelToken? cancelToken,
  }) async {
    final form = FormData.fromMap({
      'date': date,
      'mealType': mealType.apiValue,
      'requestId': requestId,
      'file': MultipartFile.fromBytes(
        bytes,
        filename: filename,
        contentType: DioMediaType('image', mimeSubtype),
      ),
    });
    final response = await _api.photoRequest(
      'POST', '/api/v1/meal-photos',
      data: form,
      cancelToken: cancelToken,
      timeout: const Duration(seconds: 60),
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw const ApiException(message: '餐照上传结果待核对。');
    }
    return _checkedPhoto(_asMap(response.data)['photo']);
  }

  /// Reconciles an uncertain upload before deciding whether to re-POST.
  Future<MealPhoto?> checkMealPhotoByRequestId(
    String requestId, {CancelToken? cancelToken}
  ) async {
    final response = await _api.photoRequest(
      'GET', '/api/v1/meal-photos',
      queryParameters: {'requestId': requestId},
      cancelToken: cancelToken,
      timeout: const Duration(seconds: 15),
    );
    final data = _asMap(response.data);
    if (response.statusCode != 200 || !data.containsKey('photo')) {
      throw const ApiException(message: '无法核对餐照，请稍后重试。');
    }
    final photo = data['photo'];
    if (photo == null) return null;
    return _checkedPhoto(photo);
  }

  MealPhoto _checkedPhoto(dynamic value) {
    final json = _asMap(value);
    final id = json['id'];
    final date = json['date'];
    final position = json['position'];
    bool validUrl(dynamic raw) {
      final uri = raw is String ? Uri.tryParse(raw) : null;
      return uri != null && uri.host.isNotEmpty &&
          (uri.scheme == 'https' || uri.scheme == 'http');
    }
    if (id is! String || !Uuid.isValidUUID(fromString: id) ||
        date is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        !MealType.values.any((m) => m.apiValue == json['mealType']) ||
        !validUrl(json['url']) || !validUrl(json['thumbUrl']) ||
        [json['width'], json['height']].any((n) => n is! int || n <= 0) ||
        position is! int || position < 0) {
      throw const ApiException(message: '餐照数据不完整，请重新核对。');
    }
    try {
      BizDate.parse(date);
    } on FormatException {
      throw const ApiException(message: '餐照日期无效，请重新核对。');
    }
    return MealPhoto.fromJson(json);
  }

  Future<void> deleteMealPhoto(String photoId, {CancelToken? cancelToken}) async {
    final response = await _api.photoRequest(
      'DELETE', '/api/v1/meal-photos/$photoId',
      cancelToken: cancelToken,
      timeout: const Duration(seconds: 15),
    );
    if (response.statusCode != 200 || _asMap(response.data)['ok'] != true) {
      throw const ApiException(message: '餐照删除结果待核对。');
    }
  }

  // ---------------------------------------------------------------------------
  // Foods
  // ---------------------------------------------------------------------------

  Future<List<FoodItem>> searchFoods({String? query, bool favoriteOnly = false, CancelToken? cancelToken}) async {
    final params = {
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      if (favoriteOnly) 'favorite': 'true',
    };
    final data = await _foodQuery('/api/v1/foods', params, cancelToken);
    final raw = (_asMap(data)['foods'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(FoodItem.fromJson)
        .toList();
  }

  Future<List<FoodItem>> getRecentFoods() async {
    final data = await _api.get('/api/v1/foods/recents');
    final raw = (_asMap(data)['foods'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(FoodItem.fromJson)
        .toList();
  }

  Future<FoodItem> createFood(FoodCreatePayload payload) async {
    final data = await _api.post('/api/v1/foods', data: payload.toJson());
    return FoodItem.fromJson(_asMap(_asMap(data)['food']));
  }

  Future<FoodItem> updateFood(String id, FoodPatchPayload patch) async {
    final data = await _api.patch('/api/v1/foods/$id', data: patch.toJson());
    return FoodItem.fromJson(_asMap(_asMap(data)['food']));
  }

  Future<void> deleteFood(String id) async {
    await _api.delete('/api/v1/foods/$id');
  }

  Future<dynamic> _foodQuery(String path, Map<String, dynamic> params, CancelToken? cancelToken) =>
      cancelToken == null ? _api.get(path, queryParameters: params)
          : _api.getCancellable(path, queryParameters: params, cancelToken: cancelToken);

  Future<List<ReferenceFoodItem>> searchReferenceFoods(String query, {CancelToken? cancelToken}) async {
    if (query.trim().isEmpty) return const [];
    final data = await _foodQuery('/api/v1/foods/reference', {'q': query.trim()}, cancelToken);
    final raw = (_asMap(data)['foods'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(ReferenceFoodItem.fromJson)
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Measurements
  // ---------------------------------------------------------------------------

  Future<MeasurementDashboard> getMeasurements({String range = '30'}) async {
    final data = await _api.get(
      '/api/v1/measurements',
      queryParameters: {'range': range},
    );
    return MeasurementDashboard.fromJson(_asMap(data));
  }

  Future<MeasurementEntry> createMeasurement({
    required MeasurementWritePayload payload,
    String? requestId,
  }) async {
    final data = await _api.post(
      '/api/v1/measurements',
      data: {
        'requestId': requestId ?? newRequestId(),
        'measurement': payload.toMeasurementJson(),
      },
    );
    return MeasurementEntry.fromJson(_asMap(_asMap(data)['entry']));
  }

  Future<MeasurementEntry> updateMeasurement({
    required String id,
    required int version,
    required MeasurementWritePayload payload,
  }) async {
    final data = await _api.patch(
      '/api/v1/measurements/$id',
      data: {
        'version': version,
        'measurement': payload.toMeasurementJson(),
      },
    );
    return MeasurementEntry.fromJson(_asMap(_asMap(data)['entry']));
  }

  Future<void> deleteMeasurement({
    required String id,
    required int version,
  }) async {
    await _api.delete(
      '/api/v1/measurements/$id',
      data: {'version': version},
    );
  }

  // ---------------------------------------------------------------------------
  // Supplements
  // ---------------------------------------------------------------------------

  Future<SupplementItem> createSupplement(
    SupplementCreatePayload payload,
    String requestId,
  ) async {
    final data = await _api.post(
      '/api/v1/supplements',
      data: payload.toJson(requestId: requestId),
    );
    return SupplementItem.fromJson(_asMap(_asMap(data)['supplement']));
  }

  Future<SupplementItem> updateSupplement(
    String id,
    Map<String, dynamic> changes,
  ) async {
    if (changes.isEmpty) throw const FormatException('至少修改一项内容。');
    final data = await _api.patch('/api/v1/supplements/$id', data: changes);
    return SupplementItem.fromJson(_asMap(_asMap(data)['supplement']));
  }

  Future<void> deleteSupplement(String id) async {
    await _api.delete('/api/v1/supplements/$id');
  }

  Future<DietTrendsResponse> getTrends({int days = 30}) async {
    final data = await _api.get(
      '/api/v1/trends',
      queryParameters: {'days': days},
    );
    return DietTrendsResponse.fromJson(_asMap(data));
  }

  Future<SupplementDashboard> getSupplements(String date) async {
    final data = await _api.get(
      '/api/v1/supplements',
      queryParameters: {'date': date},
    );
    return SupplementDashboard.fromJson(_asMap(data));
  }

  Future<SupplementIntake> recordSupplementIntake({
    required String supplementId,
    required String date,
    required SupplementSlot slot,
    double? quantity,
    String? takenTime,
    String? note,
    String? requestId,
  }) async {
    final data = await _api.post(
      '/api/v1/supplements/intakes',
      data: {
        'requestId': requestId ?? newRequestId(),
        'intake': {
          'supplementId': supplementId,
          'date': date,
          'slot': slot.apiValue,
          'quantity': ?quantity,
          'takenTime': takenTime,
          'note': note,
        },
      },
    );
    return SupplementIntake.fromJson(_asMap(_asMap(data)['entry']));
  }

  Future<SupplementIntake> recordAdhocSupplementIntake({
    required String date,
    required SupplementSlot slot,
    required String name,
    required double quantity,
    required String unit,
    String? spec,
    String? takenTime,
    String? note,
    String? requestId,
  }) async {
    final data = await _api.post(
      '/api/v1/supplements/intakes',
      data: {
        'requestId': requestId ?? newRequestId(),
        'intake': {
          'supplementId': null,
          'date': date,
          'slot': slot.apiValue,
          'name': name.trim(),
          'quantity': quantity,
          'unit': unit.trim(),
          'spec': spec?.trim().isEmpty == true ? null : spec?.trim(),
          'takenTime': takenTime,
          'note': note,
        },
      },
    );
    return SupplementIntake.fromJson(_asMap(_asMap(data)['entry']));
  }

  /// Sends supplement check-ins in idempotent chunks of <= 30 items per API spec.
  Future<List<SupplementIntake>> recordSupplementBatch(
    List<Map<String, dynamic>> items,
  ) async {
    final results = <SupplementIntake>[];
    for (final chunk in chunkItems(items, supplementBatchChunkSize)) {
      final data = await _api.post(
        '/api/v1/supplements/intakes/batch',
        data: {'items': chunk},
      );
      final raw = (_asMap(data)['entries'] as List?) ?? const [];
      results.addAll(
        raw.whereType<Map<String, dynamic>>().map(SupplementIntake.fromJson),
      );
    }
    return results;
  }

  Future<SupplementIntake> updateSupplementIntake({
    required String id,
    required int version,
    required String date,
    required SupplementSlot slot,
    required double quantity,
    String? takenTime,
    String? note,
  }) async {
    final data = await _api.patch(
      '/api/v1/supplements/intakes/$id',
      data: {
        'version': version,
        'intake': {
          'date': date,
          'slot': slot.apiValue,
          'quantity': quantity,
          'takenTime': takenTime,
          'note': note,
        },
      },
    );
    return SupplementIntake.fromJson(_asMap(_asMap(data)['entry']));
  }

  Future<void> deleteSupplementIntake({
    required String id,
    required int version,
  }) async {
    await _api.delete(
      '/api/v1/supplements/intakes/$id',
      data: {'version': version},
    );
  }

  // ---------------------------------------------------------------------------
  // Goals, Profile & Records
  // ---------------------------------------------------------------------------

  Future<DailyGoals> getGoals() async {
    final data = await _api.get('/api/v1/goals');
    return DailyGoals.fromJson(_asMap(_asMap(data)['goals']));
  }

  Future<DailyGoals> saveGoals(DailyGoals goals) async {
    final data = await _api.put('/api/v1/goals', data: goals.toPutJson());
    return DailyGoals.fromJson(_asMap(_asMap(data)['goals']));
  }

  Future<UserProfile> getProfile() async {
    final data = await _api.get('/api/v1/profile');
    return UserProfile.fromJson(_asMap(_asMap(data)['profile']));
  }

  Future<UserProfile> saveProfile(UserProfile profile) async {
    final data = await _api.put('/api/v1/profile', data: profile.toPutJson());
    return UserProfile.fromJson(_asMap(_asMap(data)['profile']));
  }

  Future<WorkoutDashboard> getWorkoutDashboard(
    String date,
    String weekStart,
  ) async {
    if (BizDate.isFuture(date) ||
        getWeekRange(
              weekStart,
            ).start.compareTo(getWeekRange(BizDate.today()).start) >
            0) {
      throw const FormatException('请选择可查看的日期和自然周。');
    }
    return WorkoutDashboard.fromJson(
      _asMap(
        await _api.get(
          '/api/v1/workouts',
          queryParameters: {'date': date, 'weekStart': weekStart},
        ),
      ),
    );
  }

  Future<List<WorkoutExercise>> getWorkoutExercises() async {
    final data = _asMap(await _api.get('/api/v1/workouts/exercises'));
    return (data['exercises'] as List)
        .cast<WorkoutJson>()
        .map(WorkoutExercise.fromJson)
        .toList();
  }

  Future<WorkoutExercise> createWorkoutExercise(
    WorkoutExerciseCreatePayload payload,
    String id,
  ) async {
    final data = _asMap(
      await _api.post('/api/v1/workouts/exercises', data: payload.toJson(id)),
    );
    return WorkoutExercise.fromJson(_asMap(data['exercise']));
  }

  Future<WorkoutExerciseDetail> getWorkoutDetail(String id) async =>
      WorkoutExerciseDetail.fromJson(
        _asMap(await _api.get('/api/v1/workouts/exercises/$id')),
      );
  Future<WorkoutExercise> patchWorkoutExercise(
    String id,
    WorkoutExercisePatchPayload patch,
  ) async {
    final data = _asMap(
      await _api.patch('/api/v1/workouts/exercises/$id', data: patch.fields),
    );
    return WorkoutExercise.fromJson(_asMap(data['exercise']));
  }

  Future<void> deleteWorkoutExercise(String id) async {
    await _api.delete('/api/v1/workouts/exercises/$id');
  }

  Future<void> reorderWorkoutExercises(List<String> ids) async {
    if (ids.isEmpty || ids.length > 200 || ids.toSet().length != ids.length) {
      throw const FormatException('请选择 1–200 个不同动作排序。');
    }
    await _api.post(
      '/api/v1/workouts/exercises/reorder',
      data: {'exerciseIds': ids},
    );
  }

  Future<WorkoutLogEntry> createWorkoutLog(
    WorkoutLogCreatePayload payload,
    String id,
  ) async {
    final data = _asMap(
      await _api.post('/api/v1/workouts/logs', data: payload.toJson(id)),
    );
    return WorkoutLogEntry.fromJson(_asMap(data['entry']));
  }

  Future<WorkoutLogEntry> patchWorkoutLog(
    String id,
    int version,
    WorkoutLogUpdatePayload payload,
  ) async {
    final data = _asMap(
      await _api.patch(
        '/api/v1/workouts/logs/$id',
        data: {'version': version, 'log': payload.toJson()},
      ),
    );
    return WorkoutLogEntry.fromJson(_asMap(data['entry']));
  }

  Future<void> deleteWorkoutLog(String id, int version) async {
    await _api.delete('/api/v1/workouts/logs/$id', data: {'version': version});
  }

  Future<ClearRecordsResult> clearAllRecords() async {
    final data = _asMap(await _api.delete('/api/v1/records'));
    if (data['ok'] != true || data['cleared'] is! Map) {
      throw const ApiException(message: '清空结果待核对。');
    }
    return ClearRecordsResult.fromJson(data);
  }

  /// Submits a 7-day grace-period account deletion request (`DELETE /api/v1/account`).
  Future<AccountDeletionResult> requestAccountDeletion() async {
    final data = _asMap(await _api.delete('/api/v1/account'));
    if (data['ok'] != true) {
      throw const ApiException(message: '注销申请提交结果待核对，请稍后重试。');
    }
    return AccountDeletionResult.fromJson(data);
  }

  static List<List<T>> chunkItems<T>(List<T> items, int maxChunkSize) {
    if (items.isEmpty) return const [];
    final chunks = <List<T>>[];
    for (var i = 0; i < items.length; i += maxChunkSize) {
      final end = (i + maxChunkSize).clamp(0, items.length);
      chunks.add(items.sublist(i, end));
    }
    return chunks;
  }

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    throw const ApiException(message: '服务端返回了意外的数据结构。');
  }
}
