import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/distance_option.dart';
import '../models/interest_category.dart';
import '../models/user_location.dart';
import '../models/user_preferences.dart';

/// 사용자 개인화 설정을 보관하고 기기에 저장하는 저장소.
///
/// 외부 상태관리 패키지 없이 [ValueNotifier] 로 변경을 알리고,
/// 값이 바뀔 때마다 SharedPreferences 에 기록한다.
/// 추후 서버 동기화를 붙일 때도 이 클래스 내부만 바꾸면 된다.
class PreferencesStore {
  PreferencesStore._();

  static final PreferencesStore instance = PreferencesStore._();

  static const String _storageKey = 'user_preferences';

  final ValueNotifier<UserPreferences> notifier = ValueNotifier(
    const UserPreferences(),
  );

  /// 저장 작업을 한 줄로 세우는 체인.
  ///
  /// 병렬로 내보내면 먼저 시작한 쓰기가 나중에 끝나면서
  /// 최신 설정을 옛 값으로 덮어쓸 수 있어 반드시 순서를 지킨다.
  Future<void> _pendingWrite = Future<void>.value();

  /// 진행 중인 저장이 끝날 때까지 기다린다.
  ///
  /// 설정 변경은 화면을 막지 않으려고 저장을 기다리지 않으므로,
  /// 저장 완료가 보장되어야 하는 곳(테스트 등)에서 이 값을 await 한다.
  Future<void> get pendingWrite => _pendingWrite;

  UserPreferences get value => notifier.value;

  /// 저장된 설정을 읽어온다. 앱 시작 시 스플래시에서 한 번 호출한다.
  ///
  /// 저장된 값이 없거나 형식이 깨졌으면 기본값을 유지한다.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null) return;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        notifier.value = UserPreferences.fromJson(decoded);
      }
    } on FormatException catch (error) {
      debugPrint('저장된 설정을 읽지 못해 기본값을 사용합니다: $error');
    }
  }

  void setInterests(Set<InterestCategory> interests) {
    _update(value.copyWith(interests: Set.unmodifiable(interests)));
  }

  void setDistance(DistanceOption distance) {
    _update(value.copyWith(distance: distance));
  }

  void setLocation(UserLocation location) {
    _update(value.copyWith(location: location));
  }

  /// 로그아웃 등으로 설정을 초기화하고 저장된 값도 지운다.
  Future<void> reset() {
    notifier.value = const UserPreferences();
    return _enqueue(_removeStored);
  }

  void _update(UserPreferences next) {
    notifier.value = next;
    // 저장 실패가 화면 전환을 막지 않도록 기다리지 않는다.
    unawaited(_enqueue(_persist));
  }

  /// [task] 를 앞선 저장 뒤에 이어 붙인다.
  ///
  /// 저장이 실패해도 체인이 끊기지 않도록 오류를 여기서 흡수한다.
  Future<void> _enqueue(Future<void> Function() task) {
    _pendingWrite = _pendingWrite.then((_) => task()).catchError(_onWriteError);
    return _pendingWrite;
  }

  void _onWriteError(Object error) {
    debugPrint('설정을 저장하지 못했습니다: $error');
  }

  /// 호출 시점의 최신 값을 기록한다.
  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(value.toJson()));
  }

  Future<void> _removeStored() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }
}
