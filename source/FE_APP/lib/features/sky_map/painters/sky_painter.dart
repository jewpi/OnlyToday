import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../astronomy/angle_utils.dart';
import '../astronomy/projection.dart';
import '../astronomy/sky_snapshot.dart';
import '../astronomy/solar_system.dart';
import '../data/constellation_catalog.dart';
import '../data/star_catalog.dart';
import '../models/constellation.dart';
import '../models/device_orientation.dart';
import '../models/horizontal_coordinate.dart';

/// 카탈로그의 한계 등급. 맨눈으로 보이는 가장 어두운 별에 해당한다.
const _faintestMagnitude = 6.0;

/// 하늘에서 가장 밝은 별(시리우스, -1.46)을 감싸는 값.
const _brightestMagnitude = -1.5;

/// 이보다 밝은 별에만 이름을 붙인다. 5천 개 전부에 붙이면 화면이 글자로 덮인다.
const _labelMagnitude = 2.1;

/// 이보다 밝은 별에는 번짐을 준다.
const _glowMagnitude = 1.3;

/// 능선을 훑는 방위 간격(도). 촘촘할수록 곡선이 매끄럽지만 그만큼 느려진다.
///
/// 뾰족한 봉우리를 살리려면 짧은 주기 성분이 필요한데, 간격이 넓으면 그 성분이
/// 표본 사이로 빠져 봉우리 끝이 잘린다.
const ridgeSampleDegrees = 0.5;

/// 산맥 한 겹.
///
/// 먼 산일수록 높고 옅으며 눈이 많이 걸린다. 여러 겹을 앞뒤로 겹쳐 그리면
/// 한 겹짜리 실루엣보다 거리감이 살아난다.
class RidgeLayer {
  const RidgeLayer({
    required this.baseDegrees,
    required this.relief,
    required this.phase,
    required this.snowLineDegrees,
    required this.snow,
    required this.body,
  });

  /// 봉우리의 기준 높이(도).
  final double baseDegrees;

  /// 봉우리 높이가 기준에서 벗어나는 폭. 0 이면 죄다 같은 키가 된다.
  final double relief;

  /// 겹마다 다른 위상. 같은 값을 쓰면 산맥이 포개져 한 겹처럼 보인다.
  final double phase;

  /// 설선(雪線)의 고도(도). 이보다 높이 솟은 봉우리에만 눈이 쌓인다.
  ///
  /// 눈을 능선 전체에 고르게 입히면 산이 아니라 안개 띠로 보인다. 고도로 끊어야
  /// 높은 봉우리만 흰 삼각형을 이고 낮은 안부는 어둡게 남는다.
  final double snowLineDegrees;

  /// 눈 덮인 꼭대기 색.
  final Color snow;

  /// 눈 아래 산자락 색.
  final Color body;
}

/// 뒤에서 앞으로 그릴 산맥. 먼 산이 먼저다.
const ridgeLayers = <RidgeLayer>[
  // 뒷산은 높이 솟되 기복이 완만하다. 앞산에 거의 가리지 않도록 충분히 높다.
  RidgeLayer(
    baseDegrees: 9.0,
    relief: 0.4,
    phase: 0,
    snowLineDegrees: 8.6,
    // 멀수록 대기에 씻겨 흐릿하다.
    snow: Color(0xFF94A6BE),
    body: Color(0xFF141D2B),
  ),
  // 앞산은 낮고 들쭉날쭉하며 짙다. 이따금 뒷산 위로 봉우리를 내민다.
  RidgeLayer(
    baseDegrees: 5.5,
    relief: 0.5,
    phase: 1.3,
    snowLineDegrees: 4.6,
    snow: Color(0xFFC8D4E4),
    body: Color(0xFF080C13),
  ),
];

/// 마루에서 이만큼 내려오면 산자락이 밤에 잠긴다(도).
const _ridgeFootSpanDegrees = 14.0;

/// 산자락 발치 색.
const _ridgeFoot = Color(0xFF03050A);

/// 산자락 색에서 발치 색으로 가는 중간 톤.
Color _footColor(Color body) => Color.lerp(body, _ridgeFoot, 0.7)!;

/// [direction] 방향으로 [point] 가 얼마나 나아가 있는지.
///
/// 기기를 비틀면 화면의 위아래가 하늘·땅과 어긋난다. 화면 y 대신 하늘 방향에
/// 투영해 재야 어느 각도에서든 '더 높은 곳'을 제대로 고른다.
double _along(Offset point, Offset direction) =>
    point.dx * direction.dx + point.dy * direction.dy;

