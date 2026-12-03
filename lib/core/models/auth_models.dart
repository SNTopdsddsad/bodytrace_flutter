/// Auth user model aligned with Better Auth `/api/auth/*`.
///
/// Phone-registered users receive an internal placeholder email ending with
/// `.invalid` (`@phone.bodytrace.invalid`), which must never be shown to users.
class AuthUser {
  const AuthUser({
    required this.id,
    required this.name,
    this.email,
    this.phoneNumber,
    this.phoneNumberVerified = false,
  });

  final String id;
  final String name;
  final String? email;
  final String? phoneNumber;
  final bool phoneNumberVerified;

  bool get hasVisibleEmail {
    final value = email?.trim();
    if (value == null || value.isEmpty) return false;
    return !value.toLowerCase().endsWith('.invalid');
  }

  /// Safe, privacy-preserving identifier for UI headers without exposing
  /// internal `.invalid` emails or raw unmasked phone numbers.
  String get displayAccountLabel {
    final phone = phoneNumber?.trim();
    if (phone != null && phone.length >= 7) {
      final tail = phone.substring(phone.length - 4);
      final head = phone.startsWith('+86') && phone.length >= 10
          ? phone.substring(3, 6)
          : phone.substring(0, 3);
      return '$head****$tail';
    }
    if (hasVisibleEmail) {
      return email!.trim();
    }
    return 'BodyTrace 账号';
  }

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'BodyTrace 用户').toString(),
      email: json['email'] as String?,
      phoneNumber: json['phoneNumber'] as String?,
      phoneNumberVerified: json['phoneNumberVerified'] == true,
    );
  }
}

class AuthSession {
  const AuthSession({
    required this.user,
    required this.token,
  });

  final AuthUser user;
  final String token;
}
