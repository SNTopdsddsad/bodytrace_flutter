import 'dart:async';

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import 'debug_log_store.dart';

/// Unified exception parsed from BodyTrace `/api/v1` (`{error}`) or
/// Better Auth `/api/auth` (`{code, message}`) responses.
class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
    this.code,
    this.retryAfterSeconds,
  });

  final String message;
  final int? statusCode;
  final String? code;
  final int? retryAfterSeconds;

  bool get isUnauthorized => statusCode == 401;
  bool get isConflict => statusCode == 409;
  bool get isNotFound => statusCode == 404;

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}

/// Thin Dio wrapper targeting BodyTrace `/api/v1` and `/api/auth`.
///
/// Key contract guarantees:
/// - Sends `Authorization: Bearer <token>` when signed in.
/// - Never attaches a browser `Origin` or `Cookie` header so native Bearer
///   requests pass `/api/v1` and `/api/auth` checks cleanly.
/// - Never logs auth tokens, OTP codes, or full phone numbers.
class BodyTraceApiClient {
  BodyTraceApiClient({
    required String baseUrl,
    this.onUnauthorized,
    Dio? dio,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: AppConfig.normalizeBaseUrl(baseUrl),
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 20),
                sendTimeout: const Duration(seconds: 30),
                headers: const {
                  'Accept': 'application/json',
                },
              ),
            ) {
    _dio.options.baseUrl = AppConfig.normalizeBaseUrl(baseUrl);
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.extra['_bt_start_ms'] = DateTime.now().millisecondsSinceEpoch;
          options.headers.remove('Origin');
          options.headers.remove('origin');
          if (options.uri.origin != Uri.parse(options.baseUrl).origin) {
            options.headers.remove('Authorization');
          }
          handler.next(options);
        },
        onResponse: (response, handler) {
          _recordLog(
            options: response.requestOptions,
            response: response,
          );
          handler.next(response);
        },
        onError: (error, handler) {
          _recordLog(
            options: error.requestOptions,
            response: error.response,
            error: error,
          );
          handler.next(error);
        },
      ),
    );
  }

  final Dio _dio;
  FutureOr<void> Function()? onUnauthorized;
  String? _bearerToken;

  String get baseUrl => _dio.options.baseUrl;
  String? get bearerToken => _bearerToken;

  void setBaseUrl(String baseUrl) {
    final normalized = AppConfig.normalizeBaseUrl(baseUrl);
    if (_dio.options.baseUrl.isNotEmpty &&
        Uri.parse(_dio.options.baseUrl).origin != Uri.parse(normalized).origin) {
      setBearerToken(null);
    }
    _dio.options.baseUrl = normalized;
  }

  void setBearerToken(String? token) {
    final trimmed = token?.trim();
    _bearerToken = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    // Dio copies these headers when a request starts, before async interceptors.
    if (_bearerToken == null) {
      _dio.options.headers.remove('Authorization');
    } else {
      _dio.options.headers['Authorization'] = 'Bearer $_bearerToken';
    }
  }

  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    return getCancellable(path, queryParameters: queryParameters);
  }

  Future<dynamic> getCancellable(String path, {Map<String, dynamic>? queryParameters, CancelToken? cancelToken}) {
    return _guard(() => _dio.get<dynamic>(path, queryParameters: queryParameters, cancelToken: cancelToken));
  }

  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await postWithResponse(
      path,
      data: data,
      queryParameters: queryParameters,
    );
    return response.data;
  }

  Future<Response<dynamic>> postWithResponse(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    return _guardResponse(
      () => _dio.post<dynamic>(path, data: data, queryParameters: queryParameters),
    );
  }

  Future<dynamic> put(
    String path, {
    Object? data,
  }) async {
    return _guard(() => _dio.put<dynamic>(path, data: data));
  }

  Future<dynamic> patch(
    String path, {
    Object? data,
  }) async {
    return _guard(() => _dio.patch<dynamic>(path, data: data));
  }

  Future<dynamic> delete(
    String path, {
    Object? data,
  }) async {
    return _guard(() => _dio.delete<dynamic>(path, data: data));
  }

  /// Each photo request has its own deadline, so a timed-out POST can still
  /// be reconciled with a fresh GET using the original upload's cancellation.
  Future<Response<dynamic>> photoRequest(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    required Duration timeout,
  }) async {
    final token = CancelToken();
    if (cancelToken?.isCancelled == true) token.cancel();
    unawaited(cancelToken?.whenCancel.then((_) => token.cancel()));
    var expired = false;
    final timer = Timer(timeout, () {
      expired = true;
      token.cancel();
    });
    try {
      return await _guardResponse(
        () => _dio.request<dynamic>(
          path,
          data: data,
          queryParameters: queryParameters,
          cancelToken: token,
          options: Options(
            method: method,
            sendTimeout: data == null ? null : timeout,
            receiveTimeout: timeout,
          ),
        ),
      );
    } on ApiException {
      if (expired) throw const ApiException(message: '餐照请求超时。', code: 'TIMEOUT');
      rethrow;
    } finally {
      timer.cancel();
    }
  }

  Future<dynamic> _guard(Future<Response<dynamic>> Function() call) async {
    final response = await _guardResponse(call);
    return response.data;
  }

  Future<Response<dynamic>> _guardResponse(
    Future<Response<dynamic>> Function() call,
  ) async {
    try {
      return await call();
    } on DioException catch (error) {
      final parsed = _parseError(error);
      final request = error.requestOptions;
      if (parsed.isUnauthorized &&
          request.path.startsWith('/api/v1') &&
          _bearerToken != null &&
          request.headers['Authorization'] == 'Bearer $_bearerToken' &&
          request.uri.origin == Uri.parse(baseUrl).origin) {
        await onUnauthorized?.call();
      }
      throw parsed;
    }
  }

  void _recordLog({
    required RequestOptions options,
    Response<dynamic>? response,
    DioException? error,
  }) {
    final requestToken = options.headers['Authorization'];
    if (options.uri.origin != Uri.parse(baseUrl).origin ||
        (requestToken != null && requestToken != 'Bearer $_bearerToken')) {
      return;
    }
    final startMs = (options.extra['_bt_start_ms'] as int?) ??
        DateTime.now().millisecondsSinceEpoch;
    final durationMs =
        (DateTime.now().millisecondsSinceEpoch - startMs).clamp(0, 999999);
    DebugLogStore.instance.add(
      ApiLogEntry(
        timestamp: DateTime.now(),
        method: options.method,
        url: options.uri.toString(),
        durationMs: durationMs,
        statusCode: response?.statusCode,
        dioErrorType: error?.type.name,
        underlyingError: error == null
            ? null
            : [
                if (error.message != null) error.message!,
                if (error.error != null) error.error.toString(),
              ].join(' | '),
        requestHeaders: DebugLogStore.redactRequestHeaders(options.headers),
        requestBody: DebugLogStore.formatRedactedBody(options.data),
        responseHeaders: DebugLogStore.redactResponseHeaders(response?.headers),
        responseBody: DebugLogStore.formatRedactedBody(response?.data),
      ),
    );
  }

  ApiException _parseError(DioException error) {
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return const ApiException(
        message: '请求超时，请检查网络或确认服务端状态后重试。',
        code: 'TIMEOUT',
      );
    }
    if (error.type == DioExceptionType.connectionError) {
      return ApiException(
        message: '无法连接到服务器（${_dio.options.baseUrl}），请核对服务地址与网络。',
        code: 'CONNECTION_ERROR',
      );
    }

    final response = error.response;
    final status = response?.statusCode;
    final retryAfterHeader = response?.headers.value('retry-after');
    final retryAfter =
        retryAfterHeader != null ? int.tryParse(retryAfterHeader) : null;

    final data = response?.data;
    if (data is Map<String, dynamic>) {
      final v1Error = data['error'];
      if (v1Error is String && v1Error.trim().isNotEmpty) {
        return ApiException(
          message: v1Error.trim(),
          statusCode: status,
          retryAfterSeconds: retryAfter,
        );
      }
      final authMessage = data['message'];
      final authCode = data['code']?.toString();
      if (authMessage is String && authMessage.trim().isNotEmpty) {
        return ApiException(
          message: authMessage.trim(),
          statusCode: status,
          code: authCode,
          retryAfterSeconds: retryAfter,
        );
      }
    }

    return ApiException(
      message: status == 401
          ? '登录状态已失效，请重新登录。'
          : '请求失败（HTTP ${status ?? '未知'}），请稍后重试。',
      statusCode: status,
      retryAfterSeconds: retryAfter,
    );
  }
}
