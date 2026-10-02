import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/main.dart';
import 'package:oneulman_app/widgets/floating_dock.dart';

/// 위젯 테스트에서 앱을 띄우는 공통 진입점.
extension PumpApp on WidgetTester {
  /// '동작 줄이기'를 켠 상태로 앱을 띄운다.
  ///
  /// 별 반짝임처럼 끝없이 반복되는 애니메이션이 하나라도 있으면
  /// [WidgetTester.pumpAndSettle] 은 프레임 예약이 끊기지 않아 영원히 끝나지 않는다.
  /// 접근성 설정을 켜면 그 모션들이 정지 프레임으로 고정되므로,
  /// 테스트는 실제 사용자가 '동작 줄이기'를 켠 것과 같은 화면을 검증하게 된다.
  Future<void> pumpApp() {
    final data = MediaQueryData.fromView(view)
        .copyWith(disableAnimations: true);
    return pumpWidget(MediaQuery(data: data, child: const OneulmanApp()));
  }

  /// [label] 탭으로 옮긴다.
  ///
  /// 폰 폭에서는 떠 있는 독, 넓은 화면(테스트 기본 800px 포함)에서는 왼쪽
  /// 레일이 메뉴다. 독은 목록을 아래로 스크롤한 뒤 활성 탭 하나로 접혀 다른
  /// 탭이 트리에 없으므로, 접힌 알약이 있으면 먼저 눌러 펼친다(이미 펼쳐져
  /// 있으면 아무 일도 없다). 비활성 탭은 아이콘만 보이므로 라벨은 툴팁에 있다.
  Future<void> switchTab(String label) async {
    final active = find.byKey(FloatingDock.activeKey);
    if (active.evaluate().isNotEmpty) {
      await tap(active);
      await pumpAndSettle();
    }
    await tap(find.byTooltip(label));
    await pumpAndSettle();
  }
}
