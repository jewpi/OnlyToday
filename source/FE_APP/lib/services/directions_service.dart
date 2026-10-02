import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:kakao_map_sdk/kakao_map_sdk.dart' show LatLng;

import '../core/config/map_config.dart';

/// 어떤 경로를 고를지.
///
/// 카카오모빌리티가 `priority` 로 받는 값이다. 같은 구간이라도 결과가 다르다.
/// 서울시청 → 판교 기준으로 [shortest] 는 [recommend] 보다 343m 짧고
/// 266초 느렸다.
enum RoutePriority {
  /// 카카오가 권하는 경로. 거리와 시간을 섞어 고른다.
  recommend('RECOMMEND'),

  /// 가장 빠른 경로.
  fastest('TIME'),

  /// 가장 짧은 경로.
  shortest('DISTANCE');

  const RoutePriority(this.value);

  final String value;
}

/// 사용자에게 그대로 보여 줄 수 있는 길찾기 실패.
class DirectionsException implements Exception {
  const DirectionsException(this.message);

  final String message;

  @override
  String toString() => 'DirectionsException($message)';
}

/// 길찾기 결과 한 건.
class RouteResult {
  const RouteResult({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.tollFare,
  });

  /// 지도에 그릴 경로 좌표. 출발지에서 목적지 순서다.
  final List<LatLng> points;

  final int distanceMeters;
  final int durationSeconds;

  /// 통행료(원). 무료면 0.
  final int tollFare;

  /// '12.4km' 처럼 읽히는 거리.
  String get distanceLabel {
    if (distanceMeters < 1000) return '${distanceMeters}m';
    final km = distanceMeters / 1000;
    // 10km 를 넘으면 소수점이 의미 없다.
    return km >= 10 ? '${km.round()}km' : '${km.toStringAsFixed(1)}km';
  }

  /// '1시간 25분' 처럼 읽히는 소요 시간.
  String get durationLabel {
    final minutes = (durationSeconds / 60).round();
    if (minutes < 60) return '$minutes분';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours시간' : '$hours시간 $rest분';
  }
}

/// 카카오모빌리티 자동차 길찾기.
///
/// 문서: https://developers.kakaomobility.com/docs/navi-api/directions/
///
/// 도보·자전거도 같은 호스트에 있지만 제휴 파트너 전용이라 계약 없이는
/// 403 이 돌아온다. 그래서 이 서비스가 다루는 것은 자동차뿐이고, 화면도
/// '차로' 라고 밝혀 준다.
class DirectionsService {
  DirectionsService({http.Client? httpClient, this.config})
    : _http = httpClient ?? http.Client();

  /// 앱 전역에서 쓰는 인스턴스. 테스트에서 가짜 클라이언트로 바꿔 끼운다.
  static DirectionsService instance = DirectionsService();

  static const Duration timeout = Duration(seconds: 12);

  static const String _host = 'apis-navi.kakaomobility.com';
  static const String _path = '/v1/directions';

  final http.Client _http;

  /// 이 서비스만 다른 설정을 쓰게 할 때 넣는다. 테스트용 구멍이다.
  ///
  /// 비워 두면 호출할 때마다 [MapConfig.current] 를 본다. 생성 시점에 붙들지
  /// 않으므로, 테스트가 전역 설정을 갈아 끼우면 그대로 따라간다.
  final MapConfig? config;

  MapConfig get _settings => config ?? MapConfig.current;

