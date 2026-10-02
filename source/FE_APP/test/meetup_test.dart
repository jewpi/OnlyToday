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
import 'package:oneulman_app/services/meetup_chat_controller.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 상세 화면 동행 탭: 모집 글 올리기 → 참여 → 방 대화.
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

  /// 홈 → 검색 → '빛의 시간 기획전'(seoul:EX-1) 상세 → 동행 탭.
  Future<void> openMeetups(WidgetTester tester) async {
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
    await tester.tap(find.textContaining('동행'));
    await tester.pumpAndSettle();
  }

  /// 아래 고정 행동 줄이 덮지 않도록 끝까지 내린다.
  Future<void> scrollDown(WidgetTester tester) async {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
  }

  setUp(() => resetAppForTest(stored: onboarded()));

  testWidgets('모집 글을 올리면 내가 첫 참여자가 되고 방에서 대화할 수 있다', (tester) async {
    await openMeetups(tester);
    expect(find.text('아직 동행 모집이 없어요'), findsOneWidget);
    expect(find.text('첫 모집 글을 올려보세요'), findsOneWidget);

    await scrollDown(tester);
    await tester.tap(find.text('같이 갈 사람 모집하기'));
    await tester.pumpAndSettle();
    expect(find.text('같이 갈 사람 모집'), findsOneWidget);
    // 시간·장소를 적기 전에는 올릴 수 없다.
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '모집 글 올리기'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('3명'));
    await tester.enterText(
      find.widgetWithText(TextField, '만날 시간과 장소'),
      '18:30 정문 앞',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '한마디 (선택)'),
      '조용히 보고 커피 한 잔',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '모집 글 올리기'));
    await tester.pumpAndSettle();

    expect(find.textContaining('모집 글을 올렸어요'), findsOneWidget);
    expect(find.text('동행 모집 1개'), findsOneWidget);
    expect(find.text('내가 모집 중 · 1/3명'), findsOneWidget);
    expect(find.text('1/3명 모집 중'), findsOneWidget);
    expect(find.text('조용히 보고 커피 한 잔'), findsOneWidget);
    expect(find.text('모집 닫기'), findsOneWidget);
    // 탭 라벨에 개수, 모집 버튼은 사라진다.
    expect(find.text('동행 1'), findsOneWidget);
    expect(find.text('같이 갈 사람 모집하기'), findsNothing);
    final saved = fakeMeetups.values.single;
    expect(saved['capacity'], 3);
    expect(saved['meetAt'], '18:30 정문 앞');
    expect(saved['endDate'], FakeApi.feed()['baseDate']);

    // 저장 스낵바가 입력 줄을 덮지 않도록 내려간 뒤 방을 연다.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // 방 열기 → 대화.
    await tester.tap(find.text('방 열기'));
    await tester.pumpAndSettle();
    expect(find.byType(MeetupChatScreen), findsOneWidget);
    expect(find.textContaining('아직 대화가 없어요'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, '메시지를 입력하세요'),
      '정문에서 봐요!',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('보내기'));
    await tester.pumpAndSettle();
    expect(find.text('정문에서 봐요!'), findsOneWidget);
    expect(fakeMeetupMessages.values.single.single['body'], '정문에서 봐요!');
    // 보낸 뒤에는 보내기 버튼이 로딩 표시에서 돌아온다.
    expect(
      find.descendant(
        of: find.byTooltip('보내기'),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );

    // 다른 참여자가 보낸 글은 폴링으로 들어온다.
    fakeMeetupMessages.values.single.add({
      'id': 'msg-other',
      'userId': 'device-other-0001',
      'nickname': '전시러버',
      'body': '저도 갈게요',
      'createdAt': DateTime.now()
          .add(const Duration(seconds: 1))
          .toUtc()
          .toIso8601String(),
    });
    await tester.pump(MeetupChatController.defaultInterval);
    await tester.pumpAndSettle();
    expect(find.text('저도 갈게요'), findsOneWidget);
    expect(find.text('전시러버'), findsOneWidget);

    // 방을 닫아야 폴링 타이머가 멈춘다.
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(find.byType(MeetupChatScreen), findsNothing);
  });

  testWidgets('다른 사람 글에 참여하고 취소할 수 있고, 찬 글은 마감으로 보인다', (tester) async {
    seedFakeMeetup(
      'seoul:EX-1',
      hostId: 'device-host-0001',
      hostNickname: '전시러버',
      capacity: 2,
      meetAt: '19시 매표소',
      note: '같이 봐요',
    );
    seedFakeMeetup(
      'seoul:EX-1',
      hostId: 'device-host-0002',
      hostNickname: '익명 9f3a',
      capacity: 2,
      meetAt: '20시 카페 앞',
      others: {'device-x-0001': '익명 aa11'},
    );
    await openMeetups(tester);

    expect(find.text('동행 모집 2개'), findsOneWidget);
    expect(find.text('동행 2'), findsOneWidget);
    expect(find.text('전시러버'), findsOneWidget);
    expect(find.text('2/2명 · 마감'), findsOneWidget);
    expect(find.text('마감'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '참여하기'), findsOneWidget);

    await scrollDown(tester);
    await tester.tap(find.widgetWithText(FilledButton, '참여하기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('참여했어요'), findsOneWidget);
    expect(find.text('참여 중 · 2/2명'), findsOneWidget);
    expect(find.text('참여 취소'), findsOneWidget);
    // 참여 중이니 새 모집 버튼은 숨는다.
    expect(find.text('같이 갈 사람 모집하기'), findsNothing);
    expect((fakeMeetups['meet-1']!['members'] as Map).length, 2);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('참여 취소'));
    await tester.pumpAndSettle();
    expect(find.text('참여를 취소할까요?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '취소하기'));
    await tester.pumpAndSettle();
    expect(find.text('참여를 취소했어요'), findsOneWidget);
    expect((fakeMeetups['meet-1']!['members'] as Map).length, 1);
    expect(find.text('같이 갈 사람 모집하기'), findsOneWidget);
  });
}
