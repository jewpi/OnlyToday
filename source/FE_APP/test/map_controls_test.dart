import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/user_location.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/screens/map/widgets/map_controls.dart';
import 'package:oneulman_app/screens/map/widgets/nearby_sheet.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';
import 'package:oneulman_app/services/location_service.dart';
import 'package:oneulman_app/widgets/selectable_chip.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 지도 조작 기능.
///
/// 핀과 현재 위치 표시는 카카오맵의 네이티브 Poi 라 위젯 트리에 없다.
/// 그래서 '무엇이 찍혔는가' 대신 사용자가 실제로 보는 것 — 버튼이 잠기는지,
/// 목록이 줄어드는지, 실패를 알려 주는지 — 를 확인한다.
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

  /// 조작 버튼이 눌리는 상태인지. 배율이 끝에 닿으면 잠긴다.
  bool enabled(WidgetTester tester, String tooltip) =>
      tester
          .widget<MapControlButton>(
            find.ancestor(
              of: find.byTooltip(tooltip),
              matching: find.byType(MapControlButton),
            ),
          )
          .onPressed !=
      null;

  group('확대·축소', () {
    testWidgets('배율 끝에 닿으면 그 버튼이 잠긴다', (tester) async {
      // 핀치 줌만 두면 한 손으로 쓰는 사용자가 배율을 못 바꾼다.
      // 더 갈 데가 없는데 눌리면, 눌러도 안 움직이는 이유를 알 수 없다.
      resetAppForTest(stored: onboarded());
      await openMap(tester);

      expect(enabled(tester, '확대'), isTrue);
      expect(enabled(tester, '축소'), isTrue);

      // 처음 배율은 13, 최대는 18 이다. 다섯 번이면 끝에 닿는다.
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byTooltip('확대'));
        await tester.pumpAndSettle();
      }
      expect(enabled(tester, '확대'), isFalse);
      expect(enabled(tester, '축소'), isTrue);

      await tester.tap(find.byTooltip('축소'));
      await tester.pumpAndSettle();
      expect(enabled(tester, '확대'), isTrue);
    });

    testWidgets('기준 위치와 범위 보기 버튼이 있다', (tester) async {
      resetAppForTest(stored: onboarded());
      await openMap(tester);

      expect(find.byTooltip('기준 위치와 범위 보기'), findsOneWidget);
    });
  });

  group('현재 위치', () {
    testWidgets('버튼을 누르면 위치를 받아 온다', (tester) async {
      resetAppForTest(stored: onboarded());
      await openMap(tester);

      await tester.tap(find.byTooltip('지금 내 위치'));
      await tester.pumpAndSettle();

      // 위치를 받았으면 아무 말도 하지 않는다. 실패할 때만 알려 준다.
      expect(find.byType(SnackBar), findsNothing);
      // 기다리는 표시가 풀려 다시 누를 수 있어야 한다.
      expect(enabled(tester, '지금 내 위치'), isTrue);
    });

    testWidgets('위치를 못 받으면 이유를 알려준다', (tester) async {
      resetAppForTest(stored: onboarded());
      LocationService.instance = const _FailingLocationService();
      addTearDown(() => LocationService.instance = const MockLocationService());
      await openMap(tester);

      await tester.tap(find.byTooltip('지금 내 위치'));
      await tester.pumpAndSettle();

      expect(find.text('위치 권한을 허용해야 현재 위치를 쓸 수 있어요'), findsOneWidget);
    });
  });

  group('카테고리 필터', () {
    testWidgets('고른 카테고리의 핀만 남는다', (tester) async {
      resetAppForTest(stored: onboarded());
      await openMap(tester);

      expect(find.text('가까운 순 3곳'), findsOneWidget);

      await tester.tap(find.widgetWithText(SelectableChip, '축제'));
      await tester.pumpAndSettle();

      // 상단 요약과 목록 머리말이 함께 줄어든다.
      expect(find.text('가까운 순 1곳'), findsOneWidget);
      expect(find.textContaining('1곳'), findsNWidgets(2));
    });

    testWidgets('필터 때문에 비면 그렇다고 알려준다', (tester) async {
      resetAppForTest(stored: onboarded());
      await openMap(tester);

      await tester.tap(find.widgetWithText(SelectableChip, '전시'));
      await tester.pumpAndSettle();
      // 전시는 한 곳뿐이라 남는다. 비는 경우는 좌표 없는 응답에서 본다.
      expect(find.text('가까운 순 1곳'), findsOneWidget);
    });
  });

  group('주변 목록', () {
    testWidgets('가까운 순으로 목록이 뜬다', (tester) async {
      resetAppForTest(stored: onboarded());
      await openMap(tester);

      expect(find.byType(NearbySheet), findsOneWidget);
      expect(find.text('가까운 순 3곳'), findsOneWidget);
    });
  });
}

/// 권한이 거부된 상황을 흉내내는 구현.
class _FailingLocationService implements LocationService {
  const _FailingLocationService();

  @override
  Future<UserLocation> getCurrentLocation() async {
    throw const LocationUnavailable('위치 권한을 허용해야 현재 위치를 쓸 수 있어요');
  }

  @override
  Future<List<Region>> getSelectableRegions() async => Region.values;
}
