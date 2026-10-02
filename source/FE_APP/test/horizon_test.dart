import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/features/sky_map/astronomy/angle_utils.dart';
import 'package:oneulman_app/features/sky_map/astronomy/projection.dart';
import 'package:oneulman_app/features/sky_map/models/device_orientation.dart';
import 'package:oneulman_app/features/sky_map/models/horizontal_coordinate.dart';

const _size = Size(400, 800);

SkyProjection _lookingAt({
  required double altitude,
  double azimuth = 180,
  double roll = 0,
  double fieldOfView = 60,
}) => SkyProjection(
  camera: DeviceOrientation(
    azimuthDegrees: azimuth,
    altitudeDegrees: altitude,
    rollDegrees: roll,
  ),
  size: _size,
  fieldOfViewDegrees: fieldOfView,
);

void main() {
  group('지평선 영역', () {
    test('수평을 보면 화면 아래 절반이 땅이다', () {
      final ground = _lookingAt(altitude: 0).groundRegion();

      expect(ground.hasHorizon, isTrue);
      // 지평선이 화면 한가운데를 가로지른다.
      expect(ground.horizonStart!.dy, closeTo(_size.height / 2, 0.001));
      expect(ground.horizonEnd!.dy, closeTo(_size.height / 2, 0.001));
      // 아래쪽 두 모서리가 땅에 포함된다.
      expect(ground.polygon, contains(const Offset(0, 800)));
      expect(ground.polygon, contains(const Offset(400, 800)));
    });

    test('충분히 올려다보면 땅이 화면에서 사라진다', () {
      final ground = _lookingAt(altitude: 80).groundRegion();

      expect(ground.polygon, isEmpty);
      expect(ground.hasHorizon, isFalse);
    });

    test('충분히 내려다보면 화면 전체가 땅이다', () {
      final ground = _lookingAt(altitude: -80).groundRegion();

      expect(ground.coversScreen, isTrue);
      expect(ground.polygon.length, 4);
    });

    test('지평선 선분 위의 점은 고도 0 으로 되돌아온다', () {
      // groundRegion 은 project 를 뒤집어 유도한 식이라, 두 계산이 서로 맞는지
      // 확인한다. 지평선 선분을 따라 여러 점을 투영 대상과 대조한다.
      final projection = _lookingAt(altitude: 12, azimuth: 95);
      final ground = projection.groundRegion();
      expect(ground.hasHorizon, isTrue);

      // 고도 0 인 방위각들을 투영하면 모두 그 선분 위에 있어야 한다.
      final start = ground.horizonStart!;
      final end = ground.horizonEnd!;
      final direction = (end - start) / (end - start).distance;

      var checked = 0;
      for (var azimuth = 0.0; azimuth < 360; azimuth += 1) {
        final point = projection.project(
          HorizontalCoordinate(altitudeDegrees: 0, azimuthDegrees: azimuth),
        );
        if (point == null) continue;
        checked++;
        // 선분에서 수직으로 얼마나 떨어져 있는지.
        final relative = point.offset - start;
        final along = relative.dx * direction.dx + relative.dy * direction.dy;
        final perpendicular = (relative - direction * along).distance;
        expect(perpendicular, lessThan(0.01));
      }
      expect(checked, greaterThan(10));
    });

    test('카메라에 roll 을 주면 지평선도 그만큼 기운다', () {
      // SkyProjection 자체는 일반적인 카메라라 roll 을 반영한다. 화면에 쓸 때는
      // leveled 로 걷어내지만(아래 그룹), 투영 자체의 정확성은 여기서 본다.
      final level = _lookingAt(altitude: 0).groundRegion();
      final tilted = _lookingAt(altitude: 0, roll: 30).groundRegion();

      double slope(GroundRegion g) {
        final delta = g.horizonEnd! - g.horizonStart!;
        return delta.dy / delta.dx;
      }

      expect(slope(level).abs(), lessThan(0.001));
      expect(slope(tilted).abs(), greaterThan(0.1));
      // 하늘 방향은 항상 지평선에 수직이다.
      final delta = tilted.horizonEnd! - tilted.horizonStart!;
      final alongHorizon =
          delta.dx * tilted.skywardDirection.dx +
          delta.dy * tilted.skywardDirection.dy;
      expect(alongHorizon.abs(), lessThan(0.01 * delta.distance));
    });

    test('하늘 방향은 화면 위쪽을 가리킨다', () {
      final ground = _lookingAt(altitude: 0).groundRegion();
      expect(ground.skywardDirection.dy, lessThan(0));
      expect(ground.skywardDirection.distance, closeTo(1, 0.001));
    });
  });

  group('기기를 비틀면 지평선이 반대로 돌아 실제 지평선과 겹친다', () {
    /// 화면에 그려진 지평선이 화면 가로축과 이루는 각(도). 시계 방향이 양수다.
    double horizonAngle(double roll) {
      final ground = SkyProjection(
        camera: DeviceOrientation(
          azimuthDegrees: 0,
          altitudeDegrees: 0,
          rollDegrees: roll,
        ),
        size: _size,
        fieldOfViewDegrees: 60,
      ).groundRegion();
      var delta = ground.horizonEnd! - ground.horizonStart!;
      // 선분의 두 끝점 순서는 자르는 순서에 달려 있어 뒤집힐 수 있다.
      if (delta.dx < 0) delta = -delta;
      return radiansToDegrees(math.atan2(delta.dy, delta.dx));
    }

    test('비튼 각도만큼 지평선이 기운다', () {
      for (final roll in [-40.0, -15.0, 0.0, 15.0, 40.0]) {
        expect(horizonAngle(roll), closeTo(roll, 0.001), reason: 'roll $roll');
      }
    });

    test('왼쪽으로 비틀면 지평선은 오른쪽으로 돈다', () {
      // 부호가 서로 반대여야 화면 속 지평선이 제자리에 남는다.
      expect(horizonAngle(15).sign, isNot(horizonAngle(-15).sign));
      expect(horizonAngle(15).abs(), closeTo(horizonAngle(-15).abs(), 0.001));
    });

    test('비틀어도 지평선은 화면 중앙을 지난다', () {
      // 겨누는 고도가 그대로면 지평선까지의 각거리도 그대로다. 비틀기만 해서는
      // 지평선이 화면에서 위아래로 밀려나지 않아야 한다.
      for (final roll in [-70.0, 0.0, 35.0]) {
        final ground = SkyProjection(
          camera: DeviceOrientation(
            azimuthDegrees: 0,
            altitudeDegrees: 0,
            rollDegrees: roll,
          ),
          size: _size,
          fieldOfViewDegrees: 60,
        ).groundRegion();

        final midpoint = Offset.lerp(
          ground.horizonStart,
          ground.horizonEnd,
          0.5,
        )!;
        expect(midpoint.dy, closeTo(_size.height / 2, 0.001));
        expect(midpoint.dx, closeTo(_size.width / 2, 0.001));
      }
    });
  });
}
