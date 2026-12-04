import 'dart:convert';

class AiError implements Exception {
  const AiError(this.message);
  final String message;
  @override
  String toString() => message;
}

const officialDeepSeek = 'https://api.deepseek.com';
const defaultDeepSeekModel = 'deepseek-flash';

String normalizeDeepSeekBaseUrl(String raw) {
  final input = raw.trim();
  // Match the authority before URI canonicalization can remove userinfo or dot segments.
  final match = RegExp(
    r'^https://api\.deepseek\.com(?::443)?((?:/(?:v1|beta))?(?:/chat/completions)?)/?$',
    caseSensitive: false,
  ).firstMatch(input);
  final path = match?.group(1);
  if (path == null || path != path.toLowerCase()) {
    throw const AiError('请输入 DeepSeek 官方 HTTPS 地址，支持 /v1 或 /beta。');
  }
  return officialDeepSeek +
      path.replaceFirst(RegExp(r'/chat/completions$'), '');
}

String maskApiKey(String key) {
  if (key.isEmpty) return '';
  if (key.length <= 2) return '••••';
  if (key.length <= 8) return '••••${key.substring(key.length - 2)}';
  return '${key.substring(0, 3)}••••••${key.substring(key.length - 4)}';
}

class DeepSeekConfig {
  DeepSeekConfig({
    required this.userId,
    required String apiKey,
    String baseUrl = officialDeepSeek,
    String model = '',
  }) : baseUrl = normalizeDeepSeekBaseUrl(baseUrl),
       model = model.trim().isEmpty || model.trim() == 'deepseek-chat'
           ? defaultDeepSeekModel
           : model.trim(),
       apiKey = apiKey.trim() {
    if (userId.isEmpty ||
        this.apiKey.isEmpty ||
        RegExp(r'\s').hasMatch(this.apiKey)) {
      throw const AiError('请填写有效的 DeepSeek API Key。');
    }
  }
  final String userId, baseUrl, apiKey, model;
  String get chatUrl => '$baseUrl/chat/completions';
  String encode() => jsonEncode({
    'userId': userId,
    'baseUrl': baseUrl,
    'apiKey': apiKey,
    'model': model,
  });
  static DeepSeekConfig? restore(String? raw, String userId) {
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw);
      if (data is! Map || data['userId'] != userId) return null;
      return DeepSeekConfig(
        userId: userId,
        apiKey: data['apiKey'] as String,
        baseUrl: data['baseUrl'] as String,
        model: data['model'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}
