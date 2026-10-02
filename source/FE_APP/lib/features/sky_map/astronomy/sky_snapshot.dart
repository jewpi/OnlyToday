import 'dart:math' as math;

import '../data/star_catalog.dart';
import '../models/equatorial_coordinate.dart';
import '../models/horizontal_coordinate.dart';
import '../models/observer_location.dart';
import 'angle_utils.dart';
import 'coordinate_converter.dart';
import 'solar_system.dart';

/// 한 시각·한 관측지에서 본 하늘.
///
/// 별 5천 개의 적도→지평 변환은 시각과 관측지에만 의존한다. 화면을 드래그하는
/// 동안에는 두 값이 그대로이므로, 프레임마다 다시 계산하지 않도록 결과를 한 번
/// 만들어 재사용한다. 방향이 바뀔 때 다시 해야 하는 일은 투영뿐이다.
class SkySnapshot {
  const SkySnapshot._({
    required this.dateTime,
    required this.observer,
    required this.starPositions,
    required this.sun,
    required this.moon,
    required this.moonSunward,
    required this.moonIlluminatedFraction,
  });

  factory SkySnapshot.compute({
    required DateTime dateTime,
    required ObserverLocation observer,
  }) {
    HorizontalCoordinate toHorizontal(EquatorialCoordinate equatorial) =>
        equatorialToHorizontal(
          rightAscensionDegrees: equatorial.rightAscensionDegrees,
          declinationDegrees: equatorial.declinationDegrees,
          latitudeDegrees: observer.latitude,
          longitudeDegrees: observer.longitude,
          dateTime: dateTime,
        );

    final stars = StarCatalog.stars;
    final positions = List<HorizontalCoordinate>.generate(stars.length, (i) {
      final star = stars[i];
      return equatorialToHorizontal(
        rightAscensionDegrees: star.rightAscensionDegrees,
        declinationDegrees: star.declinationDegrees,
        latitudeDegrees: observer.latitude,
        longitudeDegrees: observer.longitude,
        dateTime: dateTime,
      );
    }, growable: false);

    final sunEq = sunEquatorial(dateTime);
    final moonEq = moonEquatorial(dateTime);
    final sun = toHorizontal(sunEq);
    final moon = toHorizontal(moonEq);

    return SkySnapshot._(
      dateTime: dateTime,
      observer: observer,
      starPositions: positions,
      sun: sun,
      moon: moon,
      moonSunward: _towards(moon, sun),
      moonIlluminatedFraction: illuminatedFraction(sunEq, moonEq),
    );
  }

  final DateTime dateTime;
  final ObserverLocation observer;

  /// [StarCatalog.stars] 와 같은 순서·길이.
  final List<HorizontalCoordinate> starPositions;

  final HorizontalCoordinate sun;
  final HorizontalCoordinate moon;

  /// 달에서 태양 쪽으로 1° 옮긴 점. 위상의 밝은 쪽이 화면에서 어느 방향인지는
  /// 천구상의 방향이라 화면 좌표로 직접 계산할 수 없다. 이 점을 달과 함께
  /// 투영해 두 점을 잇는 방향을 쓴다.
  final HorizontalCoordinate moonSunward;

  /// 0 이면 삭, 1 이면 망.
  final double moonIlluminatedFraction;

  bool matches(DateTime dateTime, ObserverLocation observer) =>
      this.dateTime == dateTime &&
      this.observer.latitude == observer.latitude &&
      this.observer.longitude == observer.longitude;
}

/// [from] 에서 [to] 방향으로 1° 이동한 지평좌표.
HorizontalCoordinate _towards(
  HorizontalCoordinate from,
  HorizontalCoordinate to,
) {
  final a = _unitVector(from);
  final b = _unitVector(to);

  // b 에서 a 성분을 뺀 접선 방향. 두 점이 겹치거나 정반대면 0 벡터가 되는데,
  // 그때는 방향을 정할 수 없으므로 원래 점을 그대로 돌려준다.
  final dot = a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  final tangent = [b[0] - dot * a[0], b[1] - dot * a[1], b[2] - dot * a[2]];
  final length = math.sqrt(
    tangent[0] * tangent[0] + tangent[1] * tangent[1] + tangent[2] * tangent[2],
  );
  if (length < 1e-9) return from;

  const stepRadians = math.pi / 180;
  final cosStep = math.cos(stepRadians);
  final sinStep = math.sin(stepRadians) / length;
  final moved = [
    a[0] * cosStep + tangent[0] * sinStep,
    a[1] * cosStep + tangent[1] * sinStep,
    a[2] * cosStep + tangent[2] * sinStep,
  ];

  return HorizontalCoordinate(
    altitudeDegrees: radiansToDegrees(math.asin(moved[2].clamp(-1.0, 1.0))),
    azimuthDegrees: normalizeDegrees(
      radiansToDegrees(math.atan2(moved[0], moved[1])),
    ),
  );
}

/// 지평좌표를 단위벡터로. projection.dart 의 축 정의와 같다
/// (x 동쪽, y 북쪽, z 천정).
List<double> _unitVector(HorizontalCoordinate coordinate) {
  final altitude = degreesToRadians(coordinate.altitudeDegrees);
  final azimuth = degreesToRadians(coordinate.azimuthDegrees);
  final cosAltitude = math.cos(altitude);
  return [
    cosAltitude * math.sin(azimuth),
    cosAltitude * math.cos(azimuth),
    math.sin(altitude),
  ];
}
