import '../theme/bodytrace_tokens.dart';

enum MealType {
  breakfast('breakfast', '早餐', AmbientWash.yellow),
  lunch('lunch', '午餐', AmbientWash.green),
  dinner('dinner', '晚餐', AmbientWash.peach),
  snack('snack', '加餐', AmbientWash.lavender);

  const MealType(this.apiValue, this.label, this.wash);

  final String apiValue;
  final String label;
  final AmbientWash wash;

  static MealType fromApi(String raw) {
    return MealType.values.firstWhere(
      (value) => value.apiValue == raw,
      orElse: () => MealType.snack,
    );
  }
}

/// Top-level capture entry mode for `QuickCaptureScreen`.
enum CaptureMode {
  camera,
  input;

  static CaptureMode? tryParse(String? raw) {
    if (raw == null) return null;
    for (final mode in CaptureMode.values) {
      if (mode.name == raw) return mode;
    }
    return null;
  }
}

/// User-configured default tab when opening `QuickCaptureScreen` from the
/// center `+` button on `FloatingDock`.
enum CaptureDefaultMode {
  lastUsed('上次使用'),
  input('输入台'),
  camera('相机');

  const CaptureDefaultMode(this.label);

  final String label;

  static CaptureDefaultMode? tryParse(String? raw) {
    if (raw == null) return null;
    for (final mode in CaptureDefaultMode.values) {
      if (mode.name == raw) return mode;
    }
    return null;
  }
}

class MacroTotals {
  const MacroTotals({
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
  });

  final double calories;
  final double protein;
  final double carbs;
  final double fat;

  static const MacroTotals zero = MacroTotals(
    calories: 0,
    protein: 0,
    carbs: 0,
    fat: 0,
  );

  factory MacroTotals.fromJson(Map<String, dynamic> json) {
    return MacroTotals(
      calories: _num(json['calories']),
      protein: _num(json['protein']),
      carbs: _num(json['carbs']),
      fat: _num(json['fat']),
    );
  }
}

class MealEntry {
  const MealEntry({
    required this.id,
    required this.date,
    required this.mealType,
    required this.name,
    required this.grams,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.foodId,
    this.createdAt,
  });

  final String id;
  final String date;
  final MealType mealType;
  final String? foodId;
  final String name;
  final double grams;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final String? createdAt;

  MealEntry copyWith({
    double? grams,
    double? calories,
    double? protein,
    double? carbs,
    double? fat,
  }) {
    return MealEntry(
      id: id,
      date: date,
      mealType: mealType,
      foodId: foodId,
      name: name,
      grams: grams ?? this.grams,
      calories: calories ?? this.calories,
      protein: protein ?? this.protein,
      carbs: carbs ?? this.carbs,
      fat: fat ?? this.fat,
      createdAt: createdAt,
    );
  }

  factory MealEntry.fromJson(Map<String, dynamic> json) {
    return MealEntry(
      id: (json['id'] ?? '').toString(),
      date: (json['date'] ?? '').toString(),
      mealType: MealType.fromApi((json['mealType'] ?? 'snack').toString()),
      foodId: json['foodId'] as String?,
      name: (json['name'] ?? '').toString(),
      grams: _num(json['grams']),
      calories: _num(json['calories']),
      protein: _num(json['protein']),
      carbs: _num(json['carbs']),
      fat: _num(json['fat']),
      createdAt: json['createdAt'] as String?,
    );
  }
}

class MealPhoto {
  const MealPhoto({
    required this.id,
    required this.date,
    required this.mealType,
    required this.url,
    required this.thumbUrl,
    required this.width,
    required this.height,
    required this.position,
  });

  final String id;
  final String date;
  final MealType mealType;
  final String url;
  final String thumbUrl;
  final int width;
  final int height;
  final int position;

  factory MealPhoto.fromJson(Map<String, dynamic> json) {
    return MealPhoto(
      id: (json['id'] ?? '').toString(),
      date: (json['date'] ?? '').toString(),
      mealType: MealType.fromApi((json['mealType'] ?? 'snack').toString()),
      url: (json['url'] ?? '').toString(),
      thumbUrl: (json['thumbUrl'] ?? '').toString(),
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      position: (json['position'] as num?)?.toInt() ?? 0,
    );
  }
}

class MealGroup {
  const MealGroup({
    required this.mealType,
    required this.label,
    required this.entries,
    required this.photos,
    this.version,
  });