/// [points] 중 하늘 쪽으로 가장 멀리 나간 점.
Offset _highest(List<Offset> points, Offset skyward) {
  var best = points.first;
  var bestHeight = _along(best, skyward);
  for (final point in points.skip(1)) {
    final height = _along(point, skyward);
    if (height > bestHeight) {
      bestHeight = height;
      best = point;
    }
  }
  return best;
}

/// 능선이 뻗어 나가는 쪽의 단위 벡터.
///
/// 지평선과 나란하고, 구간의 시작에서 끝으로 향하는 쪽을 가리킨다. 기기를
/// 비틀면 화면의 좌우가 지평선과 어긋나므로 화면 x축을 그대로 쓸 수 없다.
Offset _sideDirection(List<Offset> crest, Offset skyward) {
  final alongHorizon = Offset(-skyward.dy, skyward.dx);
  final forward =
      _along(crest.last, alongHorizon) >= _along(crest.first, alongHorizon);
  return forward ? alongHorizon : -alongHorizon;
}

/// [points] 중 가장 낮은 점이 하늘 방향으로 나아간 거리.
double _lowestAlong(List<Offset> points, Offset skyward) {
  var lowest = _along(points.first, skyward);
  for (final point in points.skip(1)) {
    lowest = math.min(lowest, _along(point, skyward));
  }
  return lowest;
}

/// 능선을 훑다가 얻은 한 방위의 표본.
class _RidgeSample {
  const _RidgeSample({
    required this.crest,
    required this.snowLine,
    required this.snowy,
  });

  /// 능선 마루의 화면 좌표.
  final Offset crest;

  /// 같은 방위에서 설선 높이의 화면 좌표. 눈 조각의 아랫변이 된다.
  final Offset snowLine;

  /// 이 방위의 마루가 설선 위로 솟았는지.
  final bool snowy;
}

/// 한 겹에 놓는 봉우리 수. 시야 60도에 서넛이 들어오는 간격이다.
const _peaksPerLayer = 26;

/// 봉우리 하나. 꼭대기에서 양옆으로 곧게 떨어지는 삼각형이다.
class _Peak {
  const _Peak(this.azimuthDegrees, this.heightDegrees, this.halfWidthDegrees);

  final double azimuthDegrees;
  final double heightDegrees;

  /// 꼭대기에서 산자락까지의 방위 거리. 좁을수록 가파르다.
  final double halfWidthDegrees;
}

/// 겹마다 한 번만 만들어 두는 봉우리 목록.
///
/// 매 프레임 720번씩 다시 계산할 것이 아니라서 미리 펼쳐 둔다.
final _ridgePeaks = [
  for (var layer = 0; layer < ridgeLayers.length; layer++) _buildPeaks(layer),
];

List<_Peak> _buildPeaks(int layer) {
  final spec = ridgeLayers[layer];
  const spacing = 360 / _peaksPerLayer;
  return [
    for (var i = 0; i < _peaksPerLayer; i++)
      _Peak(
        // 균등 간격에서 조금씩 흔들어 놓는다. 딱 맞게 세우면 울타리가 된다.
        (i + 0.2 + 0.6 * _noise(i, spec.phase)) * spacing,
        spec.baseDegrees *
            (1 - spec.relief + 2 * spec.relief * _noise(i, spec.phase + 7.1)),
        spacing * (0.9 + 0.9 * _noise(i, spec.phase + 13.7)),
      ),
  ];
}

/// 0 이상 1 미만의 재현 가능한 난수.
///
/// 같은 입력이면 늘 같은 값이라, 화면을 둘러봤다 돌아와도 산이 제자리에 있다.
double _noise(int index, double salt) {
  final x = math.sin(index * 12.9898 + salt * 78.233) * 43758.5453;
  return x - x.floorToDouble();
}

