import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/user_location.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';
import 'package:oneulman_app/services/profile_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 마이 탭에서 닉네임을 정하면 서버에 저장되고 글쓰기 안내에 그 이름이 보인다.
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

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();
  }

  setUp(() => resetAppForTest(stored: onboarded()));

  testWidgets('닉네임을 정하면 마이 탭과 글쓰기 안내에 반영된다', (tester) async {
    await boot(tester);
    await tester.switchTab('마이');
    expect(find.text('둘러보기 사용자'), findsOneWidget);

    await tester.tap(find.byTooltip('닉네임 바꾸기'));
    await tester.pumpAndSettle();
    expect(find.text('닉네임'), findsOneWidget);
    // 두 글자 미만은 저장할 수 없다.
    await tester.enterText(find.byType(TextField), '진');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '저장'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), '전시러버');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle();

    expect(find.text('이제 전시러버 님으로 보여요'), findsOneWidget);
    expect(find.text('전시러버'), findsOneWidget);
    expect(find.text('둘러보기 사용자'), findsNothing);
    expect(find.textContaining('둘러보기 중'), findsOneWidget);
    expect(fakeNicknames.values.single, '전시러버');
    expect(ProfileStore.instance.nickname.value, '전시러버');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('custom_nickname'), '전시러버');

    // 리뷰 작성 칸 안내에도 그 이름이 보인다.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.switchTab('홈');
    await tester.tap(find.byTooltip('검색'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '빛의 시간');
    await tester.pumpAndSettle();
    await tester.tap(find.text('빛의 시간 기획전'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('리뷰'));
    await tester.pumpAndSettle();
    expect(find.text('전시러버 님으로 남겨요'), findsOneWidget);
  });

  testWidgets('저장된 닉네임은 다음 실행에도 보이고 서버 오류는 시트에 표시된다', (tester) async {
    resetAppForTest(stored: {...onboarded(), 'custom_nickname': '별보는사람'});
    await boot(tester);
    await tester.switchTab('마이');
    expect(find.text('별보는사람'), findsOneWidget);

    await tester.tap(find.byTooltip('닉네임 바꾸기'));
    await tester.pumpAndSettle();
    // 서버 규칙에 걸리면 시트가 닫히지 않고 이유를 보여준다.
    await tester.enterText(find.byType(TextField), '익명 친구');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle();
    expect(find.text("'익명'으로 시작하는 이름은 쓸 수 없어요."), findsOneWidget);
    expect(find.text('닉네임'), findsOneWidget);
    expect(ProfileStore.instance.nickname.value, '별보는사람');
  });
}
