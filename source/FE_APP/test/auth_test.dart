import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/models/app_user.dart';
import 'package:oneulman_app/models/distance_option.dart';
import 'package:oneulman_app/models/interest_category.dart';
import 'package:oneulman_app/models/recommendation.dart';
import 'package:oneulman_app/models/user_location.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/screens/splash/splash_screen.dart';
import 'package:oneulman_app/services/auth_store.dart';
import 'package:oneulman_app/services/api_client.dart';
import 'package:oneulman_app/services/favorite_store.dart';
import 'package:oneulman_app/widgets/social_login_button.dart';

import 'support/pump_app.dart';
import 'support/test_env.dart';

/// 소셜 로그인 흐름.
///
/// 실제 카카오/구글 SDK 대신 [FakeAuthService] 를 끼워, 콘솔 키 없이도
/// 성공·취소·실패와 '키 없는 빌드'까지 검증한다.
void main() {
  Future<void> pumpToLogin(WidgetTester tester) async {
    await tester.pumpApp();
    await tester.pump(SplashScreen.holdDuration);
    await tester.pumpAndSettle();
  }

  group('로그인 화면', () {
    testWidgets('키가 없는 빌드에서는 소셜 버튼을 그리지 않는다', (tester) async {
      resetAppForTest(authConfigured: false);
      await pumpToLogin(tester);

      expect(find.byType(SocialLoginButton), findsNothing);
      expect(find.text('카카오로 시작하기'), findsNothing);
      expect(find.text('Google로 시작하기'), findsNothing);

      // 둘러보기가 유일한 진입로라면 주 버튼이어야 한다.
      // 흐린 글씨 하나만 남으면 화면이 고장 난 것처럼 보인다.
      expect(find.widgetWithText(FilledButton, '로그인 없이 둘러보기'), findsOneWidget);
    });

    testWidgets('키가 있으면 두 버튼이 모두 나온다', (tester) async {
      resetAppForTest();
      await pumpToLogin(tester);

      expect(find.byType(SocialLoginButton), findsNWidgets(2));
      expect(find.text('로그인 없이 둘러보기'), findsOneWidget);
    });

    testWidgets('둘러보기는 로그인하지 않고 온보딩으로 간다', (tester) async {
      resetAppForTest();
      await pumpToLogin(tester);

      await tester.tap(find.text('로그인 없이 둘러보기'));
      await tester.pumpAndSettle();

      expect(find.text('어떤 경험을 좋아하세요?'), findsOneWidget);
      expect(AuthStore.instance.isSignedIn, isFalse);
    });
  });

  group('로그인 결과', () {
    testWidgets('성공하면 온보딩으로 가고 상태가 남는다', (tester) async {
      resetAppForTest();
      await pumpToLogin(tester);

      await tester.tap(find.text('카카오로 시작하기'));
      await tester.pumpAndSettle();

      expect(find.text('어떤 경험을 좋아하세요?'), findsOneWidget);
      expect(AuthStore.instance.value?.provider, AuthProvider.kakao);
      expect(AuthStore.instance.value?.nickname, '테스트 사용자');
      expect(AuthStore.instance.value?.id, 'user-account-1');
    });

    testWidgets('취소하면 아무 일도 일어나지 않는다', (tester) async {
      // 창을 닫는 건 실패가 아니다. 오류를 띄우면 사용자를 탓하는 꼴이 된다.
      resetAppForTest(authBehavior: FakeAuthBehavior.cancelled);
      await pumpToLogin(tester);

      await tester.tap(find.text('Google로 시작하기'));
      await tester.pumpAndSettle();

      expect(find.text('Google로 시작하기'), findsOneWidget);
      expect(AuthStore.instance.isSignedIn, isFalse);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('실패하면 이유를 알려주고 화면에 머문다', (tester) async {
      resetAppForTest(authBehavior: FakeAuthBehavior.failure);
      await pumpToLogin(tester);

      await tester.tap(find.text('카카오로 시작하기'));
      await tester.pumpAndSettle();

      expect(find.text('로그인에 실패했어요'), findsOneWidget);
      expect(find.text('카카오로 시작하기'), findsOneWidget);
      expect(AuthStore.instance.isSignedIn, isFalse);
    });
  });

  group('로그인 상태 보관', () {
    test('저장했다 읽으면 프로필이 복원된다', () async {
      resetAppForTest();
      final store = AuthStore.instance;

      await store.signIn(AuthProvider.google);
      expect(store.isSignedIn, isTrue);

      // 메모리를 비우고 저장소에서만 복원한다.
      store.user.value = null;
      await store.load();

      expect(store.value?.provider, AuthProvider.google);
      expect(store.value?.nickname, '테스트 사용자');
    });

    test('로그인 뒤 추천 요청에는 서버 세션을 보낸다', () async {
      resetAppForTest();
      await AuthStore.instance.signIn(AuthProvider.google);

      await ApiClient.instance.fetchRecommendations();

      expect(lastAuthorizationHeader, 'Bearer test-account-session-token');
    });

    test('로그인하면 로컬 찜과 다른 기기의 계정 찜을 병합한다', () async {
      resetAppForTest();
      final sections = FakeApi.feed()['sections']! as Map<String, Object?>;
      final localJson = (sections['onlyToday']! as List).first as Map;
      final remoteJson = (sections['fromToday']! as List).first as Map;
      final local = Recommendation.fromJson(localJson.cast<String, Object?>());
      fakeServerFavorites[remoteJson['id']! as String] = remoteJson.cast();
      FavoriteStore.instance.toggle(local);
      await FavoriteStore.instance.pendingWrite;

      await AuthStore.instance.signIn(AuthProvider.google);
      await FavoriteStore.instance.pendingWrite;

      expect(FavoriteStore.instance.favorites.value, {
        local.id,
        remoteJson['id'],
      });
      expect(lastFavoriteSyncBody, isNotNull);
      expect(lastAuthorizationHeader, 'Bearer test-account-session-token');
    });

    test('저장된 값이 깨져 있으면 로그아웃 상태로 시작한다', () async {
      // 로그인 정보가 깨졌다고 앱이 뜨지 않으면 안 된다.
      resetAppForTest(stored: {'auth_user': '{ 깨진 값'});
      await AuthStore.instance.load();
      expect(AuthStore.instance.isSignedIn, isFalse);
    });

    test('로그아웃하면 제공자 세션까지 끊는다', () async {
      resetAppForTest();
      final store = AuthStore.instance;
      await store.signIn(AuthProvider.kakao);

      await store.signOut();

      expect(store.isSignedIn, isFalse);
      // 앱에서만 지우면 다음 로그인에서 계정 선택 없이 그대로 들어온다.
      expect(fakeAuth.signOutCalls, [AuthProvider.kakao]);

      await store.load();
      expect(store.isSignedIn, isFalse);
    });
  });

  group('마이 탭', () {
    /// 온보딩을 마친 상태로 저장해 두면 스플래시가 곧장 홈으로 보낸다.
    Map<String, Object> onboarded() => {
      'user_preferences': jsonEncode(
        const UserPreferences(
          interests: {InterestCategory.exhibition},
          distance: DistanceOption.km20,
          location: UserLocation.current(
            latitude: 37.5665,
            longitude: 126.978,
            resolvedAddress: '서울 마포구 서교동',
          ),
        ).toJson(),
      ),
    };

    testWidgets('로그인 전에는 둘러보기 사용자로 보인다', (tester) async {
      resetAppForTest(stored: onboarded());
      await pumpToLogin(tester);

      await tester.switchTab('마이');

      expect(find.text('둘러보기 사용자'), findsOneWidget);
      expect(find.text('로그인하면 취향과 찜을 안전하게 저장할 수 있어요'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('account-auth-action')),
        300,
      );

      expect(find.text('로그인'), findsOneWidget);
      expect(find.text('로그아웃'), findsNothing);
    });

    testWidgets('마이 화면에서 로그인하면 기존 취향을 유지하고 돌아온다', (tester) async {
      resetAppForTest(stored: onboarded());
      await pumpToLogin(tester);

      await tester.switchTab('마이');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('account-auth-action')),
        300,
      );
      await tester.tap(find.text('로그인'));
      await tester.pumpAndSettle();

      expect(find.text('카카오로 시작하기'), findsOneWidget);
      await tester.tap(find.text('카카오로 시작하기'));
      await tester.pumpAndSettle();

      expect(AuthStore.instance.value?.nickname, '테스트 사용자');
      expect(AuthStore.instance.value?.provider, AuthProvider.kakao);
      expect(find.text('로그아웃'), findsOneWidget);
    });

    testWidgets('로그인하면 닉네임과 제공자가 보인다', (tester) async {
      resetAppForTest(stored: onboarded());
      await AuthStore.instance.signIn(AuthProvider.kakao);
      await pumpToLogin(tester);

      await tester.switchTab('마이');

      expect(find.text('테스트 사용자'), findsOneWidget);
      expect(find.text('카카오로 로그인했어요'), findsOneWidget);
    });
  });
}
