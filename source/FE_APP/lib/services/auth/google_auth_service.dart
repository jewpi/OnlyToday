import 'package:google_sign_in/google_sign_in.dart';

import '../auth_service.dart';
import 'provider_auth.dart';

/// Google 로그인.
///
/// Firebase 없이 Google Cloud OAuth 만 쓴다. Android 에서는 웹 클라이언트 ID 를
/// [serverClientId] 로 넘겨야 하고, Android 클라이언트 ID 는 코드에 넣지 않는다.
/// 구글이 패키지명 + 서명 지문으로 알아서 맞춘다.
class GoogleAuthService implements ProviderAuth {
  GoogleAuthService({required this.serverClientId});

  /// Google Cloud 의 **웹** 애플리케이션 클라이언트 ID.
  final String serverClientId;

  /// 초기화는 한 번이면 된다.
  ///
  /// 앱을 켤 때가 아니라 처음 로그인할 때 한다. 로그인하지 않는 사용자의
  /// 시작 시간을 이것 때문에 늦출 이유가 없다.
  Future<void>? _initialized;

  Future<void> _ensureInitialized() {
    return _initialized ??= GoogleSignIn.instance.initialize(
      serverClientId: serverClientId,
    );
  }

  @override
  Future<SocialCredential?> signIn() async {
    try {
      await _ensureInitialized();
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthException('Google 서버 인증 토큰을 받을 수 없어요');
      }
      return SocialCredential(credential: idToken);
    } on GoogleSignInException catch (error) {
      // 창을 닫은 것은 실패가 아니다.
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      throw AuthException(_message(error));
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _ensureInitialized();
      // disconnect 는 권한 자체를 회수한다. 로그아웃에는 signOut 이 맞다.
      await GoogleSignIn.instance.signOut();
    } on GoogleSignInException {
      // 이미 끊긴 상태면 실패한다. 앱 쪽 상태는 어차피 지운다.
    }
  }

  /// SDK 오류를 사용자에게 보여 줄 한 줄로 바꾼다.
  static String _message(GoogleSignInException error) {
    // 설정이 어긋난 경우는 사용자가 아니라 우리가 고칠 문제다.
    // 무엇이 틀렸는지 알아야 콘솔 등록을 바로잡을 수 있어 이유를 남긴다.
    if (error.code == GoogleSignInExceptionCode.clientConfigurationError) {
      return 'Google 로그인 설정이 올바르지 않아요 (${error.description ?? '패키지명·SHA-1 등록 확인'})';
    }
    final detail = error.description?.trim();
    return detail == null || detail.isEmpty
        ? 'Google 로그인에 실패했어요'
        : 'Google 로그인에 실패했어요 ($detail)';
  }
}
