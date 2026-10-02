import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../astronomy/angle_utils.dart';
import '../astronomy/constellation_guide.dart';
import '../astronomy/projection.dart';
import '../astronomy/sky_snapshot.dart';
import '../models/constellation.dart';
import '../models/device_orientation.dart';
import '../models/horizontal_coordinate.dart';
import '../models/observer_location.dart';
import '../painters/sky_painter.dart';
import '../services/orientation_service.dart';

/// 실제 천구를 그리는 별자리 뷰.
///
/// SkyViewSlot 이 정해 둔 계약(위도·경도·관측 시각)을 그대로 받는다. 관측 지점은
/// 사용자가 온보딩에서 고른 기준 위치에서 오므로 이 위젯은 위치를 직접 구하지
/// 않는다. 높이는 부모가 정한다.
///
/// 겨눈 방향은 오로지 회전 벡터 센서에서 온다. 손으로 끌어 둘러보는 길은 두지
/// 않는다. 폰을 든 방향과 화면 속 하늘이 늘 같아야 창밖의 별과 겹쳐 보인다.
class StarMapView extends StatefulWidget {
  const StarMapView({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.observedAt,
    this.active = true,
    this.onTap,
    this.borderRadius = 24,
  });

  /// 관측 지점 위도.
  final double latitude;

  /// 관측 지점 경도.
  final double longitude;

  /// 관측 시각. 이 시각에서 시작해 1초마다 흐른다.
  final DateTime observedAt;

  /// 별자리 탭이 실제로 보이는 중인지.
  ///
  /// MainShell 이 IndexedStack 으로 탭을 살려 두므로, 이 값이 없으면 다른 탭에
  /// 있는 동안에도 회전 벡터 센서 구독과 1초 시계가 계속 돈다.
  final bool active;

  /// 하늘을 누르면 할 일. null 이면 누름을 받지 않는다.
  ///
  /// 전체화면으로 넘어가는 데 쓴다. 전체화면 안에서는 넘어갈 곳이 없으므로
  /// 그쪽에서는 null 로 둔다.
  final VoidCallback? onTap;

  /// 모서리를 둥글릴 반지름. 전체화면에서는 0 이다.
  final double borderRadius;

  @override
  State<StarMapView> createState() => _StarMapViewState();
}

class _StarMapViewState extends State<StarMapView> with WidgetsBindingObserver {
  final _orientationService = OrientationService();
  StreamSubscription<DeviceOrientation>? _orientationSubscription;
  Timer? _clock;

  late ObserverLocation _observer = _observerFromWidget();
  late DateTime _now = widget.observedAt.toUtc();

  DeviceOrientation _orientation = const DeviceOrientation.initial();
  bool _sensorAvailable = true;
  bool _hasOrientation = false;
  bool _appResumed = true;

  /// 시야각(도). 고정이다. 핀치 확대를 없앴으므로 바뀌지 않는다.
  static const _fieldOfView = 60.0;

  ObserverLocation _observerFromWidget() =>
      ObserverLocation(latitude: widget.latitude, longitude: widget.longitude);

  SkySnapshot? _cachedSnapshot;
  DateTime? _featuredDay;
  Constellation? _featured;

  /// 별 5천 개의 좌표 변환은 시각과 관측지에만 의존한다. 방향이 바뀔 때마다
  /// (센서는 초당 수십 번 온다) 다시 계산하지 않도록 값이 그대로면 재사용한다.
  SkySnapshot _skySnapshot() {
    final cached = _cachedSnapshot;
    if (cached != null && cached.matches(_now, _observer)) return cached;
    return _cachedSnapshot = SkySnapshot.compute(
      dateTime: _now,
      observer: _observer,
    );
  }