/// 방위에 따른 능선의 고도(도).
///
/// 삼각형 봉우리를 여러 개 겹쳐 놓고 그 방위에서 가장 높이 솟은 것을 고른다.
/// 사인을 겹쳐 만들면 꼭대기가 둥글어 산이 아니라 언덕이 되지만, 삼각형을
/// 쓰면 비탈이 곧고 마루가 뾰족해 멀리 선 산맥처럼 보인다. 겹친 삼각형끼리
/// 비탈이 교차하면서 앞뒤로 늘어선 능선도 저절로 생긴다.
///
/// 방위만 넣으면 같은 높이가 나오고, 봉우리 사이 거리를 360도로 감아 재므로
/// 북쪽을 한 바퀴 돌아 제자리로 와도 이음매가 보이지 않는다.
double ridgeAltitudeDegrees(double azimuthDegrees, {int layer = 0}) {
  final spec = ridgeLayers[layer];
  // 봉우리 사이가 완전히 꺼지면 능선이 땅에 묻혀 끊겨 보인다.
  var altitude = spec.baseDegrees * 0.3;

  for (final peak in _ridgePeaks[layer]) {
    var gap = (azimuthDegrees - peak.azimuthDegrees).abs() % 360;
    if (gap > 180) gap = 360 - gap;
    if (gap >= peak.halfWidthDegrees) continue;
    final slope = peak.heightDegrees * (1 - gap / peak.halfWidthDegrees);
    if (slope > altitude) altitude = slope;
  }

  // 비탈이 자로 그은 듯 곧으면 종이를 오린 것처럼 보인다. 잔물결로 흐트러뜨린다.
  final ripple =
      0.22 * math.sin(31 * degreesToRadians(azimuthDegrees) + spec.phase);
  return math.max(0.25, altitude + ripple);
}

class SkyPainter extends CustomPainter {
  const SkyPainter({
    required this.snapshot,
    required this.orientation,
    required this.fieldOfViewDegrees,
    this.featuredConstellation,
  });

  final SkySnapshot snapshot;
  final DeviceOrientation orientation;
  final double fieldOfViewDegrees;
  final Constellation? featuredConstellation;

  @override
  void paint(Canvas canvas, Size size) {
    final background = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -0.3),
        radius: 1.15,
        colors: [Color(0xFF101B35), Color(0xFF02050C)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, background);

    // 하늘과 땅을 같은 카메라로 그린다. 기기를 비틀면 화면 속 지평선이 그만큼
    // 반대로 돌아, 창밖의 실제 지평선과 계속 겹쳐 보인다.
    final projection = SkyProjection(
      camera: orientation,
      size: size,
      fieldOfViewDegrees: fieldOfViewDegrees,
    );

    final ground = projection.groundRegion();
    _drawAzimuthGrid(canvas, projection);
    _drawGround(canvas, ground);
    _drawHorizon(canvas, ground);

    final stars = StarCatalog.stars;
    final positions = snapshot.starPositions;
    final projectedByHr = <int, ProjectedPoint>{};
    final visible = <int>[];
    for (var i = 0; i < stars.length; i++) {
      // 지평선 아래는 투영을 시도하지도 않는다. 비교 한 번으로 절반이 걸러진다.
      if (positions[i].altitudeDegrees < 0) continue;
      final point = projection.project(positions[i]);
      if (point == null) continue;
      projectedByHr[stars[i].hr] = point;
      visible.add(i);
    }