  final MealType mealType;
  final String label;
  final List<MealEntry> entries;
  final List<MealPhoto> photos;
  final String? version;

  double get totalCalories =>
      entries.fold(0, (sum, entry) => sum + entry.calories);

  factory MealGroup.fromJson(Map<String, dynamic> json) {
    final mealType = MealType.fromApi((json['mealType'] ?? 'snack').toString());
    final rawVersion = json['version'];
    final version = rawVersion is String && rawVersion.trim().isNotEmpty
        ? rawVersion.trim()
        : null;
    return MealGroup(
      mealType: mealType,
      label: (json['label'] ?? mealType.label).toString(),
      entries: ((json['entries'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MealEntry.fromJson)
          .toList(),
      photos: ((json['photos'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MealPhoto.fromJson)
          .toList(),
      version: version,
    );
  }
}

class ClearedMealResult {
  const ClearedMealResult({
    required this.mealEntries,
    required this.mealPhotos,
  });

  final int mealEntries;
  final int mealPhotos;

  bool get wasEmpty => mealEntries == 0 && mealPhotos == 0;

  factory ClearedMealResult.fromJson(Map<String, dynamic> json) {
    return ClearedMealResult(
      mealEntries: (json['mealEntries'] as num?)?.toInt() ?? 0,
      mealPhotos: (json['mealPhotos'] as num?)?.toInt() ?? 0,
    );
  }
}

class DailySummary {
  const DailySummary({
    required this.date,
    required this.byMeal,
    required this.totals,
    required this.goals,
    this.goalSource = 'base',
  });

  final String date;
  final List<MealGroup> byMeal;
  final MacroTotals totals;
  final MacroTotals goals;
  final String goalSource;

  List<MealEntry> get allEntries => [
    for (final group in byMeal) ...group.entries,
  ];

  factory DailySummary.fromJson(Map<String, dynamic> json) {
    return DailySummary(
      date: (json['date'] ?? '').toString(),
      byMeal: ((json['byMeal'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MealGroup.fromJson)
          .toList(),
      totals: MacroTotals.fromJson(
        (json['totals'] as Map<String, dynamic>?) ?? const {},
      ),
      goals: MacroTotals.fromJson(
        (json['goals'] as Map<String, dynamic>?) ?? const {},
      ),
      goalSource: (json['goalSource'] ?? 'base').toString(),
    );
  }
}

class FoodItem {
  const FoodItem({
    required this.id,
    required this.name,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.brand,
    this.servingGrams,
    this.isFavorite = false,
  });

  final String id;
  final String name;
  final String? brand;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double? servingGrams;
  final bool isFavorite;

  factory FoodItem.fromJson(Map<String, dynamic> json) {
    return FoodItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      brand: json['brand'] as String?,
      calories: _num(json['calories']),
      protein: _num(json['protein']),
      carbs: _num(json['carbs']),
      fat: _num(json['fat']),
      servingGrams: json['servingGrams'] == null
          ? null
          : _num(json['servingGrams']),
      isFavorite: json['isFavorite'] == true,
    );
  }
}

class ReferenceFoodItem {
  const ReferenceFoodItem({
    required this.id,
    required this.foodCode,
    required this.name,
    required this.category,
    this.englishName,
    this.dietaryFiber,
    this.edible,
    this.calories,
    this.protein,
    this.carbs,
    this.fat,
  });

  final int id;
  final String foodCode;
  final String name;
  final String category;
  final String? englishName;
  final double? dietaryFiber;
  final int? edible;
  final double? calories;
  final double? protein;
  final double? carbs;
  final double? fat;

  factory ReferenceFoodItem.fromJson(Map<String, dynamic> json) {
    return ReferenceFoodItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      foodCode: (json['foodCode'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      englishName: json['englishName'] as String?,
      dietaryFiber: (json['dietaryFiber'] as num?)?.toDouble(),
      edible: (json['edible'] as num?)?.toInt(),
      calories: json['calories'] == null ? null : _num(json['calories']),
      protein: json['protein'] == null ? null : _num(json['protein']),
      carbs: json['carbs'] == null ? null : _num(json['carbs']),
      fat: json['fat'] == null ? null : _num(json['fat']),
    );
  }
}

class RecentMealItem {
  const RecentMealItem({
    required this.id,
    this.foodId,
    required this.name,
    required this.grams,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
  });

  final String id;
  final String? foodId;
  final String name;
  final double grams;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;

  factory RecentMealItem.fromJson(Map<String, dynamic> json) => RecentMealItem(
    id: json['id'] as String,
    foodId: json['foodId'] as String?,
    name: json['name'] as String,
    grams: _num(json['grams']),
    calories: _num(json['calories']),
    protein: _num(json['protein']),
    carbs: _num(json['carbs']),
    fat: _num(json['fat']),
  );
}

class RecentMealSummary {
  const RecentMealSummary({
    required this.date,
    required this.mealType,
    required this.label,
    required this.itemCount,
    required this.totals,
    required this.items,
  });

  final String date;
  final MealType mealType;
  final String label;
  final int itemCount;
  final MacroTotals totals;
  final List<RecentMealItem> items;
  List<String> get itemNames =>
      List.unmodifiable(items.map((item) => item.name));

  factory RecentMealSummary.fromJson(Map<String, dynamic> json) {
    final mealType = MealType.fromApi((json['mealType'] ?? 'snack').toString());
    final rawItems = (json['items'] as List?) ?? const [];
    return RecentMealSummary(
      date: (json['date'] ?? '').toString(),
      mealType: mealType,
      label: (json['label'] ?? mealType.label).toString(),
      itemCount: (json['itemCount'] as num?)?.toInt() ?? rawItems.length,
      totals: MacroTotals.fromJson(
        (json['totals'] as Map<String, dynamic>?) ?? const {},
      ),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(RecentMealItem.fromJson)
          .toList(),
    );
  }
}

class FoodCreatePayload {
  const FoodCreatePayload({
    required this.name,
    required this.calories,
    this.brand,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.servingGrams,
  });

  final String name;
  final String? brand;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double? servingGrams;

  Map<String, dynamic> toJson() => FoodPatchPayload(
    name: name,
    brand: brand,
    calories: calories,
    protein: protein,
    carbs: carbs,
    fat: fat,
    servingGrams: servingGrams,
  ).toJson();
}

const _omitted = Object();

class FoodPatchPayload {
  const FoodPatchPayload({
    this.name,
    this.brand = _omitted,
    this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.servingGrams = _omitted,
    this.isFavorite,
  });

  final String? name;
  final double? calories;
  final double? protein;
  final double? carbs;
  final double? fat;
  final bool? isFavorite;
  // These two fields can be explicitly cleared with null.
  final Object? brand;
  final Object? servingGrams;

  factory FoodPatchPayload.changes(
    FoodItem original,
    FoodCreatePayload edited,
  ) {
    final newName = edited.name.trim();
    final newBrand = _brand(edited.brand);
    return FoodPatchPayload(
      name: original.name == newName ? null : newName,
      brand: original.brand == newBrand ? _omitted : newBrand,
      calories: original.calories == edited.calories ? null : edited.calories,
      protein: original.protein == edited.protein ? null : edited.protein,
      carbs: original.carbs == edited.carbs ? null : edited.carbs,
      fat: original.fat == edited.fat ? null : edited.fat,
      servingGrams: original.servingGrams == edited.servingGrams
          ? _omitted
          : edited.servingGrams,
    );
  }

  Map<String, dynamic> toJson() {
    final trimmedName = name?.trim();
    if (trimmedName != null &&
        (trimmedName.isEmpty || trimmedName.length > 100)) {
      throw const FormatException('食物名称须为 1–100 个字符。');
    }
    return {
      'name': ?trimmedName,
      if (!identical(brand, _omitted)) 'brand': _brand(brand as String?),
      if (calories != null) 'calories': _inRange(calories!, 0, 2000, '热量'),
      if (protein != null) 'protein': _inRange(protein!, 0, 200, '蛋白质'),
      if (carbs != null) 'carbs': _inRange(carbs!, 0, 200, '碳水'),
      if (fat != null) 'fat': _inRange(fat!, 0, 200, '脂肪'),
      if (!identical(servingGrams, _omitted))
        'servingGrams': servingGrams == null
            ? null
            : _inRange(servingGrams as num, 1, 5000, '每份克数'),
      'isFavorite': ?isFavorite,
    };
  }

  static String? _brand(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.length > 50) throw const FormatException('品牌不能超过 50 个字符。');
    return trimmed.isEmpty ? null : trimmed;
  }

  static num _inRange(num value, int min, int max, String label) {
    if (!value.isFinite || value < min || value > max) {
      throw FormatException('$label 须在 $min–$max 之间。');
    }
    return value;
  }
}

double _num(dynamic value) => (value as num?)?.toDouble() ?? 0;
