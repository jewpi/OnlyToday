import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kakao_map_sdk/kakao_map_sdk.dart' show LatLng;
import 'package:oneulman_app/core/config/map_config.dart';
import 'package:oneulman_app/services/directions_service.dart';

/// 길찾기(카카오모빌리티 자동차 경로).
///
/// 이 API 는 실패해도 HTTP 200 으로 내려오고, 경로 좌표는 위/경도 쌍이 아니라
/// `[x, y, x, y, ...]` 로 납작하게 온다. 둘 다 잘못 읽으면 조용히 엉뚱한 선을
/// 그리게 되므로 파싱을 직접 확인한다.
void main() {
  const seoul = LatLng(37.5665, 126.9780);
  const yeonsei = LatLng(37.5665, 126.9380);

  /// 응답 하나를 돌려주는 서비스.
  DirectionsService serving(
    Object? body, {
    int status = 200,
    void Function(http.Request request)? onRequest,
  }) => DirectionsService(
    config: const MapConfig(restApiKey: 'test-rest-key'),
    httpClient: MockClient((request) async {
      onRequest?.call(request);
      return http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  );

  Map<String, Object?> okBody({
    List<double> vertexes = const [126.978, 37.5665, 126.938, 37.5665],
    int distance = 12400,
    int duration = 1500,
  }) => {
    'routes': [
      {
        'result_code': 0,
        'result_msg': '길찾기 성공',
        'summary': {
          'distance': distance,
          'duration': duration,
          'fare': {'taxi': 9800, 'toll': 1200},
        },
        'sections': [
          {
            'roads': [
              {'name': '양화로', 'vertexes': vertexes},
            ],
          },
        ],
      },
    ],
  };

  group('경로 파싱', () {
    test('vertexes 를 경도·위도 순으로 읽는다', () async {
      // 카카오는 x(경도)를 먼저 준다. 순서를 뒤집으면 좌표가 바다로 간다.
      final result = await serving(okBody())
          .findRoute(origin: seoul, destination: yeonsei);

      expect(result.points, hasLength(2));
      expect(result.points.first.latitude, closeTo(37.5665, 1e-9));
      expect(result.points.first.longitude, closeTo(126.978, 1e-9));
      expect(result.points.last.longitude, closeTo(126.938, 1e-9));
    });

    test('여러 구간과 도로를 한 줄로 잇는다', () async {
      final result = await serving({
        'routes': [
          {
            'result_code': 0,
            'summary': {'distance': 100, 'duration': 60},
            'sections': [
              {
                'roads': [
                  {
                    'vertexes': [127.0, 37.0, 127.1, 37.1],
                  },
                  {
                    'vertexes': [127.1, 37.1, 127.2, 37.2],
                  },
                ],
              },
              {
                'roads': [
                  {
                    'vertexes': [127.2, 37.2, 127.3, 37.3],
                  },
                ],
              },
            ],
          },
        ],
      }).findRoute(origin: seoul, destination: yeonsei);

      expect(result.points, hasLength(6));
      expect(result.points.last.latitude, closeTo(37.3, 1e-9));
    });

    test('짝이 맞지 않는 마지막 좌표는 버린다', () async {
      final result = await serving(okBody(vertexes: const [127.0, 37.0, 127.1]))
          .findRoute(origin: seoul, destination: yeonsei);

      expect(result.points, hasLength(1));
    });

    test('요약을 사람이 읽는 문구로 바꾼다', () async {
      final result = await serving(okBody(distance: 12400, duration: 5100))
          .findRoute(origin: seoul, destination: yeonsei);

      expect(result.distanceLabel, '12km');
      expect(result.durationLabel, '1시간 25분');
      expect(result.tollFare, 1200);
    });

    test('1km 미만과 1시간 미만은 단위를 바꾼다', () async {
      final result = await serving(okBody(distance: 840, duration: 720))
          .findRoute(origin: seoul, destination: yeonsei);

      expect(result.distanceLabel, '840m');
      expect(result.durationLabel, '12분');
    });
  });

  group('요청', () {
    test('경도,위도 순서와 인증 헤더를 실어 보낸다', () async {
      late http.Request sent;
      await serving(
        okBody(),
        onRequest: (request) => sent = request,
      ).findRoute(origin: seoul, destination: yeonsei);

      expect(sent.url.host, 'apis-navi.kakaomobility.com');
      expect(sent.url.queryParameters['origin'], '126.978,37.5665');
      expect(sent.url.queryParameters['destination'], '126.938,37.5665');
      expect(sent.url.path, '/v1/directions');
      expect(sent.headers['Authorization'], 'KakaoAK test-rest-key');
    });

    test('기본은 최단 거리 경로를 요청한다', () async {
      late http.Request sent;
      await serving(
        okBody(),
        onRequest: (request) => sent = request,
      ).findRoute(origin: seoul, destination: yeonsei);

      // DISTANCE 는 RECOMMEND 보다 짧고 대개 느리다. 화면에서도 '최단'이라고
      // 밝히므로 둘이 어긋나면 안 된다.
      expect(sent.url.queryParameters['priority'], 'DISTANCE');
    });

    test('우선순위를 바꾸면 그대로 실어 보낸다', () async {
      late http.Request sent;
      await serving(okBody(), onRequest: (request) => sent = request).findRoute(
        origin: seoul,
        destination: yeonsei,
        priority: RoutePriority.fastest,
      );

      expect(sent.url.queryParameters['priority'], 'TIME');
    });
  });

  group('실패', () {
    test('키가 없는 빌드면 부르지 않는다', () async {
      final service = DirectionsService(
        config: const MapConfig.empty(),
        httpClient: MockClient((_) async => fail('키가 없으면 호출하면 안 된다')),
      );

      expect(
        () => service.findRoute(origin: seoul, destination: yeonsei),
        throwsA(isA<DirectionsException>()),
      );
    });

    test('200 이어도 result_code 가 0 이 아니면 실패다', () async {
      // 이 API 의 실패는 상태 코드가 아니라 본문으로 온다.
      final service = serving({
        'routes': [
          {'result_code': 104, 'result_msg': '출발지와 도착지가 너무 가까움'},
        ],
      });

      await expectLater(
        service.findRoute(origin: seoul, destination: yeonsei),
        throwsA(
          isA<DirectionsException>().having(
            (e) => e.message,
            'message',
            '출발지와 도착지가 너무 가까워요',
          ),
        ),
      );
    });

    test('키가 막히면 다시 눌러도 소용없다고 알려 준다', () async {
      final service = serving(const <String, Object?>{}, status: 401);

      await expectLater(
        service.findRoute(origin: seoul, destination: yeonsei),
        throwsA(
          isA<DirectionsException>().having(
            (e) => e.message,
            'message',
            contains('앱 키'),
          ),
        ),
      );
    });

    test('경로 좌표가 비면 실패로 본다', () async {
      // summary 만 오고 선이 없으면 지도에 그릴 것이 없다.
      final service = serving({
        'routes': [
          {
            'result_code': 0,
            'summary': {'distance': 10, 'duration': 10},
            'sections': <Object?>[],
          },
        ],
      });

      await expectLater(
        service.findRoute(origin: seoul, destination: yeonsei),
        throwsA(isA<DirectionsException>()),
      );
    });
  });
}
