import 'interest_category.dart';
import 'recommendation.dart';

/// `GET /api/v1/recommend` 응답 한 벌.
///
/// 세 섹션을 한 번에 받는다. 섹션마다 요청을 나누면 로딩이 세 번 깜빡인다.
class RecommendationFeed {
  const RecommendationFeed({
    required this.baseDate,
    required this.sections,
    this.requestId = '',
    this.notes = const [],
    this.originIsDefault = false,
  });

  /// 서버가 계산한 '오늘'(KST).
  ///
  /// 서버는 UTC 로 도는데 '오늘'은 KST 기준이라, 이 값을 기준으로 D-day 를
  /// 계산해야 기기 시간대와 어긋나지 않는다.
  final DateTime baseDate;

  final Map<RecommendationSection, List<Recommendation>> sections;

  /// 이 추천 응답과 이후 행동을 연결하는 서버 발급 식별자.
  final String requestId;

  /// 사용자에게 보여줄 안내 문구. 예: `오늘 천문현상 없음 — 이번 주 예정으로 대체 표시`
  final List<String> notes;

  /// 위치를 못 보내 서울시청 기준으로 계산됐는지 여부.
  final bool originIsDefault;

  List<Recommendation> section(RecommendationSection section) =>
      sections[section] ?? const [];

  /// 모든 섹션의 항목을 한 줄로 편 것.
  Iterable<Recommendation> get all => sections.values.expand((e) => e);

  bool get isEmpty => sections.values.every((list) => list.isEmpty);

  /// 오늘 종료되는 콘텐츠 수. 홈 상단 문구의 재료다.
  int get endingTodayCount =>
      section(RecommendationSection.onlyToday)
          .where((r) => r.daysLeft(baseDate) == 0)
          .length;

  /// 주어진 카테고리에 속한 항목. Today Score 내림차순.
  List<Recommendation> byCategories(Set<InterestCategory> categories) {
    final items = all.where((r) => categories.contains(r.category)).toList()
      ..sort((a, b) => b.todayScore.compareTo(a.todayScore));
    return items;
  }

  /// 서버 응답에서 만든다.
  ///
  /// 앱이 모르는 카테고리·섹션의 항목은 조용히 버린다.
  /// 서버에 새 카테고리가 생겨도 화면 전체가 실패하지는 않게 한다.
  factory RecommendationFeed.fromJson(Map<String, Object?> json) {
    final rawSections = (json['sections'] as Map?)?.cast<String, Object?>();
    final sections = <RecommendationSection, List<Recommendation>>{};

    for (final section in RecommendationSection.values) {
      final rawItems = rawSections?[section.name] as List<Object?>? ?? const [];
      final items = <Recommendation>[];
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        try {
          items.add(Recommendation.fromJson(raw.cast<String, Object?>()));
        } on FormatException {
          continue;
        } on TypeError {
          continue;
        }
      }
      sections[section] = List.unmodifiable(items);
    }

    final origin = (json['origin'] as Map?)?.cast<String, Object?>();

    return RecommendationFeed(
      requestId:
          (json['requestId'] as String?) ??
          'legacy-${DateTime.now().microsecondsSinceEpoch}',
      // baseDate 가 없거나 깨졌으면 기기 날짜로 버틴다. 화면이 비는 것보다 낫다.
      baseDate:
          DateTime.tryParse(json['baseDate'] as String? ?? '') ??
          DateTime.now(),
      sections: Map.unmodifiable(sections),
      notes: List.unmodifiable([
        for (final note in (json['notes'] as List<Object?>? ?? const []))
          if (note is String) note,
      ]),
      originIsDefault: origin?['isDefault'] as bool? ?? false,
    );
  }
}
