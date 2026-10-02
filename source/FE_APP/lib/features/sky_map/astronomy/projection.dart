import 'dart:math' as math;
import 'dart:ui';

import '../models/device_orientation.dart';
import '../models/horizontal_coordinate.dart';
import 'angle_utils.dart';

class ProjectedPoint {
  const ProjectedPoint({required this.offset, required this.depth});

  final Offset offset;
  final double depth;
}

/// 화면에서 지평선이 차지하는 자리.
class GroundRegion {
  const GroundRegion({
    required this.polygon,
    required this.horizonStart,
    required this.horizonEnd,
    required this.skywardDirection,
  });

  /// 땅으로 칠할 다각형. 비어 있으면 화면 전체가 하늘이다.
  final List<Offset> polygon;

  /// 화면을 가로지르는 지평선 선분. 지평선이 화면 밖이면 둘 다 null 이다.
  final Offset? horizonStart;
  final Offset? horizonEnd;

  /// 지평선에서 하늘 쪽을 가리키는 화면상의 단위벡터.
  final Offset skywardDirection;

  bool get hasHorizon => horizonStart != null && horizonEnd != null;

  /// 화면 전체가 땅인지. 위를 올려다보다 아래로 내리면 이 상태가 된다.
  bool get coversScreen => polygon.length == 4 && !hasHorizon;
}

class _Vector3 {
  const _Vector3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  double dot(_Vector3 other) => x * other.x + y * other.y + z * other.z;

  _Vector3 cross(_Vector3 other) => _Vector3(
    y * other.z - z * other.y,
    z * other.x - x * other.z,
    x * other.y - y * other.x,
  );

  _Vector3 scale(double value) => _Vector3(x * value, y * value, z * value);

  _Vector3 plus(_Vector3 other) =>
      _Vector3(x + other.x, y + other.y, z + other.z);

  _Vector3 normalized() {
    final length = math.sqrt(x * x + y * y + z * z);
    return length == 0 ? this : scale(1 / length);
  }
}

_Vector3 _horizontalVector(double altitudeDegrees, double azimuthDegrees) {
  final altitude = degreesToRadians(altitudeDegrees);
  final azimuth = degreesToRadians(azimuthDegrees);
  final cosAltitude = math.cos(altitude);
  return _Vector3(
    cosAltitude * math.sin(azimuth),
    cosAltitude * math.cos(azimuth),
    math.sin(altitude),
  );
}

/// 비틀림이 없는 상태의 카메라 기저. 이때 [up] 은 지평선에 수직이라
/// 화면 위쪽이 항상 하늘을 향한다.
({_Vector3 forward, _Vector3 right, _Vector3 up}) _levelBasis(
  double altitudeDegrees,
  double azimuthDegrees,
) {
  final forward = _horizontalVector(
    altitudeDegrees,
    azimuthDegrees,
  ).normalized();
  const worldUp = _Vector3(0, 0, 1);
  var right = forward.cross(worldUp);
  // 천정이나 천저를 정면으로 겨누면 '지평선 방향' 이 정의되지 않는다.
  if (right.dot(right) < 1e-8) right = const _Vector3(1, 0, 0);
  right = right.normalized();
  return (
    forward: forward,
    right: right,
    up: right.cross(forward).normalized(),
  );
}

/// 화면 위쪽이 수평 기준에서 얼마나 돌아가 있는지(도).
///
/// [screenUp] 은 기기 화면의 위쪽 방향을 월드 좌표(동/북/천정)로 나타낸 것이다.
/// 여기서 얻은 값을 [DeviceOrientation.rollDegrees] 로 넣으면 화면에 그려지는
/// 하늘이 기기와 함께 돈다.
///
/// 안드로이드 `getOrientation()` 의 roll 을 쓰지 않는 이유는 두 가지다.
/// 그 값은 ±90도로 접혀서 한 바퀴 비틀면 되돌아가고, 하늘을 올려다볼 때
/// (pitch 90도 부근) 오일러 각이 짐벌락에 걸려 크게 튄다. 별 지도는 정확히
/// 그 자세로 쓰는 화면이라 둘 다 치명적이다.
double viewRollDegrees({
  required double azimuthDegrees,
  required double altitudeDegrees,
  required double screenUpEast,
  required double screenUpNorth,
  required double screenUpZenith,
}) {
  final basis = _levelBasis(altitudeDegrees, azimuthDegrees);
  final screenUp = _Vector3(screenUpEast, screenUpNorth, screenUpZenith);
  // 회전된 up = baseUp·cos(θ) - baseRight·sin(θ) 를 θ 에 대해 푼 것이다.
  return radiansToDegrees(
    math.atan2(-screenUp.dot(basis.right), screenUp.dot(basis.up)),
  );
}

/// 한 프레임 동안 고정인 카메라 기저와 초점거리.
///
/// 카메라 방향과 화각은 천체마다 같은데, 별 5천 개를 하나씩 투영하면서 매번
/// 다시 구하면 그만큼의 삼각함수 호출이 통째로 낭비된다. 프레임당 한 번만
/// 만들어 [project] 를 반복 호출한다.
class SkyProjection {
  // 기저 벡터는 비공개 필드다. Dart 는 밑줄로 시작하는 이름 있는 매개변수를
  // 허용하지 않으므로 위치 매개변수로 받는다.
  SkyProjection._(
    this.size,
    this._forward,
    this._right,
    this._up,
    this.focalLength,
  );

