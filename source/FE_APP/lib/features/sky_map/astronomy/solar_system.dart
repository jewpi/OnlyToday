import 'dart:math' as math;

import '../models/equatorial_coordinate.dart';
import 'angle_utils.dart';
import 'julian_date.dart';

/// 태양과 달의 겉보기 위치.
///
/// Astronomical Almanac 의 저정밀 공식을 쓴다. 태양은 오차 약 0.01°, 달은
/// 황경 약 0.3° / 황위 약 0.2° 다. 달의 시직경이 0.5° 이므로 화면에서는
/// 달 반 개 남짓한 차이이고, 방위를 가늠하는 용도에는 충분하다.
/// 정밀 성식(엄폐) 예보처럼 각초 단위가 필요한 계산에는 쓰면 안 된다.

/// 태양의 시직경(도). 지구 궤도 이심률에 따라 0.524~0.542 사이를 오간다.
const sunAngularDiameterDegrees = 0.533;

/// 달의 평균 시직경(도).
const moonAngularDiameterDegrees = 0.517;

/// J2000.0 부터의 경과 일수.
double _daysSinceJ2000(DateTime dateTime) => julianDate(dateTime) - 2451545.0;

/// 황도 경사각. 저정밀 계산이라 1차 항만 쓴다.
double _obliquityDegrees(double days) => 23.439 - 0.0000004 * days;

EquatorialCoordinate _eclipticToEquatorial({
  required double longitudeDegrees,
  required double latitudeDegrees,
  required double days,
}) {
  final lambda = degreesToRadians(longitudeDegrees);
  final beta = degreesToRadians(latitudeDegrees);
  final epsilon = degreesToRadians(_obliquityDegrees(days));

  final x = math.cos(beta) * math.cos(lambda);
  final y =
      math.cos(beta) * math.sin(lambda) * math.cos(epsilon) -
      math.sin(beta) * math.sin(epsilon);
  final z =
      math.cos(beta) * math.sin(lambda) * math.sin(epsilon) +
      math.sin(beta) * math.cos(epsilon);

  return EquatorialCoordinate(
    rightAscensionDegrees: normalizeDegrees(radiansToDegrees(math.atan2(y, x))),
    declinationDegrees: radiansToDegrees(math.asin(z.clamp(-1.0, 1.0))),
  );
}

/// 태양의 겉보기 적도좌표.
EquatorialCoordinate sunEquatorial(DateTime dateTime) {
  final days = _daysSinceJ2000(dateTime);
  final meanLongitude = 280.460 + 0.9856474 * days;
  final meanAnomaly = degreesToRadians(357.528 + 0.9856003 * days);
  // 중심차(equation of the center)까지만 반영한 황경. 황위는 0 으로 둔다.
  final eclipticLongitude =
      meanLongitude +
      1.915 * math.sin(meanAnomaly) +
      0.020 * math.sin(2 * meanAnomaly);
  return _eclipticToEquatorial(
    longitudeDegrees: eclipticLongitude,
    latitudeDegrees: 0,
    days: days,
  );
}

/// 달의 겉보기 적도좌표.
EquatorialCoordinate moonEquatorial(DateTime dateTime) {
  final days = _daysSinceJ2000(dateTime);
  final t = days / 36525.0;
  double sinDeg(double degrees) => math.sin(degreesToRadians(degrees));

  // Astronomical Almanac, "Low precision formulae for geocentric
  // coordinates of the Moon". 주기항 상위 몇 개만 남긴 절단식이다.
  final eclipticLongitude =
      218.32 +
      481267.881 * t +
      6.29 * sinDeg(135.0 + 477198.87 * t) -
      1.27 * sinDeg(259.3 - 413335.36 * t) +
      0.66 * sinDeg(235.7 + 890534.22 * t) +
      0.21 * sinDeg(269.9 + 954397.74 * t) -
      0.19 * sinDeg(357.5 + 35999.05 * t) -
      0.11 * sinDeg(186.5 + 966404.03 * t);
  final eclipticLatitude =
      5.13 * sinDeg(93.3 + 483202.02 * t) +
      0.28 * sinDeg(228.2 + 960400.89 * t) -
      0.28 * sinDeg(318.3 + 6003.15 * t) -
      0.17 * sinDeg(217.6 - 407332.21 * t);

  return _eclipticToEquatorial(
    longitudeDegrees: eclipticLongitude,
    latitudeDegrees: eclipticLatitude,
    days: days,
  );
}

/// 태양과 달의 이각(離角). 달의 위상을 구하는 재료다.
double elongationDegrees(EquatorialCoordinate sun, EquatorialCoordinate moon) {
  final sunDec = degreesToRadians(sun.declinationDegrees);
  final moonDec = degreesToRadians(moon.declinationDegrees);
  final deltaRa = degreesToRadians(
    sun.rightAscensionDegrees - moon.rightAscensionDegrees,
  );
  final cosElongation =
      math.sin(sunDec) * math.sin(moonDec) +
      math.cos(sunDec) * math.cos(moonDec) * math.cos(deltaRa);
  return radiansToDegrees(math.acos(cosElongation.clamp(-1.0, 1.0)));
}

/// 달의 밝은 면 비율. 0 이면 삭(그믐), 1 이면 망(보름).
///
/// 지구-달-태양 거리 차이를 무시하고 위상각을 180°−이각 으로 근사한다.
/// 이 근사의 오차는 비율로 1% 미만이라 화면에 그리는 데는 영향이 없다.
double illuminatedFraction(
  EquatorialCoordinate sun,
  EquatorialCoordinate moon,
) {
  final phaseAngle = 180.0 - elongationDegrees(sun, moon);
  return (1 + math.cos(degreesToRadians(phaseAngle))) / 2;
}
