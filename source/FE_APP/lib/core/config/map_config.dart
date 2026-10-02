import 'package:flutter/foundation.dart';

import 'auth_config.dart';

/// 지도와 길찾기에 필요한 카카오 콘솔 발급 값.
///
/// [AuthConfig] 와 같은 경로로 주입한다.
///
///   flutter run --dart-define-from-file=android/secrets.json
///
/// 지도 SDK 는 카카오 로그인과 **같은 네이티브 앱 키**를 쓴다. 키를 두 벌
/// 관리하지 않으려고 [AuthConfig] 의 값을 그대로 가져다 쓴다.
/// 길찾기(카카오모빌리티)만 REST API 키를 따로 요구한다.
///
/// 지도 SDK 에 REST API 키를 넣으면 인증이 실패한다. 두 값을 섞지 않는다.
@immutable
class MapConfig {
  const MapConfig({required this.restApiKey});

  /// 아무것도 설정되지 않은 상태. 테스트에서 '키 없는 빌드'를 만들 때 쓴다.
  const MapConfig.empty() : restApiKey = '';

  /// 빌드에 주입된 값.
  ///
  /// 테스트에서는 [current] 를 갈아 끼워 설정된/설정되지 않은 빌드를 흉내낸다.
  static MapConfig current = const MapConfig(
    restApiKey: String.fromEnvironment('KAKAO_REST_API_KEY'),
  );

  /// 카카오모빌리티 길찾기 호출에 쓰는 REST API 키.
  ///
  /// 앱에 심는 값이므로 추출될 수 있다고 보아야 한다. 호출량이 문제가 되면
  /// 서버가 대신 부르도록 옮기고, 콘솔에서 키를 재발급한다.
  final String restApiKey;

  /// 지도 SDK 초기화에 쓰는 네이티브 앱 키.
  String get nativeAppKey => AuthConfig.current.kakaoNativeAppKey;

  /// 지도 SDK 초기화가 실제로 끝났는지. main() 이 설정한다.
  ///
  /// 키가 있어도 초기화가 실패할 수 있다(콘솔 미등록 등). 그 상태로 지도
  /// 위젯을 그리면 네이티브 쪽에서 앱이 통째로 죽는다. 키 유무와 별개로
  /// 이 값을 함께 본다.
  static bool sdkReady = false;

  /// 지도를 띄울 수 있는 빌드인지. 없으면 지도 대신 안내를 보여준다.
  bool get canShowMap => nativeAppKey.isNotEmpty && sdkReady;

  /// 길찾기를 걸 수 있는 빌드인지. 없으면 길찾기 버튼을 그리지 않는다.
  ///
  /// 눌러도 아무 일이 일어나지 않는 버튼을 보여 주는 것보다 낫다.
  bool get canFindRoute => restApiKey.isNotEmpty;
}
