import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_user.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'auth_session_store.dart';
import 'favorite_store.dart';
import 'profile_store.dart';
import 'user_identity_store.dart';

/// 로그인 상태를 보관하고 기기에 저장하는 저장소.
///
/// 프로필은 화면 복원을 위해 일반 저장소에, 서버 세션은 보안 저장소에 둔다.
class AuthStore {
  AuthStore._();

  static final AuthStore instance = AuthStore._();

  static const String _storageKey = 'auth_user';

  /// 실제 제공자와 통신하는 구현.
  ///
  /// 콘솔 키가 나오면 앱 시작 지점에서 실제 구현으로 바꿔 끼운다.
  /// 테스트도 이 자리에 가짜를 넣는다.
  AuthService service = const UnavailableAuthService();

  /// 로그인한 사용자. 로그아웃 상태면 `null`.
  final ValueNotifier<AppUser?> user = ValueNotifier<AppUser?>(null);

  /// 로그인/로그아웃이 진행 중인 제공자. 버튼 상태를 여기에 맞춘다.
  final ValueNotifier<AuthProvider?> pending = ValueNotifier<AuthProvider?>(
    null,
  );

  AppUser? get value => user.value;

  bool get isSignedIn => user.value != null;

  /// 저장된 로그인 상태를 읽어온다. 앱 시작 시 스플래시에서 한 번 호출한다.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    await AuthSessionStore.instance.load();
    final raw = prefs.getString(_storageKey);
    if (raw == null || AuthSessionStore.instance.accessToken == null) {
      user.value = null;
      if (raw != null) await prefs.remove(_storageKey);
      if (AuthSessionStore.instance.accessToken != null) {
        await AuthSessionStore.instance.clear();
      }
      return;
    }

    try {
      final json = jsonDecode(raw);
      final parsed = json is Map ? AppUser.tryParse(json.cast()) : null;
      if (parsed == null) throw const FormatException('invalid user profile');
      user.value = parsed;
    } catch (error) {
      if (error is! FormatException && error is! TypeError) rethrow;
      // 저장된 값이 깨졌으면 로그아웃 상태로 시작한다.
      user.value = null;
      await prefs.remove(_storageKey);
      await AuthSessionStore.instance.clear();
    }
  }

  /// 로그인 창을 띄운다.
  ///
  /// 성공하면 `true`. 사용자가 취소하면 `false` 를 돌려주고 아무것도 바꾸지
  /// 않는다. 그 밖의 실패는 [AuthException] 이 그대로 올라간다.
  Future<bool> signIn(AuthProvider provider) async {
    if (pending.value != null) return false;
    pending.value = provider;
    try {
      final social = await service.signIn(provider);
      if (social == null) return false;
      final anonymousUserId = await UserIdentityStore.instance.userId;
      final session = await ApiClient.instance.socialSignIn(
        provider: provider,
        credential: social.credential,
        anonymousUserId: anonymousUserId,
      );
      await AuthSessionStore.instance.save(session);
      user.value = session.user;
      await _persist();
      // 서버 찜 병합은 백그라운드에서 진행한다. 네트워크 응답을 기다리느라
      // 로그인 화면이 무한 로딩처럼 남아 있으면 안 된다.
      unawaited(FavoriteStore.instance.syncWithAccount());
      // 둘러보기로 정한 닉네임이 있으면 계정에도 붙인다.
      unawaited(ProfileStore.instance.resyncIfCustom());
      return true;
    } on ApiException catch (error) {
      throw AuthException(error.message);
    } finally {
      pending.value = null;
    }
  }

  /// 로그아웃한다.
  ///
  /// 제공자 세션 해제가 실패해도 앱 쪽 상태는 반드시 지운다.
  /// 사용자가 로그아웃을 눌렀는데 로그인 상태로 남아 있으면 안 된다.
  Future<void> signOut() async {
    final current = user.value;
    try {
      await ApiClient.instance.accountLogout();
    } on ApiException catch (error) {
      debugPrint('서버 로그아웃 실패: ${error.message}');
    }
    await AuthSessionStore.instance.clear();
    user.value = null;
    await _persist();

    if (current != null) {
      try {
        await service.signOut(current.provider);
      } on AuthException catch (error) {
        debugPrint('${current.provider.label} 세션을 끊지 못했습니다: ${error.message}');
      }
      // 다음 둘러보기 행동이 방금 로그아웃한 계정에 다시 합쳐지지 않게 분리한다.
      await UserIdentityStore.instance.rotate();
      // 새 기기 식별자에도 정한 이름을 붙여 둔다.
      unawaited(ProfileStore.instance.resyncIfCustom());
    }
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final current = user.value;
    if (current == null) {
      await prefs.remove(_storageKey);
      return;
    }
    await prefs.setString(_storageKey, jsonEncode(current.toJson()));
  }
}