    _drawConstellations(canvas, projectedByHr);
    _drawStars(canvas, visible, projectedByHr);
    _drawFeaturedConstellation(canvas, projectedByHr);
    _drawMoon(canvas, projection);
    _drawSun(canvas, projection);
    // 산은 눈앞의 실루엣이라 천체 위에 얹는다. 다만 방위 표시는 읽혀야 하므로
    // 그 앞에 둔다.
    _drawRidge(canvas, projection, ground);
    _drawCardinalMarkers(canvas, projection);
    _drawCrosshair(canvas, size);
  }

  void _drawAzimuthGrid(Canvas canvas, SkyProjection projection) {
    final paint = Paint()
      ..color = const Color(0xFF4C6B91).withValues(alpha: 0.12)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;
    for (var altitude = 15.0; altitude <= 75; altitude += 15) {
      canvas.drawPath(_sampleAltitudePath(projection, altitude), paint);
    }
  }

  /// 지평선 아래를 땅으로 덮는다. 하늘과 확실히 구분돼야 어느 쪽이 위인지
  /// 한눈에 들어오므로, 파란 하늘보다 어둡고 채도가 낮은 색을 쓴다.
  ///
  /// 능선 실루엣을 이 위에 얹으므로, 그보다는 밝아야 산이 드러난다.
  void _drawGround(Canvas canvas, GroundRegion ground) {
    if (ground.polygon.isEmpty) return;

    final path = Path()..addPolygon(ground.polygon, true);
    // 그라데이션을 지평선의 법선 방향으로 깔면 기기를 기울여도 결이 지평선과
    // 나란하게 유지된다. 화면 세로로 깔면 기울일 때 어긋나 보인다.
    final anchor = ground.hasHorizon
        ? Offset.lerp(ground.horizonStart, ground.horizonEnd, 0.5)!
        : path.getBounds().center;
    final depth = _groundGradientDepth(path.getBounds());

    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          anchor,
          anchor - ground.skywardDirection * depth,
          // 지평선 가까이가 조금 밝고, 발치로 갈수록 어둠에 잠긴다.
          const [Color(0xFF121A26), Color(0xFF080D14), Color(0xFF03050A)],
          const [0.0, 0.45, 1.0],
        ),
    );
  }

  /// 지평선 위로 낮게 깔린 능선.
  ///
  /// 능선은 화면이 아니라 방위에 묶여 있다. 화면 좌표에 고정하면 하늘을 둘러볼
  /// 때 산만 제자리에 남아 배경지처럼 보인다. 방위에 묶어 두면 다른 천체와
  /// 똑같이 흘러가고, 기기를 비틀어도 지평선과 함께 기운다.
  ///
  /// 별보다 나중에 그린다. 산은 눈앞의 실루엣이라 낮은 별을 가리는 쪽이 맞다.
  void _drawRidge(
    Canvas canvas,
    SkyProjection projection,
    GroundRegion ground,
  ) {
    if (!ground.hasHorizon) return;

    final skyward = ground.skywardDirection;
    // 능선 아래를 화면 밖까지 확실히 덮을 길이.
    final depth = projection.size.longestSide * 2;
    final footSpan = _ridgeFootSpanDegrees * projection.pixelsPerDegree;

    // 먼 산부터 그린다. 나중에 그린 앞 산이 뒤를 가려 거리감이 생긴다.
    for (var layer = 0; layer < ridgeLayers.length; layer++) {
      final spec = ridgeLayers[layer];

      for (final run in _ridgeRuns(projection, layer: layer)) {
        final crest = [for (final sample in run) sample.crest];

        final silhouette = Path()..addPolygon(crest, false);
        // 양 끝을 옆으로 한참 뺀 뒤 발치까지 내려 닫는다.
        //
        // 곧장 아래로 닫으면 구간이 끊긴 자리에 절벽 같은 세로 단면이 생긴다.
        // 시야 가장자리에서는 투영이 발산해 구간이 갈라지므로, 닫는 모서리를
        // 화면 밖으로 밀어내야 그 이음매가 보이지 않는다.
        final side = _sideDirection(crest, skyward);
        final tail = crest.last + side * depth;
        final head = crest.first - side * depth;
        silhouette
          ..lineTo(tail.dx, tail.dy)
          ..lineTo(tail.dx - skyward.dx * depth, tail.dy - skyward.dy * depth)
          ..lineTo(head.dx - skyward.dx * depth, head.dy - skyward.dy * depth)
          ..lineTo(head.dx, head.dy)
          ..close();

        // 마루에서 발치로 갈수록 어두워진다. 단색으로 칠하면 산이 평평한
        // 검정 덩어리로 보인다.
        final top = _highest(crest, skyward);
        canvas.drawPath(
          silhouette,
          Paint()
            ..shader = ui.Gradient.linear(top, top - skyward * footSpan, [
              spec.body,
              _footColor(spec.body),
            ]),
        );

        _drawSnowCaps(canvas, run, spec, skyward);

        // 하늘과 맞닿는 선. 실루엣만 있으면 능선 끝이 배경에 뭉개진다.
        canvas.drawPath(
          Path()..addPolygon(crest, false),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0
            ..color = spec.snow.withValues(alpha: 0.3),
        );
      }
    }
  }

  /// 설선 위로 솟은 조각마다 흰 봉우리를 얹는다.
  ///
  /// 눈을 능선 전체에 고르게 입히면 산이 아니라 안개 띠가 된다. 설선을 넘은
  /// 구간만 따로 떼어 칠해야 높은 봉우리 끝에만 흰 삼각형이 남는다.
  void _drawSnowCaps(
    Canvas canvas,
    List<_RidgeSample> run,
    RidgeLayer spec,
    Offset skyward,
  ) {
    var start = 0;
    while (start < run.length) {
      if (!run[start].snowy) {
        start++;
        continue;
      }
      var end = start;
      while (end + 1 < run.length && run[end + 1].snowy) {
        end++;
      }

      // 마루를 따라갔다가 설선을 따라 되돌아와 닫는다.
      final cap = <Offset>[
        for (var i = start; i <= end; i++) run[i].crest,
        for (var i = end; i >= start; i--) run[i].snowLine,
      ];
      if (cap.length > 3) {
        final top = _highest(cap, skyward);
        // 봉우리 위쪽 절반은 고르게 희고, 설선에 닿으면서 바위 색으로 풀린다.
        // 꼭대기부터 줄곧 옅어지게 하면 눈이 아니라 안개처럼 번진다.
        final span = math.max(
          1.0,
          _along(top, skyward) - _lowestAlong(cap, skyward),
        );
        canvas.drawPath(
          Path()..addPolygon(cap, true),
          Paint()
            ..shader = ui.Gradient.linear(
              top,
              top - skyward * span,
              [spec.snow, spec.snow, spec.body],
              const [0.0, 0.5, 1.0],
            ),
        );
        // 눈 얹힌 마루만 또렷하게. 능선 전체를 밝히면 봉우리가 묻힌다.
        canvas.drawPath(
          Path()..addPolygon([
            for (var i = start; i <= end; i++) run[i].crest,
          ], false),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = spec.snow.withValues(alpha: 0.85),
        );
      }

      start = end + 1;
    }
  }

  /// 화면에 걸친 능선을 끊기지 않는 구간들로 끊어 낸다.
  ///
  /// 방위를 한 바퀴 훑다 보면 시야 밖으로 나갔다 들어오는데, 그 사이를 이으면
  /// 화면을 가로지르는 엉뚱한 선이 생긴다.
  List<List<_RidgeSample>> _ridgeRuns(
    SkyProjection projection, {
    int layer = 0,
  }) {
    final spec = ridgeLayers[layer];
    final runs = <List<_RidgeSample>>[];
    var current = <_RidgeSample>[];
    Offset? previous;

    // 한 바퀴의 시작점을 등 뒤에 둔다. 북쪽에서 끊으면 북쪽을 볼 때마다 화면
    // 한가운데에 이음매가 생겨, 좌우 구간의 그라데이션이 어긋나 보인다.
    final origin = orientation.azimuthDegrees + 180;
    for (var offset = 0.0; offset <= 360; offset += ridgeSampleDegrees) {
      final azimuth = origin + offset;
      final altitude = ridgeAltitudeDegrees(azimuth, layer: layer);
      final point = projection.project(
        HorizontalCoordinate(
          altitudeDegrees: altitude,
          azimuthDegrees: azimuth,
        ),
      );
      final jumped =
          previous != null &&
          point != null &&
          (point.offset - previous).distance > projection.size.width / 3;

      if (point == null || jumped) {
        if (current.length > 1) runs.add(current);
        current = <_RidgeSample>[];
        previous = null;
        if (point == null) continue;
      }

      // 설선 높이의 같은 방위 점. 눈 조각의 아랫변으로 쓴다.
      final foot = altitude > spec.snowLineDegrees
          ? projection.project(
              HorizontalCoordinate(
                altitudeDegrees: spec.snowLineDegrees,
                azimuthDegrees: azimuth,
              ),
            )
          : null;
      current.add(
        _RidgeSample(
          crest: point.offset,
          snowLine: foot?.offset ?? point.offset,
          snowy: foot != null,
        ),
      );
      previous = point.offset;
    }
    if (current.length > 1) runs.add(current);

    return runs;
  }

  /// 그라데이션이 화면을 다 덮도록 대각선 길이를 쓴다. 지평선이 화면 구석에
  /// 걸쳐 있어도 색이 중간에 끊기지 않는다.
  double _groundGradientDepth(Rect bounds) =>
      math.max(bounds.width, bounds.height) * 1.4 + 1;

  void _drawHorizon(Canvas canvas, GroundRegion ground) {
    final start = ground.horizonStart;
    final end = ground.horizonEnd;
    if (start == null || end == null) return;

    canvas
      ..drawLine(
        start,
        end,
        Paint()
          ..color = const Color(0xFF56A8D8).withValues(alpha: 0.20)
          ..strokeWidth = 5
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      )
      ..drawLine(
        start,
        end,
        Paint()
          ..color = const Color(0xFF9BDCF8).withValues(alpha: 0.7)
          ..strokeWidth = 1.2,
      );
  }

  /// 지평선 위의 8방위 표시. 어디를 보고 있는지 화면 안에서 바로 읽히게 한다.
  void _drawCardinalMarkers(Canvas canvas, SkyProjection projection) {
    for (var azimuth = 0.0; azimuth < 360; azimuth += 45) {
      final point = projection.project(
        HorizontalCoordinate(altitudeDegrees: 0, azimuthDegrees: azimuth),
      );
      if (point == null) continue;

      final label = TextPainter(
        text: TextSpan(
          text: cardinalDirection(azimuth),
          style: TextStyle(
            // 정방위(N/E/S/W)를 사이방위보다 밝게 해 눈이 먼저 잡게 한다.
            color: azimuth % 90 == 0
                ? const Color(0xFFE8F2FF)
                : const Color(0xFF9FB4CE),
            fontSize: azimuth % 90 == 0 ? 13 : 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
            shadows: const [Shadow(color: Colors.black, blurRadius: 5)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      label.paint(
        canvas,
        point.offset - Offset(label.width / 2, label.height / 2),
      );
    }
  }

  Path _sampleAltitudePath(SkyProjection projection, double altitude) {
    final path = Path();
    Offset? previous;
    for (var azimuth = 0.0; azimuth <= 360; azimuth += 2) {
      final point = projection.project(
        HorizontalCoordinate(
          altitudeDegrees: altitude,
          azimuthDegrees: azimuth,
        ),
      );
      if (point == null ||
          (previous != null &&
              (point.offset - previous).distance > projection.size.width / 3)) {
        previous = null;
        continue;
      }
      if (previous == null) {
        path.moveTo(point.offset.dx, point.offset.dy);
      } else {
        path.lineTo(point.offset.dx, point.offset.dy);
      }
      previous = point.offset;
    }
    return path;
  }

  void _drawConstellations(
    Canvas canvas,
    Map<int, ProjectedPoint> projectedByHr,
  ) {
    final paint = Paint()
      ..color = const Color(0xFF75A8D8).withValues(alpha: 0.33)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;
    for (final constellation in ConstellationCatalog.constellations) {
      if (constellation == featuredConstellation) continue;
      // 이름을 놓을 자리를 잡으려고 그리는 김에 별 위치를 모은다.
      final corners = <Offset>{};
      for (final edge in constellation.edges) {
        final from = projectedByHr[edge.fromHr];
        final to = projectedByHr[edge.toHr];
        if (from == null || to == null) continue;
        canvas.drawLine(from.offset, to.offset, paint);
        corners
          ..add(from.offset)
          ..add(to.offset);
      }
      _drawConstellationName(canvas, constellation.koreanName, corners);
    }
  }

  /// 오늘의 목표는 다른 별자리와 명도와 선 굵기를 달리해 한눈에 잡히게 한다.
  void _drawFeaturedConstellation(
    Canvas canvas,
    Map<int, ProjectedPoint> projectedByHr,
  ) {
    final featured = featuredConstellation;
    if (featured == null) return;

    const accent = Color(0xFFFFD996);
    final glow = Paint()
      ..color = accent.withValues(alpha: 0.42)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
    final line = Paint()
      ..color = accent.withValues(alpha: 0.96)
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round;
    final points = <Offset>{};

    for (final edge in featured.edges) {
      final from = projectedByHr[edge.fromHr];
      final to = projectedByHr[edge.toHr];
      if (from == null || to == null) continue;
      canvas
        ..drawLine(from.offset, to.offset, glow)
        ..drawLine(from.offset, to.offset, line);
      points
        ..add(from.offset)
        ..add(to.offset);
    }
    if (points.isEmpty) return;

    for (final point in points) {
      canvas
        ..drawCircle(
          point,
          9,
          Paint()
            ..color = accent.withValues(alpha: 0.36)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
        )
        ..drawCircle(point, 3.2, Paint()..color = const Color(0xFFFFF1CF));
    }

    // 목표 별자리도 기존처럼 지도 안에서 이름을 읽을 수 있게 둔다.
    _drawConstellationName(canvas, featured.koreanName, points);

    if (points.length < 3) return;
    final bounds = Rect.fromPoints(
      Offset(
        points.map((point) => point.dx).reduce(math.min),
        points.map((point) => point.dy).reduce(math.min),
      ),
      Offset(
        points.map((point) => point.dx).reduce(math.max),
        points.map((point) => point.dy).reduce(math.max),
      ),
    ).inflate(15);
    _drawTargetCorners(canvas, bounds, accent);
  }

  void _drawTargetCorners(Canvas canvas, Rect bounds, Color color) {
    final frame = Paint()
      ..color = color.withValues(alpha: 0.78)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    const arm = 11.0;
    for (final (corner, dx, dy) in [
      (bounds.topLeft, 1.0, 1.0),
      (bounds.topRight, -1.0, 1.0),
      (bounds.bottomLeft, 1.0, -1.0),
      (bounds.bottomRight, -1.0, -1.0),
    ]) {
      canvas
        ..drawLine(corner, corner + Offset(arm * dx, 0), frame)
        ..drawLine(corner, corner + Offset(0, arm * dy), frame);
    }
  }

  /// 별자리 이름을 그림의 무게중심에 놓는다.
  ///
  /// 화면 밖으로 절반쯤 걸친 별자리에까지 이름을 붙이면, 보이지도 않는 그림의
  /// 이름이 구석에 떠 있게 된다. 별이 넷 이상 보일 때만 그린다.
  void _drawConstellationName(Canvas canvas, String name, Set<Offset> corners) {
    if (corners.length < 4) return;

    var center = Offset.zero;
    for (final corner in corners) {
      center += corner;
    }
    center /= corners.length.toDouble();

    final label = TextPainter(
      text: TextSpan(
        text: name,
        style: TextStyle(
          // 별 이름보다 흐리게. 별자리 선과 같은 결로 배경처럼 깔린다.
          color: const Color(0xFF9FC4E8).withValues(alpha: 0.5),
          fontSize: 12,
          letterSpacing: 1.4,
          shadows: const [Shadow(color: Colors.black, blurRadius: 5)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    label.paint(canvas, center - Offset(label.width / 2, label.height / 2));
  }

  void _drawStars(
    Canvas canvas,
    List<int> visible,
    Map<int, ProjectedPoint> projectedByHr,
  ) {
    final stars = StarCatalog.stars;
    for (final index in visible) {
      final star = stars[index];
      final offset = projectedByHr[star.hr]!.offset;
      final radius = starRadius(star.magnitude);

      if (star.magnitude < _glowMagnitude) {
        canvas.drawCircle(
          offset,
          radius * 2.6,
          Paint()
            ..color = const Color(0xFFB9DAFF).withValues(alpha: 0.12)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
      canvas.drawCircle(
        offset,
        radius,
        Paint()
          ..color = _starColor(star.magnitude)
              .withValues(alpha: starAlpha(star.magnitude)),
      );
      if (star.magnitude <= _labelMagnitude &&
          StarCatalog.properNames.containsKey(star.hr)) {
        _drawLabel(canvas, offset, StarCatalog.nameOf(star), radius);
      }
    }
  }

  void _drawSun(Canvas canvas, SkyProjection projection) {
    if (snapshot.sun.altitudeDegrees < 0) return;
    final point = projection.project(snapshot.sun);
    if (point == null) return;

    final radius = _discRadius(projection, sunAngularDiameterDegrees);
    canvas.drawCircle(
      point.offset,
      radius * 3.4,
      Paint()
        ..color = const Color(0xFFFFD98A).withValues(alpha: 0.24)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 1.6),
    );
    canvas.drawCircle(
      point.offset,
      radius,
      Paint()..color = const Color(0xFFFFF3C4),
    );
    _drawLabel(canvas, point.offset, '태양', radius);
  }

  void _drawMoon(Canvas canvas, SkyProjection projection) {
    if (snapshot.moon.altitudeDegrees < 0) return;
    final point = projection.project(snapshot.moon);
    if (point == null) return;

    final radius = _discRadius(projection, moonAngularDiameterDegrees);
    canvas.drawCircle(
      point.offset,
      radius * 2.8,
      Paint()
        ..color = const Color(0xFFCBD8F5).withValues(alpha: 0.16)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 1.4),
    );
    // 어두운 면도 지구조로 희미하게 보이므로 완전히 지우지는 않는다.
    canvas.drawCircle(
      point.offset,
      radius,
      Paint()..color = const Color(0xFF39445E).withValues(alpha: 0.85),
    );

    // 밝은 쪽은 태양을 향한다. 달과 '태양 쪽으로 1도 옮긴 점'을 함께 투영해
    // 화면상의 방향을 얻는다. 태양이 화면 뒤라 투영되지 않으면 위쪽으로 둔다.
    final sunward = projection.project(snapshot.moonSunward);
    final angle = sunward == null
        ? -math.pi / 2
        : math.atan2(
            sunward.offset.dy - point.offset.dy,
            sunward.offset.dx - point.offset.dx,
          );

    canvas
      ..save()
      ..translate(point.offset.dx, point.offset.dy)
      ..rotate(angle)
      ..drawPath(
        moonLitPath(radius, snapshot.moonIlluminatedFraction),
        Paint()..color = const Color(0xFFF4F1E6),
      )
      ..restore();

    _drawLabel(canvas, point.offset, '달', radius);
  }

  /// 시직경대로 그리되 화면에서 못 찾을 만큼 작아지지 않게 하한을 둔다.
  /// 화각 60도, 세로 800px 이면 태양·달의 실제 지름은 7px 남짓이다.
  double _discRadius(SkyProjection projection, double angularDiameterDegrees) =>
      math.max(angularDiameterDegrees / 2 * projection.pixelsPerDegree, 7.0);

  Color _starColor(double magnitude) {
    final warmth = ((magnitude + 1.5) / 5).clamp(0.0, 1.0);
    return Color.lerp(
      const Color(0xFFD9EBFF),
      const Color(0xFFFFF1CB),
      warmth,
    )!;
  }

  void _drawLabel(Canvas canvas, Offset offset, String label, double radius) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: Color(0xFFD5E7FA),
          fontSize: 11,
          letterSpacing: 0.2,
          shadows: [Shadow(color: Colors.black, blurRadius: 4)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 110);
    painter.paint(canvas, offset + Offset(radius + 5, -painter.height / 2));
  }

  void _drawCrosshair(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..strokeWidth = 0.8;
    const gap = 4.0;
    const arm = 12.0;
    canvas
      ..drawLine(
        center + const Offset(-arm, 0),
        center + const Offset(-gap, 0),
        paint,
      )
      ..drawLine(
        center + const Offset(gap, 0),
        center + const Offset(arm, 0),
        paint,
      )
      ..drawLine(
        center + const Offset(0, -arm),
        center + const Offset(0, -gap),
        paint,
      )
      ..drawLine(
        center + const Offset(0, gap),
        center + const Offset(0, arm),
        paint,
      )
      ..drawCircle(center, 1.4, paint);
  }

  @override
  bool shouldRepaint(covariant SkyPainter oldDelegate) =>
      !identical(oldDelegate.snapshot, snapshot) ||
      oldDelegate.orientation.azimuthDegrees != orientation.azimuthDegrees ||
      oldDelegate.orientation.altitudeDegrees != orientation.altitudeDegrees ||
      oldDelegate.orientation.rollDegrees != orientation.rollDegrees ||
      oldDelegate.fieldOfViewDegrees != fieldOfViewDegrees ||
      oldDelegate.featuredConstellation != featuredConstellation;
}

/// 등급을 0(한계 등급) ~ 1(가장 밝음) 로 편 값.
///
/// 겉보기 등급은 값이 작을수록 밝고 1등급 차이가 약 2.5배다. 밝기 비를 그대로
/// 화면에 옮기면 1등성 몇 개만 보이고 나머지 5천 개가 사라진다. 등급 자체가
/// 이미 로그 척도이므로 등급에 대해 선형으로 편다.
double magnitudeBrightness(double magnitude) {
  final clamped = magnitude.clamp(_brightestMagnitude, _faintestMagnitude);
  return (_faintestMagnitude - clamped) /
      (_faintestMagnitude - _brightestMagnitude);
}

/// 밝은 별일수록 크게. 지수를 1보다 크게 줘서 밝은 쪽 차이를 벌린다.
double starRadius(double magnitude) =>
    0.5 + 3.9 * math.pow(magnitudeBrightness(magnitude), 1.7);

/// 밝은 별일수록 진하게. 가장 어두운 별도 완전히 사라지지는 않게 하한을 둔다.
double starAlpha(double magnitude) =>
    0.32 + 0.68 * math.pow(magnitudeBrightness(magnitude), 0.8);

/// 원점 기준, +x 쪽이 밝은 달 위상 도형. [fraction] 은 밝은 면 비율(0~1).
///
/// 명암 경계선은 반지름 r 인 원과 x 반지름이 |1-2k|·r 인 타원의 반쪽이 만나
/// 이루는 도형이다. k 가 0.5 보다 작으면 경계가 밝은 쪽으로 파여 초승달이,
/// 크면 반대로 부풀어 볼록달이 된다.
Path moonLitPath(double radius, double fraction) {
  final k = fraction.clamp(0.0, 1.0);
  final path = Path();

  // 오른쪽 반원: 위(-90도) 에서 아래(+90도) 로.
  path.arcTo(
    Rect.fromCircle(center: Offset.zero, radius: radius),
    -math.pi / 2,
    math.pi,
    true,
  );
  // 반달(k=0.5)이면 경계가 직선이라 타원이 납작해진다. 폭 0 은 그려지지 않으므로
  // 아주 얇은 타원으로 남겨 직선처럼 보이게 한다.
  final terminator = Rect.fromCenter(
    center: Offset.zero,
    width: math.max(2 * radius * (1 - 2 * k).abs(), 0.02),
    height: 2 * radius,
  );
  path.arcTo(terminator, math.pi / 2, k < 0.5 ? -math.pi : math.pi, false);
  path.close();
  return path;
}
