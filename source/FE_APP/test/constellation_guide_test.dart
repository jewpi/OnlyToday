import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/features/sky_map/astronomy/constellation_guide.dart';
import 'package:oneulman_app/features/sky_map/astronomy/sky_snapshot.dart';
import 'package:oneulman_app/features/sky_map/models/horizontal_coordinate.dart';
import 'package:oneulman_app/features/sky_map/models/device_orientation.dart';
import 'package:oneulman_app/features/sky_map/models/observer_location.dart';

void main() {
  const seoul = ObserverLocation(latitude: 37.5665, longitude: 126.9780);

  test('연중 밤하늘에서 실제로 떠 있는 별자리를 고른다', () {
    for (var month = 1; month <= 12; month++) {
      // 한국 시각 21시·자정·새벽 3시.
      for (final utcHour in [12, 15, 18]) {
        final snapshot = SkySnapshot.compute(
          dateTime: DateTime.utc(2026, month, 17, utcHour),
          observer: seoul,
        );
        final featured = featuredConstellation(snapshot);
        expect(featured, isNotNull, reason: '$month월 UTC $utcHour시');
        final center = constellationCenter(featured!, snapshot);
        expect(center, isNotNull);
        expect(
          center!.altitudeDegrees,
          greaterThan(10),
          reason: '$month월 UTC $utcHour시',
        );
      }
    }
  });

  test('방위 0도 경계를 넘어도 짧은 회전 방향을 안내한다', () {
    const target = HorizontalCoordinate(altitudeDegrees: 40, azimuthDegrees: 5);
    expect(
      directionToConstellation(
        target: target,
        azimuthDegrees: 350,
        altitudeDegrees: 20,
      ),
      '오른쪽 15° · 위 20°',
    );
    expect(
      directionToConstellation(
        target: target,
        azimuthDegrees: 20,
        altitudeDegrees: 40,
      ),
      '왼쪽 15°',
    );
  });

  test('화면 뒤 목표도 올바른 회전 방향을 가리킨다', () {
    const target = HorizontalCoordinate(
      altitudeDegrees: 25,
      azimuthDegrees: 180,
    );
    const facingNorth = DeviceOrientation(
      azimuthDegrees: 0,
      altitudeDegrees: 25,
      rollDegrees: 0,
    );
    final direction = screenDirectionToConstellation(
      target: target,
      orientation: facingNorth,
    );
    expect(direction.dx, lessThan(0));
    expect(direction.dy.abs(), lessThan(0.001));
  });
}
