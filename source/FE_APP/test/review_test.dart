import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/user_location.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/screens/detail/detail_screen.dart';
import 'package:oneulman_app/screens/detail/review_tab.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 상세 화면 리뷰 탭: 쓰기 → 고치기 → 지우기, 다른 사람 리뷰 표시.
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

  /// 홈 → 검색 → '빛의 시간 기획전'(seoul:EX-1) 상세 → 리뷰 탭.
  Future<void> openReviews(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('검색'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '빛의 시간');
    await tester.pumpAndSettle();
    await tester.tap(find.text('빛의 시간 기획전'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsOneWidget);
    await tester.tap(find.textContaining('리뷰'));
    await tester.pumpAndSettle();
  }

  /// 끝까지 내린다. 아래 고정 행동 줄(길찾기)이 화면 밑을 덮으므로 폼의
  /// 버튼은 끝까지 내려야 눌릴 자리에 온다. 본문 아래 여백이 그만큼 있다.
  Future<void> scrollToSave(WidgetTester tester) async {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
  }

  setUp(() => resetAppForTest(stored: onboarded()));

  testWidgets('리뷰가 없으면 첫 리뷰 안내가 보이고, 남기면 내 리뷰가 된다', (tester) async {
    await openReviews(tester);
    expect(find.text('아직 리뷰가 없어요'), findsOneWidget);
    expect(find.text('첫 리뷰를 남겨보세요'), findsOneWidget);
    // 별을 고르기 전에는 남길 수 없다.
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '리뷰 남기기'))
          .onPressed,
      isNull,
    );

    await tester.tap(find.byTooltip('4점'));
    await tester.pump();
    expect(find.text('좋아요'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(ReviewTab),
        matching: find.byType(TextField),
      ),
      '빛이 정말 예뻤어요',
    );
    await scrollToSave(tester);
    await tester.tap(find.widgetWithText(FilledButton, '리뷰 남기기'));
    await tester.pumpAndSettle();

    expect(find.text('리뷰를 남겼어요'), findsOneWidget);
    expect(find.text('리뷰 1개'), findsOneWidget);
    expect(find.text('4.0'), findsOneWidget);
    expect(find.text('내 리뷰'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '수정 저장'), findsOneWidget);
    expect(find.text('삭제'), findsOneWidget);
    // 탭 라벨에도 개수가 붙는다.
    expect(find.text('리뷰 1'), findsOneWidget);
    // 서버에는 기기 식별자로 익명 저장됐다.
    final saved = fakeReviews['seoul:EX-1']!.values.single;
    expect(saved['rating'], 4);
    expect(saved['body'], '빛이 정말 예뻤어요');
    expect(saved['nickname'], startsWith('익명 '));
  });

  testWidgets('다른 사람 리뷰는 닉네임·별점으로 보이고 내 것만 지울 수 있다', (tester) async {
    seedFakeReview(
      'seoul:EX-1',
      userId: 'device-other-0001',
      nickname: '전시러버',
      rating: 5,
      body: '올해 본 전시 중 최고',
      at: DateTime.now().subtract(const Duration(days: 1)),
    );
    seedFakeReview(
      'seoul:EX-1',
      userId: 'device-other-0002',
      nickname: '익명 9f3a',
      rating: 3,
      body: '',
    );
    await openReviews(tester);

    expect(find.text('리뷰 2개'), findsOneWidget);
    expect(find.text('4.0'), findsOneWidget);
    expect(find.text('다른 사람들의 리뷰 2'), findsOneWidget);
    expect(find.text('전시러버'), findsOneWidget);
    expect(find.text('올해 본 전시 중 최고'), findsOneWidget);
    expect(find.textContaining('어제'), findsOneWidget);
    expect(find.text('익명 9f3a'), findsOneWidget);
    // 남의 리뷰에는 삭제 버튼이 없다.
    expect(find.text('삭제'), findsNothing);

    await tester.tap(find.byTooltip('2점'));
    await tester.pump();
    await scrollToSave(tester);
    await tester.tap(find.widgetWithText(FilledButton, '리뷰 남기기'));
    await tester.pumpAndSettle();
    expect(find.text('리뷰 3개'), findsOneWidget);
    expect(find.text('3.3'), findsOneWidget);
    // 저장 스낵바가 내려간 뒤에 지워야 지움 스낵바가 바로 보인다.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await scrollToSave(tester);
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(find.text('리뷰를 지울까요?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '지우기'));
    await tester.pumpAndSettle();

    expect(find.text('리뷰를 지웠어요'), findsOneWidget);
    expect(find.text('리뷰 2개'), findsOneWidget);
    expect(find.text('삭제'), findsNothing);
    expect(fakeReviews['seoul:EX-1']!.length, 2);
    // 폼은 다시 비어 있다.
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '리뷰 남기기'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('서버가 아프면 다시 시도할 수 있다', (tester) async {
    fakeReviewsDown = true;
    await openReviews(tester);
    expect(find.text('리뷰 저장소를 확인할 수 없습니다.'), findsOneWidget);
    fakeReviewsDown = false;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('아직 리뷰가 없어요'), findsOneWidget);
  });

  test('리뷰 날짜는 오늘·어제·월.일 로 읽힌다', () {
    final now = DateTime(2026, 9, 22, 15);
    expect(formatReviewDate(DateTime(2026, 9, 22, 1), now: now), '오늘');
    expect(formatReviewDate(DateTime(2026, 9, 21, 23), now: now), '어제');
    expect(formatReviewDate(DateTime(2026, 9, 3), now: now), '9.3');
    expect(formatReviewDate(DateTime(2025, 12, 31), now: now), '2025.12.31');
  });
}
