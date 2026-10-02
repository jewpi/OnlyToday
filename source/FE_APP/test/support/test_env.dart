import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:oneulman_app/core/config/auth_config.dart';
import 'package:oneulman_app/core/config/map_config.dart';
import 'package:oneulman_app/core/config/server_config.dart';
import 'package:oneulman_app/models/app_user.dart';
import 'package:oneulman_app/models/user_preferences.dart';
import 'package:oneulman_app/services/auth_service.dart';
import 'package:oneulman_app/services/auth_session_store.dart';
import 'package:oneulman_app/services/auth_store.dart';
import 'package:oneulman_app/screens/home/widgets/update_prompt.dart';
import 'package:oneulman_app/services/api_client.dart';
import 'package:oneulman_app/services/category_meta_store.dart';
import 'package:oneulman_app/services/directions_service.dart';
import 'package:oneulman_app/services/favorite_store.dart';
import 'package:oneulman_app/services/location_service.dart';
import 'package:oneulman_app/services/main_shell_controller.dart';
import 'package:oneulman_app/services/map_route_requests.dart';
import 'package:oneulman_app/services/preferences_store.dart';
import 'package:oneulman_app/services/profile_store.dart';
import 'package:oneulman_app/services/recommendation_store.dart';
import 'package:oneulman_app/services/reliable_interaction_service.dart';
import 'package:oneulman_app/services/speech_input.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// 테스트에서 서버 대신 쓰는 응답.
///
/// 실제 서버에서 받아 본 응답의 모양을 그대로 옮겼다.
/// 특히 천문현상 항목은 `endDate`·`sourceUrl` 이 null 이고 거리가 `0.0` 인,
/// 파싱이 깨지기 가장 쉬운 형태를 일부러 담았다.
abstract final class FakeApi {
  /// 오늘 날짜. 기간 라벨이 '오늘 종료'로 나오도록 응답을 여기에 맞춘다.
  static final DateTime today = DateTime.now();

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static Map<String, Object?> feed({
    List<String> notes = const [],
    bool withCoordinates = true,
  }) {
    final json = <String, Object?>{
      'requestId': 'test-request-1',
      'baseDate': _date(today),
      'generatedAt': '${_date(today)}T09:00:00+09:00',
      'origin': {'lat': 37.5665, 'lng': 126.978, 'isDefault': false},
      'sections': {
        'onlyToday': [
          {
            'id': 'kopis:PF299116',
            'title': '제20회 한국 교수 콰이어 정기 연주회',
            'category': 'performance',
            'place': '연세대학교 백주년기념관',
            'distanceKm': 1.4,
            'section': 'onlyToday',
            'reason': '오늘 하루만 열려요',
            'todayScore': 92,
            'startDate': _date(today),
            'endDate': _date(today),
            'badge': null,
            'isHighlighted': true,
            'sourceUrl': 'https://www.kopis.or.kr/example',
            'lat': 37.5665,
            'lng': 126.9780,
            'imageUrl': 'https://www.kopis.or.kr/upload/pfmPoster/PF_TEST.png',
          },
          {
            'id': 'seoul:EX-1',
            'title': '빛의 시간 기획전',
            'category': 'exhibition',
            'place': '서울시립미술관',
            'distanceKm': 3.2,
            'section': 'onlyToday',
            'reason': '전시를 좋아하고 오늘이 마지막 날이에요',
            'todayScore': 84,
            'startDate': _date(today.subtract(const Duration(days: 20))),
            'endDate': _date(today),
            'badge': null,
            'isHighlighted': false,
            'sourceUrl': null,
            'lat': 37.5530,
            'lng': 126.9780,
            'imageUrl': 'https://example.test/poster/exhibition.jpg',
          },
        ],
        'fromToday': [
          {
            'id': 'fest:LT-9',
            'title': '서울빛초롱축제',
            'category': 'festival',
            'place': '청계천 청계광장',
            'distanceKm': 2.1,
            'section': 'fromToday',
            'reason': '오늘 개막! 첫날 저녁 점등식을 볼 수 있어요',
            'todayScore': 90,
            'startDate': _date(today),
            'endDate': _date(today.add(const Duration(days: 14))),
            'badge': null,
            'isHighlighted': true,
            'sourceUrl': 'https://example.test/festival',
            'lat': 37.5800,
            'lng': 126.9780,
            'imageUrl': 'https://example.test/poster/festival.jpg',
          },
        ],
        'maybeToday': [
          // 천문현상: 종료일도 원문 링크도 없고 좌표가 없어 거리가 0.0 이다.
          {
            'id': 'astro:2026-09-09:1',
            'title': '달과 목성의 근접(0.8°)',
            'category': 'astronomy',
            'place': '전국',
            'distanceKm': 0.0,
            'section': 'maybeToday',
            'reason': '천문을(를) 좋아하고 오늘 밤 관측 예정이에요',
            'todayScore': 74,
            'startDate': _date(today),
            'endDate': null,
            'badge': '오늘 밤 관측',
            'isHighlighted': true,
            'sourceUrl': null,
            'lat': null,
            'lng': null,
            'imageUrl': null,
          },
        ],
      },
      'notes': notes,
    };

    // 서버가 lat/lng 를 아직 안 보내는 상태를 흉내낸다.
    if (!withCoordinates) {
      for (final items in (json['sections']! as Map).values) {
        for (final item in items as List) {
          (item as Map).remove('lat');
          item.remove('lng');
        }
      }
    }
    return json;
  }

