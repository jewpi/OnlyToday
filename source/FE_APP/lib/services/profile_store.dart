import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'auth_store.dart';

/// 사용자가 직접 정한 표시 이름.
///
/// 서버에 저장되고 리뷰·동행 모집·방 대화에 이 이름으로 보인다. 기기에도
/// 같이 두어 앱을 켤 때 바로 보인다. 정하지 않았으면 로그인 닉네임, 그것도
/// 없으면 서버가 정한 '익명 xxxx' 로 보인다.
class ProfileStore {
  ProfileStore._();

  static final ProfileStore instance = ProfileStore._();

  static const String _storageKey = 'custom_nickname';
  static const int minChars = 2;
  static const int maxChars = 12;

  final ValueNotifier<String?> nickname = ValueNotifier<String?>(null);

  /// 화면에 보일 이름. 정한 이름 → 로그인 닉네임 → null(둘러보기).
  String? get displayName =>
      nickname.value ?? AuthStore.instance.value?.nickname;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    nickname.value = prefs.getString(_storageKey);
  }

  /// 서버에 저장하고 성공하면 기기에도 남긴다. 실패는 [ApiException] 으로 올라간다.
  Future<String> save(String raw) async {
    final saved = await ApiClient.instance.updateNickname(raw.trim());
    nickname.value = saved;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, saved);
    return saved;
  }

  /// 로그인·로그아웃 뒤 서버 쪽 식별자가 바뀌었을 때 정한 이름을 다시 올린다.
  Future<void> resyncIfCustom() async {
    final current = nickname.value;
    if (current == null) return;
    try {
      await ApiClient.instance.updateNickname(current);
    } on ApiException catch (e) {
      debugPrint('닉네임 재동기화 실패: ${e.message}');
    }
  }

  void resetForTest() => nickname.value = null;
}
