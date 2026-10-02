import 'package:flutter/foundation.dart';

import '../models/interest_category.dart';
import '../models/recommendation_feed.dart';
import '../models/user_preferences.dart';
import 'api_client.dart';
import 'reliable_interaction_service.dart';

/// 추천 요청을 결정하는 값들.
///
/// 이 값이 그대로면 다시 요청하지 않는다. 탭을 옮길 때마다 서버를 부르면
/// 요청 속도 제한(IP당 초 10회)에 걸릴 뿐 아니라 화면도 계속 깜빡인다.
@immutable
class RecommendationQuery {
  const RecommendationQuery({
    this.lat,
    this.lng,
    this.radiusKm,
    this.interests = const {},
  });

  /// 사용자 설정에서 만든다.
  factory RecommendationQuery.from(UserPreferences prefs) {
    final location = prefs.location;
    return RecommendationQuery(
      lat: location?.latitude,
      lng: location?.longitude,
      radiusKm: prefs.distance.km?.toDouble(),
      interests: prefs.interests,
    );
  }

  final double? lat;
  final double? lng;
  final double? radiusKm;
  final Set<InterestCategory> interests;

  /// 관심사 집합의 순서를 없앤 비교용 표현.
  String get _interestsKey =>
      (interests.map((c) => c.name).toList()..sort()).join(',');

  @override
  bool operator ==(Object other) =>
      other is RecommendationQuery &&
      other.lat == lat &&
      other.lng == lng &&
      other.radiusKm == radiusKm &&
      other._interestsKey == _interestsKey;

  @override
  int get hashCode => Object.hash(lat, lng, radiusKm, _interestsKey);
}

/// 추천 화면의 상태.
///
/// 새로고침 중에도 [feed] 를 그대로 들고 있어, 이미 보던 목록이 사라지지 않는다.
@immutable
class FeedState {
  const FeedState({this.feed, this.error, this.loading = false});

  final RecommendationFeed? feed;

  /// 마지막 요청이 실패한 이유. 성공하면 지운다.
  final ApiException? error;

  final bool loading;

  bool get hasData => feed != null;

  /// 보여 줄 게 아무것도 없는 첫 로딩인지.
  bool get isInitialLoading => loading && feed == null;
}

/// 추천 목록을 한 번 받아 앱 전체가 나눠 쓴다.
///
/// 홈·별자리·찜이 같은 응답을 본다. 화면마다 따로 부르지 않는다.
class RecommendationStore {
  RecommendationStore._();

  static final RecommendationStore instance = RecommendationStore._();

  final ValueNotifier<FeedState> notifier = ValueNotifier<FeedState>(
    const FeedState(),
  );

  FeedState get value => notifier.value;

  RecommendationQuery? _loadedQuery;

  /// 응답이 뒤바뀌어 도착해도 마지막 요청만 반영하기 위한 표식.
  int _requestId = 0;

  /// 필요할 때만 부른다. 같은 조건으로 이미 받아 뒀으면 아무 일도 하지 않는다.
  Future<void> load(RecommendationQuery query, {bool force = false}) async {
    if (!force && query == _loadedQuery && value.hasData) return;

    final requestId = ++_requestId;
    notifier.value = FeedState(feed: value.feed, loading: true);

    try {
      final feed = await ApiClient.instance.fetchRecommendations(
        lat: query.lat,
        lng: query.lng,
        radiusKm: query.radiusKm,
        interests: query.interests,
      );
      if (requestId != _requestId) return;
      _loadedQuery = query;
      notifier.value = FeedState(feed: feed);
      ReliableInteractionService.instance.prepareFeed(feed);
    } on ApiException catch (error) {
      if (requestId != _requestId) return;
      // 실패해도 직전 목록은 남긴다. 빈 화면보다 낡은 목록이 낫다.
      notifier.value = FeedState(feed: value.feed, error: error);
    }
  }

  /// 같은 조건으로 다시 받아온다. 당겨서 새로고침에 쓴다.
  Future<void> refresh() async {
    final query = _loadedQuery;
    if (query == null) return;
    await load(query, force: true);
  }

  /// 받아 둔 목록을 버린다.
  ///
  /// 서버 주소가 바뀌면 이전 서버의 응답은 더 이상 맞지 않는다.
  void reset() {
    _loadedQuery = null;
    _requestId++;
    notifier.value = const FeedState();
  }
}
