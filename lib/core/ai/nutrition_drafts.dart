import 'dart:convert';
import 'package:uuid/uuid.dart';
import '../models/meal_models.dart';
import 'deepseek_config.dart';

enum DraftStatus { pending, foodUnknown, mealUnknown, logged, stored }

enum DraftField { grams, name, calories, protein, carbs, fat }

enum AiStage { idle, preparingImage, searching, estimating }

extension DraftFoodBasis on FoodCreatePayload {
  FoodItem? matchLibraryFood(FoodItem? candidate) {
    if (candidate == null ||
        candidate.name != name.trim() ||
        candidate.calories != calories ||
        candidate.protein != protein ||
        candidate.carbs != carbs ||
        candidate.fat != fat) {
      return null;
    }
    return candidate;
  }
}

class NutritionDraft {
  NutritionDraft({
    required this.food,
    required this.grams,
    this.source = 'ai',
    this.personal,
    this.referenceCode,
    this.assumption = '',
    this.saveToLibrary = false,
    this.previousId,
    this.basisChanged = false,
  }) : id = const Uuid().v4();
  String id;
  final String? previousId;
  final bool basisChanged;
  FoodCreatePayload food;
  double grams;
  String source, assumption;
  FoodItem? personal, savedFood;
  String? referenceCode, message, targetDate;
  MealType? targetMeal;
  bool saveToLibrary, selected = true;
  final invalidInputs = <DraftField, String>{};
  bool get validInput => invalidInputs.isEmpty;
  DraftStatus status = DraftStatus.pending;
  bool get editable => status == DraftStatus.pending;
  FoodItem? get libraryMatch => food.matchLibraryFood(savedFood ?? personal);

  Map<String, dynamic> get context => {
    'previousDraftId': id,
    'name': food.name,
    'grams': grams,
    'per100g': food.toJson(),
    'source': source,
    'matchedFoodId': libraryMatch?.id,
    'matchedReferenceCode': referenceCode,
    'saved': !editable,
  };
}

typedef WebSource = ({String title, String url, String summary});

class NutritionEstimate {
  NutritionEstimate(
    this.items, {
    this.reply = '',
    this.replies = const [],
    this.sources = const [],
    this.searchWarning,
    this.webSearchUsed = false,
    this.visionUsed = false,
  });
  final List<NutritionDraft> items;
  final String reply;
  final List<String> replies;
  final List<WebSource> sources;
  final String? searchWarning;
  final bool webSearchUsed;
  final bool visionUsed;
}

const invalidEstimate = AiError('返回结构不完整，请重试或改用手动录入。');
Map<String, dynamic> parseAiObject(String text) {
  final left = text.indexOf('{'), right = text.lastIndexOf('}');
  if (left < 0 || right <= left) throw invalidEstimate;
  try {
    final value = jsonDecode(text.substring(left, right + 1));
    if (value is Map<String, dynamic>) return value;
  } on FormatException {
    throw invalidEstimate;
  }
  throw invalidEstimate;
}

double _number(dynamic raw, double min, double max) {
  final n = double.tryParse(raw.toString());
  if (n == null || !n.isFinite) throw invalidEstimate;
  return (n.clamp(min, max) * 10).round() / 10;
}

T? _match<T>(
  List<T> list,
  dynamic id,
  String name,
  String Function(T) identifier,
  String Function(T) label,
) {
  final hits = list.where(
    (e) => id != null
        ? identifier(e) == id
        : label(e).trim().toLowerCase() == name.toLowerCase(),
  );
  return hits.length == 1 ? hits.first : null;
}

