import 'dart:convert';
import 'dart:typed_data';

import '../config/app_config.dart';
import '../models/auth_models.dart';
import '../models/meal_models.dart';
import '../models/measurement_models.dart';
import '../models/profile_models.dart';
import '../models/supplement_models.dart';
import 'local_snapshot_cache_memory.dart';
import 'local_snapshot_cache_memory.dart'
    if (dart.library.io) 'local_snapshot_cache_io.dart'
    as platform;

/// Computes a lowercase hex SHA-256 digest of [input] using UTF-8 bytes.
///
/// Implemented in pure Dart (FIPS 180-4) so account directory hashing works
/// identically on iOS, Android, desktop, and web with zero extra dependencies.
String sha256Hex(String input) {
  final bytes = utf8.encode(input);
  final bitLength = bytes.length * 8;
  final paddedLength = ((bytes.length + 9 + 63) ~/ 64) * 64;
  final padded = Uint8List(paddedLength)..setAll(0, bytes);
  padded[bytes.length] = 0x80;

  final data = ByteData.sublistView(padded);
  // Write 64-bit big-endian bit length safely across both 64-bit VM and web.
  final highBits = (bitLength / 0x100000000).floor();
  final lowBits = bitLength & 0xFFFFFFFF;
  data.setUint32(paddedLength - 8, highBits, Endian.big);
  data.setUint32(paddedLength - 4, lowBits, Endian.big);

  const k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  var h0 = 0x6a09e667;
  var h1 = 0xbb67ae85;
  var h2 = 0x3c6ef372;
  var h3 = 0xa54ff53a;
  var h4 = 0x510e527f;
  var h5 = 0x9b05688c;
  var h6 = 0x1f83d9ab;
  var h7 = 0x5be0cd19;

  int rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xFFFFFFFF;

  final w = Uint32List(64);
  for (var offset = 0; offset < paddedLength; offset += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = data.getUint32(offset + i * 4, Endian.big);
    }
    for (var i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
    }

    var a = h0;
    var b = h1;
    var c = h2;
    var d = h3;
    var e = h4;
    var f = h5;
    var g = h6;
    var h = h7;

    for (var i = 0; i < 64; i++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
      final temp1 = (h + s1 + ch + k[i] + w[i]) & 0xFFFFFFFF;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xFFFFFFFF;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xFFFFFFFF;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xFFFFFFFF;
    }

    h0 = (h0 + a) & 0xFFFFFFFF;
    h1 = (h1 + b) & 0xFFFFFFFF;
    h2 = (h2 + c) & 0xFFFFFFFF;
    h3 = (h3 + d) & 0xFFFFFFFF;
    h4 = (h4 + e) & 0xFFFFFFFF;
    h5 = (h5 + f) & 0xFFFFFFFF;
    h6 = (h6 + g) & 0xFFFFFFFF;
    h7 = (h7 + h) & 0xFFFFFFFF;
  }

  final buffer = StringBuffer();
  for (final word in [h0, h1, h2, h3, h4, h5, h6, h7]) {
    buffer.write(word.toRadixString(16).padLeft(8, '0'));
  }
  return buffer.toString();
}

/// Normalizes a server URL to its origin (`scheme://host[:port]`).
String normalizeSnapshotOrigin(String baseUrl) {
  final uri = Uri.tryParse(baseUrl.trim());
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    return uri.origin;
  }
  return baseUrl.trim();
}

/// Account-isolated directory key: `sha256(origin + '|' + userId)`.
String snapshotScopeHash(String origin, String userId) =>
    sha256Hex('${normalizeSnapshotOrigin(origin)}|$userId');

/// Read-only non-sensitive offline snapshot for a single signed-in account.
///
/// Security invariants:
/// - Never persists auth tokens, passwords, or DeepSeek API keys.
/// - Strips every [MealPhoto.url] and [MealPhoto.thumbUrl] before serialization
///   so signed COS URLs are never written to disk.
/// - Retains at most [maxCachedDays] recent business days for summaries and
///   supplement dashboards.
class AccountSnapshot {
  AccountSnapshot({
    required this.origin,
    required this.user,
    required this.today,
    required this.savedAtUtc,
    Map<String, DailySummary> summariesByDate = const {},
    Map<String, SupplementDashboard> supplementsByDate = const {},
    this.goals = DailyGoals.defaults,
    this.profile = const UserProfile(),
    this.measurements,
    this.foods = const [],
    this.recentFoods = const [],
    this.foodsLoaded = false,
  }) : summariesByDate = Map.unmodifiable(
         _pruneRecentDays(
           {
             for (final entry in summariesByDate.entries)
               entry.key: stripSummaryPhotoUrls(entry.value),
           },
           referenceToday: today,
         ),
       ),
       supplementsByDate = Map.unmodifiable(
         _pruneRecentDays(supplementsByDate, referenceToday: today),
       );

