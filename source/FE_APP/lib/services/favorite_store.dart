import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/recommendation.dart';
import 'api_client.dart';
import 'auth_session_store.dart';
import 'reliable_interaction_service.dart';

/// 찜한 콘텐츠를 보관하고 기기에 저장하는 저장소.
///
/// id 만 저장하지 않고 항목 전체를 남긴다.
/// 추천 응답은 매일 바뀌어서 어제 찜한 행사가 오늘 목록에 없을 수 있는데,
/// id 만 있으면 그때 카드를 그릴 수 없다.
class FavoriteStore {
  FavoriteStore._();

  static final FavoriteStore instance = FavoriteStore._();

  /// 항목 전체를 담는 저장 키.
  static const String _storageKey = 'favorite_items';

  /// id 만 담던 이전 버전의 키. 한 번 옮기고 지운다.
  static const String _legacyKey = 'favorite_ids';

  /// 오프라인에서 해제한 찜이 서버 병합 후 되살아나지 않게 하는 삭제 대기 목록.
  static const String _removedStorageKey = 'favorite_removed_ids';

  /// 서버에 아직 반영하지 못한 새 찜. 전체 캐시와 구분해야 다른 기기의 삭제가 되살아나지 않는다.
  static const String _addedStorageKey = 'favorite_added_ids';

  /// 찜한 항목. 찜한 순서를 유지한다.
  final ValueNotifier<List<Recommendation>> items =
      ValueNotifier<List<Recommendation>>(const []);

  /// 찜한 id 집합. 카드가 하트 상태를 볼 때 쓴다.
  final ValueNotifier<Set<String>> favorites = ValueNotifier<Set<String>>(
    const {},
  );

  /// 저장 작업을 한 줄로 세우는 체인.
  ///
  /// 병렬로 내보내면 먼저 시작한 쓰기가 나중에 끝나면서
  /// 최신 값을 옛 값으로 덮어쓸 수 있어 반드시 순서를 지킨다.
  Future<void> _pendingWrite = Future<void>.value();

  final Set<String> _pendingRemovedIds = <String>{};
  final Set<String> _pendingAddedIds = <String>{};
  int _revision = 0;

  /// 진행 중인 저장이 끝날 때까지 기다린다.
  ///
  /// 찜 토글은 화면 반응을 막지 않으려고 저장을 기다리지 않으므로,
  /// 저장 완료가 보장되어야 하는 곳(테스트 등)에서 이 값을 await 한다.
  Future<void> get pendingWrite => _pendingWrite;

  bool isFavorite(String id) => favorites.value.contains(id);

  /// 서버에 아직 반영되지 않은 로컬 변경이 있는지 확인한다.
  bool get hasPendingChanges =>
      _pendingAddedIds.isNotEmpty || _pendingRemovedIds.isNotEmpty;

  /// 저장된 찜 목록을 읽어온다. 앱 시작 시 스플래시에서 한 번 호출한다.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final storedAddedIds = prefs.getStringList(_addedStorageKey);
    _pendingRemovedIds
      ..clear()
      ..addAll(prefs.getStringList(_removedStorageKey) ?? const []);
    _pendingAddedIds
      ..clear()
      ..addAll(storedAddedIds ?? const []);

    final raw = prefs.getStringList(_storageKey);
    if (raw != null) {
      _setItems([for (final line in raw) ?_decode(line)]);
      // 이 버전으로 처음 올라온 기존 로컬 찜은 익명 상태에서 만든 것으로 보고
      // 한 번만 계정에 병합한다. 이후에는 빈 목록도 명시적으로 저장된다.
      if (storedAddedIds == null) {
        _pendingAddedIds.addAll(items.value.map((item) => item.id));
      }
      return;
    }