  /// 카테고리 메타. 실제와 같이 5개는 0건이다.
  static List<Object?> categoryMeta() => [
    {'category': 'exhibition', 'label': '전시', 'hasData': true, 'count': 78},
    {'category': 'performance', 'label': '공연', 'hasData': true, 'count': 2193},
    {'category': 'musical', 'label': '뮤지컬', 'hasData': true, 'count': 483},
    {'category': 'popup', 'label': '팝업', 'hasData': true, 'count': 41},
    {'category': 'festival', 'label': '축제', 'hasData': true, 'count': 274},
    {'category': 'astronomy', 'label': '천문', 'hasData': true, 'count': 13},
    {'category': 'sports', 'label': '스포츠', 'hasData': false, 'count': 0},
    {'category': 'nature', 'label': '자연', 'hasData': false, 'count': 0},
    {'category': 'localEvent', 'label': '지역행사', 'hasData': false, 'count': 0},
  ];
}

/// 가짜 소셜 로그인이 어떻게 굴 것인지.
enum FakeAuthBehavior {
  /// 정상적으로 사용자를 돌려준다.
  success,

  /// 사용자가 로그인 창을 닫았다. 실패가 아니다.
  cancelled,

  /// 제공자 쪽 오류.
  failure,
}

/// 실제 카카오/구글 SDK 자리에 끼우는 가짜.
///
/// 콘솔 키 없이도 로그인 성공·취소·실패 세 갈래를 모두 검증할 수 있다.
class FakeAuthService implements AuthService {
  FakeAuthService({this.behavior = FakeAuthBehavior.success});

  FakeAuthBehavior behavior;

  /// 세션 해제가 실제로 불렸는지 확인하려고 남긴다.
  final List<AuthProvider> signOutCalls = [];

  @override
  Future<SocialCredential?> signIn(AuthProvider provider) async {
    return switch (behavior) {
      FakeAuthBehavior.success => SocialCredential(
        credential: 'test-${provider.name}-credential',
      ),
      FakeAuthBehavior.cancelled => null,
      FakeAuthBehavior.failure => throw const AuthException('로그인에 실패했어요'),
    };
  }

  @override
  Future<void> signOut(AuthProvider provider) async {
    signOutCalls.add(provider);
  }
}

/// 마이크 없이 음성 인식을 흉내 낸다. [say] 로 들은 말을 밀어 넣는다.
class FakeSpeechInput implements SpeechInput {
  FakeSpeechInput({this.available = true});

  /// 인식기를 쓸 수 있는지. `false` 면 권한 거부·미지원 기기.
  bool available;
  bool listening = false;
  int listenCalls = 0;
  void Function(String text, bool isFinal)? _onResult;
  void Function()? _onDone;