  /// [origin] 에서 [destination] 까지의 자동차 경로.
  ///
  /// 경로를 찾지 못하면 [DirectionsException] 을 던진다. 출발지와 목적지가
  /// 너무 가깝거나 섬처럼 도로로 이어지지 않는 곳이면 흔히 일어난다.
  Future<RouteResult> findRoute({
    required LatLng origin,
    required LatLng destination,
    RoutePriority priority = RoutePriority.shortest,
  }) async {
    final key = _settings.restApiKey;
    if (key.isEmpty) {
      throw const DirectionsException('길찾기 키가 설정되지 않은 빌드예요');
    }

    // 카카오는 경도(x)를 먼저 받는다. 위도부터 넘기면 좌표가 바다로 간다.
    final uri = Uri.https(_host, _path, {
      'origin': '${origin.longitude},${origin.latitude}',
      'destination': '${destination.longitude},${destination.latitude}',
      'priority': priority.value,
      // 응답을 키우기만 하는 값이라 끈다. 우리는 선 하나만 그린다.
      'road_details': 'false',
      'alternatives': 'false',
    });

    final http.Response response;
    try {
      response = await _http
          .get(uri, headers: {'Authorization': 'KakaoAK $key'})
          .timeout(timeout);
    } on TimeoutException {
      throw const DirectionsException('길찾기가 오래 걸려요. 잠시 후 다시 시도해 주세요');
    } on SocketException {
      throw const DirectionsException('네트워크에 연결되지 않았어요');
    } on http.ClientException {
      throw const DirectionsException('길찾기를 불러오지 못했어요');
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      // 키 자체가 막힌 것이라 사용자가 다시 눌러도 달라지지 않는다.
      throw const DirectionsException('길찾기 권한이 없어요. 앱 키 설정을 확인해 주세요');
    }
    if (response.statusCode != 200) {
      throw const DirectionsException('길찾기를 불러오지 못했어요');
    }

    return _parse(response.bodyBytes);
  }

  RouteResult _parse(List<int> bodyBytes) {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bodyBytes));
    } on FormatException {
      throw const DirectionsException('길찾기 응답을 읽지 못했어요');
    }

    if (decoded is! Map<String, Object?>) {
      throw const DirectionsException('길찾기 응답을 읽지 못했어요');
    }

    final routes = decoded['routes'];
    if (routes is! List || routes.isEmpty) {
      throw const DirectionsException('갈 수 있는 길을 찾지 못했어요');
    }

    final route = routes.first;
    if (route is! Map<String, Object?>) {
      throw const DirectionsException('길찾기 응답을 읽지 못했어요');
    }

    // 성공이어도 HTTP 200 으로 내려온다. 실패는 result_code 로만 알 수 있다.
    final resultCode = route['result_code'];
    if (resultCode is int && resultCode != 0) {
      throw DirectionsException(_messageForCode(resultCode));
    }

    final summary = route['summary'];
    final distance = _intAt(summary, 'distance');
    final duration = _intAt(summary, 'duration');
    final tollFare = summary is Map<String, Object?>
        ? _intAt(summary['fare'], 'toll')
        : 0;

    final points = _vertexes(route['sections']);
    if (points.isEmpty) {
      throw const DirectionsException('갈 수 있는 길을 찾지 못했어요');
    }

    return RouteResult(
      points: points,
      distanceMeters: distance,
      durationSeconds: duration,
      tollFare: tollFare,
    );
  }

  /// `sections[].roads[].vertexes` 를 한 줄로 잇는다.
  ///
  /// vertexes 는 `[x1, y1, x2, y2, ...]` 로 납작하게 온다. 좌표 쌍이 아니라
  /// 숫자 배열이므로 둘씩 끊어 읽어야 한다.
  static List<LatLng> _vertexes(Object? sections) {
    if (sections is! List) return const [];

    final points = <LatLng>[];
    for (final section in sections) {
      if (section is! Map<String, Object?>) continue;
      final roads = section['roads'];
      if (roads is! List) continue;

      for (final road in roads) {
        if (road is! Map<String, Object?>) continue;
        final vertexes = road['vertexes'];
        if (vertexes is! List) continue;

        // 홀수 개로 끝나면 마지막 하나는 짝이 없다. 버린다.
        for (var i = 0; i + 1 < vertexes.length; i += 2) {
          final x = vertexes[i];
          final y = vertexes[i + 1];
          if (x is! num || y is! num) continue;
          points.add(LatLng(y.toDouble(), x.toDouble()));
        }
      }
    }
    return points;
  }

  static int _intAt(Object? source, String key) {
    if (source is! Map<String, Object?>) return 0;
    final value = source[key];
    return value is num ? value.round() : 0;
  }

  /// 문서의 result_code 중 사용자가 알아들을 수 있는 것만 따로 적는다.
  static String _messageForCode(int code) => switch (code) {
    101 => '출발지 주변에 도로가 없어요',
    102 => '도착지 주변에 도로가 없어요',
    103 => '출발지와 도착지가 너무 가까워요',
    104 => '출발지와 도착지가 너무 가까워요',
    105 => '출발지가 서비스 지역이 아니에요',
    106 => '도착지가 서비스 지역이 아니에요',
    _ => '갈 수 있는 길을 찾지 못했어요',
  };
}
