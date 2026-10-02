import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/recommendation.dart';
import '../models/recommendation_feed.dart';
import 'api_client.dart';
import 'user_identity_store.dart';

class _InteractionContext {
  const _InteractionContext({
    required this.requestId,
    required this.section,
    required this.position,
    required this.item,
  });

  final String requestId;
  final RecommendationSection section;
  final int position;
  final Recommendation item;
}

/// 실제 노출과 후속 행동을 로컬에 먼저 보관한 뒤 서버로 전송한다.
class ReliableInteractionService {
  ReliableInteractionService._();

  static final ReliableInteractionService instance =
      ReliableInteractionService._();
  static const pendingStorageKey = 'pending_recommendation_interactions_v1';
  static const _maxPending = 500;
  static const _batchSize = 100;
  static const _retryDelay = Duration(seconds: 30);
  static const _flushDelay = Duration(milliseconds: 350);

  final Map<String, _InteractionContext> _contexts = {};
  final Set<String> _recordedImpressions = {};
  final List<Map<String, Object?>> _pending = [];
  final Random _random = Random.secure();

  Future<void> _serial = Future<void>.value();
  Timer? _flushTimer;
  bool _pendingLoaded = false;

  /// 새 추천 응답의 문맥만 준비한다. 목록을 받았다는 이유로 노출하지 않는다.
  void prepareFeed(RecommendationFeed feed) {
    _contexts.clear();
    _recordedImpressions.clear();
    for (final section in RecommendationSection.values) {
      final items = feed.section(section);
      for (var position = 0; position < items.length; position++) {
        final item = items[position];
        _contexts[item.id] = _InteractionContext(
          requestId: feed.requestId,
          section: section,
          position: position,
          item: item,
        );
      }
    }
    unawaited(flushPending());
  }

  Future<void> recordVisibleImpression(
    String contentId,
    String requestId,
  ) async {
    final context = _contexts[contentId];
    if (context == null || context.requestId != requestId) return;
    final key = '${context.requestId}:$contentId';
    if (!_recordedImpressions.add(key)) return;
    try {
      await _enqueue([_interaction(contentId, 'IMPRESSION', context)]);
    } catch (error) {
      _recordedImpressions.remove(key);
      debugPrint('추천 노출 임시 저장 실패: $error');
    }
  }

  Future<void> recordInteraction(String contentId, String action) async {
    final context = _contexts[contentId];
    final records = <Map<String, Object?>>[];
    String? addedImpressionKey;

    // 빠른 클릭/찜도 실제 노출을 전제로 하므로 노출 이벤트를 먼저 보장한다.
    if (context != null) {
      final impressionKey = '${context.requestId}:$contentId';
      if (_recordedImpressions.add(impressionKey)) {
        addedImpressionKey = impressionKey;
        records.add(_interaction(contentId, 'IMPRESSION', context));
      }
    }
    records.add(_interaction(contentId, action, context));
    try {
      await _enqueue(records);
    } catch (error) {
      if (addedImpressionKey != null) {
        _recordedImpressions.remove(addedImpressionKey);
      }
      debugPrint('추천 행동 임시 저장 실패: $error');
    }
  }

  Map<String, Object?> _interaction(
    String contentId,
    String action,
    _InteractionContext? context,
  ) => {
    'clientEventId': _newEventId(),
    'contentId': contentId,
    'action': action,
    'occurredAt': DateTime.now().toUtc().toIso8601String(),
    if (context != null) ..._contextJson(context),
  };

  String _newEventId() =>
      'evt-${DateTime.now().microsecondsSinceEpoch}-'
      '${_random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0')}';

  Future<void> _enqueue(List<Map<String, Object?>> records) async {
    final userId = await UserIdentityStore.instance.userId;
    await _runSerial(() async {
      await _loadPending();
      for (final record in records) {
        _pending.add({...record, 'userId': userId});
      }
      if (_pending.length > _maxPending) {
        _pending.removeRange(0, _pending.length - _maxPending);
      }
      await _persistPending();
      _scheduleFlush(_flushDelay);
    });
  }

  Future<void> flushPending() async {
    try {
      await _runSerial(_flushPending);
    } catch (error) {
      debugPrint('보관된 추천 행동 확인 실패: $error');
    }
  }

  Future<void> _flushPending() async {
    await _loadPending();
    _flushTimer?.cancel();
    _flushTimer = null;
    while (_pending.isNotEmpty) {
      final count = min(_batchSize, _pending.length);
      final batch = [
        for (var index = 0; index < count; index++)
          Map<String, Object?>.from(_pending[index]),
      ];
      try {
        await ApiClient.instance.postInteractions(batch);
      } catch (error) {
        debugPrint('추천 행동 전송 실패, 재시도 예정: $error');
        _scheduleFlush(_retryDelay);
        return;
      }
      _pending.removeRange(0, count);
      await _persistPending();
    }
  }

  void _scheduleFlush(Duration delay) {
    _flushTimer?.cancel();
    _flushTimer = Timer(delay, () => unawaited(flushPending()));
  }

  Future<void> _loadPending() async {
    if (_pendingLoaded) return;
    _pendingLoaded = true;
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(pendingStorageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final value in decoded) {
        if (value is Map) _pending.add(value.cast<String, Object?>());
      }
    } on FormatException {
      await preferences.remove(pendingStorageKey);
    } on TypeError {
      await preferences.remove(pendingStorageKey);
    }
  }

  Future<void> _persistPending() async {
    final preferences = await SharedPreferences.getInstance();
    if (_pending.isEmpty) {
      await preferences.remove(pendingStorageKey);
      return;
    }
    await preferences.setString(pendingStorageKey, jsonEncode(_pending));
  }

  Future<T> _runSerial<T>(Future<T> Function() operation) {
    final completer = Completer<T>();
    _serial = _serial.then((_) async {
      try {
        completer.complete(await operation());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  static Map<String, Object?> _contextJson(_InteractionContext context) {
    final item = context.item;
    return {
      'requestId': context.requestId,
      'section': context.section.name,
      'position': context.position,
      'ruleScore': item.ruleScore,
      'contentSimilarity': item.contentSimilarity,
      'behaviorPreference': item.behaviorPreference,
      'explicitInterestMatch': item.explicitInterestMatch,
      'distanceKm': item.distanceKm,
      'rankerScore': item.rankerScore,
      'mlProbability': item.mlProbability,
      'weatherAdverse': item.weatherAdverse,
      'weatherPenalty': item.weatherPenalty,
    };
  }

  @visibleForTesting
  void resetForTest() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _contexts.clear();
    _recordedImpressions.clear();
    _pending.clear();
    _pendingLoaded = false;
    _serial = Future<void>.value();
  }
}
