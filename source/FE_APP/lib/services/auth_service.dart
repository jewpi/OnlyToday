import '../core/config/auth_config.dart';
import '../models/app_user.dart';

/// 소셜 SDK가 돌려준 서버 검증용 인증 정보.
class SocialCredential {
  const SocialCredential({required this.credential});

  final String credential;
}

/// 사용자에게 그대로 보여 줄 수 있는 로그인 실패.
class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => 'AuthException($message)';
}

/// 소셜 제공자와 실제로 통신하는 부분.
///
/// ── 콘솔 키가 나온 뒤 붙일 자리 ──────────────────────────────────────
/// `KakaoAuthService` 와 `GoogleAuthService` 를 이 인터페이스로 구현해
/// [AuthStore.service] 에 끼우면 된다. 화면·저장소는 손대지 않는다.
///
/// 각 구현이 할 일은 셋뿐이다.
///   1. 제공자 로그인 창을 띄운다
///   2. 서버 검증용 토큰을 [SocialCredential] 로 만든다
///   3. 실패를 [AuthException] 으로 바꾼다
/// ────────────────────────────────────────────────────────────────────
abstract interface class AuthService {
  /// 로그인 창을 띄우고 사용자를 돌려준다.
  ///
  /// 사용자가 창을 닫으면 `null`. 취소는 실패가 아니므로 오류를 띄우지 않는다.
  /// 그 밖의 실패는 [AuthException] 을 던진다.
  Future<SocialCredential?> signIn(AuthProvider provider);

  /// 제공자 쪽 세션까지 끊는다.
  ///
  /// 앱에서만 지우면 다음 로그인에서 계정 선택 없이 곧바로 다시 들어와,
  /// 사용자는 로그아웃이 안 된 것으로 느낀다.
  Future<void> signOut(AuthProvider provider);
}

/// 아직 콘솔 키가 없어 실제 로그인을 붙이지 못한 상태.
///
/// 키가 없으면 로그인 화면이 해당 버튼을 아예 그리지 않으므로 여기까지 오지
/// 않는다. 그래도 조용히 실패하지 않도록 이유를 남긴다.
class UnavailableAuthService implements AuthService {
  const UnavailableAuthService();

  @override
  Future<SocialCredential?> signIn(AuthProvider provider) async {
    throw AuthException(
      AuthConfig.current.has(provider)
          ? '${provider.label} 로그인이 아직 연결되지 않았어요'
          : '${provider.label} 로그인 설정이 이 빌드에 없어요',
    );
  }

  @override
  Future<void> signOut(AuthProvider provider) async {}
}