  @override
  Future<bool> initialize() async => available;

  @override
  Future<void> listen({
    required void Function(String text, bool isFinal) onResult,
    required void Function() onDone,
  }) async {
    listenCalls += 1;
    listening = true;
    _onResult = onResult;
    _onDone = onDone;
  }

  /// 인식기가 [text] 를 들었다. 마지막 결과면 듣기도 끝난다.
  void say(String text, {bool isFinal = true}) {
    _onResult?.call(text, isFinal);
    if (isFinal) _finish();
  }

  void _finish() {
    listening = false;
    final done = _onDone;
    _onDone = null;
    _onResult = null;
    done?.call();
  }

  @override
  Future<void> stop() async => _finish();

  @override
  Future<void> cancel() async => _finish();
}

/// 직전 [resetAppForTest] 가 끼운 가짜. 테스트에서 동작을 바꾸거나 확인한다.
late FakeAuthService fakeAuth;
late FakeSpeechInput fakeSpeech;

/// `/api/v1/search/intent` 가 돌려줄 해석. null 이면 키 없는 서버처럼
/// '이해하지 못함' 을 돌려준다.
Map<String, Object?>? fakeRemoteIntent;
final List<String> remoteIntentQueries = [];

/// 가짜 서버의 리뷰 저장소. 콘텐츠 id → 작성자 id → 리뷰.
/// 계정으로 요청하면 작성자는 `user-account-1`(테스트 사용자), 아니면 기기 id.
final Map<String, Map<String, Map<String, Object?>>> fakeReviews = {};

/// 리뷰 요청을 실패시킬 때 true.
bool fakeReviewsDown = false;

/// 가짜 서버가 받은 신고. `{targetType, targetId, reason, detail, userId}`.
final List<Map<String, Object?>> fakeReports = [];

/// 가짜 서버에 저장된 표시 이름. 사용자 id → 닉네임.
final Map<String, String> fakeNicknames = {};

/// 가짜 서버의 동행 모집. 모집 id → 글. 참여자는 `members`(사용자 id → 닉네임).
final Map<String, Map<String, Object?>> fakeMeetups = {};

/// 가짜 서버의 방 대화. 모집 id → 메시지 목록.
final Map<String, List<Map<String, Object?>>> fakeMeetupMessages = {};
int _fakeMeetupSeq = 0;

/// 테스트가 다른 사람의 모집 글을 미리 심을 때 쓴다.
String seedFakeMeetup(
  String contentId, {
  required String hostId,
  required String hostNickname,
  required int capacity,
  required String meetAt,
  String note = '',
  Map<String, String> others = const {},
}) {
  final id = 'meet-${++_fakeMeetupSeq}';
  fakeMeetups[id] = {
    'contentId': contentId,
    'hostId': hostId,
    'capacity': capacity,
    'meetAt': meetAt,
    'note': note,
    'endDate': FakeApi._date(FakeApi.today),
    'createdAt': DateTime.now().toUtc().toIso8601String(),
    'members': <String, String>{hostId: hostNickname, ...others},
  };
  return id;
}

Map<String, Object?> _fakeMeetupList(String contentId, String? viewerId) {
  final items = <Map<String, Object?>>[];
  for (final entry in fakeMeetups.entries) {
    final m = entry.value;
    if (m['contentId'] != contentId) continue;
    final members = m['members'] as Map<String, String>;
    items.add({
      'id': entry.key,
      'hostNickname': members[m['hostId']],
      'hostProfileImageUrl': null,
      'capacity': m['capacity'],
      'memberCount': members.length,
      'members': [
        for (final e in members.entries)
          {
            'nickname': e.value,
            'profileImageUrl': null,
            'mine': e.key == viewerId,
          },
      ],
      'meetAt': m['meetAt'],
      'note': m['note'],
      'endDate': m['endDate'],
      'createdAt': m['createdAt'],
      'mine': m['hostId'] == viewerId,
      'joined': viewerId != null && members.containsKey(viewerId),
      'full': members.length >= (m['capacity'] as int),
    });
  }
  return {'items': items.reversed.toList(), 'count': items.length};
}

