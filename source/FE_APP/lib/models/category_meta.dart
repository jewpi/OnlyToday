import 'interest_category.dart';

/// `GET /api/v1/meta/categories` 항목 하나.
///
/// 어떤 카테고리에 데이터가 있는지는 수집기 상황에 따라 바뀐다.
/// 앱에 하드코딩하지 않고 이 응답을 보고 판단하면, 수집기가 추가될 때
/// 앱을 다시 배포하지 않아도 칩이 살아난다.
class CategoryMeta {
  const CategoryMeta({
    required this.category,
    required this.hasData,
    required this.count,
  });

  final InterestCategory category;

  /// 지금 이 카테고리로 보여 줄 콘텐츠가 있는지.
  final bool hasData;

  /// 활성 콘텐츠 수.
  final int count;

  /// 응답 목록에서 카테고리별 표를 만든다.
  ///
  /// 앱이 모르는 카테고리는 버린다.
  static Map<InterestCategory, CategoryMeta> parseList(List<Object?> json) {
    final result = <InterestCategory, CategoryMeta>{};
    for (final raw in json) {
      if (raw is! Map) continue;
      final map = raw.cast<String, Object?>();
      final category = InterestCategory.fromName(map['category'] as String?);
      if (category == null) continue;
      result[category] = CategoryMeta(
        category: category,
        hasData: map['hasData'] as bool? ?? false,
        count: (map['count'] as num?)?.toInt() ?? 0,
      );
    }
    return Map.unmodifiable(result);
  }
}
