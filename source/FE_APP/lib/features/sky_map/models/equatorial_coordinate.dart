/// 적도좌표(적경·적위). 별 카탈로그는 값을 직접 들고 있지만, 태양·달처럼
/// 시각마다 다시 계산해야 하는 천체는 이 형태로 주고받는다.
class EquatorialCoordinate {
  const EquatorialCoordinate({
    required this.rightAscensionDegrees,
    required this.declinationDegrees,
  });

  final double rightAscensionDegrees;
  final double declinationDegrees;
}
