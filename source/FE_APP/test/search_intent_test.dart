import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/recommendation_feed.dart';
import 'package:oneulman_app/services/search_intent.dart';

import 'support/test_env.dart';

/// 말한 문장을 카테고리·키워드·거리로 바꾸는 규칙 해석기.
void main() {
  SearchIntent parse(String text) => SearchIntentParser.parse(text);

  group('규칙 해석', () {
    test('주어·시점·바람 표현을 버리고 카테고리만 남긴다', () {
      final intent = parse('나는 오늘 뮤지컬이 보고싶어');
      expect(intent.category, InterestCategory.musical);
      expect(intent.keywords, isEmpty);
      expect(intent.maxDistanceKm, isNull);
      expect(intent.understood, isTrue);
      expect(intent.summary, '뮤지컬');
    });

    test('장소는 키워드, 근처는 5km 로 읽는다', () {
      final intent = parse('청계천 근처 축제 있어?');
      expect(intent.category, InterestCategory.festival);
      expect(intent.keywords, ['청계천']);
      expect(intent.maxDistanceKm, 5);
      expect(intent.summary, "축제 · '청계천' · 5km 이내");
    });

    test('걸어서는 2km, 숫자 km 는 그대로', () {
      expect(parse('걸어서 갈 수 있는 전시').maxDistanceKm, 2);
      expect(parse('걸어서 갈 수 있는 전시').keywords, isEmpty);
      final intent = parse('3km 안에 공연 뭐 있어');
      expect(intent.category, InterestCategory.performance);
      expect(intent.maxDistanceKm, 3);
      expect(intent.keywords, isEmpty);
    });

    test('두 번째 카테고리 말은 제목 검색어로 남는다', () {
      final intent = parse('재즈 콘서트 보고 싶어');
      expect(intent.category, InterestCategory.performance);
      expect(intent.keywords, ['재즈']);
    });

    test('조건이 될 말이 하나도 없으면 이해하지 못한 것이다', () {
      expect(parse('애들이랑 볼 만한 거').understood, isFalse);
      expect(parse('뭐 재밌는 거 없나').understood, isFalse);
      expect(parse('   ').understood, isFalse);
    });

    test('조사는 두 글자 이상 남을 때만 뗀다', () {
      expect(parse('작가와 함께').keywords, ['작가']);
      expect(parse('한강에서 불꽃놀이').keywords, ['한강']);
      expect(parse('한강에서 불꽃놀이').category, InterestCategory.festival);
      // '작가' 의 '가' 는 조사가 아니다.
      expect(parse('작가 사진전').keywords, ['작가']);
      expect(parse('빛초롱').keywords, ['빛초롱']);
      // 동행 표현은 조건이 아니라 버린다.
      expect(parse('아이와 함께 볼 전시').keywords, isEmpty);
    });
  });

  group('조건 적용', () {
    final pool = RecommendationFeed.fromJson(FakeApi.feed()).all.toList();

    test('카테고리로 거르고 Today Score 순으로 준다', () {
      final results = SearchIntentParser.apply(parse('오늘 축제 보고싶어'), pool);
      expect(results.map((r) => r.title), ['서울빛초롱축제']);
    });

    test('카테고리와 키워드와 거리를 함께 만족해야 한다', () {
      expect(
        SearchIntentParser.apply(parse('청계천 근처 축제'), pool).map((r) => r.title),
        ['서울빛초롱축제'],
      );
      expect(SearchIntentParser.apply(parse('청계천 근처 전시'), pool), isEmpty);
      expect(SearchIntentParser.apply(parse('걸어서 갈 전시'), pool), isEmpty);
    });

    test('키워드가 여럿인데 모두 맞는 게 없으면 하나라도 맞는 것으로 넓힌다', () {
      final results = SearchIntentParser.apply(
        const SearchIntent(keywords: ['청계천', '없는말']),
        pool,
      );
      expect(results.map((r) => r.title), ['서울빛초롱축제']);
    });
  });

  group('서버 응답', () {
    test('이해하지 못함은 빈 조건이 된다', () {
      final intent = SearchIntent.fromJson({
        'understood': false,
        'category': 'festival',
        'keywords': ['청계천'],
        'source': 'none',
      });
      expect(intent.understood, isFalse);
      expect(intent.source, 'none');
    });

    test('모르는 카테고리와 빈 키워드는 버린다', () {
      final intent = SearchIntent.fromJson({
        'understood': true,
        'category': 'movie',
        'keywords': ['  ', '재즈'],
        'maxDistanceKm': 5,
        'source': 'gemini',
      });
      expect(intent.category, isNull);
      expect(intent.keywords, ['재즈']);
      expect(intent.maxDistanceKm, 5);
      expect(intent.fromServer, isTrue);
    });
  });
}