String _fakeNickname(bool signedIn, String viewerId) =>
    signedIn ? '테스트 사용자' : '익명 ${viewerId.substring(viewerId.length - 4)}';

/// 테스트가 다른 사람 리뷰를 미리 심을 때 쓴다.
void seedFakeReview(
  String contentId, {
  required String userId,
  required String nickname,
  required int rating,
  required String body,
  String? profileImageUrl,
  DateTime? at,
}) {
  final when = (at ?? DateTime.now()).toUtc().toIso8601String();
  fakeReviews.putIfAbsent(contentId, () => {})[userId] = {
    'nickname': nickname,
    'profileImageUrl': profileImageUrl,
    'rating': rating,
    'body': body,
    'createdAt': when,
    'updatedAt': when,
  };
}

Map<String, Object?> _fakeReviewList(String contentId, String? viewerId) {
  final rows = fakeReviews[contentId] ?? const {};
  Map<String, Object?> out(String userId, Map<String, Object?> row) => {
    'id': 'rev-$userId',
    ...row,
    'mine': userId == viewerId,
  };
  final items = [
    for (final entry in rows.entries)
      if (entry.key == viewerId) out(entry.key, entry.value),
    for (final entry in rows.entries)
      if (entry.key != viewerId) out(entry.key, entry.value),
  ];
  final ratings = rows.values.map((r) => r['rating'] as int).toList();
  final mine = viewerId == null || !rows.containsKey(viewerId)
      ? null
      : out(viewerId, rows[viewerId]!);
  return {
    'items': items,
    'count': rows.length,
    'averageRating': ratings.isEmpty
        ? null
        : (ratings.reduce((a, b) => a + b) / ratings.length * 10).round() / 10,
    'mine': mine,
  };
}

String? lastAuthorizationHeader;
Map<String, Object?>? lastFavoriteSyncBody;
final List<Map<String, Object?>> postedInteractions = [];
final Map<String, Map<String, Object?>> fakeServerFavorites = {};

