import '../auth_service.dart';

/// 소셜 제공자 하나를 다루는 부분.
///
/// [AuthService] 는 제공자를 인자로 받는데, 실제 구현은 제공자마다 완전히
/// 다른 SDK 를 쓴다. 제공자별로 클래스를 나누고 [SocialAuthService] 가
/// 알맞은 쪽으로 넘긴다.
abstract interface class ProviderAuth {
  /// 로그인 창을 띄운다. 사용자가 취소하면 `null`.
  Future<SocialCredential?> signIn();

  /// 제공자 쪽 세션을 끊는다.
  Future<void> signOut();
}
