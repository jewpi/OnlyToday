import 'dart:math' as math;
import 'dart:ui';

import '../data/constellation_catalog.dart';
import '../data/star_catalog.dart';
import '../models/constellation.dart';
import '../models/device_orientation.dart';
import '../models/horizontal_coordinate.dart';
import 'angle_utils.dart';
import 'sky_snapshot.dart';

/// 카탈로그의 HR 번호를 스냅샷의 별 위치에 연결한다.
final _starIndexByHr = {
  for (final (index, star) in StarCatalog.stars.indexed) star.hr: index,
};

/// 별자리의 실제 별들을 구면 위에서 평균낸 중심. 북쪽 0° 경계도 안전하게 넘는다.
HorizontalCoordinate? constellationCenter(
  Constellation constellation,
  SkySnapshot snapshot,
) {
  final hrs = {
    for (final edge in constellation.edges) ...[edge.fromHr, edge.toHr],
  };
  var east = 0.0;
  var north = 0.0;
  var up = 0.0;
  var count = 0;
  for (final hr in hrs) {
    final index = _starIndexByHr[hr];
    if (index == null) continue;
    final position = snapshot.starPositions[index];
    final altitude = degreesToRadians(position.altitudeDegrees);
    final azimuth = degreesToRadians(position.azimuthDegrees);
    east += math.cos(altitude) * math.sin(azimuth);
    north += math.cos(altitude) * math.cos(azimuth);
    up += math.sin(altitude);
    count++;
  }
  if (count == 0) return null;
  final horizontal = math.sqrt(east * east + north * north);
  return HorizontalCoordinate(
    altitudeDegrees: radiansToDegrees(math.atan2(up, horizontal)),
    azimuthDegrees: normalizeDegrees(radiansToDegrees(math.atan2(east, north))),
  );
}

/// 관측 시각에 별 모양을 온전히 알아볼 수 있는 별자리를 하나 고른다.
/// 고도가 낮거나 일부만 지평선 위인 별자리보다 45° 부근의 별자리를 우선한다.
Constellation? featuredConstellation(SkySnapshot snapshot) {
  Constellation? best;
  var bestScore = double.negativeInfinity;
  for (final constellation in ConstellationCatalog.constellations) {
    final center = constellationCenter(constellation, snapshot);
    if (center == null) continue;
    final hrs = {
      for (final edge in constellation.edges) ...[edge.fromHr, edge.toHr],
    };
    final altitudes = [
      for (final hr in hrs)
        if (_starIndexByHr[hr] case final index?)
          snapshot.starPositions[index].altitudeDegrees,
    ];
    if (altitudes.isEmpty) continue;
    final visibleFraction =
        altitudes.where((altitude) => altitude >= 10).length / altitudes.length;
    if (visibleFraction < 0.75) continue;

    final score = visibleFraction * 100 - (center.altitudeDegrees - 45).abs();
    if (score > bestScore) {
      best = constellation;
      bestScore = score;
    }
  }
  return best;
}

/// 기기 방향에서 목표까지의 좌우·상하 차이를 짧은 한국어 안내로 만든다.
String directionToConstellation({
  required HorizontalCoordinate target,
  required double azimuthDegrees,
  required double altitudeDegrees,
}) {
  final horizontal = normalizeSignedDegrees(
    target.azimuthDegrees - azimuthDegrees,
  );
  final vertical = target.altitudeDegrees - altitudeDegrees;
  if (horizontal.abs() < 7 && vertical.abs() < 7) return '거의 다 왔어요';

  final parts = <String>[];
  if (horizontal.abs() >= 7) {
    parts.add('${horizontal > 0 ? '오른쪽' : '왼쪽'} ${horizontal.abs().round()}°');
  }
  if (vertical.abs() >= 7) {
    parts.add('${vertical > 0 ? '위' : '아래'} ${vertical.abs().round()}°');
  }
  return parts.join(' · ');
}

/// 화면 밖 별자리 쪽을 가리키는 화살표 방향. 먼 목표가 카메라 뒤에 있어도
/// 짧게 돌아갈 방위를 택하고, 기기를 비튼 각도만큼 화면 좌표로 회전한다.
Offset screenDirectionToConstellation({
  required HorizontalCoordinate target,
  required DeviceOrientation orientation,
}) {
  final horizontal = normalizeSignedDegrees(
    target.azimuthDegrees - orientation.azimuthDegrees,
  );
  final vertical = target.altitudeDegrees - orientation.altitudeDegrees;
  final roll = degreesToRadians(orientation.rollDegrees);
  return Offset(
    horizontal * math.cos(roll) + vertical * math.sin(roll),
    horizontal * math.sin(roll) - vertical * math.cos(roll),
  );
}

String koreanCardinalDirection(double azimuthDegrees) {
  const labels = ['북', '북동', '동', '남동', '남', '남서', '서', '북서'];
  return '${labels[((normalizeDegrees(azimuthDegrees) + 22.5) ~/ 45) % 8]}쪽';
}