/// 테스트마다 앱 전역 상태를 처음으로 되돌린다.
///
/// 저장소·설정·찜·추천 목록이 전부 싱글턴이라 테스트 사이에 값이 새어 나간다.
/// [stored] 로 저장소에 미리 넣어 둘 값을 준다.
void resetAppForTest({
  Map<String, Object> stored = const {},
  List<String> notes = const [],
  int status = 200,
  Duration delay = Duration.zero,

  /// 콘솔 키가 주입된 빌드인지. `false` 면 소셜 버튼이 사라진다.
  bool authConfigured = true,
  FakeAuthBehavior authBehavior = FakeAuthBehavior.success,

  /// 추천 항목에 좌표를 담을지. `false` 면 지도에 찍을 것이 없어진다.
  bool withCoordinates = true,

  /// 길찾기 REST 키가 주입된 빌드인지. `false` 면 길찾기 버튼이 사라진다.
  bool routeConfigured = true,
}) {
  VisibilityDetectorController.instance.updateInterval = Duration.zero;
  SharedPreferences.setMockInitialValues(stored);
  // 플러그인의 테스트 구현이 이 맵을 직접 수정하므로 변경 가능한 맵을 넘긴다.
  FlutterSecureStorage.setMockInitialValues(<String, String>{});
  AuthSessionStore.instance.resetForTest();
  lastAuthorizationHeader = null;
  lastFavoriteSyncBody = null;
  postedInteractions.clear();
  fakeServerFavorites.clear();
  fakeRemoteIntent = null;
  remoteIntentQueries.clear();
  fakeReviews.clear();
  fakeReviewsDown = false;
  fakeMeetups.clear();
  fakeMeetupMessages.clear();
  fakeReports.clear();
  fakeNicknames.clear();
  ProfileStore.instance.resetForTest();
  _fakeMeetupSeq = 0;
  fakeSpeech = FakeSpeechInput();
  SpeechInput.instance = fakeSpeech;
  PreferencesStore.instance.notifier.value = const UserPreferences();
  FavoriteStore.instance.resetForTest();
  RecommendationStore.instance.reset();
  ReliableInteractionService.instance.resetForTest();
  CategoryMetaStore.instance.reset();
  // 탭 선택과 길찾기 요청도 싱글턴이다. 앞 테스트가 지도 탭에 두고 끝나면
  // 다음 테스트가 지도 탭에서 시작해 버린다.
  MainShellController.instance.resetForTest();
  MapRouteRequests.instance.resetForTest();
  ServerConfig.instance.notifier.value = ServerConfig.defaultBaseUrl;
  resetUpdatePromptForTest();

  AuthConfig.current = authConfigured
      ? const AuthConfig(
          kakaoNativeAppKey: 'test-kakao-key',
          googleWebClientId: 'test.apps.googleusercontent.com',
        )
      : const AuthConfig.empty();

  // 지도 SDK 키는 [AuthConfig] 의 네이티브 앱 키를 그대로 쓴다. 길찾기 키만
  // 따로 둔다. 키가 있으면 지도 화면이 네이티브 뷰를 올리는데, 위젯 테스트의
  // 플랫폼 뷰는 빈 자리만 차지하므로 나머지 화면 검증에는 지장이 없다.
  MapConfig.current = routeConfigured
      ? const MapConfig(restApiKey: 'test-rest-key')
      : const MapConfig.empty();
  // 실기기에서는 main() 이 SDK 초기화에 성공해야 켜지는 값이다. 테스트는
  // 네이티브를 띄우지 않으므로 직접 세워 준다.
  MapConfig.sdkReady = true;
  DirectionsService.instance = DirectionsService(
    httpClient: MockClient((request) async => http.Response('{}', 404)),
  );

  fakeAuth = FakeAuthService(behavior: authBehavior);
  AuthStore.instance
    ..service = fakeAuth
    ..user.value = null
    ..pending.value = null;

  // 실제 구현은 geolocator 를 타는데 위젯 테스트에는 플랫폼 채널이 없다.
  LocationService.instance = const MockLocationService(latency: Duration.zero);

  ApiClient.instance = ApiClient(
    httpClient: _fakeClient(
      notes: notes,
      status: status,
      delay: delay,
      withCoordinates: withCoordinates,
    ),
  );
}

