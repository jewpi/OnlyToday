import 'package:flutter/foundation.dart';

/// 메인 탭 선택 상태.
///
/// 탭 전환은 독을 누를 때만 일어나지 않는다. 홈의 '오늘 밤' 카드가 별자리
/// 탭으로, 상세 화면의 길찾기가 지도 탭으로 보낸다. 그 화면들은 MainShell
/// 위에 따로 떠 있어 위젯 트리로 닿지 않으므로 여기서 값을 나눠 쓴다.
class MainShellController {
  MainShellController._();

  static final MainShellController instance = MainShellController._();

  static const int home = 0;
  static const int map = 1;
  static const int sky = 2;
  static const int favorites = 3;
  static const int my = 4;

  final ValueNotifier<int> index = ValueNotifier<int>(home);

  void select(int tab) {
    index.value = tab;
  }

  @visibleForTesting
  void resetForTest() {
    index.value = home;
  }
}
