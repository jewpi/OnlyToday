import 'package:flutter/foundation.dart';

import '../../models/app_user.dart';

/// 소셜 로그인에 필요한 콘솔 발급 값.
///
/// 저장소에 넣지 않고 빌드할 때 주입한다.
///
///   flutter run --dart-define-from-file=android/secrets.json
///
/// CI 는 같은 이름의 CI/CD 변수를 `--dart-define` 으로 넘긴다.
/// 값이 없으면 해당 제공자의 버튼을 아예 그리지 않는다. 눌러도 아무 일이
/// 일어나지 않는 버튼을 보여 주는 것보다 낫다.
@immutable
class AuthConfig {
  const AuthConfig({
    required this.kakaoNativeAppKey,
    required this.googleWebClientId,
  });

  /// 아무것도 설정되지 않은 상태. 테스트에서 '키 없는 빌드'를 만들 때 쓴다.
  const AuthConfig.empty() : kakaoNativeAppKey = '', googleWebClientId = '';

  /// 빌드에 주입된 값.
  ///
  /// 테스트에서는 [current] 를 갈아 끼워 설정된/설정되지 않은 빌드를 흉내낸다.
  static AuthConfig current = const AuthConfig(
    kakaoNativeAppKey: String.fromEnvironment('KAKAO_NATIVE_APP_KEY'),
    googleWebClientId: String.fromEnvironment('GOOGLE_WEB_CLIENT_ID'),
  );

  /// 카카오 네이티브 앱 키. Android 는 이 키만 쓴다.
  final String kakaoNativeAppKey;

  /// Google Cloud 의 **웹** 애플리케이션 클라이언트 ID.
  ///
  /// Android 클라이언트 ID 는 코드에 넣지 않는다.
  /// 구글이 패키지명 + 서명 지문으로 알아서 맞춘다.
  final String googleWebClientId;

  bool has(AuthProvider provider) => switch (provider) {
    AuthProvider.kakao => kakaoNativeAppKey.isNotEmpty,
    AuthProvider.google => googleWebClientId.isNotEmpty,
  };

  /// 이 빌드에서 쓸 수 있는 제공자.
  List<AuthProvider> get available =>
      AuthProvider.values.where(has).toList(growable: false);

  bool get hasAny => available.isNotEmpty;
}
