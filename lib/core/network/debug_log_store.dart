import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

class ApiLogEntry {
  const ApiLogEntry({
    required this.timestamp,
    required this.method,
    required this.url,
    required this.durationMs,
    this.statusCode,
    this.dioErrorType,
    this.underlyingError,
    this.requestHeaders = const <String, String>{},
    this.requestBody,
    this.responseHeaders = const <String, String>{},
    this.responseBody,
  });

  final DateTime timestamp;
  final String method;
  final String url;
  final int durationMs;
  final int? statusCode;
  final String? dioErrorType;
  final String? underlyingError;
  final Map<String, String> requestHeaders;
  final String? requestBody;
  final Map<String, String> responseHeaders;
  final String? responseBody;

  bool get isError =>
      dioErrorType != null || (statusCode != null && statusCode! >= 400);

  String get timeLabel {
    final h = timestamp.hour.toString().padLeft(2, '0');
    final m = timestamp.minute.toString().padLeft(2, '0');
    final s = timestamp.second.toString().padLeft(2, '0');
    final ms = timestamp.millisecond.toString().padLeft(3, '0');
    return '$h:$m:$s.$ms';
  }

  String toFormattedText() {
    final buf = StringBuffer()
      ..writeln(
        '[$timeLabel] $method $url -> ${statusCode ?? dioErrorType ?? 'ERR'} (${durationMs}ms)',
      );
    if (requestHeaders.isNotEmpty) {
      buf.writeln('  ReqHeaders: ${jsonEncode(requestHeaders)}');
    }
    if (requestBody != null && requestBody!.isNotEmpty) {
      buf.writeln('  ReqBody: $requestBody');
    }
    if (responseHeaders.isNotEmpty) {
      buf.writeln('  ResHeaders: ${jsonEncode(responseHeaders)}');
    }
    if (responseBody != null && responseBody!.isNotEmpty) {
      buf.writeln('  ResBody: $responseBody');
    }
    if (underlyingError != null && underlyingError!.isNotEmpty) {
      buf.writeln('  Error: $underlyingError');
    }
    return buf.toString().trimRight();
  }
}

/// In-memory ring buffer + `debugPrint` logger with strict secret/PII redaction.
class DebugLogStore extends ChangeNotifier {
  DebugLogStore._();

  static final DebugLogStore instance = DebugLogStore._();

  static const int maxEntries = 80;
  static const int maxBodyChars = 1500;

  final List<ApiLogEntry> _entries = <ApiLogEntry>[];

  List<ApiLogEntry> get entries => List.unmodifiable(_entries);

  void add(ApiLogEntry entry) {
    _entries.insert(0, entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    if (kDebugMode) {
      debugPrint('[BodyTrace-API] ${entry.toFormattedText()}');
    }
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }

  String exportAllText() {
    if (_entries.isEmpty) return '(暂无接口日志)';
    return _entries.map((e) => e.toFormattedText()).join('\n\n');
  }

  // ---------------------------------------------------------------------------
  // Strict redaction helpers (never leak tokens, passwords, OTPs, or phones)
  // ---------------------------------------------------------------------------

  static const Set<String> _secretKeys = {
    'password',
    'newpassword',
    'code',
    'otp',
    'token',
    'apikey',
    'api_key',
    'secret',
    'authorization',
    'cookie',
    'set-cookie',
    'set-auth-token',
  };

  static const Set<String> _phoneKeys = {
    'phonenumber',
    'phone_number',
    'phone',
  };

  static const Set<String> _interestingResponseHeaders = {
    'content-type',
    'location',
    'retry-after',
    'cache-control',
    'server',
    'x-powered-by',
    'set-auth-token',
    'set-cookie',
    'cf-ray',
  };

  static Map<String, String> redactRequestHeaders(Map<String, dynamic> raw) {
    final out = <String, String>{};
    raw.forEach((key, value) {
      final lower = key.toLowerCase();
      if (_secretKeys.contains(lower)) {
        final str = value?.toString() ?? '';
        out[key] = str.startsWith('Bearer ')
            ? 'Bearer *** (len=${str.length - 7})'
            : '*** (len=${str.length})';
      } else {
        out[key] = value?.toString() ?? '';
      }
    });
    return out;
  }

  static Map<String, String> redactResponseHeaders(Headers? headers) {
    if (headers == null) return const {};
    final out = <String, String>{};
    headers.forEach((name, values) {
      final lower = name.toLowerCase();
      if (!_interestingResponseHeaders.contains(lower)) return;
      if (lower == 'set-auth-token' || lower == 'set-cookie') {
        out[name] = '<present count=${values.length}>';
      } else {
        out[name] = values.join(', ');
      }
    });
    return out;
  }

  static String? formatRedactedBody(Object? data) {
    if (data == null) return null;
    if (data is FormData) {
      final fields = {
        for (final entry in data.fields)
          entry.key: _redactField(entry.key, entry.value),
      };
      final files = [
        for (final entry in data.files)
          '${entry.key}:${entry.value.filename}(${entry.value.length}B)',
      ];
      return _truncate(jsonEncode({'fields': fields, 'files': files}));
    }
    final redacted = redactValue(data);
    try {
      return _truncate(
        redacted is String ? redacted : jsonEncode(redacted),
      );
    } catch (_) {
      return _truncate(redacted.toString());
    }
  }

  static Object? redactValue(Object? value) {
    if (value is String &&
        value.trimLeft().toLowerCase().startsWith('data:image/')) {
      return '<base64 image redacted len=${value.length}>';
    }
    if (value is Map) {
      final out = <String, Object?>{};
      value.forEach((k, v) {
        final keyStr = k.toString();
        out[keyStr] = _redactField(keyStr, v);
      });
      return out;
    }
    if (value is List) {
      return value.map(redactValue).toList();
    }
    return value;
  }

  static Object? _redactField(String key, Object? value) {
    final lower = key.toLowerCase();
    if (value is String &&
        value.trimLeft().toLowerCase().startsWith('data:image/')) {
      return '<base64 image redacted len=${value.length}>';
    }
    if ((lower == 'url' || lower == 'thumburl') &&
        value is String && Uri.tryParse(value)?.hasQuery == true) {
      return '<临时地址已隐藏>';
    }
    if (_secretKeys.contains(lower)) {
      final str = value?.toString() ?? '';
      return str.isEmpty ? '' : '*** (len=${str.length})';
    }
    if (_phoneKeys.contains(lower) && value is String) {
      return maskPhone(value);
    }
    return redactValue(value);
  }

  static String maskPhone(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length < 7) return '***';
    final tail = trimmed.substring(trimmed.length - 4);
    final head = trimmed.startsWith('+86') && trimmed.length >= 10
        ? trimmed.substring(0, 6)
        : trimmed.substring(0, 3);
    return '$head****$tail';
  }

  static String _truncate(String input) {
    if (input.length <= maxBodyChars) return input;
    return '${input.substring(0, maxBodyChars)}... <truncated ${input.length} chars>';
  }
}
