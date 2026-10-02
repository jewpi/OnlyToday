/// 기준 위치에서 이동 가능한 반경.
///
/// 추후 추천 시스템의 거리 기반 필터링 및 Today Score 계산에 사용된다.
enum DistanceOption {
  km3(3),
  km5(5),
  km10(10),
  km20(20),
  km30(30),
  km50(50),
  unlimited(null);

  const DistanceOption(this.km);

  /// 반경(km). `null` 이면 거리 제한 없음.
  final int? km;

  bool get isUnlimited => km == null;

  /// Chip 등에 표시하는 짧은 라벨. 예: `10km`, `제한 없음`
  String get label => isUnlimited ? '제한 없음' : '${km}km';

  /// 문장 안에서 쓰는 범위 라벨. 예: `10km 이내`, `거리 제한 없음`
  String get rangeLabel => isUnlimited ? '거리 제한 없음' : '${km}km 이내';

  /// 시각화용 비율(0.0 ~ 1.0). 제한 없음은 최대치.
  double get fraction => (index + 1) / values.length;

  /// 주어진 거리가 이 반경 안에 있는지 여부.
  bool contains(double distanceKm) => isUnlimited || distanceKm <= km!;
}