  static const int schemaVersion = 1;
  static const int maxCachedDays = 7;

  final String origin;
  final AuthUser user;
  final String today;
  final String savedAtUtc;
  final Map<String, DailySummary> summariesByDate;
  final Map<String, SupplementDashboard> supplementsByDate;
  final DailyGoals goals;
  final UserProfile profile;
  final MeasurementDashboard? measurements;
  final List<FoodItem> foods;
  final List<FoodItem> recentFoods;
  final bool foodsLoaded;

  DailySummary? summaryFor(String date) => summariesByDate[date];
  SupplementDashboard? supplementsFor(String date) => supplementsByDate[date];

  AccountSnapshot copyWith({
    String? origin,
    AuthUser? user,
    String? today,
    String? savedAtUtc,
    Map<String, DailySummary>? summariesByDate,
    Map<String, SupplementDashboard>? supplementsByDate,
    DailyGoals? goals,
    UserProfile? profile,
    Object? measurements = _snapshotUnset,
    List<FoodItem>? foods,
    List<FoodItem>? recentFoods,
    bool? foodsLoaded,
  }) {
    return AccountSnapshot(
      origin: origin ?? this.origin,
      user: user ?? this.user,
      today: today ?? this.today,
      savedAtUtc: savedAtUtc ?? this.savedAtUtc,
      summariesByDate: summariesByDate ?? this.summariesByDate,
      supplementsByDate: supplementsByDate ?? this.supplementsByDate,
      goals: goals ?? this.goals,
      profile: profile ?? this.profile,
      measurements: identical(measurements, _snapshotUnset)
          ? this.measurements
          : measurements as MeasurementDashboard?,
      foods: foods ?? this.foods,
      recentFoods: recentFoods ?? this.recentFoods,
      foodsLoaded: foodsLoaded ?? this.foodsLoaded,
    );
  }

  /// Strips remote photo URLs while keeping photo metadata and `id` so local
  /// die-cut stickers remain renderable offline.
  static DailySummary stripSummaryPhotoUrls(DailySummary summary) {
    return DailySummary(
      date: summary.date,
      totals: summary.totals,
      goals: summary.goals,
      goalSource: summary.goalSource,
      byMeal: [
        for (final group in summary.byMeal)
          MealGroup(
            mealType: group.mealType,
            label: group.label,
            entries: group.entries,
            version: group.version,
            photos: [
              for (final photo in group.photos)
                MealPhoto(
                  id: photo.id,
                  date: photo.date,
                  mealType: photo.mealType,
                  url: '',
                  thumbUrl: '',
                  width: photo.width,
                  height: photo.height,
                  position: photo.position,
                ),
            ],
          ),
      ],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'schemaVersion': schemaVersion,
      'origin': normalizeSnapshotOrigin(origin),
      'today': today,
      'savedAtUtc': savedAtUtc,
      'user': _encodeUser(user),
      'goals': goals.toPutJson(),
      'profile': _encodeProfile(profile),
      'measurements': measurements == null
          ? null
          : _encodeMeasurements(measurements!),
      'summariesByDate': {
        for (final entry in summariesByDate.entries)
          entry.key: _encodeSummary(stripSummaryPhotoUrls(entry.value)),
      },
      'supplementsByDate': {
        for (final entry in supplementsByDate.entries)
          entry.key: _encodeSupplementDashboard(entry.value),
      },
      'foods': [for (final food in foods) _encodeFood(food)],
      'recentFoods': [for (final food in recentFoods) _encodeFood(food)],
      'foodsLoaded': foodsLoaded,
    };
  }

  static AccountSnapshot? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    if (raw['schemaVersion'] != schemaVersion) return null;
    final origin = raw['origin'];
    final today = raw['today'];
    final userRaw = raw['user'];
    if (origin is! String ||
        origin.trim().isEmpty ||
        today is! String ||
        !_isValidYmd(today) ||
        userRaw is! Map<String, dynamic>) {
      return null;
    }
    final user = AuthUser.fromJson(userRaw);
    if (user.id.trim().isEmpty) return null;

    final summaries = <String, DailySummary>{};
    final rawSummaries = raw['summariesByDate'];
    if (rawSummaries is Map<String, dynamic>) {
      for (final entry in rawSummaries.entries) {
        if (!_isValidYmd(entry.key)) continue;
        final value = entry.value;
        if (value is! Map<String, dynamic>) continue;
        final parsed = DailySummary.fromJson(value);
        if (parsed.date == entry.key) {
          summaries[entry.key] = stripSummaryPhotoUrls(parsed);
        }
      }
    }

