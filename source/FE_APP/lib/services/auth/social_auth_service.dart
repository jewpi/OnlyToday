import '../../core/config/auth_config.dart';
import '../../models/app_user.dart';
import '../auth_service.dart';
import 'google_auth_service.dart';
import 'kakao_auth_service.dart';
import 'provider_auth.dart';

/// 실제 소셜 SDK 를 묶어 [AuthService] 로 내보낸다.
///
/// 어떤 제공자를 쓸 수 있는지는 빌드에 주입된 키가 정한다.
/// 키가 없는 제공자는 아예 만들지 않는다.
class SocialAuthService implements AuthService {
  SocialAuthService._(this._providers);

  /// 주입된 키를 보고 쓸 수 있는 제공자만 준비한다.
  ///
  /// 각 SDK 초기화는 첫 로그인 때 각자 한다. 로그인하지 않는 사용자의
  /// 시작 시간을 SDK 준비로 늦출 이유가 없다.
  factory SocialAuthService.fromConfig(AuthConfig config) {
    final providers = <AuthProvider, ProviderAuth>{};

    if (config.has(AuthProvider.kakao)) {
      providers[AuthProvider.kakao] = KakaoAuthService(
        nativeAppKey: config.kakaoNativeAppKey,
      );
    }
    if (config.has(AuthProvider.google)) {
      providers[AuthProvider.google] = GoogleAuthService(
        serverClientId: config.googleWebClientId,
      );
    }
    return SocialAuthService._(providers);
  }

  final Map<AuthProvider, ProviderAuth> _providers;

  @override
  Future<SocialCredential?> signIn(AuthProvider provider) {
    final target = _providers[provider];
    if (target == null) {
      throw AuthException('${provider.label} 로그인 설정이 이 빌드에 없어요');
    }
    return target.signIn();
  }

  @override
  Future<void> signOut(AuthProvider provider) async {
    await _providers[provider]?.signOut();
  }
}
