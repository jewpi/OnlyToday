import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/meetup.dart';
import 'api_client.dart';

/// 동행 방 대화. 실시간 연결 없이 몇 초마다 새 글만 당겨 온다.
///
/// 처음엔 최근 대화를 통째로 받고, 그 뒤로는 서버가 준 시각 이후의 글만
/// 받아 붙인다. 화면이 닫히면 [dispose] 로 폴링을 멈춘다.
class MeetupChatController extends ChangeNotifier {
  MeetupChatController(this.meetupId, {this.interval = defaultInterval});

  final String meetupId;
  final Duration interval;

  static const Duration defaultInterval = Duration(seconds: 4);

  final List<MeetupMessage> _messages = [];
  final Set<String> _seen = {};
  String? _after;
  int _memberCount = 0;
  bool _loaded = false;
  bool _sending = false;
  String? _error;
  Timer? _timer;
  bool _polling = false;

  List<MeetupMessage> get messages => List.unmodifiable(_messages);
  int get memberCount => _memberCount;
  bool get loaded => _loaded;
  bool get sending => _sending;
  String? get error => _error;

  /// 첫 대화를 받고 폴링을 시작한다.
  Future<void> start() async {
    await poll();
    _timer ??= Timer.periodic(interval, (_) => poll());
  }

  Future<void> poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final page = await ApiClient.instance.fetchMeetupMessages(
        meetupId,
        after: _after,
      );
      _after = page.serverTime;
      _memberCount = page.memberCount;
      var changed = !_loaded;
      for (final message in page.items) {
        if (_seen.add(message.id)) {
          _messages.add(message);
          changed = true;
        }
      }
      _loaded = true;
      if (_error != null) {
        _error = null;
        changed = true;
      }
      if (changed) notifyListeners();
    } on ApiException catch (e) {
      // 한 번 실패해도 다음 폴링에서 다시 시도한다. 첫 로드 실패만 알린다.
      if (!_loaded) {
        _error = e.message;
        notifyListeners();
      }
    } finally {
      _polling = false;
    }
  }

  /// 보낸 글은 서버 응답을 바로 붙여 다음 폴링을 기다리지 않게 한다.
  Future<String?> send(String body) async {
    final text = body.trim();
    if (text.isEmpty || _sending) return null;
    _sending = true;
    notifyListeners();
    try {
      final message = await ApiClient.instance.sendMeetupMessage(
        meetupId,
        text,
      );
      if (_seen.add(message.id)) _messages.add(message);
      return null;
    } on ApiException catch (e) {
      return e.message;
    } finally {
      _sending = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
