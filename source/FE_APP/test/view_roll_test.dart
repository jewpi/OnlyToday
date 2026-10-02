import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/features/sky_map/astronomy/angle_utils.dart';
import 'package:oneulman_app/features/sky_map/astronomy/projection.dart';
import 'package:oneulman_app/features/sky_map/models/device_orientation.dart';
import 'package:oneulman_app/features/sky_map/models/horizontal_coordinate.dart';

const _size = Size(400, 800);

/// 겨누는 방향의 단위벡터(월드 동/북/천정).
List<double> _forwardFor({
  required double azimuthDegrees,
  required double altitudeDegrees,
}) {
  final altitude = degreesToRadians(altitudeDegrees);
  final azimuth = degreesToRadians(azimuthDegrees);
  return [
    math.cos(altitude) * math.sin(azimuth),
    math.cos(altitude) * math.cos(azimuth),
    math.sin(altitude),
  ];
}

/// 방위·고도를 겨눈 상태에서 화면 위쪽을 [rollDegrees] 만큼 비틀었을 때의
/// 화면 위쪽 방향(월드 동/북/천정). 센서가 보내주는 값을 흉내 낸다.
(double, double, double) _screenUpFor({
  required double azimuthDegrees,
  required double altitudeDegrees,
  required double rollDegrees,
}) {
  final forward = _forwardFor(
    azimuthDegrees: azimuthDegrees,
    altitudeDegrees: altitudeDegrees,
  );

  // baseRight = forward × 천정
  var right = [forward[1], -forward[0], 0.0];
  final rightLength = math.sqrt(right[0] * right[0] + right[1] * right[1]);
  right = [right[0] / rightLength, right[1] / rightLength, 0.0];
  // baseUp = baseRight × forward
  final up = [
    right[1] * forward[2] - right[2] * forward[1],
    right[2] * forward[0] - right[0] * forward[2],
    right[0] * forward[1] - right[1] * forward[0],
  ];

  final roll = degreesToRadians(rollDegrees);
  return (
    up[0] * math.cos(roll) - right[0] * math.sin(roll),
    up[1] * math.cos(roll) - right[1] * math.sin(roll),
    up[2] * math.cos(roll) - right[2] * math.sin(roll),
  );
}

double _rollFor({
  required double azimuthDegrees,
  required double altitudeDegrees,
  required double rollDegrees,
}) {
  final up = _screenUpFor(
    azimuthDegrees: azimuthDegrees,
    altitudeDegrees: altitudeDegrees,
    rollDegrees: rollDegrees,
  );
  return viewRollDegrees(
    azimuthDegrees: azimuthDegrees,
    altitudeDegrees: altitudeDegrees,
    screenUpEast: up.$1,
    screenUpNorth: up.$2,
    screenUpZenith: up.$3,
  );
}

