import 'package:flutter/foundation.dart';

import '../models/content_review.dart';
import 'api_client.dart';

/// 한 콘텐츠의 리뷰 상태. 상세 화면이 열릴 때 만들고 닫힐 때 버린다.
///
/// 탭 라벨의 개수와 리뷰 탭 본문이 같은 데이터를 본다. 쓰기·지우기는 서버가
/// 돌려준 최신 목록으로 통째로 갈아 끼우므로 로컬 계산이 어긋날 일이 없다.
class ReviewsController extends ChangeNotifier {
  ReviewsController(this.contentId);

  final String contentId;

  ReviewList? _list;
  bool _loading = false;
  bool _saving = false;
  String? _error;

  ReviewList? get list => _list;
  bool get loading => _loading;
  bool get saving => _saving;
  String? get error => _error;

  /// 탭 라벨용. 아직 못 받았으면 null.
  int? get count => _list?.count;

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _list = await ApiClient.instance.fetchReviews(contentId);
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 리뷰를 남기거나 고친다. 성공하면 true.
  Future<bool> save({required int rating, required String body}) => _mutate(
    () =>
        ApiClient.instance.submitReview(contentId, rating: rating, body: body),
  );

  Future<bool> remove() =>
      _mutate(() => ApiClient.instance.deleteReview(contentId));

  Future<bool> _mutate(Future<ReviewList> Function() call) async {
    if (_saving) return false;
    _saving = true;
    _error = null;
    notifyListeners();
    try {
      _list = await call();
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      return false;
    } finally {
      _saving = false;
      notifyListeners();
    }
  }
}
