import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

class UserIdentityStore {
  UserIdentityStore._();

  static final UserIdentityStore instance = UserIdentityStore._();
  static const _storageKey = 'anonymous_user_id';

  String? _cached;

  Future<String> get userId async {
    if (_cached case final String value) return value;
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString(_storageKey);
    if (saved != null && saved.isNotEmpty) {
      _cached = saved;
      return saved;
    }
    final generated = _generate();
    await preferences.setString(_storageKey, generated);
    _cached = generated;
    return generated;
  }

  /// 로그아웃 뒤의 비회원 행동을 이전 계정과 분리한다.
  Future<String> rotate() async {
    final generated = _generate();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_storageKey, generated);
    _cached = generated;
    return generated;
  }

  String _generate() {
    final random = Random.secure();
    return 'device-${DateTime.now().microsecondsSinceEpoch}-'
        '${random.nextInt(1 << 32).toRadixString(16)}';
  }
}
