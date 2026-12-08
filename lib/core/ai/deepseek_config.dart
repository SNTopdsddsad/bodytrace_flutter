import 'dart:convert';

class AiError implements Exception {
  const AiError(this.message);
  final String message;
  @override
  String toString() => message;
}

const officialDeepSeek = 'https://api.deepseek.com';
const defaultDeepSeekModel = 'deepseek-flash';

enum AiProviderPreset {
  deepseekOfficial,
  openaiCompatible;

  static AiProviderPreset? tryParse(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}

class AiCompatibleTemplate {
  const AiCompatibleTemplate({
    required this.label,
    required this.baseUrl,
    required this.model,
    this.supportsVision = true,
  });

  final String label;
  final String baseUrl;
  final String model;
  final bool supportsVision;
}

const aiCompatibleTemplates = <AiCompatibleTemplate>[
  AiCompatibleTemplate(
    label: '通义千问',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    model: 'qwen-vl-plus',
  ),
  AiCompatibleTemplate(
    label: 'Gemini',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    model: 'gemini-2.5-flash',
  ),
  AiCompatibleTemplate(
    label: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    model: 'gpt-4o-mini',
  ),
  AiCompatibleTemplate(
    label: 'OpenRouter',
    baseUrl: 'https://openrouter.ai/api/v1',
    model: 'google/gemini-2.5-flash',
  ),
];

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

String normalizeOpenAiCompatibleBaseUrl(String raw) {
  final input = raw.trim();
  if (input.isEmpty ||
      RegExp(r'\s').hasMatch(input) ||
      !input.toLowerCase().startsWith('https://') ||
      input.contains('@') ||
      input.contains('?') ||
      input.contains('#') ||
      input.contains('\\')) {
    throw const AiError('请输入有效的 HTTPS 兼容接口地址，不可包含凭据、查询参数或片段。');
  }
  // Check raw dot segments before Uri.tryParse canonicalizes them away.
  final afterScheme = input.substring('https://'.length);
  final slashIndex = afterScheme.indexOf('/');
  final rawPath = slashIndex < 0 ? '' : afterScheme.substring(slashIndex);
  if (rawPath.split('/').any((seg) => seg == '.' || seg == '..')) {
    throw const AiError('接口地址路径不合法，请重新检查。');
  }
  final uri = Uri.tryParse(input);
  if (uri == null ||
      uri.scheme != 'https' ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
    throw const AiError('请输入有效的 HTTPS 兼容接口地址（如 https://api.openai.com/v1）。');
  }
  var cleanPath = uri.path.replaceAll(RegExp(r'/+$'), '');
  if (cleanPath.toLowerCase().endsWith('/chat/completions')) {
    cleanPath = cleanPath.substring(
      0,
      cleanPath.length - '/chat/completions'.length,
    );
    cleanPath = cleanPath.replaceAll(RegExp(r'/+$'), '');
  }
  final portSuffix = uri.hasPort && uri.port != 443 ? ':${uri.port}' : '';
  return 'https://${uri.host.toLowerCase()}$portSuffix$cleanPath';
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
    this.provider = AiProviderPreset.deepseekOfficial,
    String baseUrl = officialDeepSeek,
    String model = '',
    bool supportsVision = false,
  }) : baseUrl = provider == AiProviderPreset.deepseekOfficial
           ? normalizeDeepSeekBaseUrl(baseUrl)
           : normalizeOpenAiCompatibleBaseUrl(baseUrl),
       model = _normalizeModel(provider, model),
       apiKey = apiKey.trim(),
       enableWebSearch = provider == AiProviderPreset.deepseekOfficial,
       supportsVision =
           provider == AiProviderPreset.openaiCompatible && supportsVision {
    if (userId.isEmpty ||
        this.apiKey.isEmpty ||
        RegExp(r'\s').hasMatch(this.apiKey)) {
      throw AiError(
        provider == AiProviderPreset.deepseekOfficial
            ? '请填写有效的 DeepSeek API Key。'
            : '请填写有效的 API Key。',
      );
    }
  }

  static String _normalizeModel(AiProviderPreset provider, String raw) {
    final trimmed = raw.trim();
    if (provider == AiProviderPreset.deepseekOfficial) {
      if (trimmed.isEmpty) return defaultDeepSeekModel;
      if (RegExp(r'\s').hasMatch(trimmed)) {
        throw const AiError('模型名称不能包含空格。');
      }
      return trimmed;
    }
    if (trimmed.isEmpty || RegExp(r'\s').hasMatch(trimmed)) {
      throw const AiError('请填写有效的模型名称（如 qwen-vl-plus、gpt-4o-mini）。');
    }
    return trimmed;
  }

  final String userId;
  final AiProviderPreset provider;
  final String baseUrl;
  final String apiKey;
  final String model;
  final bool enableWebSearch;
  final bool supportsVision;

  bool get isOfficialDeepSeek => provider == AiProviderPreset.deepseekOfficial;
  bool get usesOfficialWebSearch => isOfficialDeepSeek && enableWebSearch;
  String get chatUrl => '$baseUrl/chat/completions';
  String get providerLabel =>
      isOfficialDeepSeek ? 'DeepSeek 官方' : 'OpenAI 兼容';
  String get hostLabel => Uri.tryParse(baseUrl)?.host ?? baseUrl;

  String encode() => jsonEncode({
    'userId': userId,
    'provider': provider.name,
    'baseUrl': baseUrl,
    'apiKey': apiKey,
    'model': model,
    'enableWebSearch': enableWebSearch,
    'supportsVision': supportsVision,
  });

  static DeepSeekConfig? restore(String? raw, String userId) {
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw);
      if (data is! Map || data['userId'] != userId) return null;
      final baseUrl = data['baseUrl'] as String;
      final parsedProvider = AiProviderPreset.tryParse(data['provider']);
      final provider = parsedProvider ?? _inferProvider(baseUrl);
      return DeepSeekConfig(
        userId: userId,
        provider: provider,
        apiKey: data['apiKey'] as String,
        baseUrl: baseUrl,
        model: data['model'] as String? ?? '',
        supportsVision: data['supportsVision'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  static AiProviderPreset _inferProvider(String baseUrl) {
    try {
      normalizeDeepSeekBaseUrl(baseUrl);
      return AiProviderPreset.deepseekOfficial;
    } catch (_) {
      return AiProviderPreset.openaiCompatible;
    }
  }
}
