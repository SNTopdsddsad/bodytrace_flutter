/// Environment and business-date configuration aligned with BodyTrace backend.
///
/// Business dates (`YYYY-MM-DD`) always follow `APP_TIMEZONE` (`Asia/Shanghai`,
/// UTC+8) rather than device local timezone so travel or simulator timezone
/// drift never alters diet/measurement dates.
class AppConfig {
  const AppConfig._();

  static const String appTimeZone = 'Asia/Shanghai';
  static const Duration appUtcOffset = Duration(hours: 8);

  static const String productionBaseUrl = 'https://www.aigcwe.com';

  /// Hides unfinished BodyTrace Pro preview banners by default for App Store
  /// compliance (Guideline 2.1); pass `--dart-define=BODYTRACE_PRO_PREVIEW=true`
  /// when previewing Phase 3C subscription surfaces locally.
  static const bool enableProPreview = bool.fromEnvironment(
    'BODYTRACE_PRO_PREVIEW',
    defaultValue: false,
  );

  static const String _compiledBaseUrl = String.fromEnvironment(
    'BODYTRACE_API_URL',
    defaultValue: '',
  );

  static String defaultBaseUrl() {
    final trimmed = _compiledBaseUrl.trim();
    if (serverUri(trimmed) != null) return normalizeBaseUrl(trimmed);
    return productionBaseUrl;
  }

  static String normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return defaultBaseUrl();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  static Uri? serverUri(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    return uri;
  }
}

/// Business-date utilities strictly calculated in `Asia/Shanghai` (UTC+8).
class BizDate {
  const BizDate._();

  static String today([DateTime? nowUtc]) {
    final utc = (nowUtc ?? DateTime.now()).toUtc();
    final shanghai = utc.add(AppConfig.appUtcOffset);
    return formatYmd(shanghai.year, shanghai.month, shanghai.day);
  }

  static String formatYmd(int year, int month, int day) {
    final y = year.toString().padLeft(4, '0');
    final m = month.toString().padLeft(2, '0');
    final d = day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime parse(String ymd) {
    final parts = ymd.split('-');
    if (parts.length != 3) {
      throw FormatException('Invalid business date: $ymd');
    }
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final day = int.parse(parts[2]);
    final dt = DateTime.utc(year, month, day);
    if (dt.year != year || dt.month != month || dt.day != day) {
      throw FormatException('Non-existent calendar date: $ymd');
    }
    return dt;
  }

  static String shift(String ymd, int deltaDays) {
    final dt = parse(ymd).add(Duration(days: deltaDays));
    return formatYmd(dt.year, dt.month, dt.day);
  }

  static bool isFuture(String ymd, {String? referenceToday}) {
    final todayStr = referenceToday ?? today();
    return ymd.compareTo(todayStr) > 0;
  }

  /// Weekday index matching backend `src/lib/supplements.ts`: 0=周一 … 6=周日.
  static int weekdayMonday0(String ymd) => parse(ymd).weekday - 1;

  static const List<String> weekdayShortLabels = [
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  static String shortWeekday(String ymd) =>
      weekdayShortLabels[weekdayMonday0(ymd)];

  static String displayMonthDay(String ymd) {
    final dt = parse(ymd);
    return '${dt.month}月${dt.day}日';
  }

  static String displayFullDate(String ymd) {
    final dt = parse(ymd);
    return '${dt.year}年${dt.month}月${dt.day}日';
  }

  static String displayHeader(String ymd) {
    final dt = parse(ymd);
    return '${dt.month}月${dt.day}日 · 周${shortWeekday(ymd)}';
  }

  /// 极简月份展示文案：与参考今日同年显示「12月」，跨年时补全年份「2025年12月」。
  static String displayMonth(String ymd, {String? referenceToday}) {
    final dt = parse(ymd);
    final refYear = parse(referenceToday ?? today()).year;
    if (dt.year == refYear) {
      return '${dt.month}月';
    }
    return '${dt.year}年${dt.month}月';
  }
}

/// Nutrition rounding and snapshot scaling helpers matching `src/lib/nutrition.ts`.
class NutritionMath {
  const NutritionMath._();

  static double round1(double value) => (value * 10).round() / 10;

  static double scaleFromPer100g(double per100g, double grams) {
    // Match the API's scaleMacro operation order at decimal rounding boundaries.
    return round1(per100g * (grams / 100.0));
  }

  static double scaleSnapshotValue({
    required double previousValue,
    required double previousGrams,
    required double nextGrams,
  }) {
    if (previousGrams <= 0) return 0;
    return round1(previousValue * (nextGrams / previousGrams));
  }

  /// Derives a per-100g value from a recorded serving total so snapshot writes
  /// round-trip accurately back to the original 1-decimal serving total.
  static double per100gFromTotal(
    double total,
    double grams, {
    double? max,
  }) {
    if (!total.isFinite || !grams.isFinite || grams <= 0 || total <= 0) {
      return 0;
    }
    final raw = (total / grams) * 100.0;
    final rounded = (raw * 100).round() / 100.0;
    return max == null ? rounded : rounded.clamp(0.0, max);
  }

  static String formatNumber(double value) {
    final rounded = round1(value);
    if ((rounded - rounded.roundToDouble()).abs() < 0.001) {
      return rounded.round().toString();
    }
    return rounded.toStringAsFixed(1);
  }
}