    final supplements = <String, SupplementDashboard>{};
    final rawSupplements = raw['supplementsByDate'];
    if (rawSupplements is Map<String, dynamic>) {
      for (final entry in rawSupplements.entries) {
        if (!_isValidYmd(entry.key)) continue;
        final value = entry.value;
        if (value is! Map<String, dynamic>) continue;
        final parsed = SupplementDashboard.fromJson(value);
        if (parsed.date == entry.key) {
          supplements[entry.key] = parsed;
        }
      }
    }

    final rawGoals = raw['goals'];
    final rawProfile = raw['profile'];
    final rawMeasurements = raw['measurements'];

    return AccountSnapshot(
      origin: normalizeSnapshotOrigin(origin),
      user: user,
      today: today,
      savedAtUtc: (raw['savedAtUtc'] as String?) ?? '',
      summariesByDate: summaries,
      supplementsByDate: supplements,
      goals: rawGoals is Map<String, dynamic>
          ? DailyGoals.fromJson(rawGoals)
          : DailyGoals.defaults,
      profile: rawProfile is Map<String, dynamic>
          ? UserProfile.fromJson(rawProfile)
          : const UserProfile(),
      measurements: rawMeasurements is Map<String, dynamic>
          ? MeasurementDashboard.fromJson(rawMeasurements)
          : null,
      foods: ((raw['foods'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(FoodItem.fromJson)
          .toList(),
      recentFoods: ((raw['recentFoods'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(FoodItem.fromJson)
          .toList(),
      foodsLoaded: raw['foodsLoaded'] == true,
    );
  }
}

/// Per-account private snapshot store with disk (IO) and memory implementations.
abstract interface class LocalSnapshotCache {
  factory LocalSnapshotCache() => platform.createLocalSnapshotCache();
  factory LocalSnapshotCache.memory() = MemoryLocalSnapshotCache;

  Future<void> write(String origin, String userId, AccountSnapshot snapshot);
  Future<AccountSnapshot?> read(String origin, String userId);
  Future<AccountSnapshot?> readLatestForOrigin(String origin);
  Future<void> clearAccount(String origin, String userId);
  Future<void> clearAll();
}

const Object _snapshotUnset = Object();

bool _isValidYmd(String value) {
  try {
    BizDate.parse(value);
    return true;
  } catch (_) {
    return false;
  }
}

Map<String, T> _pruneRecentDays<T>(
  Map<String, T> source, {
  required String referenceToday,
}) {
  if (source.isEmpty) return const {};
  final validKeys = source.keys.where(_isValidYmd).toList()
    ..sort((a, b) => b.compareTo(a));
  final hasRefToday = _isValidYmd(referenceToday);
  final minDate = hasRefToday
      ? BizDate.shift(referenceToday, -(AccountSnapshot.maxCachedDays - 1))
      : null;

  final kept = <String, T>{};
  for (final key in validKeys) {
    if (kept.length >= AccountSnapshot.maxCachedDays) break;
    if (hasRefToday) {
      if (key.compareTo(referenceToday) > 0) continue;
      if (minDate != null && key.compareTo(minDate) < 0) continue;
    }
    kept[key] = source[key] as T;
  }
  return kept;
}

Map<String, dynamic> _encodeUser(AuthUser user) => {
  'id': user.id,
  'name': user.name,
  'email': user.email,
  'phoneNumber': user.phoneNumber,
  'phoneNumberVerified': user.phoneNumberVerified,
};

Map<String, dynamic> _encodeProfile(UserProfile profile) => {
  'gender': profile.gender,
  'heightCm': profile.heightCm,
  'weightKg': profile.weightKg,
  'targetWeightKg': profile.targetWeightKg,
};

Map<String, dynamic> _encodeMacroTotals(MacroTotals totals) => {
  'calories': totals.calories,
  'protein': totals.protein,
  'carbs': totals.carbs,
  'fat': totals.fat,
};

Map<String, dynamic> _encodeMealEntry(MealEntry entry) => {
  'id': entry.id,
  'date': entry.date,
  'mealType': entry.mealType.apiValue,
  'foodId': entry.foodId,
  'name': entry.name,
  'grams': entry.grams,
  'calories': entry.calories,
  'protein': entry.protein,
  'carbs': entry.carbs,
  'fat': entry.fat,
  'createdAt': entry.createdAt,
};

Map<String, dynamic> _encodeMealPhotoStripped(MealPhoto photo) => {
  'id': photo.id,
  'date': photo.date,
  'mealType': photo.mealType.apiValue,
  // Intentionally stripped: signed COS URLs must never persist in local cache.
  'url': '',
  'thumbUrl': '',
  'width': photo.width,
  'height': photo.height,
  'position': photo.position,
};

Map<String, dynamic> _encodeMealGroup(MealGroup group) => {
  'mealType': group.mealType.apiValue,
  'label': group.label,
  'entries': [for (final entry in group.entries) _encodeMealEntry(entry)],
  'photos': [
    for (final photo in group.photos) _encodeMealPhotoStripped(photo),
  ],
  'version': group.version,
};

Map<String, dynamic> _encodeSummary(DailySummary summary) => {
  'date': summary.date,
  'byMeal': [for (final group in summary.byMeal) _encodeMealGroup(group)],
  'totals': _encodeMacroTotals(summary.totals),
  'goals': _encodeMacroTotals(summary.goals),
  'goalSource': summary.goalSource,
};

Map<String, dynamic> _encodeFood(FoodItem food) => {
  'id': food.id,
  'name': food.name,
  'brand': food.brand,
  'calories': food.calories,
  'protein': food.protein,
  'carbs': food.carbs,
  'fat': food.fat,
  'servingGrams': food.servingGrams,
  'isFavorite': food.isFavorite,
};

Map<String, dynamic> _encodeMeasurementEntry(MeasurementEntry entry) => {
  'id': entry.id,
  'kind': entry.kind.apiValue,
  'date': entry.date,
  'time': entry.time,
  'timeZone': entry.timeZone,
  'value': entry.value,
  'systolic': entry.systolic,
  'diastolic': entry.diastolic,
  'period': entry.period?.apiValue,
  'note': entry.note,
  'version': entry.version,
  'createdAt': entry.createdAt,
};

Map<String, dynamic> _encodeMeasurements(MeasurementDashboard dash) => {
  'range': dash.range,
  'entries': [for (final entry in dash.entries) _encodeMeasurementEntry(entry)],
  'latest': {
    'weight': dash.latestWeight == null
        ? null
        : _encodeMeasurementEntry(dash.latestWeight!),
    'bodyFat': dash.latestBodyFat == null
        ? null
        : _encodeMeasurementEntry(dash.latestBodyFat!),
    'bloodPressure': dash.latestBloodPressure == null
        ? null
        : _encodeMeasurementEntry(dash.latestBloodPressure!),
  },
  'previous': {
    'weight': dash.previousWeight == null
        ? null
        : _encodeMeasurementEntry(dash.previousWeight!),
    'bodyFat': dash.previousBodyFat == null
        ? null
        : _encodeMeasurementEntry(dash.previousBodyFat!),
    'bloodPressure': dash.previousBloodPressure == null
        ? null
        : _encodeMeasurementEntry(dash.previousBloodPressure!),
  },
  'targetWeightKg': dash.targetWeightKg,
  'legacyWeightKg': dash.legacyWeightKg,
  'today': dash.today,
  'timeZone': dash.timeZone,
};

Map<String, dynamic> _encodeSupplementItem(SupplementItem item) => {
  'id': item.id,
  'name': item.name,
  'defaultQuantity': item.defaultQuantity,
  'unit': item.unit,
  'spec': item.spec,
  'mode': item.mode.apiValue,
  'status': item.status,
  'schedule': [for (final slot in item.schedule) slot.toJson()],
  'weekdays': item.weekdays,
  'note': item.note,
  'startDate': item.startDate,
};

Map<String, dynamic> _encodeSupplementIntake(SupplementIntake intake) => {
  'id': intake.id,
  'supplementId': intake.supplementId,
  'date': intake.date,
  'slot': intake.slot.apiValue,
  'takenTime': intake.takenTime,
  'name': intake.name,
  'quantity': intake.quantity,
  'unit': intake.unit,
  'spec': intake.spec,
  'note': intake.note,
  'isAdhoc': intake.isAdhoc,
  'version': intake.version,
};

Map<String, dynamic> _encodeSupplementRecentDay(SupplementRecentDay day) => {
  'date': day.date,
  'planned': day.planned,
  'completed': day.completed,
  'taken': day.taken,
};

Map<String, dynamic> _encodeSupplementDashboard(SupplementDashboard dash) => {
  'date': dash.date,
  'today': dash.today,
  'timeZone': dash.timeZone,
  'supplements': [
    for (final item in dash.supplements) _encodeSupplementItem(item),
  ],
  'intakes': [
    for (final intake in dash.intakes) _encodeSupplementIntake(intake),
  ],
  'windowIntakes': [
    for (final intake in dash.windowIntakes) _encodeSupplementIntake(intake),
  ],
  'recentDays': [
    for (final day in dash.recentDays) _encodeSupplementRecentDay(day),
  ],
};
