import 'app_user.dart';

/// 오늘만 서버가 소셜 토큰 검증 후 발급한 계정 세션.
class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.expiresAt,
    required this.user,
  });

  final String accessToken;
  final DateTime expiresAt;
  final AppUser user;

  static AuthSession? tryParse(Map<String, Object?> json) {
    final accessToken = json['accessToken'];
    final expiresAt = DateTime.tryParse(json['expiresAt'] as String? ?? '');
    final rawUser = json['user'];
    final user = rawUser is Map
        ? AppUser.tryParse(rawUser.cast<String, Object?>())
        : null;
    if (accessToken is! String ||
        accessToken.isEmpty ||
        expiresAt == null ||
        user == null) {
      return null;
    }
    return AuthSession(
      accessToken: accessToken,
      expiresAt: expiresAt,
      user: user,
    );
  }
}