NutritionEstimate parseDeepSeekEstimateContent(
  String text, {
  List<FoodItem> personal = const [],
  List<ReferenceFoodItem> references = const [],
  bool revising = false,
  List<WebSource> sources = const [],
  String? searchWarning,
  bool webSearchUsed = false,
  bool visionUsed = false,
}) {
  final obj = parseAiObject(text);
  final rows = obj['items'];
  if (rows is! List || rows.length > 12 || (rows.isEmpty && !revising)) {
    throw invalidEstimate;
  }
  final items = <NutritionDraft>[];
  for (final row in rows) {
    if (row is! Map || row['name'] is! String || row['per100g'] is! Map) {
      throw invalidEstimate;
    }
    final name = (row['name'] as String).trim();
    if (name.isEmpty || name.length > 100) throw invalidEstimate;
    final p = row['per100g'] as Map;
    final serving = row['servingGrams'] == null
        ? null
        : _number(row['servingGrams'], 1, 5000);
    final own = row['source'] == 'personal'
        ? _match(
            personal,
            row['matchedFoodId'],
            name,
            (x) => x.id,
            (x) => x.name,
          )
        : null;
    final ref = row['source'] == 'reference'
        ? _match(
            references,
            row['matchedReferenceCode'],
            name,
            (x) => x.foodCode,
            (x) => x.name,
          )
        : null;
    final official = ref?.calories == null ? null : ref;
    final food = FoodCreatePayload(
      name: own?.name ?? official?.name ?? name,
      calories:
          own?.calories ??
          official?.calories ??
          _number(p['calories'], 0, 2000),
      protein:
          own?.protein ??
          (official != null
              ? official.protein ?? 0
              : _number(p['protein'], 0, 200)),
      carbs:
          own?.carbs ??
          (official != null
              ? official.carbs ?? 0
              : _number(p['carbs'], 0, 200)),
      fat:
          own?.fat ??
          (official != null ? official.fat ?? 0 : _number(p['fat'], 0, 200)),
      servingGrams: own?.servingGrams ?? serving,
    );
    final prev = row['previousDraftId'];
    if (prev != null && prev is! String) throw invalidEstimate;
    items.add(
      NutritionDraft(
        food: food,
        grams: _number(row['grams'], 1, 5000),
        personal: own,
        referenceCode: official?.foodCode,
        source: own != null
            ? 'personal'
            : official != null
            ? 'reference'
            : 'ai',
        assumption: row['assumption']?.toString() ?? '',
        saveToLibrary: own == null && row['suggestSaveToLibrary'] == true,
        previousId: prev as String?,
        basisChanged: row['basisChanged'] == true,
      ),
    );
  }
  final replies = obj['quickReplies'];
  return NutritionEstimate(
    items,
    reply: obj['reply']?.toString() ?? '',
    sources: sources,
    searchWarning: searchWarning,
    webSearchUsed: webSearchUsed,
    visionUsed: visionUsed,
    replies: replies is List
        ? replies
              .whereType<String>()
              .map((s) => String.fromCharCodes(s.trim().runes.take(24)))
              .where((s) => s.isNotEmpty)
              .toSet()
              .take(4)
              .toList()
        : [],
  );
}

List<NutritionDraft> revisePendingDrafts(
  List<NutritionDraft> previous,
  List<NutritionDraft> next,
) {
  final revisions = <String, NutritionDraft>{};
  final additions = <NutritionDraft>[];
  for (final item in next) {
    final candidates = item.previousId == null
        ? previous.where((d) => d.editable)
        : previous;
    final matches = candidates
        .where(
          (d) => item.previousId != null
              ? item.previousId == d.id
              : (item.personal != null &&
                        item.personal?.id == d.personal?.id) ||
                    item.food.name.toLowerCase() == d.food.name.toLowerCase(),
        )
        .toList();
    if (matches.length > 1 ||
        (matches.isEmpty && item.previousId != null) ||
        (matches.isNotEmpty && revisions.containsKey(matches.first.id))) {
      throw const AiError('未能对应原有食物，已保留上一轮草稿。');
    }
    if (matches.isEmpty) {
      additions.add(item);
      continue;
    }
    final old = matches.single;
    revisions[old.id] = item;
    item.id = old.id;
    item.selected = old.selected;
    item.saveToLibrary = old.saveToLibrary;
    item.savedFood = old.savedFood;
    if (!item.basisChanged && item.food.name == old.food.name) {
      item.food = old.food;
      item.source = old.source;
      item.personal = old.personal;
      item.referenceCode = old.referenceCode;
    }
  }
  return [
    for (final old in previous)
      if (!old.editable)
        old
      else if (revisions.containsKey(old.id))
        revisions[old.id]!,
    ...additions,
  ];
}
