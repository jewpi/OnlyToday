import 'dart:math' as math;

import '../models/horizontal_coordinate.dart';
import 'angle_utils.dart';
import 'sidereal_time.dart';

HorizontalCoordinate equatorialToHorizontal({
  required double rightAscensionDegrees,
  required double declinationDegrees,
  required double latitudeDegrees,
  required double longitudeDegrees,
  required DateTime dateTime,
}) {
  final hourAngle = degreesToRadians(
    normalizeSignedDegrees(
      localSiderealTime(dateTime, longitudeDegrees) - rightAscensionDegrees,
    ),
  );
  final declination = degreesToRadians(declinationDegrees);
  final latitude = degreesToRadians(latitudeDegrees);

  final sinAltitude =
      math.sin(declination) * math.sin(latitude) +
      math.cos(declination) * math.cos(latitude) * math.cos(hourAngle);
  final altitude = math.asin(sinAltitude.clamp(-1.0, 1.0));
  final azimuth = math.atan2(
    -math.sin(hourAngle) * math.cos(declination),
    math.sin(declination) * math.cos(latitude) -
        math.cos(declination) * math.sin(latitude) * math.cos(hourAngle),
  );

  return HorizontalCoordinate(
    altitudeDegrees: radiansToDegrees(altitude),
    azimuthDegrees: normalizeDegrees(radiansToDegrees(azimuth)),
  );
}
