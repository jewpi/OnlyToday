import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/recommendation_feed.dart';
import 'package:oneulman_app/screens/sky/sky_screen.dart';

import 'support/test_env.dart';

/// 별자리 탭은 밤하늘 화면이므로 천문현상만 싣는다.
void main() {
  test('오늘 밤 볼 만한 것에 자연 콘텐츠는 들어가지 않는다', () {
    final json = FakeApi.feed();
    // 오늘만? 에 낮에 보는 자연 콘텐츠(꽃무릇 같은 고정 큐레이션)를 섞는다.
    (json['sections']! as Map)['maybeToday'] = <Map<String, Object?>>[
      ...((json['sections']! as Map)['maybeToday'] as List)
          .cast<Map<String, Object?>>(),
      <String, Object?>{
        'id': 'pinned:test:flower',
        'title': '길상사 꽃무릇 절정',
        'category': 'nature',
        'place': '길상사',
        'distanceKm': 4.1,
        'section': 'maybeToday',
        'reason': '이번 주가 마지막이에요',
        'todayScore': 96,
        'startDate': null,
        'endDate': null,
        'badge': '이번 주 마지막',
        'isHighlighted': true,
        'sourceUrl': null,
        'lat': 37.6003,
        'lng': 126.9958,
        'imageUrl': null,
      },
    ];

    final feed = RecommendationFeed.fromJson(json);
    expect(
      feed.all.where((r) => r.category == InterestCategory.nature).length,
      1,
      reason: '홈에는 그대로 남아야 한다',
    );

    final sky = feed.byCategories(SkyScreen.skyCategories);
    expect(sky.map((r) => r.category).toSet(), {InterestCategory.astronomy});
    expect(sky.map((r) => r.title), contains('달과 목성의 근접(0.8°)'));
    expect(sky.map((r) => r.title), isNot(contains('길상사 꽃무릇 절정')));
  });
}
