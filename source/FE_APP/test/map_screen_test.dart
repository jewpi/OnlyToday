import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/recommendation.dart';
import 'package:oneulman_app/models/user_location.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/screens/map/widgets/nearby_sheet.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 지도 탭.
///
/// 서버가 좌표를 주기 시작하면 핀이 찍힌다. 좌표가 없는 항목(천문현상 등)은
/// 지도에 올릴 방법이 없으므로 조용히 빠진다.
///
/// 핀 자체는 카카오맵의 네이티브 Poi 라 위젯 트리에 나타나지 않는다. 그래서
/// '무엇이 지도에 올라갔는가'는 같은 목록을 쓰는 주변 시트로 확인한다.
void main() {
  Map<String, Object> onboarded() => {
    'user_preferences': jsonEncode(
      const UserPreferences(
        interests: {InterestCategory.exhibition},
        distance: DistanceOption.km10,
        location: UserLocation.current(
          latitude: 37.5665,
          longitude: 126.978,
          resolvedAddress: '서울 마포구 서교동',
        ),
      ).toJson(),
    ),
  };

  Future<void> openMap(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();
    await tester.switchTab('지도');
  }

  group('좌표 파싱', () {
    test('lat/lng 를 읽는다', () {
      final item = Recommendation.fromJson({
        'id': 'x',
        'title': '공연',
        'category': 'performance',
        'place': '세종문화회관',
        'section': 'onlyToday',
        'reason': '이유',
        'todayScore': 80,
        'lat': 37.5725,
        'lng': 126.9759,
      });
      expect(item.hasCoordinate, isTrue);
      expect(item.latitude, 37.5725);
      expect(item.longitude, 126.9759);
    });

    test('좌표가 없으면 지도에 올리지 않는다', () {
      final item = Recommendation.fromJson({
        'id': 'astro:1',
        'title': '달과 목성의 근접',
        'category': 'astronomy',
        'place': '전국',
        'section': 'maybeToday',
        'reason': '이유',
        'todayScore': 70,
        'lat': null,
        'lng': null,
      });
      expect(item.hasCoordinate, isFalse);
    });

    test('한국 범위를 벗어난 좌표는 버린다', () {
      // 수집 원본이 0 이나 빈 값을 넣어 보내는 경우가 있다.
      // 그대로 믿으면 핀이 아프리카 앞바다에 찍힌다.
      final item = Recommendation.fromJson({
        'id': 'x',
        'title': '제목',
        'category': 'festival',
        'place': '장소',
        'section': 'fromToday',
        'reason': '이유',
        'todayScore': 50,
        'lat': 0.0,
        'lng': 0.0,
      });
      expect(item.hasCoordinate, isFalse);
    });

    test('찜한 항목도 좌표를 그대로 복원한다', () {
      const item = Recommendation(
        id: 'x',
        title: '제목',
        category: InterestCategory.festival,
        place: '장소',
        section: RecommendationSection.onlyToday,
        reason: '이유',
        todayScore: 50,
        latitude: 37.5,
        longitude: 127.0,
      );
      final restored = Recommendation.fromJson(item.toJson());
      expect(restored.latitude, 37.5);
      expect(restored.longitude, 127.0);
    });
  });

  group('지도 화면', () {
    testWidgets('좌표가 있는 행사만 지도에 올린다', (tester) async {
      // 고정 응답은 4건 중 3건에 좌표가 있고 천문현상 1건은 없다.
      resetAppForTest(stored: onboarded());
      await openMap(tester);

      expect(find.byType(NearbySheet), findsOneWidget);
      // 상단 요약과 주변 목록 머리말 양쪽에 개수가 나온다.
      expect(find.textContaining('3곳'), findsNWidgets(2));
    });

    testWidgets('목록에서 고르면 그 행사 카드가 올라온다', (tester) async {
      resetAppForTest(stored: onboarded());
      await openMap(tester);

      // 주변 시트는 접힌 채로 열린다. 항목을 누르려면 먼저 끌어 올린다.
      await tester.drag(find.byType(NearbySheet), const Offset(0, -420));
      await tester.pumpAndSettle();

      await tester.tap(find.text('제20회 한국 교수 콰이어 정기 연주회').first);
      await tester.pumpAndSettle();

      // 어떤 것을 골랐는지까지 확인한다. 정렬이 흔들리면 엉뚱한 카드가 뜬다.
      // 제목은 올라온 카드와 주변 목록 양쪽에 있다.
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('제20회 한국 교수 콰이어 정기 연주회'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('고른 행사에서 길찾기로 넘어갈 수 있다', (tester) async {
      resetAppForTest(stored: onboarded());
      await openMap(tester);

      await tester.drag(find.byType(NearbySheet), const Offset(0, -420));
      await tester.pumpAndSettle();
      await tester.tap(find.text('제20회 한국 교수 콰이어 정기 연주회').first);
      await tester.pumpAndSettle();

      // 고른 행사의 좌표까지 가는 길을 지도에 그려 준다.
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('길찾기'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('길찾기 키가 없으면 그 버튼을 그리지 않는다', (tester) async {
      // 눌러도 아무 일이 일어나지 않는 버튼을 보여 주는 것보다 낫다.
      resetAppForTest(stored: onboarded(), routeConfigured: false);
      await openMap(tester);

      await tester.drag(find.byType(NearbySheet), const Offset(0, -420));
      await tester.pumpAndSettle();
      await tester.tap(find.text('제20회 한국 교수 콰이어 정기 연주회').first);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('길찾기'),
        ),
        findsNothing,
      );
    });

    testWidgets('좌표가 하나도 없으면 이유를 알려준다', (tester) async {
      // 서버가 아직 lat/lng 를 안 보내는 동안의 상태다.
      resetAppForTest(stored: onboarded(), withCoordinates: false);
      await openMap(tester);

      expect(find.byType(NearbySheet), findsNothing);
      expect(find.text('지도에 찍을 행사 좌표가 아직 없어요'), findsOneWidget);
    });
  });
}
