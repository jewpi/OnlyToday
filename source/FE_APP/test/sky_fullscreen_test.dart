import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/features/sky_map/data/constellation_catalog.dart';
import 'package:oneulman_app/features/sky_map/widgets/star_map_view.dart';
import 'package:oneulman_app/screens/sky/sky_fullscreen_page.dart';
import 'package:oneulman_app/screens/sky/sky_screen.dart';

import 'support/test_env.dart';

/// 별자리 탭만 띄운다. 온보딩을 거치지 않고 바로 이 화면을 본다.
///
/// 우주 배경의 별 반짝임은 끝없이 반복되므로 '동작 줄이기'를 켜 멈춘다.
/// 그렇지 않으면 pumpAndSettle 이 끝나지 않는다.
Future<void> _pumpSkyTab(WidgetTester tester) async {
  resetAppForTest();
  final data = MediaQueryData.fromView(tester.view)
      .copyWith(disableAnimations: true);
  await tester.pumpWidget(
    MediaQuery(
      data: data,
      child: const MaterialApp(home: SkyScreen()),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('오늘의 별자리가 미리보기와 전체화면에서 이어진다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpSkyTab(tester);

    expect(find.text('오늘 밤 찾을 별자리'), findsOneWidget);
    final selectedName = ConstellationCatalog.constellations
        .map((constellation) => constellation.koreanName)
        .singleWhere((name) => find.text(name).evaluate().isNotEmpty);

    await tester.tap(find.byKey(const Key('sky-map-gesture')));
    await tester.pumpAndSettle();

    expect(find.text(selectedName), findsOneWidget);
    expect(find.textContaining('TONIGHT’S CONSTELLATION'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('하늘을 누르면 전체화면으로 넘어간다', (tester) async {
    await _pumpSkyTab(tester);
    expect(find.byType(SkyFullscreenPage), findsNothing);

    await tester.tap(find.byKey(const Key('sky-map-gesture')));
    await tester.pumpAndSettle();

    expect(find.byType(SkyFullscreenPage), findsOneWidget);
    // 전체화면 안에서는 또 들어갈 곳이 없다.
    final view = tester.widget<StarMapView>(find.byType(StarMapView));
    expect(view.onTap, isNull);
    expect(view.borderRadius, 0);
  });

  testWidgets('닫기 버튼으로 전체화면을 빠져나온다', (tester) async {
    await _pumpSkyTab(tester);
    await tester.tap(find.byKey(const Key('sky-map-gesture')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sky-fullscreen-close')));
    await tester.pumpAndSettle();

    expect(find.byType(SkyFullscreenPage), findsNothing);
    expect(find.byType(SkyScreen), findsOneWidget);
  });

  testWidgets('전체화면 안에서 눌러도 화면이 겹쳐 열리지 않는다', (tester) async {
    await _pumpSkyTab(tester);
    await tester.tap(find.byKey(const Key('sky-map-gesture')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sky-map-gesture')));
    await tester.pumpAndSettle();

    expect(find.byType(SkyFullscreenPage), findsOneWidget);
  });

  testWidgets('끌어도 겨눈 방향이 바뀌지 않는다', (tester) async {
    await _pumpSkyTab(tester);
    // 손으로 둘러보는 길을 없앴으므로 드래그는 아무 일도 하지 않아야 한다.
    // 방위 표시가 그대로면 화면이 따라 돌지 않았다는 뜻이다.
    final before = tester.widget<Text>(find.textContaining('°').first).data;

    await tester.drag(
      find.byKey(const Key('sky-map-gesture')),
      const Offset(-140, 0),
    );
    await tester.pump();

    final after = tester.widget<Text>(find.textContaining('°').first).data;
    expect(after, before);
    // 드래그가 탭으로 잘못 읽혀 전체화면이 열려서도 안 된다.
    expect(find.byType(SkyFullscreenPage), findsNothing);
  });
}
