import 'package:dio/dio.dart';

import '../models/auth_models.dart';
import '../network/api_client.dart';

/// Better Auth client targeting `/api/auth/*` with Bearer token flow.
class AuthRepository {
  AuthRepository(this._api);

  final BodyTraceApiClient _api;

  Future<void> sendPhoneOtp(String phoneNumber) async {
    await _api.post(
      '/api/auth/phone-number/send-otp',
      data: {'phoneNumber': phoneNumber.trim()},
    );
  }

  Future<AuthSession> verifyPhoneOtp({
    required String phoneNumber,
    required String code,
  }) async {
    final response = await _api.postWithResponse(
      '/api/auth/phone-number/verify',
      data: {
        'phoneNumber': phoneNumber.trim(),
        'code': code.trim(),
      },
    );
    return _parseAuthSession(response);
  }

  Future<AuthSession> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final response = await _api.postWithResponse(
      '/api/auth/sign-in/email',
      data: {
        'email': email.trim(),
        'password': password,
      },
    );
    return _parseAuthSession(response);
  }

  Future<AuthUser?> getSession() async {
    final data = await _api.get('/api/auth/get-session');
    if (data == null) return null;
    if (data is Map<String, dynamic>) {
      final userJson = data['user'];
      if (userJson is Map<String, dynamic>) {
        return AuthUser.fromJson(userJson);
      }
    }
    return null;
  }

  Future<void> signOut() async {
    await _api.post('/api/auth/sign-out', data: const <String, dynamic>{});
  }

  /// Better Auth's bearer plugin emits the signed session token in the
  /// `set-auth-token` response header; fall back to body `token` if absent.
  static String extractBearerToken({
    required String? headerToken,
    required Object? bodyToken,
  }) {
    final fromHeader = headerToken?.trim();
    if (fromHeader != null && fromHeader.isNotEmpty) return fromHeader;
    return (bodyToken ?? '').toString().trim();
  }

  AuthSession _parseAuthSession(Response<dynamic> response) {
    final raw = response.data;
    if (raw is! Map<String, dynamic>) {
      throw const ApiException(message: '登录响应格式异常，请稍后重试。');
    }
    final token = extractBearerToken(
      headerToken: response.headers.value('set-auth-token'),
      bodyToken: raw['token'],
    );
    final userRaw = raw['user'];
    if (token.isEmpty || userRaw is! Map<String, dynamic>) {
      throw const ApiException(message: '未收到有效会话令牌，请检查服务端 Bearer 配置。');
    }
    return AuthSession(
      token: token,
      user: AuthUser.fromJson(userRaw),
    );
  }
}
