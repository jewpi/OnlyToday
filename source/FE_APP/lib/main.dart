import 'dart:ffi' show Abi;

import 'package:flutter/material.dart';
import 'package:kakao_map_sdk/kakao_map_sdk.dart';

import 'core/config/auth_config.dart';
import 'core/config/map_config.dart';
import 'core/constants/app_strings.dart';
import 'core/theme/app_theme.dart';
import 'screens/splash/splash_screen.dart';
import 'services/auth/social_auth_service.dart';
import 'services/auth_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 콘솔 키가 주입된 제공자만 실제 SDK 로 연결된다.
  // 키가 없으면 로그인 화면이 해당 버튼을 아예 그리지 않는다.
  AuthStore.instance.service = SocialAuthService.fromConfig(AuthConfig.current);

  // 지도 SDK 는 위젯을 그리기 전에 키를 받아 두어야 한다.
  // 키가 없는 빌드에서 부르면 인증 오류를 던지므로, 있을 때만 초기화하고
  // 지도 화면은 키가 없으면 지도 대신 안내를 보여준다.
  //
  // 실패를 삼키는 이유: 여기서 예외가 runApp 까지 올라가면 화면이 그려지기
  // 전에 앱이 죽는다. 콘솔에 키 해시가 등록되지 않았다거나 잠깐 네트워크가
  // 끊긴 것 때문에 앱 전체를 못 쓰게 되는 것은 과하다. 지도 화면은 이미
  // 인증 실패를 받아 안내를 띄우도록 되어 있으므로(_mapError), 거기까지
  // 보내 준다.
  // 카카오맵 네이티브 라이브러리는 Android x86 에뮬레이터에서 제공되지 않는다.
  // 실제 ARM 기기에서는 그대로 사용하고, 에뮬레이터에서는 초기화를 건너뛴다.
  const mapEnabled = bool.fromEnvironment('MAP_ENABLED', defaultValue: false);
  final mapAbiSupported = switch (Abi.current()) {
    Abi.androidIA32 || Abi.androidX64 => false,
    _ => true,
  };

  if (mapEnabled &&
      mapAbiSupported &&
      MapConfig.current.nativeAppKey.isNotEmpty) {
    try {
      await KakaoMapSdk.instance.initialize(MapConfig.current.nativeAppKey);
      MapConfig.sdkReady = true;
    } catch (error, stack) {
      debugPrint('카카오맵 SDK 초기화 실패: $error');
      debugPrintStack(stackTrace: stack);
    }
  } else if (mapEnabled && !mapAbiSupported) {
    debugPrint(
      'Kakao Map SDK initialization skipped: the Android x86 emulator ABI '
      'is not supported. Use an ARM device to test the native map.',
    );
  }

  runApp(const OneulmanApp());
}

/// 오늘만 앱 루트.
class OneulmanApp extends StatelessWidget {
  const OneulmanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      // Dark 테마는 이번 단계에서 구현하지 않으므로 Light 로 고정한다.
      themeMode: ThemeMode.light,
      home: const SplashScreen(),
    );
  }
}
