import 'package:flutter/foundation.dart';

import '../models/meetup.dart';
import 'api_client.dart';

/// 한 콘텐츠의 동행 모집 상태. 상세 화면이 열릴 때 만들고 닫힐 때 버린다.
///
/// 쓰기·참여·나가기는 서버가 돌려준 최신 목록으로 통째로 갈아 끼운다.
class MeetupsController extends ChangeNotifier {
  MeetupsController(this.contentId, {required this.endDate});

  final String contentId;

  /// 콘텐츠 종료일. 모집 글은 이 날까지만 보인다.
  final DateTime endDate;

  MeetupList? _list;
  bool _loading = false;
  bool _busy = false;
  String? _error;

  MeetupList? get list => _list;
  bool get loading => _loading;
  bool get busy => _busy;
  String? get error => _error;

  /// 탭 라벨용. 아직 못 받았으면 null.
  int? get count => _list?.count;

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _list = await ApiClient.instance.fetchMeetups(contentId);
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 모집 글을 올린다. 실패하면 이유를 돌려주고, 성공하면 null.
  Future<String?> create({
    required int capacity,
    required String meetAt,
    required String note,
  }) => _mutate(
    () => ApiClient.instance.createMeetup(
      contentId,
      capacity: capacity,
      meetAt: meetAt,
      note: note,
      endDate: endDate,
    ),
  );

  Future<String?> join(String meetupId) =>
      _mutate(() => ApiClient.instance.joinMeetup(meetupId));

  /// 참여를 그만둔다. 내가 올린 글이면 글이 닫힌다.
  Future<String?> leave(String meetupId) =>
      _mutate(() => ApiClient.instance.leaveMeetup(meetupId));

  Future<String?> _mutate(Future<MeetupList> Function() call) async {
    if (_busy) return '잠시만요';
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      _list = await call();
      return null;
    } on ApiException catch (e) {
      _error = e.message;
      return e.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