  /// 낮에는 오늘 21시의 하늘을 기준으로 고른다. 같은 날짜에는 목표를 고정해
  /// 센서와 시계가 갱신되어도 안내 대상이 갑자기 바뀌지 않게 한다.
  Constellation? _featuredFor(SkySnapshot current) {
    final local = _now.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    if (_featuredDay == day) return _featured;
    final selectionSnapshot = local.hour >= 7 && local.hour < 18
        ? SkySnapshot.compute(
            dateTime: DateTime(local.year, local.month, local.day, 21).toUtc(),
            observer: _observer,
          )
        : current;
    _featured = featuredConstellation(selectionSnapshot);
    _featuredDay = day;
    return _featured;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.active) _activate();
  }

  @override
  void didUpdateWidget(covariant StarMapView oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.latitude != oldWidget.latitude ||
        widget.longitude != oldWidget.longitude) {
      _observer = _observerFromWidget();
      _featuredDay = null;
    }

    if (widget.active != oldWidget.active) {
      if (widget.active && _appResumed) {
        _activate();
      } else {
        _deactivate();
      }
    }
  }

  void _activate() {
    _clock ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now().toUtc());
    });
    _subscribeToOrientation();
  }

  void _deactivate() {
    _clock?.cancel();
    _clock = null;
    _orientationSubscription?.cancel();
    _orientationSubscription = null;
  }

  void _subscribeToOrientation() {
    _orientationSubscription?.cancel();
    _orientationService.reset();
    _hasOrientation = false;
    _orientationSubscription = _orientationService.stream.listen(
      (orientation) {
        if (!mounted) return;
        setState(() {
          _orientation = orientation;
          _sensorAvailable = true;
          _hasOrientation = true;
        });
      },
      onError: (_) {
        if (mounted) setState(() => _sensorAvailable = false);
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      if (widget.active) _activate();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _deactivate();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deactivate();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _skySnapshot();
    final featured = _featuredFor(snapshot);
    final target = featured == null
        ? null
        : constellationCenter(featured, snapshot);
    // 밤하늘은 앱 테마와 무관하게 항상 어둡다. 별이 보여야 하기 때문이다.
    return Theme(
      data: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            final projection = SkyProjection(
              camera: _orientation,
              size: size,
              fieldOfViewDegrees: _fieldOfView,
            );
            final projected = target == null
                ? null
                : projection.project(target);
            final targetInView =
                projected != null &&
                Rect.fromLTWH(
                  24,
                  70,
                  math.max(0, size.width - 48),
                  math.max(0, size.height - (widget.onTap == null ? 245 : 138)),
                ).contains(projected.offset);
            final direction = target == null
                ? null
                : screenDirectionToConstellation(
                    target: target,
                    orientation: _orientation,
                  );
            final beacon =
                widget.onTap == null &&
                    _sensorAvailable &&
                    _hasOrientation &&
                    target != null &&
                    target.altitudeDegrees >= 5 &&
                    !targetInView &&
                    direction != null
                ? _beaconPosition(size, direction)
                : null;
            return GestureDetector(
              key: const Key('sky-map-gesture'),
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: SkyPainter(
                        snapshot: snapshot,
                        // 비틀림을 그대로 넘긴다. 기기를 비틀면 하늘도 지평선도
                        // 함께 반대로 돌아 실제 하늘과 겹쳐 보인다.
                        orientation: _orientation,
                        fieldOfViewDegrees: _fieldOfView,
                        featuredConstellation: featured,
                      ),
                    ),
                  ),
                  if (beacon != null)
                    Positioned(
                      left: beacon.dx - 23,
                      top: beacon.dy - 23,
                      child: _TargetBeacon(direction: direction!),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      children: [
                        _HeadingPanel(
                          orientation: _orientation,
                          sensorAvailable: _sensorAvailable,
                        ),
                        const Spacer(),
                        if (featured != null)
                          widget.onTap != null
                              ? _FeaturedPreview(name: featured.koreanName)
                              : _TargetGuideCard(
                                  name: featured.koreanName,
                                  target: target,
                                  orientation: _orientation,
                                  sensorAvailable: _sensorAvailable,
                                  sensorReady: _hasOrientation,
                                  targetInView: targetInView,
                                ),
                        if (featured == null && widget.onTap != null)
                          const _FullscreenHint(),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// 안내 카드와 상단 방위 패널을 피해 목표 방향 쪽 화면 가장자리에 둔다.
  Offset? _beaconPosition(Size size, Offset direction) {
    if (direction.distance < 1e-5 || size.width < 130 || size.height < 360) {
      return null;
    }
    final area = Rect.fromLTRB(40, 92, size.width - 40, size.height - 210);
    if (area.height <= 0) return null;
    final center = area.center;
    final horizontalDistance = direction.dx >= 0
        ? area.right - center.dx
        : center.dx - area.left;
    final verticalDistance = direction.dy >= 0
        ? area.bottom - center.dy
        : center.dy - area.top;
    final horizontalScale = direction.dx.abs() < 1e-5
        ? double.infinity
        : horizontalDistance / direction.dx.abs();
    final verticalScale = direction.dy.abs() < 1e-5
        ? double.infinity
        : verticalDistance / direction.dy.abs();
    return center + direction * math.min(horizontalScale, verticalScale);
  }
}

class _TargetBeacon extends StatelessWidget {
  const _TargetBeacon({required this.direction});

  final Offset direction;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '별자리 방향',
      child: Transform.rotate(
        angle: math.atan2(direction.dy, direction.dx) + math.pi / 2,
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: const Color(0xEE17263A),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFFFD996), width: 1.3),
            boxShadow: const [
              BoxShadow(color: Color(0x66FFD996), blurRadius: 16),
            ],
          ),
          child: const Icon(
            Icons.navigation_rounded,
            color: Color(0xFFFFD996),
            size: 26,
          ),
        ),
      ),
    );
  }
}

