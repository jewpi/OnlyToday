import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/user_location.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';
import 'package:oneulman_app/widgets/category_tile.dart';
import 'package:oneulman_app/widgets/error_view.dart';
import 'package:oneulman_app/widgets/skeleton.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 서버 응답이 화면에 어떻게 닿는지 검증한다.
///
/// 실제 서버가 아니라 [FakeApi] 의 고정 응답을 쓴다.
/// 응답 모양은 운영 서버에서 받아 본 것을 그대로 옮겼다.
void main() {
  /// 온보딩을 마친 상태로 저장해 두면 스플래시가 곧장 홈으로 보낸다.
  Map<String, Object> onboarded({
    Set<InterestCategory> interests = const {InterestCategory.exhibition},
  }) {
    return {
      'user_preferences': jsonEncode(
        UserPreferences(
          interests: interests,
          distance: DistanceOption.km20,
          location: const UserLocation.current(
            latitude: 37.5665,
            longitude: 126.978,
            resolvedAddress: '서울 마포구 서교동',
          ),
        ).toJson(),
      ),
    };
  }

  /// 홈이 뜰 때까지 진행한다.
  ///
  /// 홈은 히어로 카드와 세로형 카드 세 줄이라 길다. 세 섹션이 한 화면에
  /// 모두 그려지도록 세로를 넉넉히 잡는다(스크롤 밖의 카드는 만들어지지 않는다).
  Future<void> pumpToHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 6200);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();
  }

  testWidgets('받아온 목록이 섹션별로 카드가 된다', (tester) async {
    resetAppForTest(stored: onboarded());
    await pumpToHome(tester);

    expect(find.text('제20회 한국 교수 콰이어 정기 연주회'), findsOneWidget);
    expect(find.text('서울빛초롱축제'), findsOneWidget);

    // 오늘 끝나는 항목이 둘이므로 상단 헤드라인이 그 수를 말한다.
    expect(find.text('오늘 시작하기 좋은 것들'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            (w.textSpan?.toPlainText() ?? '').contains('오늘만 볼 수 있는\n경험 2개'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('천문현상 카드에는 거리를 붙이지 않는다', (tester) async {
    resetAppForTest(stored: onboarded());
    await pumpToHome(tester);

    // 서버는 좌표가 없어 0.0 을 보내지만, '전국'에 거리를 붙이면 거짓말이 된다.
    expect(find.text('전국'), findsOneWidget);
    expect(find.text('전국 · 0.0km'), findsNothing);

    // 좌표가 있는 항목은 그대로 거리를 보여준다.
    expect(find.text('연세대학교 백주년기념관 · 1.4km'), findsOneWidget);
  });

  testWidgets('첫 로딩에는 카드 자리를 지키는 뼈대가 보인다', (tester) async {
    resetAppForTest(
      stored: onboarded(),
      delay: const Duration(milliseconds: 300),
    );

    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pump();
    await tester.pump();

    expect(find.byType(SkeletonBox), findsWidgets);

    await tester.pumpAndSettle();

    expect(find.byType(SkeletonBox), findsNothing);
    expect(find.text('서울빛초롱축제'), findsOneWidget);
  });

  testWidgets('서버가 실패하면 이유와 함께 다시 시도할 수 있다', (tester) async {
    resetAppForTest(stored: onboarded(), status: 503);
    await pumpToHome(tester);

    expect(find.byType(ErrorView), findsOneWidget);
    expect(find.text('서버에 문제가 생겼어요'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '다시 시도'), findsOneWidget);
  });

  testWidgets('서버가 보낸 안내 문구를 배너로 보여준다', (tester) async {
    const note = '오늘 천문현상 없음 — 이번 주 예정으로 대체 표시';
    resetAppForTest(stored: onboarded(), notes: [note]);
    await pumpToHome(tester);

    expect(find.text(note), findsOneWidget);
  });

  testWidgets('데이터가 없는 카테고리 칩은 고를 수 없다', (tester) async {
    resetAppForTest(
      stored: onboarded(
        interests: {InterestCategory.exhibition, InterestCategory.sports},
      ),
    );
    await pumpToHome(tester);

    // 타일은 숨기지 않는다. 눌러 보면 왜 비었는지 알 수 있어야 한다.
    await tester.tap(find.widgetWithText(CategoryTile, '스포츠'));
    await tester.pump();
    expect(find.text('스포츠 콘텐츠는 아직 모으는 중이에요'), findsOneWidget);

    // 데이터가 있는 카테고리는 평소대로 걸린다.
    await tester.tap(find.widgetWithText(CategoryTile, '전시'));
    await tester.pumpAndSettle();
    expect(find.text('빛의 시간 기획전'), findsOneWidget);
    expect(find.text('서울빛초롱축제'), findsNothing);
  });
}
