import 'angle_utils.dart';
import 'julian_date.dart';

double greenwichMeanSiderealTime(DateTime dateTime) {
  final jd = julianDate(dateTime);
  final centuries = (jd - 2451545.0) / 36525.0;
  return normalizeDegrees(
    280.46061837 +
        360.98564736629 * (jd - 2451545.0) +
        0.000387933 * centuries * centuries -
        centuries * centuries * centuries / 38710000.0,
  );
}

double localSiderealTime(DateTime dateTime, double longitudeDegrees) =>
    normalizeDegrees(greenwichMeanSiderealTime(dateTime) + longitudeDegrees);
