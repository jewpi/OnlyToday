import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/recommendation.dart';
import 'package:oneulman_app/models/user_location.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/screens/main_shell.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';
import 'package:oneulman_app/services/favorite_store.dart';
import 'package:oneulman_app/services/preferences_store.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 저장 테스트에서 쓰는 최소한의 추천 항목.
Recommendation _sample(String id, String title) => Recommendation(
  id: id,
  title: title,
  category: InterestCategory.festival,
  place: '서울',
  distanceKm: 2.1,
  section: RecommendationSection.onlyToday,
  reason: '테스트',
  todayScore: 80,
);

/// 설정 저장/복원과 스플래시 진입 분기를 검증한다.
void main() {
  /// 저장소를 비우고 메모리 상태도 초기값으로 되돌린다.
  ///
  /// `setMockInitialValues` 는 캐시된 SharedPreferences 인스턴스도 함께 버리므로
  /// 테스트마다 깨끗한 저장소에서 시작한다.
  void resetStores([Map<String, Object> stored = const {}]) {
    resetAppForTest(stored: stored);
  }

  setUp(resetStores);

  group('UserPreferences 직렬화', () {
    test('저장했다 읽으면 값이 그대로 복원된다', () {
      const original = UserPreferences(
        interests: {InterestCategory.exhibition, InterestCategory.astronomy},
        distance: DistanceOption.km20,
        location: UserLocation.current(
          latitude: 37.5563,
          longitude: 126.9236,
          resolvedAddress: '서울 마포구 서교동',
        ),
      );

      final restored = UserPreferences.fromJson(original.toJson());

      expect(restored.interests, original.interests);
      expect(restored.distance, DistanceOption.km20);
      expect(restored.location?.isCurrent, isTrue);
      expect(restored.location?.resolvedAddress, '서울 마포구 서교동');
    });

    test('지역 기준 위치도 복원된다', () {
      final original = UserPreferences(
        interests: const {InterestCategory.festival},
        location: UserLocation.region(Region.busan),
      );

      final restored = UserPreferences.fromJson(original.toJson());

      expect(restored.location?.region, Region.busan);
      expect(restored.location?.detailLabel, '부산 기준');
    });

    test('알 수 없는 항목이 섞여 있어도 나머지 설정은 살아남는다', () {
      final restored = UserPreferences.fromJson({
        'interests': ['exhibition', 'deleted_category', 'popup'],
        'distance': 'km30',
        'location': {'mode': 'unknown_mode'},
      });

      expect(restored.interests, {
        InterestCategory.exhibition,
        InterestCategory.popup,
      });
      expect(restored.distance, DistanceOption.km30);
      expect(restored.location, isNull);
    });

    test('거리 값이 깨져 있으면 기본값 10km 를 쓴다', () {
      final restored = UserPreferences.fromJson({'distance': 'km999'});
      expect(restored.distance, DistanceOption.km10);
    });
  });

  group('저장소', () {
    test('설정을 바꾸면 저장되고 다시 읽어올 수 있다', () async {
      final store = PreferencesStore.instance;
      store.setInterests({InterestCategory.popup});
      store.setDistance(DistanceOption.km5);
      store.setLocation(UserLocation.region(Region.daejeon));
      await store.pendingWrite;

      // 메모리를 비우고 저장소에서만 복원한다.
      store.notifier.value = const UserPreferences();
      await store.load();

      expect(store.value.interests, {InterestCategory.popup});
      expect(store.value.distance, DistanceOption.km5);
      expect(store.value.location?.region, Region.daejeon);
      expect(store.value.isComplete, isTrue);
    });

    test('찜 목록도 저장되고 복원된다', () async {
      final store = FavoriteStore.instance;
      store.toggle(_sample('ot-1', '서울재즈페스티벌'));
      store.toggle(_sample('mt-1', '페르세우스 유성우'));
      await store.pendingWrite;

      store.items.value = const [];
      store.favorites.value = const {};
      await store.load();

      expect(store.favorites.value, {'ot-1', 'mt-1'});
      // id 만이 아니라 카드를 그릴 내용까지 남아 있어야 한다.
      // 어제 찜한 행사가 오늘 추천 목록에서 빠져도 찜 탭은 멀쩡해야 하기 때문이다.
      expect(store.items.value.map((e) => e.title), ['서울재즈페스티벌', '페르세우스 유성우']);
    });

    test('찜한 항목의 세부 내용까지 복원된다', () async {
      final store = FavoriteStore.instance;
      store.toggle(
        Recommendation(
          id: 'astro:1',
          title: '달과 목성의 근접',
          category: InterestCategory.astronomy,
          place: '전국',
          section: RecommendationSection.maybeToday,
          reason: '오늘 밤 관측 예정이에요',
          todayScore: 74,
          badge: '오늘 밤 관측',
          startDate: DateTime(2026, 9, 9),
        ),
      );
      await store.pendingWrite;

      store.items.value = const [];
      await store.load();

      final restored = store.items.value.single;
      expect(restored.category, InterestCategory.astronomy);
      expect(restored.badge, '오늘 밤 관측');
      expect(restored.endDate, isNull);
      // 천문현상은 거리를 표시하지 않는다.
      expect(restored.hasDistance, isFalse);
      expect(restored.placeLabel, '전국');
    });

    test('로그아웃하면 저장된 설정과 찜이 모두 지워진다', () async {
      final prefs = PreferencesStore.instance;
      final favorites = FavoriteStore.instance;
      prefs.setInterests({InterestCategory.exhibition});
      favorites.toggle(_sample('ft-5', 'LCK 서머'));
      await prefs.pendingWrite;
      await favorites.pendingWrite;

      await prefs.reset();
      await favorites.clear();

      // 저장소에 남은 값이 없으므로 다시 읽어도 초기 상태다.
      await prefs.load();
      await favorites.load();

      expect(prefs.value.interests, isEmpty);
      expect(prefs.value.isComplete, isFalse);
      expect(favorites.favorites.value, isEmpty);
    });
  });

  group('스플래시 진입 분기', () {
    testWidgets('온보딩을 마친 사용자는 로그인을 건너뛰고 홈으로 간다', (tester) async {
      const seeded = UserPreferences(
        interests: {InterestCategory.exhibition},
        distance: DistanceOption.km20,
        location: UserLocation.current(resolvedAddress: '서울 마포구 서교동'),
      );
      resetStores({'user_preferences': jsonEncode(seeded.toJson())});

      await tester.pumpApp();
      await tester.pump(SplashScreen.holdDuration);
      await tester.pumpAndSettle();

      expect(find.byType(MainShell), findsOneWidget);
      expect(find.text('카카오로 시작하기'), findsNothing);
      expect(find.text('현재 위치 · 20km 이내'), findsOneWidget);
    });

    testWidgets('온보딩을 마치지 않았으면 로그인 화면이 뜬다', (tester) async {
      await tester.pumpApp();
      await tester.pump(SplashScreen.holdDuration);
      await tester.pumpAndSettle();

      expect(find.text('카카오로 시작하기'), findsOneWidget);
      expect(find.byType(MainShell), findsNothing);
    });

    testWidgets('위치만 있고 관심사가 없으면 온보딩이 끝난 것으로 보지 않는다', (tester) async {
      const partial = UserPreferences(
        location: UserLocation.current(resolvedAddress: '서울 마포구 서교동'),
      );
      resetStores({'user_preferences': jsonEncode(partial.toJson())});

      await tester.pumpApp();
      await tester.pump(SplashScreen.holdDuration);
      await tester.pumpAndSettle();

      expect(find.text('카카오로 시작하기'), findsOneWidget);
    });
  });
}
