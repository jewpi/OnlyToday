import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/config/server_config.dart';
import '../models/app_user.dart';
import '../models/auth_session.dart';
import '../models/category_meta.dart';
import '../models/content_review.dart';
import '../models/interest_category.dart';
import '../models/meetup.dart';
import '../models/recommendation.dart';
import '../models/recommendation_feed.dart';
import 'user_identity_store.dart';
import 'auth_session_store.dart';

/// 사용자에게 그대로 보여 줄 수 있는 API 실패.
///
/// 화면은 이 [message] 를 띄우기만 하면 된다.
/// 스택트레이스나 상태 코드를 사용자에게 보여 주지 않는다.
class ApiException implements Exception {
  const ApiException(this.message, {this.isNetwork = false});

  final String message;

  /// 서버가 아니라 연결 자체가 실패한 경우. 재시도가 의미 있다.
  final bool isNetwork;

  @override
  String toString() => 'ApiException($message)';
}

/// 오늘만 서빙 API 호출.
class ApiClient {
  ApiClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  /// 앱 전역에서 쓰는 인스턴스. 테스트에서 가짜 클라이언트로 바꿔 끼운다.
  static ApiClient instance = ApiClient();

  static const Duration timeout = Duration(seconds: 12);

  final http.Client _http;

  /// 홈 추천 3개 섹션.
  ///
  /// [interests] 는 거르는 조건이 아니라 가점·문구용이다(BE_TO_FE 1절).
  Future<RecommendationFeed> fetchRecommendations({
    double? lat,
    double? lng,
    double? radiusKm,
    Set<InterestCategory> interests = const {},
  }) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _getJson('/api/v1/recommend', {
      'userId': userId,
      if (lat != null) 'lat': '$lat',
      if (lng != null) 'lng': '$lng',
      if (radiusKm != null) 'radiusKm': '$radiusKm',
      if (interests.isNotEmpty)
        'interests': interests.map((c) => c.name).join(','),
    });

