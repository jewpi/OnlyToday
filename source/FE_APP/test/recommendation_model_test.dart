import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/recommendation.dart';
import 'package:oneulman_app/models/recommendation_feed.dart';

/// 서버 응답을 앱 모델로 옮기는 규칙을 검증한다.
void main() {
  final today = DateTime(2026, 9, 9);

  Recommendation build({
    required RecommendationSection section,
    DateTime? startDate,
    DateTime? endDate,
    String? badge,
  }) => Recommendation(
    id: 'x',
    title: 't',
    category: InterestCategory.performance,
    place: 'p',
    section: section,
    reason: 'r',
    todayScore: 80,
    startDate: startDate,
    endDate: endDate,
    badge: badge,
  );

  group('기간 라벨', () {
    test("'오늘부터' 섹션은 종료일이 가까워도 시작을 알려준다", () {
      // 같은 항목이라도 어느 섹션에 놓였는지에 따라 알고 싶은 날짜가 다르다.
      final item = build(
        section: RecommendationSection.fromToday,
        startDate: today,
        endDate: today.add(const Duration(days: 4)),
      );
      expect(item.periodLabel(today), '오늘 시작');
    });

    test("'오늘만' 섹션은 종료를 알려준다", () {
      final item = build(
        section: RecommendationSection.onlyToday,
        startDate: today.subtract(const Duration(days: 20)),
        endDate: today,
      );
      expect(item.periodLabel(today), '오늘 종료');
    });

    test('서버가 배지를 직접 주면 그대로 쓴다', () {
      final item = build(
        section: RecommendationSection.maybeToday,
        startDate: today,
        badge: '오늘 밤 관측',
      );
      expect(item.periodLabel(today), '오늘 밤 관측');
    });

    test('날짜가 하나도 없으면 상시로 둔다', () {
      final item = build(section: RecommendationSection.onlyToday);
      expect(item.periodLabel(today), '상시');
    });
  });

  group('응답 파싱', () {
    test('null 이 오는 네 필드를 그대로 받아낸다', () {
      // 천문현상은 startDate 를 뺀 나머지가 모두 null 로 온다.
      final item = Recommendation.fromJson({
        'id': 'astro:1',
        'title': '달과 목성의 근접',
        'category': 'astronomy',
        'place': '전국',
        'distanceKm': 0.0,
        'section': 'maybeToday',
        'reason': '오늘 밤 관측 예정이에요',
        'todayScore': 74,
        'startDate': '2026-09-09',
        'endDate': null,
        'badge': null,
        'sourceUrl': null,
        'isHighlighted': true,
      });

      expect(item.endDate, isNull);
      expect(item.sourceUrl, isNull);
      expect(item.badge, isNull);
      // 서버가 0.0 을 보내도 천문현상에는 거리를 붙이지 않는다.
      expect(item.hasDistance, isFalse);
      expect(item.placeLabel, '전국');
    });

    test('모르는 카테고리가 섞여 있어도 나머지 항목은 살아남는다', () {
      // 서버에 카테고리가 하나 추가돼도 화면 전체가 비면 안 된다.
      final feed = RecommendationFeed.fromJson({
        'baseDate': '2026-09-09',
        'sections': {
          'onlyToday': [
            {
              'id': 'a',
              'title': '알 수 없는 것',
              'category': 'workshop',
              'place': 'p',
              'distanceKm': 1.0,
              'section': 'onlyToday',
              'reason': 'r',
              'todayScore': 50,
            },
            {
              'id': 'b',
              'title': '전시 하나',
              'category': 'exhibition',
              'place': 'p',
              'distanceKm': 1.0,
              'section': 'onlyToday',
              'reason': 'r',
              'todayScore': 50,
            },
          ],
        },
        'notes': ['안내 문구'],
      });

      final items = feed.section(RecommendationSection.onlyToday);
      expect(items.map((e) => e.id), ['b']);
      expect(feed.notes, ['안내 문구']);
      // 응답에 없는 섹션도 빈 목록으로 채워 둔다.
      expect(feed.section(RecommendationSection.maybeToday), isEmpty);
    });

    test('baseDate 가 깨져 있어도 목록은 살린다', () {
      final feed = RecommendationFeed.fromJson({
        'baseDate': '알 수 없음',
        'sections': <String, Object?>{},
      });
      expect(feed.baseDate, isNotNull);
      expect(feed.isEmpty, isTrue);
    });
  });
}