void main() {
  group('시선 축 기준 비틀림', () {
    test('똑바로 세워 들면 0 이다', () {
      expect(
        _rollFor(azimuthDegrees: 0, altitudeDegrees: 0, rollDegrees: 0),
        closeTo(0, 1e-9),
      );
      expect(
        _rollFor(azimuthDegrees: 137, altitudeDegrees: 42, rollDegrees: 0),
        closeTo(0, 1e-9),
      );
    });

    test('넣은 각도를 그대로 되돌려준다', () {
      for (final roll in [-170.0, -90.0, -30.0, 15.0, 90.0, 175.0]) {
        expect(
          _rollFor(azimuthDegrees: 213, altitudeDegrees: 27, rollDegrees: roll),
          closeTo(roll, 1e-6),
          reason: 'roll $roll',
        );
      }
    });

    test('90도를 넘겨도 접히지 않는다', () {
      // getOrientation() 의 roll 은 ±90도로 잘려서 120도가 60도로 되돌아온다.
      // 이 값은 한 바퀴 전체를 구분해야 한다.
      final past = _rollFor(
        azimuthDegrees: 45,
        altitudeDegrees: 10,
        rollDegrees: 120,
      );
      expect(past, closeTo(120, 1e-6));
      expect(past, isNot(closeTo(60, 1)));
    });

    test('하늘을 올려다봐도 튀지 않는다', () {
      // 고도 89도는 오일러 각 기준으로 짐벌락 자세다. 별 지도가 실제로 쓰이는
      // 자세이므로 여기서 값이 흔들리면 화면이 홱홱 돈다.
      for (final altitude in [80.0, 85.0, 89.0, 89.9]) {
        expect(
          _rollFor(
            azimuthDegrees: 300,
            altitudeDegrees: altitude,
            rollDegrees: -47,
          ),
          closeTo(-47, 1e-5),
          reason: 'altitude $altitude',
        );
      }
    });
  });

  group('비틀린 카메라로 그린 하늘', () {
    test('화면 위쪽이 기기의 위쪽과 맞는다', () {
      const azimuth = 120.0;
      const altitude = 30.0;
      const roll = 40.0;

      final up = _screenUpFor(
        azimuthDegrees: azimuth,
        altitudeDegrees: altitude,
        rollDegrees: roll,
      );
      final projection = SkyProjection(
        camera: const DeviceOrientation(
          azimuthDegrees: azimuth,
          altitudeDegrees: altitude,
          rollDegrees: roll,
        ),
        size: _size,
        fieldOfViewDegrees: 60,
      );

      // 화면 위쪽 벡터 자체는 시선 축과 정확히 90도라 화면 밖이다.
      // 시선에서 위쪽으로 10도만 기운 지점을 본다.
      const tilt = 10.0;
      final forward = _forwardFor(
        azimuthDegrees: azimuth,
        altitudeDegrees: altitude,
      );
      final cos = math.cos(degreesToRadians(tilt));
      final sin = math.sin(degreesToRadians(tilt));
      final target = [
        forward[0] * cos + up.$1 * sin,
        forward[1] * cos + up.$2 * sin,
        forward[2] * cos + up.$3 * sin,
      ];

      final point = projection.project(
        HorizontalCoordinate(
          altitudeDegrees: radiansToDegrees(
            math.asin(target[2].clamp(-1.0, 1.0)),
          ),
          azimuthDegrees: normalizeDegrees(
            radiansToDegrees(math.atan2(target[0], target[1])),
          ),
        ),
      );

      expect(point, isNotNull);
      expect(point!.offset.dx, closeTo(_size.width / 2, 0.5));
      expect(point.offset.dy, lessThan(_size.height / 2));
    });

    test('별과 지평선이 서로에 대해 제자리를 지킨다', () {
      // 하늘과 땅을 같은 카메라로 그리므로, 기기를 비틀어도 지평선 바로 위에
      // 있던 별은 계속 지평선 위에 있어야 한다. 두 그림을 다른 카메라로
      // 그리면 여기서 어긋난다.
      const nearHorizon = HorizontalCoordinate(
        altitudeDegrees: 3,
        azimuthDegrees: 90,
      );

      for (final roll in [0.0, 25.0, -60.0, 130.0]) {
        final projection = SkyProjection(
          camera: DeviceOrientation(
            azimuthDegrees: 90,
            altitudeDegrees: 5,
            rollDegrees: roll,
          ),
          size: _size,
          fieldOfViewDegrees: 60,
        );

        final star = projection.project(nearHorizon);
        final ground = projection.groundRegion();
        expect(star, isNotNull, reason: 'roll $roll');
        expect(ground.hasHorizon, isTrue, reason: 'roll $roll');

        // 별이 지평선의 하늘 쪽에 있는지, 지평선 법선으로 재서 확인한다.
        final toStar = star!.offset - ground.horizonStart!;
        final skyward =
            toStar.dx * ground.skywardDirection.dx +
            toStar.dy * ground.skywardDirection.dy;
        expect(skyward, greaterThan(0), reason: 'roll $roll');
      }
    });
  });
}
