import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakao_map_sdk/kakao_map_sdk.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/features/sky_map/widgets/star_map_view.dart';
import 'package:oneulman_app/screens/map/widgets/nearby_sheet.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';
import 'package:oneulman_app/services/favorite_store.dart';
import 'package:oneulman_app/services/preferences_store.dart';
import 'package:oneulman_app/widgets/floating_dock.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 스플래시 → 로그인 → 온보딩 3단계 → 완료 → 메인 홈 → 탭 순회.
///
/// 화면 전환뿐 아니라 각 화면의 레이아웃 오버플로우 예외도 함께 잡는다.
void main() {
  setUp(resetAppForTest);

  testWidgets('온보딩 전체 흐름을 끝내면 메인 홈이 열리고 설정이 반영된다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();

    // 로그인
    await tester.tap(find.text('카카오로 시작하기'));
    await tester.pumpAndSettle();

    // 1. 취향 선택
    expect(find.text('어떤 경험을 좋아하세요?'), findsOneWidget);
    await tester.tap(find.text('전시'));
    await tester.tap(find.text('팝업'));
    await tester.tap(find.text('천문'));
    await tester.pumpAndSettle();
    expect(find.text('3개 선택'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();

    // 2. 활동 가능 거리
    expect(find.text('오늘 어디까지 갈 수 있나요?'), findsOneWidget);
    expect(find.text('10km 이내'), findsOneWidget); // 기본값
    await tester.tap(find.text('20km'));
    await tester.pumpAndSettle();
    expect(find.text('20km 이내'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();

    // 3. 위치 설정 - 위치를 고르기 전에는 다음 버튼 비활성
    expect(find.text('어디를 기준으로 추천할까요?'), findsOneWidget);
    final nextFinder = find.widgetWithText(FilledButton, '다음');
    expect(tester.widget<FilledButton>(nextFinder).onPressed, isNull);

    await tester.tap(find.text('현재 위치 사용'));
    await tester.pump(); // 로딩 상태
    expect(find.text('위치를 확인하고 있어요...'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('서울 마포구 서교동'), findsOneWidget);
    expect(tester.widget<FilledButton>(nextFinder).onPressed, isNotNull);
    await tester.tap(nextFinder);
    await tester.pumpAndSettle();

    // 온보딩 완료 요약
    expect(find.text('준비 완료!'), findsOneWidget);
    expect(find.text('전시 · 팝업 · 천문'), findsOneWidget);
    expect(find.text('20km 이내'), findsOneWidget);
    expect(find.text('현재 위치'), findsOneWidget);
    await tester.tap(find.text('오늘 뭐 할지 보러가기'));
    await tester.pumpAndSettle();

    // 메인 홈
    expect(find.byType(FloatingDock), findsOneWidget);
    expect(find.text('현재 위치 · 20km 이내'), findsOneWidget);
    expect(find.text('오늘만!', findRichText: true), findsOneWidget);

    // 홈에서 찜하기 → 찜 탭에 나타난다. 맨 위 히어로 카드의 하트가 첫 번째다.
    await tester.tap(find.byTooltip('찜하기').first);
    await tester.pumpAndSettle();
    expect(FavoriteStore.instance.favorites.value.length, 1);

    // 히어로 카드와 세로형 카드 줄이 커서 다음 섹션들은 화면 아래에 있다.
    // 보이지 않는 섹션은 스크롤해야 검사할 수 있다.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('오늘부터!', findRichText: true), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text('오늘만?', findRichText: true), findsOneWidget);
    expect(find.textContaining('Today '), findsWidgets);

    final prefs = PreferencesStore.instance.value;
    expect(prefs.interests.length, 3);
    expect(prefs.distance, DistanceOption.km20);
    expect(prefs.location?.isCurrent, isTrue);

    // 지도 탭: 좌표가 있는 행사가 지도에 올라간다.
    // 핀은 네이티브 Poi 라 위젯으로 세지 못한다. 같은 목록을 쓰는 주변 시트로 본다.
    await tester.switchTab('지도');
    expect(find.byType(KakaoMap), findsOneWidget);
    expect(find.byType(NearbySheet), findsOneWidget);

    // 별자리 탭: 별자리 뷰 자리와 오늘 밤 목록이 뜬다.
    await tester.switchTab('별자리');
    expect(find.text('오늘 밤'), findsOneWidget);
    expect(find.byType(StarMapView), findsOneWidget);
    expect(find.text('오늘 밤 볼 만한 것'), findsOneWidget);

    await tester.switchTab('찜');
    expect(find.byTooltip('찜 해제'), findsOneWidget);

    await tester.switchTab('마이');
    expect(find.text('활동 가능 거리'), findsOneWidget);
    expect(find.text('전시 · 팝업 · 천문'), findsOneWidget);

    // 마이 탭에서 거리 수정 → 저장 후 반영
    await tester.tap(find.text('활동 가능 거리'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('제한 없음'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle();
    expect(find.text('거리 제한 없음'), findsOneWidget);
    expect(PreferencesStore.instance.value.distance, DistanceOption.unlimited);
  });

  testWidgets('찜 탭은 찜이 없으면 Empty State 를 보여준다', (tester) async {
    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();

    await tester.tap(find.text('로그인 없이 둘러보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('축제'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('부산'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();
    expect(find.text('부산 기준'), findsOneWidget);
    await tester.tap(find.text('오늘 뭐 할지 보러가기'));
    await tester.pumpAndSettle();

    await tester.switchTab('찜');
    expect(find.text('아직 찜한 경험이 없어요'), findsOneWidget);
  });
}
