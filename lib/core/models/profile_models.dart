class DailyGoals {
  const DailyGoals({
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
  });

  final int calories;
  final int protein;
  final int carbs;
  final int fat;

  static const DailyGoals defaults = DailyGoals(
    calories: 2000,
    protein: 120,
    carbs: 220,
    fat: 60,
  );

  DailyGoals copyWith({
    int? calories,
    int? protein,
    int? carbs,
    int? fat,
  }) {
    return DailyGoals(
      calories: calories ?? this.calories,
      protein: protein ?? this.protein,
      carbs: carbs ?? this.carbs,
      fat: fat ?? this.fat,
    );
  }

  Map<String, dynamic> toPutJson() => {
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
      };

  factory DailyGoals.fromJson(Map<String, dynamic> json) {
    return DailyGoals(
      calories: (json['calories'] as num?)?.round() ?? 2000,
      protein: (json['protein'] as num?)?.round() ?? 120,
      carbs: (json['carbs'] as num?)?.round() ?? 220,
      fat: (json['fat'] as num?)?.round() ?? 60,
    );
  }
}

class UserProfile {
  const UserProfile({
    this.gender,
    this.heightCm,
    this.weightKg,
    this.targetWeightKg,
    this.deletionRestoredAt,
  });

  /// `male` | `female` | `other` | `null`
  final String? gender;
  final double? heightCm;

  /// Read-only on client when measurement weights exist; omitted on PUT to
  /// avoid `409` conflict per `docs/BodyTrace_API_Reference.md`.
  final double? weightKg;
  final double? targetWeightKg;

  /// Read-only UTC ISO-8601 timestamp populated by `GET /api/v1/profile` when
  /// a pending 7-day account deletion was auto-cancelled upon re-login.
  /// Strictly omitted from `PUT /api/v1/profile`.
  final String? deletionRestoredAt;

  String get genderLabel => switch (gender) {
        'male' => '男',
        'female' => '女',
        'other' => '其他',
        _ => '未填写',
      };

  double? get bmi {
    if (heightCm == null || weightKg == null || heightCm! <= 0) return null;
    final meters = heightCm! / 100.0;
    return weightKg! / (meters * meters);
  }

  UserProfile copyWith({
    Object? gender = _sentinel,
    Object? heightCm = _sentinel,
    Object? weightKg = _sentinel,
    Object? targetWeightKg = _sentinel,
    Object? deletionRestoredAt = _sentinel,
  }) {
    return UserProfile(
      gender: identical(gender, _sentinel) ? this.gender : gender as String?,
      heightCm: identical(heightCm, _sentinel)
          ? this.heightCm
          : heightCm as double?,
      weightKg: identical(weightKg, _sentinel)
          ? this.weightKg
          : weightKg as double?,
      targetWeightKg: identical(targetWeightKg, _sentinel)
          ? this.targetWeightKg
          : targetWeightKg as double?,
      deletionRestoredAt: identical(deletionRestoredAt, _sentinel)
          ? this.deletionRestoredAt
          : deletionRestoredAt as String?,
    );
  }

  /// PUT `/api/v1/profile` requires `gender`, `heightCm`, and `targetWeightKg`
  /// (nullable, never omitted), and intentionally omits `weightKg` and
  /// `deletionRestoredAt` so latest measurement weight stays authoritative
  /// without triggering 409 or sending read-only fields.
  Map<String, dynamic> toPutJson() => {
        'gender': gender,
        'heightCm': heightCm,
        'targetWeightKg': targetWeightKg,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      gender: json['gender'] as String?,
      heightCm: (json['heightCm'] as num?)?.toDouble(),
      weightKg: (json['weightKg'] as num?)?.toDouble(),
      targetWeightKg: (json['targetWeightKg'] as num?)?.toDouble(),
      deletionRestoredAt: json['deletionRestoredAt'] as String?,
    );
  }
}

class AccountDeletionResult {
  const AccountDeletionResult({
    required this.graceDays,
    required this.deletionRequestedAt,
    required this.effectiveAt,
  });

  final int graceDays;
  final String deletionRequestedAt;
  final String effectiveAt;

  factory AccountDeletionResult.fromJson(Map<String, dynamic> json) {
    return AccountDeletionResult(
      graceDays: (json['graceDays'] as num?)?.toInt() ?? 7,
      deletionRequestedAt: (json['deletionRequestedAt'] as String?) ?? '',
      effectiveAt: (json['effectiveAt'] as String?) ?? '',
    );
  }
}

class ClearRecordsResult {
  const ClearRecordsResult({
    required this.mealEntries,
    required this.measurements,
    required this.mealPhotos,
    required this.supplementIntakes,
    required this.workoutLogs,
  });

  final int mealEntries;
  final int measurements;
  final int mealPhotos;
  final int supplementIntakes;
  final int workoutLogs;

  factory ClearRecordsResult.fromJson(Map<String, dynamic> json) {
    final cleared = (json['cleared'] as Map<String, dynamic>?) ?? json;
    return ClearRecordsResult(
      mealEntries: (cleared['mealEntries'] as num?)?.toInt() ?? 0,
      measurements: (cleared['measurements'] as num?)?.toInt() ?? 0,
      mealPhotos: (cleared['mealPhotos'] as num?)?.toInt() ?? 0,
      supplementIntakes: (cleared['supplementIntakes'] as num?)?.toInt() ?? 0,
      workoutLogs: (cleared['workoutLogs'] as num?)?.toInt() ?? 0,
    );
  }
}

const Object _sentinel = Object();