  factory SkyProjection({
    required DeviceOrientation camera,
    required Size size,
    required double fieldOfViewDegrees,
  }) {
    final basis = _levelBasis(camera.altitudeDegrees, camera.azimuthDegrees);
    final roll = degreesToRadians(camera.rollDegrees);
    return SkyProjection._(
      size,
      basis.forward,
      basis.right.scale(math.cos(roll)).plus(basis.up.scale(math.sin(roll))),
      basis.up.scale(math.cos(roll)).plus(basis.right.scale(-math.sin(roll))),
      (size.height / 2) /
          math.tan(degreesToRadians(fieldOfViewDegrees.clamp(20, 110)) / 2),
    );
  }

  final Size size;
  final _Vector3 _forward;
  final _Vector3 _right;
  final _Vector3 _up;
  final double focalLength;

  /// 1도가 화면에서 몇 픽셀인지. 태양·달을 실제 시직경대로 그릴 때 쓴다.
  /// 화면 중심 기준의 근사라 가장자리로 갈수록 실제보다 작게 나온다.
  double get pixelsPerDegree => focalLength * degreesToRadians(1);

  /// 화면 점이 바라보는 방향의 '위' 성분에 비례하는 값.
  /// 양수면 지평선 위, 음수면 아래다.
  ///
  /// project() 를 뒤집은 것이다. 화면 점 (x,y) 가 보는 방향은
  /// `forward + (u/f)·right - (v/f)·up` 에 비례하고(u,v 는 중심 기준 오프셋),
  /// 여기서 z 성분만 뽑았다. 비례상수 depth 는 화면 안에서 항상 양수라
  /// 부호 판정에 영향이 없다.
  double _skyward(Offset point) =>
      _forward.z +
      (point.dx - size.width / 2) / focalLength * _right.z -
      (point.dy - size.height / 2) / focalLength * _up.z;

  /// 화면에서 지평선 아래에 해당하는 영역.
  ///
  /// 이 투영은 gnomonic(접평면) 이라 구면의 대원이 화면에서 직선이 된다.
  /// 지평선도 대원이므로 화면을 가르는 직선 하나이고, 땅은 그 한쪽 반평면이다.
  /// 곡선으로 표본을 떠서 이어 붙이는 것보다 정확하고 빠르다.
  GroundRegion groundRegion() {
    final corners = <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(size.width, size.height),
      Offset(0, size.height),
    ];

    final polygon = <Offset>[];
    final crossings = <Offset>[];
    for (var i = 0; i < corners.length; i++) {
      final current = corners[i];
      final next = corners[(i + 1) % corners.length];
      final currentSky = _skyward(current);
      final nextSky = _skyward(next);

      if (currentSky <= 0) polygon.add(current);
      if ((currentSky <= 0) != (nextSky <= 0)) {
        final crossing = Offset.lerp(
          current,
          next,
          currentSky / (currentSky - nextSky),
        )!;
        polygon.add(crossing);
        crossings.add(crossing);
      }
    }

    return GroundRegion(
      polygon: polygon,
      horizonStart: crossings.length == 2 ? crossings[0] : null,
      horizonEnd: crossings.length == 2 ? crossings[1] : null,
      // 지평선에서 하늘 쪽으로 향하는 단위벡터. 땅 그라데이션을 이 반대로
      // 깔면 기기를 기울여도(roll) 결이 지평선과 나란하게 유지된다.
      skywardDirection: _skywardDirection(),
    );
  }

  Offset _skywardDirection() {
    final gradient = Offset(_right.z / focalLength, -_up.z / focalLength);
    final length = gradient.distance;
    // 천정이나 천저를 정면으로 보면 지평선이 화면에 없어 방향도 정의되지 않는다.
    return length < 1e-12 ? const Offset(0, -1) : gradient / length;
  }

  ProjectedPoint? project(HorizontalCoordinate coordinate) {
    final target = _horizontalVector(
      coordinate.altitudeDegrees,
      coordinate.azimuthDegrees,
    );
    final depth = target.dot(_forward);
    if (depth <= 0) return null;
    final offset = Offset(
      size.width / 2 + target.dot(_right) / depth * focalLength,
      size.height / 2 - target.dot(_up) / depth * focalLength,
    );
    if (offset.dx < -20 ||
        offset.dx > size.width + 20 ||
        offset.dy < -20 ||
        offset.dy > size.height + 20) {
      return null;
    }
    return ProjectedPoint(offset: offset, depth: depth);
  }
}

/// 천체 하나만 투영할 때 쓰는 단축 형태.
ProjectedPoint? projectHorizontalCoordinate({
  required HorizontalCoordinate coordinate,
  required DeviceOrientation camera,
  required Size size,
  required double fieldOfViewDegrees,
}) => SkyProjection(
  camera: camera,
  size: size,
  fieldOfViewDegrees: fieldOfViewDegrees,
).project(coordinate);
