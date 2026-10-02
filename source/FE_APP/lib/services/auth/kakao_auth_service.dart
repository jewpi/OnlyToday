import 'package:flutter/services.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';

import '../auth_service.dart';
import 'provider_auth.dart';

/// 카카오 로그인.
///
/// 카카오톡이 깔려 있으면 앱으로, 아니면 카카오계정(웹)으로 붙는다.
/// 카카오톡이 있어도 실패할 수 있어(로그인 안 된 상태 등) 그때는 계정 로그인으로
/// 물러선다. 이 폴백이 없으면 카카오톡을 깔았지만 로그인하지 않은 사용자가
/// 아예 진입하지 못한다.
///
/// 이메일은 요청하지 않는다. 닉네임과 프로필 사진만 쓴다.
class KakaoAuthService implements ProviderAuth {
  KakaoAuthService({required this.nativeAppKey});

  /// 카카오 개발자 콘솔의 네이티브 앱 키.
  final String nativeAppKey;

  /// 초기화는 한 번이면 된다.
  ///
  /// `KakaoSdk.init` 은 비동기라, 생성자에서 불러 두고 기다리지 않으면
  /// 첫 로그인이 초기화보다 먼저 시작될 수 있다. 로그인 직전에 반드시 끝내둔다.
  Future<void>? _initialized;

  Future<void> _ensureInitialized() {
    return _initialized ??= KakaoSdk.init(nativeAppKey: nativeAppKey);
  }

  @override
  Future<SocialCredential?> signIn() async {
    try {
      await _ensureInitialized();
      late final OAuthToken token;
      if (await isKakaoTalkInstalled()) {
        final (talkToken, talkFailure) = await _tryKakaoTalk();
        // 사용자가 카카오톡 로그인 창을 닫았으면 거기서 끝낸다.
        if (talkFailure == _TalkResult.cancelled) return null;
        if (talkFailure == _TalkResult.unavailable) {
          token = await UserApi.instance.loginWithKakaoAccount();
        } else {
          token = talkToken!;
        }
      } else {
        token = await UserApi.instance.loginWithKakaoAccount();
      }
      return SocialCredential(credential: token.accessToken);
    } on KakaoClientException catch (error) {
      if (error.reason == ClientErrorCause.cancelled) return null;
      throw AuthException(_message(error.message));
    } on KakaoAuthException catch (error) {
      throw AuthException(_message(error.errorDescription));
    } on KakaoException catch (error) {
      throw AuthException(_message(error.toString()));
    } on PlatformException catch (error) {
      if (error.code == _cancelledCode) return null;
      throw AuthException(_message(error.message));
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _ensureInitialized();
      // logout 은 토큰만 무효화한다. unlink 는 연결 해제(탈퇴)라 여기서는 과하다.
      await UserApi.instance.logout();
    } on KakaoException {
      // 이미 만료된 토큰이면 실패한다. 앱 쪽 상태는 어차피 지운다.
    }
  }

  /// 카카오톡 로그인이 사용자 취소인지, 물러설 상황인지 가른다.
  Future<(OAuthToken?, _TalkResult)> _tryKakaoTalk() async {
    try {
      final token = await UserApi.instance.loginWithKakaoTalk();
      return (token, _TalkResult.success);
    } on PlatformException catch (error) {
      return (
        null,
        error.code == _cancelledCode
            ? _TalkResult.cancelled
            : _TalkResult.unavailable,
      );
    } on KakaoClientException catch (error) {
      return (
        null,
        error.reason == ClientErrorCause.cancelled
            ? _TalkResult.cancelled
            : _TalkResult.unavailable,
      );
    } on KakaoException {
      return (null, _TalkResult.unavailable);
    }
  }

  static const String _cancelledCode = 'CANCELED';

  /// SDK 오류 문구를 사용자에게 보여 줄 한 줄로 바꾼다.
  static String _message(String? detail) {
    final text = detail?.trim();
    return text == null || text.isEmpty
        ? '카카오 로그인에 실패했어요'
        : '카카오 로그인에 실패했어요 ($text)';
  }
}

/// 카카오톡 로그인 시도 결과.
enum _TalkResult { success, cancelled, unavailable }
