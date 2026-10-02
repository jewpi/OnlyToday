import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// API 서버 주소.
///
/// 운영 주소가 기본값이지만, 마이 탭에서 바꿀 수 있게 저장소에 둔다.
/// 로컬에서 서버를 띄워 붙거나 서버를 옮길 때 앱을 다시 배포하지 않아도 된다.
class ServerConfig {
  ServerConfig._();

  static final ServerConfig instance = ServerConfig._();

  /// 배포 빌드에서 별도 값을 주입하지 않았을 때 사용하는 운영 주소.
  static const String productionBaseUrl = 'https://oneulman.duckdns.org';

  /// `--dart-define-from-file`로 개발 서버를 주입할 수 있다.
  ///
  /// Android 에뮬레이터에서 호스트 PC는 `127.0.0.1`이 아니라
  /// `http://10.0.2.2:8000`이다. 값이 비었거나 잘못되면 운영 주소로 돌아간다.
  static final String defaultBaseUrl =
      normalize(const String.fromEnvironment('SERVER_BASE_URL')) ??
      productionBaseUrl;

  static const String _storageKey = 'server_base_url';

  final ValueNotifier<String> notifier = ValueNotifier<String>(defaultBaseUrl);

  String get baseUrl => notifier.value;

  /// 기본값에서 바뀐 상태인지. 마이 탭에서 되돌리기 버튼을 보일지 판단한다.
  bool get isCustom => baseUrl != defaultBaseUrl;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_storageKey);
    if (saved != null && saved.isNotEmpty) notifier.value = saved;
  }

  /// 주소를 바꾼다. 형식이 어긋나면 바꾸지 않고 `false` 를 돌려준다.
  Future<bool> update(String raw) async {
    final normalized = normalize(raw);
    if (normalized == null) return false;
    notifier.value = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, normalized);
    return true;
  }

  Future<void> resetToDefault() => update(defaultBaseUrl);

  /// 사용자가 입력한 주소를 다듬는다.
  ///
  /// 끝의 `/` 를 떼고, 스킴이 없으면 https 를 붙인다.
  /// http/https 가 아니거나 호스트가 없으면 `null`.
  static String? normalize(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return null;
    if (!text.contains('://')) text = 'https://$text';

    final uri = Uri.tryParse(text);
    if (uri == null) return null;
    if (uri.host.isEmpty) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;

    // 쿼리·프래그먼트는 버리고 필요한 조각만 다시 조립한다.
    // Uri.replace 에 빈 문자열을 넘기면 끝에 '?' 가 남는다.
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path.replaceAll(RegExp(r'/+$'), ''),
    ).toString();
  }
}
