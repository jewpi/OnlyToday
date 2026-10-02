import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/user_location.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/screens/detail/detail_screen.dart';
import 'package:oneulman_app/screens/detail/meetup_chat_screen.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 신고: 남의 리뷰·모집 글·메시지에서만 열리고, 사유를 골라야 보낸다.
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

  Future<void> openDetail(WidgetTester tester) async {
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
  }

  Future<void> scrollDown(WidgetTester tester) async {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
  }

  Future<void> submitReport(WidgetTester tester, String reason) async {
    expect(find.text('신고하기'), findsWidgets);
    // 사유를 고르기 전에는 보낼 수 없다.
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '신고하기'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text(reason));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '신고하기'));
    await tester.pumpAndSettle();
  }

  setUp(() => resetAppForTest(stored: onboarded()));

  testWidgets('남의 리뷰만 신고할 수 있고 사유가 서버로 간다', (tester) async {
    seedFakeReview(
      'seoul:EX-1',
      userId: 'device-other-0001',
      nickname: '광고봇',
      rating: 5,
      body: '최저가 링크 클릭',
    );
    await openDetail(tester);
    await tester.tap(find.textContaining('리뷰'));
    await tester.pumpAndSettle();
    await scrollDown(tester);

    expect(find.byTooltip('신고'), findsOneWidget);
    await tester.tap(find.byTooltip('신고'));
    await tester.pumpAndSettle();
    expect(find.text('리뷰 신고'), findsOneWidget);
    await submitReport(tester, '스팸·광고');

    expect(find.textContaining('신고가 접수됐어요'), findsOneWidget);
    expect(fakeReports.single['targetType'], 'review');
    expect(fakeReports.single['targetId'], 'rev-device-other-0001');
    expect(fakeReports.single['reason'], 'spam');
  });

  testWidgets('모집 글은 카드에서, 메시지는 길게 눌러 신고한다', (tester) async {
    final meetupId = seedFakeMeetup(
      'seoul:EX-1',
      hostId: 'device-host-0001',
      hostNickname: '전시러버',
      capacity: 3,
      meetAt: '19시 매표소',
    );
    await openDetail(tester);
    await tester.tap(find.textContaining('동행'));
    await tester.pumpAndSettle();
    await scrollDown(tester);

    // 카드에는 신고 버튼이 없다. 모집 글 신고는 방 안에서 한다.
    expect(find.byTooltip('신고'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, '참여하기'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    fakeMeetupMessages.putIfAbsent(meetupId, () => []).add({
      'id': 'msg-bad',
      'userId': 'device-host-0001',
      'nickname': '전시러버',
      'body': '여기로 송금하세요',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    await tester.tap(find.text('방 열기'));
    await tester.pumpAndSettle();
    expect(find.byType(MeetupChatScreen), findsOneWidget);
    expect(find.text('여기로 송금하세요'), findsOneWidget);

    // 방 오른쪽 위 깃발 → 모집 글 신고.
    await tester.tap(find.byTooltip('신고'));
    await tester.pumpAndSettle();
    expect(find.text('모집 글 신고'), findsOneWidget);
    await submitReport(tester, '부적절한 내용');
    expect(fakeReports.last['targetType'], 'meetup');
    expect(fakeReports.last['targetId'], meetupId);
    expect(fakeReports.last['reason'], 'inappropriate');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('여기로 송금하세요'));
    await tester.pumpAndSettle();
    expect(find.text('전시러버 님의 메시지 신고'), findsOneWidget);
    await submitReport(tester, '욕설·비방');
    expect(fakeReports.last['targetType'], 'meetup_message');
    expect(fakeReports.last['targetId'], 'msg-bad');
    expect(fakeReports.last['reason'], 'abuse');
    // 신고 스낵바가 입력 줄을 덮지 않도록 내려간 뒤 진행한다.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // 내 메시지는 길게 눌러도 신고 시트가 열리지 않는다.
    await tester.enterText(
      find.widgetWithText(TextField, '메시지를 입력하세요'),
      '안녕하세요',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('보내기'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('안녕하세요'));
    await tester.pumpAndSettle();
    expect(find.text('신고하기'), findsNothing);

    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
  });
}
