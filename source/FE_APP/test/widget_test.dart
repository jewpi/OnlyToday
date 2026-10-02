import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/core/constants/app_strings.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

void main() {
  setUp(resetAppForTest);

  testWidgets('스플래시 후 로그인 화면으로 이동한다', (tester) async {
    await tester.pumpApp();

    expect(find.text(AppStrings.appName), findsOneWidget);
    expect(find.text(AppStrings.tagline), findsOneWidget);

    // 스플래시 대기 시간이 지나면 로그인 화면으로 교체된다.
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();

    expect(find.text('카카오로 시작하기'), findsOneWidget);
    expect(find.text('Google로 시작하기'), findsOneWidget);
  });

  testWidgets('취향을 1개 이상 선택해야 다음으로 넘어갈 수 있다', (tester) async {
    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();

    await tester.tap(find.text('로그인 없이 둘러보기'));
    await tester.pumpAndSettle();

    expect(find.text('어떤 경험을 좋아하세요?'), findsOneWidget);
    final nextButton = find.widgetWithText(FilledButton, '1개 이상 선택해주세요');
    expect(tester.widget<FilledButton>(nextButton).onPressed, isNull);

    await tester.tap(find.text('전시'));
    await tester.pumpAndSettle();

    expect(find.text('1개 선택'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '다음'))
          .onPressed,
      isNotNull,
    );
  });
}
