import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/auth_session.dart';

/// 서버 세션 토큰을 Android Keystore/iOS Keychain 기반 저장소에 보관한다.
class AuthSessionStore {
  AuthSessionStore._();

  static final AuthSessionStore instance = AuthSessionStore._();
  static const _tokenKey = 'account_access_token';
  static const _expiresAtKey = 'account_access_token_expires_at';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  String? _accessToken;
  bool _loaded = false;

  String? get accessToken => _accessToken;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final token = await _storage.read(key: _tokenKey);
    final rawExpiresAt = await _storage.read(key: _expiresAtKey);
    final expiresAt = DateTime.tryParse(rawExpiresAt ?? '');
    if (token == null ||
        token.isEmpty ||
        expiresAt == null ||
        !expiresAt.isAfter(DateTime.now())) {
      await clear();
      return;
    }
    _accessToken = token;
  }

  Future<void> save(AuthSession session) async {
    _accessToken = session.accessToken;
    _loaded = true;
    await _storage.write(key: _tokenKey, value: session.accessToken);
    await _storage.write(
      key: _expiresAtKey,
      value: session.expiresAt.toUtc().toIso8601String(),
    );
  }

  Future<void> clear() async {
    _accessToken = null;
    _loaded = true;
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _expiresAtKey);
  }

  @visibleForTesting
  void resetForTest() {
    _accessToken = null;
    _loaded = false;
  }
}
