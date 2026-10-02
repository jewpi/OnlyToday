import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/recommendation.dart';
import 'package:oneulman_app/models/recommendation_feed.dart';
import 'package:oneulman_app/widgets/poster_thumbnail.dart';

/// 포스터 이미지 처리.
///
/// 원본 사이트 주소 또는 서버가 캐시한 AI 생성 주소를 받는다.
/// 느리거나 404 가 날 수 있고 이미지가 없을 수도 있어서,
/// '없음'을 정상 상태로 다뤄야 한다.
void main() {
  Recommendation build({String? imageUrl}) => Recommendation(
    id: 'x',
    title: '제목',
    category: InterestCategory.performance,
    place: '장소',
    section: RecommendationSection.onlyToday,
    reason: '이유',
    todayScore: 80,
    imageUrl: imageUrl,
  );

  group('응답 파싱', () {
    test('imageUrl 을 읽는다', () {
      final item = Recommendation.fromJson({
        'id': 'kopis:PF1',
        'title': '공연',
        'category': 'performance',
        'place': '장소',
        'distanceKm': 1.0,
        'section': 'onlyToday',
        'reason': '이유',
        'todayScore': 80,
        'imageUrl': 'https://www.kopis.or.kr/upload/pfmPoster/PF_X.png',
      });
      expect(
        item.imageUrl,
        'https://www.kopis.or.kr/upload/pfmPoster/PF_X.png',
      );
    });

    test('서버가 표시한 AI 생성 이미지 여부를 읽는다', () {
      final item = Recommendation.fromJson({
        'id': 'generated:1',
        'title': '유성우 관측',
        'category': 'astronomy',
        'place': '전국',
        'section': 'maybeToday',
        'reason': '오늘 관측 가능해요',
        'todayScore': 80,
        'imageUrl': 'https://example.test/api/v1/generated-posters/a.jpg',
        'isAiGenerated': true,
      });
      expect(item.isAiGenerated, isTrue);
      expect(item.toJson()['isAiGenerated'], isTrue);
    });

    test('imageUrl 이 null 이어도 파싱이 깨지지 않는다', () {
      // 대학축제·천문현상·일부 팝업은 원본에 이미지가 없다.
      final feed = RecommendationFeed.fromJson({
        'baseDate': '2026-09-11',
        'sections': {
          'maybeToday': [
            {
              'id': 'astro:1',
              'title': '달과 목성의 근접',
              'category': 'astronomy',
              'place': '전국',
              'distanceKm': 0.0,
              'section': 'maybeToday',
              'reason': '오늘 밤 관측 예정이에요',
              'todayScore': 74,
              'imageUrl': null,
            },
          ],
        },
      });
      final item = feed.section(RecommendationSection.maybeToday).single;
      expect(item.imageUrl, isNull);
    });

    test('imageUrl 키가 아예 없어도 견딘다', () {
      // 서버가 필드를 추가하기 전 응답이 캐시돼 올 수 있다.
      final item = Recommendation.fromJson({
        'id': 'x',
        'title': '제목',
        'category': 'festival',
        'place': '장소',
        'distanceKm': 1.0,
        'section': 'fromToday',
        'reason': '이유',
        'todayScore': 50,
      });
      expect(item.imageUrl, isNull);
    });
  });

  group('찜 저장', () {
    test('찜한 항목의 포스터 주소가 그대로 복원된다', () {
      // 찜은 항목 전체를 저장한다. 이미지 주소가 빠지면 찜 탭이 밋밋해진다.
      const url = 'https://example.test/poster.jpg';
      final restored = Recommendation.fromJson(build(imageUrl: url).toJson());
      expect(restored.imageUrl, url);
    });
  });

  group('썸네일', () {
    test('콘텐츠 이름을 먼저 보고 AI 대체 이미지를 선택한다', () {
      expect(
        PosterThumbnail.fallbackAssetFor(
          title: '오늘 밤 유성우 관측',
          category: InterestCategory.performance,
        ),
        'assets/images/ai_fallback_nature.png',
      );
      expect(
        PosterThumbnail.fallbackAssetFor(
          title: '제4회 상봉먹자골목 페스티벌',
          category: InterestCategory.exhibition,
        ),
        'assets/images/ai_fallback_activity.png',
      );
      expect(
        PosterThumbnail.fallbackAssetFor(
          title: '서울 국제 작가 전시 축제',
          category: InterestCategory.festival,
        ),
        'assets/images/ai_fallback_culture.png',
      );
    });

    test('이름에 단서가 없으면 카테고리를 사용한다', () {
      expect(
        PosterThumbnail.fallbackAssetFor(
          title: '새로운 하루',
          category: InterestCategory.astronomy,
        ),
        'assets/images/ai_fallback_nature.png',
      );
    });

    testWidgets('주소가 없으면 AI 생성 대체 포스터를 표시한다', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PosterThumbnail(
              imageUrl: null,
              title: '오늘 밤 유성우',
              category: InterestCategory.astronomy,
              width: 76,
            ),
          ),
        ),
      );

      expect(find.byType(Image), findsOneWidget);
      expect(find.text('AI'), findsOneWidget);
      expect(find.bySemanticsLabel('천문 AI 생성 대체 포스터'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('주소가 있어도 자리 크기는 2:3 으로 고정된다', (tester) async {
      // 포스터가 늦게 오거나 실패해도 카드 배치가 흔들리면 안 된다.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: PosterThumbnail(
                imageUrl: 'https://example.test/poster.jpg',
                title: '정기 공연',
                category: InterestCategory.performance,
                width: 76,
              ),
            ),
          ),
        ),
      );

      final box = tester.getSize(find.byType(PosterThumbnail));
      expect(box.width, 76);
      expect(box.height, closeTo(114, 0.01));
    });
  });
}
