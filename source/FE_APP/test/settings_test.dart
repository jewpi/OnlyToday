import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/core/config/server_config.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/user_location.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/screens/my/settings_screen.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 마이 탭 첫 화면에는 서버 주소가 없고, 톱니 → 설정 화면에서만 다룬다.
void main() {
  Map<String, Object> onboarded() => {
    'user_preferences': jsonEncode(
      const UserPreferences(
        interests: {InterestCategory.exhibition},
        distance: DistanceOption.km20,
        location: UserLocation.current(
          latitude: 37.5665,
          longitude: 126.978,
          resolvedAddress: '서울 마포구 서교동',
        ),
      ).toJson(),
    ),
  };

  setUp(() => resetAppForTest(stored: onboarded()));

  testWidgets('마이 탭에는 서버 주소가 보이지 않고 설정 화면에서 바꿀 수 있다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();
    await tester.switchTab('마이');

    expect(find.text('관심사'), findsOneWidget);
    expect(find.text('서버 주소'), findsNothing);
    expect(find.text('업데이트'), findsNothing);
    expect(find.text(ServerConfig.defaultBaseUrl), findsNothing);

    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('업데이트'), findsOneWidget);
    expect(find.text('서버 주소'), findsOneWidget);
    expect(find.text(ServerConfig.defaultBaseUrl), findsOneWidget);

    // 주소 시트는 설정 화면에서 열리고, 바꾼 값이 곧바로 반영된다.
    await tester.tap(find.text('서버 주소'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'http://10.0.2.2:8000');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(ServerConfig.instance.baseUrl, 'http://10.0.2.2:8000');
    expect(find.text('http://10.0.2.2:8000'), findsOneWidget);

    // 뒤로 가면 마이 탭에는 여전히 주소가 없다(안내 스낵바가 내려간 뒤).
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.text('서버 주소'), findsNothing);
    expect(find.textContaining('10.0.2.2'), findsNothing);
  });
}
