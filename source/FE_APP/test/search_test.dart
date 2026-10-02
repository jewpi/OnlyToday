import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/user_location.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/screens/detail/detail_screen.dart';
import 'package:oneulman_app/screens/search/search_screen.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';
import 'package:oneulman_app/widgets/floating_dock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 홈 돋보기 → 받아 둔 추천 안에서 즉시 검색 → 상세.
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

  Future<void> openSearch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('검색'));
    await tester.pumpAndSettle();
  }

  setUp(() => resetAppForTest(stored: onboarded()));

  testWidgets('종 알림 버튼은 없고 돋보기는 검색 화면을 연다', (tester) async {
    await openSearch(tester);
    expect(find.byTooltip('알림'), findsNothing);
    expect(find.byType(SearchScreen), findsOneWidget);
    // 검색 화면은 셸 위에 뜨므로 독이 가리지 않는다.
    expect(find.byType(FloatingDock), findsNothing);
    expect(find.textContaining('오늘 추천 4개에서 찾아요'), findsOneWidget);
  });

  testWidgets('낱말이 모두 들어 있는 항목만 남고 누르면 상세로 간다', (tester) async {
    await openSearch(tester);

    await tester.enterText(find.byType(TextField), '빛의 시간');
    await tester.pumpAndSettle();
    expect(find.text('빛의 시간 기획전'), findsOneWidget);
    expect(find.text('서울빛초롱축제'), findsNothing);
    expect(find.text('1개 찾았어요'), findsOneWidget);

    // 띄어쓰기·대소문자와 무관하고 장소로도 찾는다.
    await tester.enterText(find.byType(TextField), '청계 광장');
    await tester.pumpAndSettle();
    expect(find.text('서울빛초롱축제'), findsOneWidget);

    await tester.tap(find.text('서울빛초롱축제'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsOneWidget);

    // 결과를 눌렀으니 최근 검색어로 남는다.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(SearchScreen.recentKey), ['청계 광장']);
  });

  testWidgets('마이크로 말한 문장은 카테고리 조건으로 걸러진다', (tester) async {
    await openSearch(tester);

    await tester.tap(find.byTooltip('말로 찾기'));
    await tester.pump();
    expect(fakeSpeech.listening, isTrue);
    expect(find.textContaining('듣고 있어요'), findsOneWidget);
    expect(find.byTooltip('듣기 멈추기'), findsOneWidget);

    // 중간 결과는 입력 칸에만 비치고, 마지막 결과에서 검색이 확정된다.
    fakeSpeech.say('나는 오늘', isFinal: false);
    await tester.pump();
    expect(find.text('나는 오늘'), findsOneWidget);

    fakeSpeech.say('나는 오늘 축제가 보고싶어');
    await tester.pumpAndSettle();
    expect(fakeSpeech.listening, isFalse);
    expect(find.textContaining('듣고 있어요'), findsNothing);
    expect(find.text('서울빛초롱축제'), findsOneWidget);
    expect(find.text('빛의 시간 기획전'), findsNothing);
    expect(find.text('제20회 한국 교수 콰이어 정기 연주회'), findsNothing);
    expect(find.text('축제(으)로 찾았어요'), findsOneWidget);
    // 앱 규칙이 풀었으니 서버는 부르지 않는다.
    expect(remoteIntentQueries, isEmpty);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(SearchScreen.recentKey), ['나는 오늘 축제가 보고싶어']);
  });

  testWidgets('규칙이 못 푼 문장은 서버(AI) 해석으로 찾는다', (tester) async {
    fakeRemoteIntent = {
      'understood': true,
      'category': 'exhibition',
      'keywords': const <String>[],
      'maxDistanceKm': null,
      'source': 'gemini',
    };
    await openSearch(tester);

    await tester.enterText(find.byType(TextField), '애들이랑 볼 만한 거');
    await tester.pump();
    // 타이핑이 멎을 때까지는 서버를 부르지 않는다.
    expect(remoteIntentQueries, isEmpty);
    await tester.pump(SearchScreen.remoteDebounce);
    await tester.pumpAndSettle();

    expect(remoteIntentQueries, ['애들이랑 볼 만한 거']);
    expect(find.text('빛의 시간 기획전'), findsOneWidget);
    expect(find.text('서울빛초롱축제'), findsNothing);
    expect(find.text('AI가 이해한 조건 · 전시'), findsOneWidget);
  });

  testWidgets('서버도 이해하지 못하면(키 없음) 그렇다고 말한다', (tester) async {
    await openSearch(tester);
    await tester.enterText(find.byType(TextField), '애들이랑 볼 만한 거');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(remoteIntentQueries, ['애들이랑 볼 만한 거']);
    expect(find.text('무슨 말인지 알아듣지 못했어요'), findsOneWidget);
  });

  testWidgets('마이크를 쓸 수 없으면 안내하고 검색은 계속된다', (tester) async {
    fakeSpeech.available = false;
    await openSearch(tester);
    await tester.tap(find.byTooltip('말로 찾기'));
    await tester.pump();
    expect(find.textContaining('마이크를 쓸 수 없어요'), findsOneWidget);
    expect(fakeSpeech.listening, isFalse);
    await tester.enterText(find.byType(TextField), '축제');
    await tester.pumpAndSettle();
    expect(find.text('서울빛초롱축제'), findsOneWidget);
  });

  testWidgets('맞는 것이 없으면 그렇다고 말한다', (tester) async {
    await openSearch(tester);
    await tester.enterText(find.byType(TextField), '없는행사');
    await tester.pumpAndSettle();
    expect(find.textContaining("'없는행사'에 맞는 오늘의 추천이 없어요"), findsOneWidget);
  });

  testWidgets('최근 검색어를 누르면 그대로 다시 찾는다', (tester) async {
    resetAppForTest(
      stored: {
        ...onboarded(),
        SearchScreen.recentKey: <String>['콰이어'],
      },
    );
    await openSearch(tester);
    expect(find.text('최근 검색'), findsOneWidget);
    await tester.tap(find.text('콰이어'));
    await tester.pumpAndSettle();
    expect(find.text('제20회 한국 교수 콰이어 정기 연주회'), findsOneWidget);
  });
}
