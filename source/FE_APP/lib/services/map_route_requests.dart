import 'package:flutter/foundation.dart';

import '../models/recommendation.dart';

/// 지도 탭에 "이 행사로 길을 찾아 달라"고 부탁하는 창구.
///
/// 상세 화면은 지도 위젯을 들고 있지 않다. 여기에 대상을 걸어 두고 지도 탭으로
/// 넘기면, 지도 화면이 준비되는 대로 받아서 핀을 고르고 경로를 그린다.
class MapRouteRequests {
  MapRouteRequests._();

  static final MapRouteRequests instance = MapRouteRequests._();

  final ValueNotifier<Recommendation?> pending = ValueNotifier<Recommendation?>(
    null,
  );

  void request(Recommendation item) {
    pending.value = item;
  }

  /// 걸려 있던 요청을 가져가고 비운다. 없으면 `null`.
  Recommendation? take() {
    final item = pending.value;
    pending.value = null;
    return item;
  }

  @visibleForTesting
  void resetForTest() {
    pending.value = null;
  }
}
