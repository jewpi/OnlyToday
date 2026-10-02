import 'package:flutter/foundation.dart';

import '../models/category_meta.dart';
import '../models/interest_category.dart';
import 'api_client.dart';

/// 카테고리별 데이터 보유 현황.
///
/// 지금 11개 중 5개가 0건이다. 어떤 게 0건인지는 수집기가 늘어나면 바뀌므로
/// 앱에 적어 두지 않고 서버에 물어본다.
class CategoryMetaStore {
  CategoryMetaStore._();

  static final CategoryMetaStore instance = CategoryMetaStore._();

  /// 카테고리별 메타. 아직 못 받았으면 비어 있다.
  ///
  /// 비어 있는 동안에는 모든 칩을 정상으로 취급한다.
  /// 메타를 못 받았다고 해서 멀쩡한 칩을 잠그면 더 나쁘다.
  final ValueNotifier<Map<InterestCategory, CategoryMeta>> notifier =
      ValueNotifier<Map<InterestCategory, CategoryMeta>>(const {});

  bool _loading = false;

  /// 데이터가 있는 카테고리인지. 메타를 아직 모르면 `true`.
  bool hasData(InterestCategory category) =>
      notifier.value[category]?.hasData ?? true;

  Future<void> load({bool force = false}) async {
    if (_loading) return;
    if (!force && notifier.value.isNotEmpty) return;

    _loading = true;
    try {
      notifier.value = await ApiClient.instance.fetchCategoryMeta();
    } on ApiException {
      // 칩 상태는 부가 정보다. 실패해도 화면을 막지 않는다.
    } finally {
      _loading = false;
    }
  }

  /// 받아 둔 메타를 버린다. 서버 주소가 바뀔 때 부른다.
  void reset() {
    _loading = false;
    notifier.value = const {};
  }
}