    if (json is! Map<String, Object?>) {
      throw const ApiException('서버 응답 형식이 예상과 달라요');
    }
    return RecommendationFeed.fromJson(json);
  }

  /// 사용자 행동 한 건을 개인화 학습 저장소에 전달한다.
  Future<void> postInteraction(Map<String, Object?> interaction) async {
    await _postJson('/api/v1/interactions', interaction);
  }

  /// 한 추천 응답의 노출 행동을 한 번에 전달한다.
  Future<void> postInteractions(List<Map<String, Object?>> interactions) async {
    await _postJson('/api/v1/interactions/batch', {
      'interactions': interactions,
    });
  }

  /// 앱 규칙이 해석하지 못한 검색 문장을 서버(Gemini)가 구조화한다.
  ///
  /// 키가 없는 서버는 `understood: false` 를 돌려준다. 오류가 아니다.
  Future<Map<String, Object?>> parseSearchIntent(String query) async {
    final json = await _postJson('/api/v1/search/intent', {'query': query});
    if (json is! Map<String, Object?>) {
      throw const ApiException('검색 해석 응답 형식이 예상과 달라요');
    }
    return json;
  }

  /// 한 콘텐츠의 리뷰 목록. 내 리뷰가 있으면 맨 앞에 온다.
  Future<ReviewList> fetchReviews(String contentId) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _getJson(_reviewsPath(contentId), {'userId': userId});
    return _parseReviewList(json);
  }

  /// 리뷰를 쓰거나 고친다. 한 사람이 한 콘텐츠에 하나만 남는다.
  Future<ReviewList> submitReview(
    String contentId, {
    required int rating,
    required String body,
  }) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _sendJson('PUT', _reviewsPath(contentId), {
      'userId': userId,
      'rating': rating,
      'body': body,
    });
    return _parseReviewList(json);
  }

  /// 내 리뷰를 지운다. 지운 뒤의 목록을 돌려받는다.
  Future<ReviewList> deleteReview(String contentId) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _sendJson(
      'DELETE',
      _reviewsPath(contentId),
      null,
      query: {'userId': userId},
    );
    return _parseReviewList(json);
  }

  // ── 동행 모집 ──

  Future<MeetupList> fetchMeetups(String contentId) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _getJson(_meetupsPath(contentId), {'userId': userId});
    return _parseMeetupList(json);
  }

  /// 모집 글을 올린다. 올린 사람이 첫 참여자가 된다.
  Future<MeetupList> createMeetup(
    String contentId, {
    required int capacity,
    required String meetAt,
    required String note,
    required DateTime endDate,
  }) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _sendJson('POST', _meetupsPath(contentId), {
      'userId': userId,
      'capacity': capacity,
      'meetAt': meetAt,
      'note': note,
      'endDate': _dateOnly(endDate),
    });
    return _parseMeetupList(json);
  }

  Future<MeetupList> joinMeetup(String meetupId) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _sendJson(
      'POST',
      '/api/v1/meetups/${Uri.encodeComponent(meetupId)}/join',
      null,
      query: {'userId': userId},
    );
    return _parseMeetupList(json);
  }

  Future<MeetupList> leaveMeetup(String meetupId) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _sendJson(
      'DELETE',
      '/api/v1/meetups/${Uri.encodeComponent(meetupId)}/join',
      null,
      query: {'userId': userId},
    );
    return _parseMeetupList(json);
  }

  /// 방 안 대화. [after] 를 주면 그 시각 이후 글만 온다.
  Future<MeetupMessagePage> fetchMeetupMessages(
    String meetupId, {
    String? after,
  }) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _getJson(
      '/api/v1/meetups/${Uri.encodeComponent(meetupId)}/messages',
      {'userId': userId, 'after': ?after},
    );
    if (json is! Map<String, Object?>) {
      throw const ApiException('대화 응답 형식이 예상과 달라요');
    }
    return MeetupMessagePage.fromJson(json);
  }

  Future<MeetupMessage> sendMeetupMessage(String meetupId, String body) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _sendJson(
      'POST',
      '/api/v1/meetups/${Uri.encodeComponent(meetupId)}/messages',
      {'userId': userId, 'body': body},
    );
    final parsed = json is Map<String, Object?>
        ? MeetupMessage.tryParse(json)
        : null;
    if (parsed == null) {
      throw const ApiException('메시지 응답 형식이 예상과 달라요');
    }
    return parsed;
  }

  /// 표시 이름을 바꾼다. 서버가 다듬은 최종 이름을 돌려준다.
  Future<String> updateNickname(String nickname) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _sendJson('PUT', '/api/v1/profile', {
      'userId': userId,
      'nickname': nickname,
    });
    final saved = json is Map ? json['nickname'] : null;
    if (saved is! String || saved.isEmpty) {
      throw const ApiException('프로필 응답 형식이 예상과 달라요');
    }
    return saved;
  }

  /// 리뷰·동행 글·메시지를 신고한다. 신고가 쌓여 숨겨졌으면 true.
  Future<bool> report({
    required String targetType,
    required String targetId,
    required String reason,
    String detail = '',
  }) async {
    final userId = await UserIdentityStore.instance.userId;
    final json = await _sendJson('POST', '/api/v1/reports', {
      'userId': userId,
      'targetType': targetType,
      'targetId': targetId,
      'reason': reason,
      'detail': detail,
    });
    return json is Map && json['hidden'] == true;
  }

  static String _meetupsPath(String contentId) =>
      '/api/v1/contents/${Uri.encodeComponent(contentId)}/meetups';

  static MeetupList _parseMeetupList(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const ApiException('동행 모집 응답 형식이 예상과 달라요');
    }
    return MeetupList.fromJson(json);
  }

  static String _dateOnly(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _reviewsPath(String contentId) =>
      '/api/v1/contents/${Uri.encodeComponent(contentId)}/reviews';

  static ReviewList _parseReviewList(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const ApiException('리뷰 응답 형식이 예상과 달라요');
    }
    return ReviewList.fromJson(json);
  }

  /// 소셜 제공자 토큰을 서버 계정과 오늘만 세션으로 교환한다.
  Future<AuthSession> socialSignIn({
    required AuthProvider provider,
    required String credential,
    required String anonymousUserId,
  }) async {
    final json = await _postJson('/api/v1/auth/social', {
      'provider': provider.name,
      'credential': credential,
      'anonymousUserId': anonymousUserId,
    }, authenticated: false);
    if (json is! Map<String, Object?>) {
      throw const ApiException('로그인 서버 응답 형식이 예상과 달라요');
    }
    final session = AuthSession.tryParse(json);
    if (session == null) {
      throw const ApiException('로그인 서버 응답을 읽을 수 없어요');
    }
    return session;
  }

  Future<void> accountLogout() async {
    if (AuthSessionStore.instance.accessToken == null) return;
    await _postJson('/api/v1/auth/logout', const {});
  }

  /// 로컬 찜과 계정 찜을 병합하고 서버의 최신 목록을 돌려받는다.
  Future<List<Recommendation>> syncFavorites({
    required List<Recommendation> items,
    Set<String> removedIds = const {},
  }) async {
    final json = await _postJson('/api/v1/favorites/sync', {
      'items': [for (final item in items) item.toJson()],
      'removedIds': removedIds.toList(growable: false),
    });
    if (json is! Map<String, Object?> || json['items'] is! List) {
      throw const ApiException('찜 목록 응답 형식이 올바르지 않아요');
    }

    final parsed = <Recommendation>[];
    for (final value in json['items']! as List) {
      if (value is! Map) continue;
      try {
        parsed.add(Recommendation.fromJson(value.cast<String, Object?>()));
      } on FormatException {
        // 깨진 한 항목 때문에 정상적인 나머지 찜까지 잃지 않는다.
      } on TypeError {
        // 서버의 오래된 스냅샷은 건너뛰고 다음 동기화에서 정리한다.
      }
    }
    return parsed;
  }

  /// 카테고리별 데이터 보유 현황.
  Future<Map<InterestCategory, CategoryMeta>> fetchCategoryMeta() async {
    final json = await _getJson('/api/v1/meta/categories', const {});
    if (json is! List<Object?>) {
      throw const ApiException('서버 응답 형식이 예상과 달라요');
    }
    return CategoryMeta.parseList(json);
  }

  /// 배포된 최신 APK 정보. 업데이트 안내에 쓴다.
  Future<Map<String, Object?>> fetchLatestBuild() async {
    final json = await _getJson('/apk/latest.json', const {});
    if (json is! Map<String, Object?>) {
      throw const ApiException('업데이트 정보 형식이 예상과 달라요');
    }
    return json;
  }

  Future<Object?> _getJson(String path, Map<String, String> query) async {
    final base = Uri.parse(ServerConfig.instance.baseUrl);
    final uri = base.replace(
      path: '${base.path}$path',
      queryParameters: query.isEmpty ? null : query,
    );

    final http.Response response;
    try {
      response = await _http
          .get(uri, headers: _headers(authenticated: true))
          .timeout(timeout);
    } on TimeoutException {
      throw const ApiException('서버 응답이 너무 느려요', isNetwork: true);
    } on SocketException {
      throw const ApiException('서버에 연결할 수 없어요', isNetwork: true);
    } on http.ClientException {
      throw const ApiException('서버에 연결할 수 없어요', isNetwork: true);
    }

    if (response.statusCode != 200) {
      throw ApiException(_errorMessage(response));
    }

    try {
      // 한글이 섞여 있으므로 헤더의 charset 추측에 맡기지 않고 UTF-8 로 읽는다.
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ApiException('서버 응답을 읽을 수 없어요');
    }
  }

  Future<Object?> _postJson(
    String path,
    Map<String, Object?> body, {
    bool authenticated = true,
  }) => _sendJson('POST', path, body, authenticated: authenticated);

  /// 본문이 있는 요청(POST·PUT·DELETE). [body] 가 null 이면 본문 없이 보낸다.
  Future<Object?> _sendJson(
    String method,
    String path,
    Map<String, Object?>? body, {
    Map<String, String> query = const {},
    bool authenticated = true,
  }) async {
    final base = Uri.parse(ServerConfig.instance.baseUrl);
    final uri = base.replace(
      path: '${base.path}$path',
      queryParameters: query.isEmpty ? null : query,
    );

    final http.Response response;
    try {
      final request = http.Request(method, uri)
        ..headers.addAll({
          'accept': 'application/json',
          if (body != null) 'content-type': 'application/json',
          ..._headers(authenticated: authenticated),
        });
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _http.send(request).timeout(timeout);
      response = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw const ApiException('서버 응답이 너무 느려요', isNetwork: true);
    } on SocketException {
      throw const ApiException('서버에 연결할 수 없어요', isNetwork: true);
    } on http.ClientException {
      throw const ApiException('서버에 연결할 수 없어요', isNetwork: true);
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(_errorMessage(response));
    }
    if (response.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ApiException('서버 응답을 읽을 수 없어요');
    }
  }

  Map<String, String> _headers({required bool authenticated}) {
    if (!authenticated) return const {};
    final token = AuthSessionStore.instance.accessToken;
    return token == null ? const {} : {'authorization': 'Bearer $token'};
  }

  /// 실패 응답을 사람이 읽을 문장으로 바꾼다.
  ///
  /// 서버는 `{"detail": "..."}` 형태로 이유를 알려 준다.
  static String _errorMessage(http.Response response) {
    final code = response.statusCode;
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map && body['detail'] is String) {
        final detail = body['detail'] as String;
        // FastAPI 기본 404 문구는 사용자에게 뜻이 없다. 아직 배포되지 않은
        // 기능을 부른 경우라 우리말로 바꾼다.
        if (code == 404 && detail == 'Not Found') {
          return '서버에 아직 없는 기능이에요. 앱 또는 서버 업데이트를 확인해주세요';
        }
        return detail;
      }
    } on FormatException {
      // 본문이 JSON 이 아니면 상태 코드로만 안내한다.
    }
    if (code == 429) return '요청이 너무 잦아요. 잠시 후 다시 시도해주세요';
    if (code >= 500) return '서버에 문제가 생겼어요 ($code)';
    return '요청을 처리하지 못했어요 ($code)';
  }
}