http.Client _fakeClient({
  required List<String> notes,
  required int status,
  required Duration delay,
  required bool withCoordinates,
}) {
  return MockClient((request) async {
    lastAuthorizationHeader = request.headers['authorization'];
    if (status != 200) {
      return _json({'detail': '서버에 문제가 생겼어요'}, status: status);
    }

    final path = request.url.path;
    if (path.endsWith('/api/v1/auth/social')) {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      final provider = body['provider'] as String;
      return _json({
        'accessToken': 'test-account-session-token',
        'tokenType': 'bearer',
        'expiresAt': DateTime.now()
            .add(const Duration(days: 30))
            .toUtc()
            .toIso8601String(),
        'user': {
          'id': 'user-account-1',
          'nickname': '테스트 사용자',
          'profileImageUrl': null,
          'provider': provider,
        },
      });
    }
    if (path.endsWith('/api/v1/auth/logout')) {
      return _json({'loggedOut': true});
    }
    if (path.endsWith('/api/v1/favorites/sync')) {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      lastFavoriteSyncBody = body;
      for (final id in (body['removedIds'] as List? ?? const [])) {
        fakeServerFavorites.remove(id);
      }
      for (final value in (body['items'] as List? ?? const [])) {
        if (value is! Map) continue;
        final item = value.cast<String, Object?>();
        final id = item['id'];
        if (id is String) fakeServerFavorites[id] = item;
      }
      return _json({'items': fakeServerFavorites.values.toList()});
    }
    if (path.endsWith('/api/v1/recommend')) {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      return _json(
        FakeApi.feed(notes: notes, withCoordinates: withCoordinates),
      );
    }
    if (path.endsWith('/api/v1/interactions') ||
        path.endsWith('/api/v1/interactions/batch')) {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      final values = body['interactions'] as List? ?? [body];
      for (final value in values) {
        if (value is Map) {
          postedInteractions.add(value.cast<String, Object?>());
        }
      }
      return _json({
        'accepted': true,
        'acceptedCount': values.length,
      }, status: 202);
    }
    final signedIn = request.headers['authorization'] != null;
    if (path.endsWith('/api/v1/profile')) {
      final body = request.method == 'PUT'
          ? jsonDecode(request.body) as Map<String, Object?>
          : const <String, Object?>{};
      final viewerId = signedIn
          ? 'user-account-1'
          : (body['userId'] as String?) ??
                request.url.queryParameters['userId']!;
      if (request.method == 'PUT') {
        final nick = (body['nickname'] as String).trim();
        if (nick.length < 2 || nick.length > 12) {
          return _json({'detail': '닉네임은 2~12자여야 해요.'}, status: 422);
        }
        if (nick.startsWith('익명')) {
          return _json({'detail': "'익명'으로 시작하는 이름은 쓸 수 없어요."}, status: 422);
        }
        fakeNicknames[viewerId] = nick;
      }
      final custom = fakeNicknames[viewerId];
      return _json({
        'nickname': custom ?? _fakeNickname(signedIn, viewerId),
        'custom': custom != null,
        'anonymous': !signedIn,
      });
    }
    if (path.endsWith('/api/v1/reports')) {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      fakeReports.add(body);
      final same = fakeReports.where(
        (r) =>
            r['targetType'] == body['targetType'] &&
            r['targetId'] == body['targetId'],
      );
      return _json({'reported': true, 'hidden': same.length >= 3}, status: 201);
    }
    final meetupListMatch = RegExp(r'/api/v1/contents/([^/]+)/meetups$')
        .firstMatch(path);
    if (meetupListMatch != null) {
      final contentId = Uri.decodeComponent(meetupListMatch.group(1)!);
      if (request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, Object?>;
        final viewerId = signedIn ? 'user-account-1' : body['userId'] as String;
        if (fakeMeetups.values.any(
          (m) => m['contentId'] == contentId && m['hostId'] == viewerId,
        )) {
          return _json({'detail': '이 콘텐츠에 이미 올린 모집 글이 있어요.'}, status: 422);
        }
        final id = 'meet-${++_fakeMeetupSeq}';
        fakeMeetups[id] = {
          'contentId': contentId,
          'hostId': viewerId,
          'capacity': body['capacity'],
          'meetAt': body['meetAt'],
          'note': body['note'] ?? '',
          'endDate': body['endDate'],
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'members': <String, String>{
            viewerId: _fakeNickname(signedIn, viewerId),
          },
        };
        return _json(_fakeMeetupList(contentId, viewerId), status: 201);
      }
      final viewerId = signedIn
          ? 'user-account-1'
          : request.url.queryParameters['userId'];
      return _json(_fakeMeetupList(contentId, viewerId));
    }
    final meetupJoinMatch = RegExp(r'/api/v1/meetups/([^/]+)/join$')
        .firstMatch(path);
    if (meetupJoinMatch != null) {
      final id = Uri.decodeComponent(meetupJoinMatch.group(1)!);
      final viewerId = signedIn
          ? 'user-account-1'
          : request.url.queryParameters['userId']!;
      final m = fakeMeetups[id];
      if (m == null) return _json({'detail': '모집 글이 없어요'}, status: 404);
      final members = m['members'] as Map<String, String>;
      if (request.method == 'POST') {
        if (!members.containsKey(viewerId)) {
          if (members.length >= (m['capacity'] as int)) {
            return _json({'detail': '이미 인원이 다 찼어요.'}, status: 409);
          }
          members[viewerId] = _fakeNickname(signedIn, viewerId);
        }
      } else if (m['hostId'] == viewerId) {
        fakeMeetups.remove(id);
        fakeMeetupMessages.remove(id);
      } else {
        members.remove(viewerId);
      }
      return _json(_fakeMeetupList(m['contentId'] as String, viewerId));
    }
    final meetupMsgMatch = RegExp(r'/api/v1/meetups/([^/]+)/messages$')
        .firstMatch(path);
    if (meetupMsgMatch != null) {
      final id = Uri.decodeComponent(meetupMsgMatch.group(1)!);
      final m = fakeMeetups[id];
      if (m == null) return _json({'detail': '모집 글이 없어요'}, status: 404);
      final members = m['members'] as Map<String, String>;
      final body = request.method == 'POST'
          ? jsonDecode(request.body) as Map<String, Object?>
          : const <String, Object?>{};
      final viewerId = signedIn
          ? 'user-account-1'
          : (body['userId'] as String?) ??
                request.url.queryParameters['userId']!;
      if (!members.containsKey(viewerId)) {
        return _json({'detail': '참여한 사람만 대화할 수 있어요.'}, status: 403);
      }
      final room = fakeMeetupMessages.putIfAbsent(id, () => []);
      final now = DateTime.now().toUtc().toIso8601String();
      if (request.method == 'POST') {
        final message = {
          'id': 'msg-${room.length + 1}-$id',
          'userId': viewerId,
          'nickname': members[viewerId],
          'body': (body['body'] as String).trim(),
          'createdAt': now,
        };
        room.add(message);
        return _json({...message, 'mine': true}..remove('userId'), status: 201);
      }
      final after = request.url.queryParameters['after'];
      return _json({
        'items': [
          for (final msg in room)
            if (after == null ||
                (msg['createdAt'] as String).compareTo(after) > 0)
              {...msg, 'mine': msg['userId'] == viewerId}..remove('userId'),
        ],
        'serverTime': now,
        'memberCount': members.length,
      });
    }
    final reviewMatch = RegExp(r'/api/v1/contents/([^/]+)/reviews$')
        .firstMatch(path);
    if (reviewMatch != null) {
      if (fakeReviewsDown) {
        return _json({'detail': '리뷰 저장소를 확인할 수 없습니다.'}, status: 503);
      }
      final contentId = Uri.decodeComponent(reviewMatch.group(1)!);
      final signedIn = request.headers['authorization'] != null;
      final body = request.method == 'PUT'
          ? jsonDecode(request.body) as Map<String, Object?>
          : const <String, Object?>{};
      final deviceId =
          (body['userId'] as String?) ?? request.url.queryParameters['userId'];
      final viewerId = signedIn ? 'user-account-1' : deviceId;
      if (request.method == 'PUT') {
        if (viewerId == null) {
          return _json({'detail': '사용자 식별자가 필요합니다.'}, status: 401);
        }
        final rows = fakeReviews.putIfAbsent(contentId, () => {});
        final existing = rows[viewerId];
        final now = DateTime.now().toUtc().toIso8601String();
        rows[viewerId] = {
          'nickname': signedIn
              ? '테스트 사용자'
              : '익명 ${viewerId.substring(viewerId.length - 4)}',
          'profileImageUrl': null,
          'rating': body['rating'],
          'body': body['body'] ?? '',
          'createdAt': existing?['createdAt'] ?? now,
          'updatedAt': now,
        };
      } else if (request.method == 'DELETE') {
        fakeReviews[contentId]?.remove(viewerId);
      }
      return _json(_fakeReviewList(contentId, viewerId));
    }
    if (path.endsWith('/api/v1/search/intent')) {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      remoteIntentQueries.add(body['query'] as String);
      return _json(
        fakeRemoteIntent ??
            {
              'understood': false,
              'category': null,
              'keywords': const <String>[],
              'maxDistanceKm': null,
              'source': 'none',
            },
      );
    }
    if (path.endsWith('/api/v1/meta/categories')) {
      return _json(FakeApi.categoryMeta());
    }
    if (path.endsWith('/apk/latest.json')) {
      return _json({
        'versionCode': 1,
        'versionName': '1.0.0',
        'downloadUrl': 'https://example.test/app.apk',
      });
    }
    return _json({'detail': '없는 경로'}, status: 404);
  });
}

/// 한글이 깨지지 않도록 항상 UTF-8 바이트로 돌려준다.
http.Response _json(Object? body, {int status = 200}) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
