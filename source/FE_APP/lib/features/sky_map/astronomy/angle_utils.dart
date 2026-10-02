import 'dart:math' as math;

double degreesToRadians(double degrees) => degrees * math.pi / 180;

double radiansToDegrees(double radians) => radians * 180 / math.pi;

double normalizeDegrees(double degrees) {
  final normalized = degrees % 360;
  return normalized < 0 ? normalized + 360 : normalized;
}

double normalizeSignedDegrees(double degrees) {
  final normalized = normalizeDegrees(degrees);
  return normalized >= 180 ? normalized - 360 : normalized;
}

double circularLerpDegrees(double from, double to, double amount) {
  final delta = normalizeSignedDegrees(to - from);
  return normalizeDegrees(from + delta * amount);
}

/// 방위각을 8방위 약어로. 헤딩 패널과 지평선의 방위 표시가 같은 표기를 쓴다.
String cardinalDirection(double degrees) {
  const directions = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  return directions[((normalizeDegrees(degrees) + 22.5) ~/ 45) % 8];
}