    // 항목 전체를 저장하기 전 버전에서 올라온 경우.
    // 내용을 복원할 방법이 없어 찜 표시만 살려 두고, 카드는 다시 만나면 채워진다.
    final legacyIds = prefs.getStringList(_legacyKey);
    if (legacyIds != null) {
      favorites.value = Set.unmodifiable(legacyIds);
      items.value = const [];
    }
  }

  /// 찜을 켜고 끈다.
  ///
  /// 켤 때는 항목 전체를 받아 저장해 둔다.
  void toggle(Recommendation item) {
    _revision++;
    final next = [...items.value];
    final removed = next.indexWhere((e) => e.id == item.id);
    if (removed >= 0) {
      next.removeAt(removed);
      _pendingAddedIds.remove(item.id);
      _pendingRemovedIds.add(item.id);
      unawaited(
        ReliableInteractionService.instance.recordInteraction(
          item.id,
          'DISLIKE',
        ),
      );
    } else {
      next.add(item);
      _pendingAddedIds.add(item.id);
      _pendingRemovedIds.remove(item.id);
      unawaited(
        ReliableInteractionService.instance.recordInteraction(item.id, 'LIKE'),
      );
    }
    _setItems(next);
    _enqueue(_persistAndSync);
  }

  /// 항목을 들고 있지 않은 곳(옛 목록에서 올라온 카드 등)에서 찜을 뗄 때.
  void removeById(String id) {
    _revision++;
    final next = items.value.where((e) => e.id != id).toList();
    _setItems(next);
    final ids = {...favorites.value}..remove(id);
    favorites.value = Set.unmodifiable(ids);
    _pendingAddedIds.remove(id);
    _pendingRemovedIds.add(id);
    unawaited(
      ReliableInteractionService.instance.recordInteraction(id, 'DISLIKE'),
    );
    _enqueue(_persistAndSync);
  }

  /// 찜을 모두 지우고 저장된 값도 삭제한다.
  Future<void> clear() {
    _revision++;
    _setItems(const []);
    _pendingAddedIds.clear();
    _pendingRemovedIds.clear();
    return _enqueue(_removeStored);
  }

  /// 익명 상태의 로컬 찜과 로그인 계정의 서버 찜을 합친다.
  ///
  /// 네트워크 오류는 로컬 상태를 유지한 채 큐에서 흡수한다. 다음 앱 시작이나
  /// 다음 찜 변경 때 같은 작업이 재시도된다.
  Future<void> syncWithAccount() {
    if (AuthSessionStore.instance.accessToken == null) {
      return Future<void>.value();
    }
    return _enqueue(_syncWithAccount);
  }

  void _setItems(List<Recommendation> next) {
    items.value = List.unmodifiable(next);
    favorites.value = Set.unmodifiable(next.map((e) => e.id));
  }

  /// [task] 를 앞선 저장 뒤에 이어 붙인다.
  ///
  /// 저장이 실패해도 체인이 끊기지 않도록 오류를 여기서 흡수한다.
  Future<void> _enqueue(Future<void> Function() task) {
    _pendingWrite = _pendingWrite.then((_) => task()).catchError(_onWriteError);
    return _pendingWrite;
  }

  void _onWriteError(Object error) {
    debugPrint('찜 목록을 저장하지 못했습니다: $error');
  }

  /// 호출 시점의 최신 값을 기록한다.
  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_storageKey, [
      for (final item in items.value) jsonEncode(item.toJson()),
    ]);
    await prefs.setStringList(
      _removedStorageKey,
      _pendingRemovedIds.toList(growable: false),
    );
    await prefs.setStringList(
      _addedStorageKey,
      _pendingAddedIds.toList(growable: false),
    );
    await prefs.remove(_legacyKey);
  }

  Future<void> _persistAndSync() async {
    await _persist();
    if (AuthSessionStore.instance.accessToken != null) {
      await _syncWithAccount();
    }
  }

  Future<void> _syncWithAccount() async {
    final requestRevision = _revision;
    final merged = await ApiClient.instance.syncFavorites(
      items: items.value
          .where((item) => _pendingAddedIds.contains(item.id))
          .toList(growable: false),
      removedIds: _pendingRemovedIds,
    );
    // 요청 중 사용자가 다른 찜을 누른 경우, 오래된 서버 응답으로 새 상태를
    // 덮어쓰지 않는다. 뒤에 대기 중인 저장 작업이 최신 변경을 재전송한다.
    if (requestRevision != _revision) return;
    _setItems(merged);
    _pendingAddedIds.clear();
    _pendingRemovedIds.clear();
    await _persist();
  }

  Future<void> _removeStored() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
    await prefs.remove(_legacyKey);
    await prefs.remove(_removedStorageKey);
    await prefs.remove(_addedStorageKey);
  }

  @visibleForTesting
  void resetForTest() {
    items.value = const [];
    favorites.value = const {};
    _pendingAddedIds.clear();
    _pendingRemovedIds.clear();
    _pendingWrite = Future<void>.value();
    _revision = 0;
  }

  /// 저장된 한 줄을 항목으로 되돌린다. 깨진 줄은 버린다.
  static Recommendation? _decode(String line) {
    try {
      final json = jsonDecode(line);
      if (json is! Map) return null;
      return Recommendation.fromJson(json.cast<String, Object?>());
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }
}