class _HeadingPanel extends StatelessWidget {
  const _HeadingPanel({
    required this.orientation,
    required this.sensorAvailable,
  });

  final DeviceOrientation orientation;
  final bool sensorAvailable;

  @override
  Widget build(BuildContext context) {
    final azimuth = normalizeDegrees(orientation.azimuthDegrees);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF07101D).withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${cardinalDirection(azimuth)}  ${azimuth.round()}°',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
            Text(
              'ALT ${orientation.altitudeDegrees.toStringAsFixed(1)}°',
              style: TextStyle(
                color: Colors.white.withValues(
                  alpha: sensorAvailable ? 0.58 : 0.34,
                ),
                fontSize: 10,
                letterSpacing: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 카드 안에서는 이름과 전체화면 진입만 짧게 보여 준다.
class _FeaturedPreview extends StatelessWidget {
  const _FeaturedPreview({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1422).withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFFFD996).withValues(alpha: 0.36),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.auto_awesome_rounded,
            size: 20,
            color: Color(0xFFFFD996),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '오늘 밤 찾을 별자리',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.58),
                    fontSize: 10,
                  ),
                ),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            '눌러서 찾기',
            style: TextStyle(
              color: Color(0xFFFFD996),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 3),
          const Icon(
            Icons.arrow_outward_rounded,
            color: Color(0xFFFFD996),
            size: 16,
          ),
        ],
      ),
    );
  }
}

/// 관측 가능한 목표가 없을 때도 기존 전체화면 진입 안내는 남긴다.
class _FullscreenHint extends StatelessWidget {
  const _FullscreenHint();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1422).withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.fullscreen, size: 15, color: Colors.white70),
          SizedBox(width: 6),
          Text(
            '눌러서 전체화면',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 11,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _TargetGuideCard extends StatelessWidget {
  const _TargetGuideCard({
    required this.name,
    required this.target,
    required this.orientation,
    required this.sensorAvailable,
    required this.sensorReady,
    required this.targetInView,
  });

  final String name;
  final HorizontalCoordinate? target;
  final DeviceOrientation orientation;
  final bool sensorAvailable;
  final bool sensorReady;
  final bool targetInView;

  @override
  Widget build(BuildContext context) {
    final position = target;
    final belowHorizon = position == null || position.altitudeDegrees < 5;
    final guidance = belowHorizon
        ? '밤하늘에 떠오르면 방향을 안내할게요'
        : !sensorAvailable
        ? '방향 센서를 사용할 수 없어요'
        : !sensorReady
        ? '기기 방향을 읽는 중이에요'
        : targetInView
        ? '찾았어요! 빛나는 선을 따라보세요'
        : directionToConstellation(
            target: position,
            azimuthDegrees: orientation.azimuthDegrees,
            altitudeDegrees: orientation.altitudeDegrees,
          );
    final detail = belowHorizon
        ? '오늘 밤 9시 무렵 하늘을 비춰보세요'
        : '${koreanCardinalDirection(position.azimuthDegrees)} 하늘 · 고도 ${position.altitudeDegrees.round()}°';

    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 460),
        padding: const EdgeInsets.fromLTRB(18, 15, 18, 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xED1C3044), Color(0xF00A1323)],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: const Color(0xFFFFD996).withValues(alpha: 0.36),
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '✦  TONIGHT’S CONSTELLATION',
              style: TextStyle(
                color: Color(0xFFFFD996),
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 23,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              detail,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 13),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFD996).withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    targetInView
                        ? Icons.gps_fixed_rounded
                        : Icons.near_me_rounded,
                    size: 17,
                    color: const Color(0xFFFFD996),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      guidance,
                      style: const TextStyle(
                        color: Color(0xFFFFE8C1),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
