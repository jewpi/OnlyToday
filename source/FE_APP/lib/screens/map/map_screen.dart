import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
// 카카오 SDK 의 Route 는 Navigator 의 Route 와 이름이 겹친다.
// 그 하나만 접두사로 떼어 두고 나머지는 그대로 쓴다.
import 'package:kakao_map_sdk/kakao_map_sdk.dart' hide Route;
import 'package:kakao_map_sdk/kakao_map_sdk.dart' as kmap show Route;

import '../../core/config/map_config.dart';
import '../../core/theme/app_theme.dart';
import '../../models/interest_category.dart';
import '../../models/recommendation.dart';
import '../../models/user_preferences.dart';
import '../../services/directions_service.dart';
import '../../services/favorite_store.dart';
import '../../services/location_service.dart';
import '../../services/map_route_requests.dart';
import '../../services/preferences_store.dart';
import '../../services/recommendation_store.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/poster_thumbnail.dart';
import '../../widgets/recommendation_card.dart';
import '../../widgets/selectable_chip.dart';
import 'widgets/event_marker.dart';
import 'widgets/map_controls.dart';
import 'widgets/nearby_sheet.dart';

/// 지도 탭.
///
/// 홈이 이미 받아 둔 추천 목록을 좌표가 있는 것만 골라 핀으로 찍는다.
/// 탭을 옮겼다고 서버를 다시 부르지 않는다.
///
/// 지도는 카카오맵 네이티브 SDK 를 플랫폼 뷰로 띄운다. 국내 행사만 다루는
/// 앱이라 국내 지명·도로 표기가 정확한 쪽이 낫고, 길찾기도 같은 계정의
/// REST 키로 바로 붙는다.
///
/// 핀은 위젯이 아니라 네이티브 Poi 다. 그래서 위젯 트리에 나타나지 않고,
/// 위젯을 그림으로 구워([KImage.fromWidget]) 아이콘으로 넘긴다. 디자인은
/// [EventMarker] 그대로 두고 그리는 방법만 바뀐 것이다.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  /// 기준 위치가 없을 때 보여줄 좌표(서울 시청).
  static const LatLng _fallbackCenter = LatLng(37.5665, 126.9780);

  static const int _minZoom = 6;
  static const int _maxZoom = 18;

  /// 지도를 처음 열 때의 배율. 도심에서 몇 정거장 범위가 들어온다.
  static const int _initialZoom = 13;

  KakaoMapController? _controller;

  /// 선택된 핀의 항목 id. `null` 이면 아무것도 안 골랐다.
  String? _selectedId;

  /// 카테고리 필터. `null` 이면 전체.
  InterestCategory? _filter;

  /// 단말 GPS 로 잡은 지금 위치. 기준 위치와 다를 수 있다.
  LatLng? _currentLocation;
  bool _locating = false;

  /// 현재 배율. 확대·축소 버튼을 잠글지 판단한다.
  ///
  /// 카메라가 실제로 멈춘 뒤에 오는 값([KakaoMap.onCameraMoveEnd])으로
  /// 맞추되, 버튼을 누른 순간에도 바로 반영한다. 왕복을 기다리면 연타할 때
  /// 버튼이 한 박자 늦게 잠긴다.
  int _zoom = _initialZoom;

  /// 지도에 올린 핀. 추천 id 로 찾는다.
  final Map<String, Poi> _pois = {};
  final Map<String, Recommendation> _pinnedItems = {};
  Poi? _originPoi;
  Poi? _currentPoi;
  Polygon? _radiusShape;
  kmap.Route? _routeShape;

  /// 구워 둔 핀 그림. 같은 모양을 매번 다시 그리지 않는다.
  final Map<String, PoiStyle> _styles = {};

  /// 핀에 넣을 포스터. 추천 id 로 찾는다.
  ///
  /// 값이 `null` 인 항목은 '받아 봤지만 없더라'는 뜻이다. 그래야 실패한
  /// 주소를 핀을 다시 그릴 때마다 또 받으러 가지 않는다.
  final Map<String, ui.Image?> _posters = {};

  /// 지금 그려져 있는 오버레이가 어떤 입력으로 만들어졌는지.
  String? _overlaySignature;

  /// 지도 영역의 높이. 로고·축척을 주변 시트 위로 올릴 때 쓴다.
  double _mapHeight = 0;

  /// 로고·축척을 지금 위치로 옮긴 근거.
  String? _guiSignature;

  /// 기준 위치와 핀이 모두 들어오도록 처음 한 번 화면을 맞춘다.
  String? _fittedSignature;

  /// 길찾기 결과. `null` 이면 경로를 안 그린 상태다.
  RouteResult? _route;

  bool _routing = false;
  String? _routeError;

  /// 지도를 띄우지 못한 이유. `null` 이면 정상이다.
  ///
  /// 가장 흔한 것은 앱 키 인증 실패(401)다. 콘솔에 이 빌드의 패키지명·키 해시가
  /// 등록되지 않았거나 카카오맵을 켜 두지 않은 경우인데, 빈 화면만 남으면
  /// 고장으로 보인다.
  String? _mapError;

  /// 상세 시트를 닫은 뒤에 길찾기를 걸 대상.
  ///
  /// 시트가 닫히면 보통 선택을 놓지만, 길찾기를 누른 것이라면 선택을 유지해야
  /// 경로와 핀이 같이 남는다.
  Recommendation? _pendingRoute;

  /// 오버레이 작업을 한 줄로 세운다.
  ///
  /// 핀을 올리고 내리는 일은 모두 플랫폼 채널 왕복이다. 겹쳐 부르면 순서가
  /// 뒤집혀 지운 핀이 되살아나거나 같은 id 로 두 번 올리게 된다.
  Future<void> _work = Future<void>.value();

  @override
  void initState() {
    super.initState();
    // 상세 화면이 길찾기를 걸어 두고 이 탭으로 넘어올 수 있다.
    MapRouteRequests.instance.pending.addListener(_consumeRouteRequest);
  }

  @override
  void dispose() {
    MapRouteRequests.instance.pending.removeListener(_consumeRouteRequest);
    // 네이티브 뷰는 위젯이 사라질 때 같이 정리된다. 남은 작업만 끊어 둔다.
    _controller = null;
    super.dispose();
  }

  /// 다른 화면이 걸어 둔 길찾기 요청을 받아 핀을 고르고 경로를 그린다.
  ///
  /// 지도가 아직 준비되지 않았으면 그대로 두고, [_onMapReady] 가 다시 부른다.
  void _consumeRouteRequest() {
    if (!mounted || _controller == null) return;
    final item = MapRouteRequests.instance.take();
    if (item == null || !item.hasCoordinate) return;

    final previous = _selectedId;
    final target = math.max(_zoom, 14);
    setState(() {
      // 필터에 가려 핀이 없으면 고를 수 없으니 전체로 되돌린다.
      _filter = null;
      _selectedId = item.id;
      _zoom = target;
    });
    _enqueue(() async {
      await _restyle([previous, item.id]);
      await _controller?.moveCamera(
        CameraUpdate.newCenterPosition(
          LatLng(item.latitude!, item.longitude!),
          zoomLevel: target,
        ),
      );
    });
    unawaited(_findRoute(item));
  }

  Future<void> _enqueue(Future<void> Function() task) {
    final next = _work
        .then((_) async {
          if (!mounted || _controller == null) return;
          await task();
        })
        .catchError((Object error) {
          // 지도를 못 그렸다고 탭 전체를 죽일 일은 아니다.
          debugPrint('지도 오버레이 갱신 실패: $error');
        });
    _work = next;
    return next;
  }

  LatLng _origin(UserPreferences prefs) {
    final location = prefs.location;
    if (location?.latitude == null || location?.longitude == null) {
      return _fallbackCenter;
    }
    return LatLng(location!.latitude!, location.longitude!);
  }

  // ───────────────────────── 핀 그림 ─────────────────────────

  /// 위젯을 그림으로 굽는다.
  ///
  /// [KImage.fromWidget] 은 위젯을 따로 렌더링하므로 앱의 위젯 트리와 이어져
  /// 있지 않다. `Theme.of` 가 닿을 조상이 없어서 여기서 직접 씌워 준다.
  static Widget _paintable(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: Theme(data: AppTheme.light, child: child),
  );

  Future<PoiStyle> _style(
    String key,
    Widget marker,
    Size size,
    KPoint anchor,
  ) async {
    final cached = _styles[key];
    if (cached != null) return cached;

    final style = PoiStyle(
      icon: await KImage.fromWidget(_paintable(marker), size, context: context),
      anchor: anchor,
      // 크기를 두 번 키우지 않기 위해 꺼 둔다.
      //
      // 플러그인의 안드로이드 쪽이 비트맵을 넘겨받을 때 이미 화면 밀도를
      // 곱해 px 로 만든다(ReferenceTypeConverter.asBitmap).
      // 여기를 켜 두면 네이티브가 그 px 에 밀도를 또 곱해서, 화면 배율이
      // 높은 단말일수록 핀이 터무니없이 커진다.
      applyDpScale: false,
    );
    _styles[key] = style;
    return style;
  }

  /// 핀 원 안에 들어갈 포스터의 가로 픽셀.
  ///
  /// 원은 44dp 라 화면 배율을 넉넉히 잡아도 이 정도면 충분하다. 원본
  /// 그대로 디코딩하면 핀 수십 개에 수백 MB 가 잡힌다.
  static const int _posterWidth = 160;

  /// 행사 핀에 넣을 포스터. 한 번 받은 것은 다시 받지 않는다.
  ///
  /// 주소가 없거나 받지 못하면 카드와 같은 대체 포스터로 채운다. 지도에서만
  /// 회색 원이 뜨면 목록과 달라 보여 오히려 고장처럼 읽힌다.
  Future<ui.Image?> _posterFor(Recommendation item) async {
    if (_posters.containsKey(item.id)) return _posters[item.id];

    final fallback = AssetImage(
      PosterThumbnail.fallbackAssetFor(
        title: item.title,
        category: item.category,
      ),
    );
    final url = item.imageUrl;

    ui.Image? image;
    if (url != null && url.isNotEmpty) {
      image = await _decode(CachedNetworkImageProvider(url));
    }
    image ??= await _decode(fallback);

    if (!mounted) return image;
    _posters[item.id] = image;
    return image;
  }

  /// [provider] 를 핀 크기로 디코딩한다. 실패하면 `null`.
  static Future<ui.Image?> _decode(ImageProvider provider) {
    final completer = Completer<ui.Image?>();
    final stream = ResizeImage(
      provider,
      width: _posterWidth,
    ).resolve(ImageConfiguration.empty);

    late final ImageStreamListener listener;
    void finish(ui.Image? image) {
      if (!completer.isCompleted) completer.complete(image);
      stream.removeListener(listener);
    }

    listener = ImageStreamListener(
      (info, _) => finish(info.image),
      // 원본 사이트에서 직접 받는 주소라 404·타임아웃이 드물지 않다.
      onError: (_, _) => finish(null),
    );
    stream.addListener(listener);

    return completer.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () {
        stream.removeListener(listener);
        return null;
      },
    );
  }

  /// 행사 핀. 꼭짓점이 좌표를 가리키도록 아래 가운데를 기준점으로 잡는다.
  ///
  /// 포스터가 항목마다 다르므로 카테고리가 아니라 항목 단위로 캐시한다.
  Future<PoiStyle> _pinStyle(Recommendation item, bool selected) async {
    final poster = await _posterFor(item);
    return _style(
      'pin:${item.id}:$selected',
      EventMarker(category: item.category, selected: selected, poster: poster),
      EventMarker.sizeOf(selected: selected),
      const KPoint(0.5, 1.0),
    );
  }

  /// 동그란 표시는 가운데가 좌표다.
  Future<PoiStyle> _originStyle() => _style(
    'origin',
    const OriginMarker(),
    const Size(OriginMarker.size, OriginMarker.size),
    const KPoint(0.5, 0.5),
  );

  Future<PoiStyle> _currentStyle() => _style(
    'current',
    const CurrentLocationMarker(),
    const Size(CurrentLocationMarker.size, CurrentLocationMarker.size),
    const KPoint(0.5, 0.5),
  );

  // ─────────────────────── 오버레이 갱신 ───────────────────────

  /// 그려야 할 것이 달라졌을 때만 다시 그린다.
  ///
  /// build 안에서 부르므로 조건 없이 다시 그리면 매 프레임 핀을 지웠다
  /// 올리게 된다.
  void _requestOverlays(
    ColorScheme scheme,
    LatLng origin,
    int? radiusKm,
    List<Recommendation> items,
  ) {
    if (_controller == null) return;

    final signature = [
      origin.latitude,
      origin.longitude,
      radiusKm,
      _currentLocation?.latitude,
      _currentLocation?.longitude,
      for (final item in items) item.id,
    ].join('|');
    if (signature == _overlaySignature) return;
    _overlaySignature = signature;

    _enqueue(() => _drawOverlays(scheme, origin, radiusKm, items));
  }

  /// 색은 호출한 쪽(build)에서 받아 온다. 이 함수는 await 를 여러 번 넘기므로
  /// 안에서 `Theme.of` 를 부르면 이미 사라진 context 를 볼 수 있다.
  Future<void> _drawOverlays(
    ColorScheme scheme,
    LatLng origin,
    int? radiusKm,
    List<Recommendation> items,
  ) async {
    final controller = _controller;
    if (controller == null) return;
    final labels = controller.labelLayer;

    for (final poi in _pois.values) {
      await poi.remove();
    }
    _pois.clear();
    _pinnedItems.clear();

    // 포스터는 한 장씩 기다리면 핀 수만큼 왕복이 직렬로 쌓인다. 먼저 한꺼번에
    // 받아 두면 아래 반복문은 캐시만 읽는다.
    await Future.wait(items.map(_posterFor));
    if (!mounted || _controller == null) return;

    for (final item in items) {
      final poi = await labels.addPoi(
        LatLng(item.latitude!, item.longitude!),
        style: await _pinStyle(item, item.id == _selectedId),
        onClick: () => _select(item),
      );
      _pois[item.id] = poi;
      _pinnedItems[item.id] = item;
    }

    await _originPoi?.remove();
    _originPoi = await labels.addPoi(origin, style: await _originStyle());

    await _currentPoi?.remove();
    _currentPoi = null;
    if (_currentLocation case final point?) {
      _currentPoi = await labels.addPoi(point, style: await _currentStyle());
    }

    final shapes = controller.shapeLayer;
    if (_radiusShape case final shape?) {
      await shapes.removePolygonShape(shape);
    }
    _radiusShape = null;
    if (radiusKm != null) {
      _radiusShape = await shapes.addPolygonShape(
        CirclePoint(radiusKm * 1000.0, origin),
        PolygonStyle(
          scheme.primary.withValues(alpha: 0.07),
          strokeWidth: 1.5,
          strokeColor: scheme.primary.withValues(alpha: 0.5),
        ),
      );
    }
  }

  /// 선택이 바뀐 핀 둘만 다시 칠한다. 전부 지웠다 올리면 지도가 깜빡인다.
  Future<void> _restyle(Iterable<String?> ids) async {
    for (final id in ids.whereType<String>().toSet()) {
      final poi = _pois[id];
      final item = _pinnedItems[id];
      if (poi == null || item == null) continue;
      await poi.changeStyles(await _pinStyle(item, id == _selectedId));
    }
  }

  /// 카카오 로고와 축척을 주변 시트 위로 올린다.
  ///
  /// 로고는 지우거나 계속 가려 둘 수 없다. 가릴 수밖에 없을 때에 한해 위치를
  /// 옮기는 것만 허용된다(카카오맵 SDK 개발 주의사항). 주변 시트는 접힌
  /// 상태에서도 지도 아래쪽을 덮으므로, 시트가 있을 때는 그만큼 띄운다.
  void _requestDefaultGui({required bool sheetVisible}) {
    if (_controller == null || _mapHeight <= 0) return;

    final signature = '$sheetVisible/${_mapHeight.round()}';
    if (signature == _guiSignature) return;
    _guiSignature = signature;

    // 시트를 끌어 올리면 더 가리지만, 그건 사용자가 잠깐 그렇게 둔 것이다.
    // 손을 떼면 돌아오는 자리(minSize)를 기준으로 잡는다.
    final lift = sheetVisible ? _mapHeight * NearbySheet.minSize + 8 : 12.0;

    _enqueue(() async {
      final controller = _controller;
      if (controller == null) return;
      await controller.logo.changePosition(
        const MapGravity(HorizontalAlign.right, VerticalAlign.bottom),
        12,
        lift,
      );
      // 배율 숫자만으로는 거리 감각이 오지 않는다. OSM 을 쓸 때 두었던 축척을
      // 카카오 기본 축척으로 되살린다.
      await controller.scaleBar.changePosition(
        const MapGravity(HorizontalAlign.left, VerticalAlign.bottom),
        12,
        lift,
      );
      await controller.scaleBar.show();
    });
  }

  // ───────────────────────── 카메라 ─────────────────────────

  /// 기준 위치와 핀이 모두 들어오도록 처음 한 번 화면을 맞춘다.
  ///
  /// 행사는 기준 위치에서 몇 km 떨어져 있을 수 있다. 기본 배율로 열면
  /// 내 위치만 보이고 핀은 화면 밖에 있어, 지도가 비어 보인다.
  void _fitToPins(LatLng origin, List<Recommendation> items) {
    if (items.isEmpty || _controller == null) return;
    final signature = items.map((e) => e.id).join(',');
    if (signature == _fittedSignature) return;
    _fittedSignature = signature;

    _enqueue(() async {
      await _controller?.moveCamera(
        CameraUpdate.fitMapPoints([
          origin,
          for (final item in items) LatLng(item.latitude!, item.longitude!),
        ], padding: 48),
      );
    });
  }

  void _zoomBy(int delta) {
    final next = (_zoom + delta).clamp(_minZoom, _maxZoom);
    if (next == _zoom) return;
    setState(() => _zoom = next);
    _enqueue(() async {
      await _controller?.moveCamera(CameraUpdate.zoomTo(next));
    });
  }

  /// 반경을 화면에 담을 만한 배율.
  ///
  /// 배율이 1 오를 때마다 보이는 범위가 절반이 된다. 반경이 두 배가 되면
  /// 배율을 1 내려야 같은 크기로 보인다.
  static int _zoomForRadius(int? radiusKm) {
    if (radiusKm == null) return 9;
    // 10km 에서 12 를 기준으로 삼고 로그 스케일로 맞춘다.
    final zoom = 12 - (math.log(radiusKm / 10) / math.ln2);
    return zoom.round().clamp(7, 15);
  }

  /// 기준 위치와 활동 반경이 한눈에 들어오도록 되돌린다.
  void _recenter(UserPreferences prefs) {
    final target = _zoomForRadius(prefs.distance.km);
    final previous = _selectedId;
    setState(() {
      _selectedId = null;
      _zoom = target;
    });
    _enqueue(() async {
      await _restyle([previous]);
      await _controller?.moveCamera(
        CameraUpdate.newCenterPosition(_origin(prefs), zoomLevel: target),
      );
    });
  }

  /// 단말 GPS 로 지금 있는 곳을 찍는다.
  ///
  /// 탭을 열 때 자동으로 부르지 않는다. 묻지도 않고 권한 창을 띄우면
  /// 사용자는 무엇 때문인지 모른 채 거절하게 된다.
  Future<void> _locate() async {
    setState(() => _locating = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final location = await LocationService.instance.getCurrentLocation();
      if (!mounted) return;

      final lat = location.latitude;
      final lng = location.longitude;
      if (lat == null || lng == null) {
        messenger.showSnackBar(const SnackBar(content: Text('위치를 확인하지 못했어요')));
        return;
      }

      final point = LatLng(lat, lng);
      // 이미 확대해 둔 상태라면 그 배율을 유지한다.
      final target = math.max(_zoom, 15);
      setState(() {
        _currentLocation = point;
        _zoom = target;
      });
      _enqueue(() async {
        await _controller?.moveCamera(
          CameraUpdate.newCenterPosition(point, zoomLevel: target),
        );
      });
    } on LocationUnavailable catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  // ───────────────────────── 선택 ─────────────────────────

  void _select(Recommendation item) {
    final previous = _selectedId;
    final target = math.max(_zoom, 14);
    setState(() {
      _selectedId = item.id;
      _zoom = target;
    });
    _enqueue(() async {
      await _restyle([previous, item.id]);
      await _controller?.moveCamera(
        CameraUpdate.newCenterPosition(
          LatLng(item.latitude!, item.longitude!),
          zoomLevel: target,
        ),
      );
    });
    _showDetail(item);
  }

  void _clearSelection() {
    if (_selectedId == null) return;
    final previous = _selectedId;
    setState(() => _selectedId = null);
    _enqueue(() => _restyle([previous]));
  }

  void _showDetail(Recommendation item) {
    final now = RecommendationStore.instance.value.feed?.baseDate;
    _pendingRoute = null;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Padding(
        // 시트 배경을 투명하게 두어 Scaffold 가 여백을 잡아 주지 않는다.
        // 버튼이 늘면서 제스처 바 영역까지 내려가므로 직접 피해 준다.
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          24 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ValueListenableBuilder<Set<String>>(
              valueListenable: FavoriteStore.instance.favorites,
              builder: (context, favorites, _) => RecommendationCard(
                item: item,
                now: now ?? DateTime.now(),
                isFavorite: favorites.contains(item.id),
                onFavoriteToggle: () => FavoriteStore.instance.toggle(item),
              ),
            ),
            if (item.hasCoordinate) ...[
              const SizedBox(height: 10),
              // 키가 없는 빌드에서는 눌러도 아무 일이 없으므로 아예 안 그린다.
              if (MapConfig.current.canFindRoute)
                FilledButton.icon(
                  onPressed: () {
                    _pendingRoute = item;
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.directions_car_rounded, size: 20),
                  label: const Text('길찾기'),
                ),
            ],
          ],
        ),
      ),
    ).whenComplete(() {
      if (!mounted) return;
      final pending = _pendingRoute;
      _pendingRoute = null;
      if (pending != null) {
        // 길찾기를 누른 것이라면 선택을 놓지 않는다. 경로와 핀이 같이 남아야
        // 어디에서 어디로 가는 길인지 보인다.
        unawaited(_findRoute(pending));
        return;
      }
      _clearSelection();
    });
  }

  // ───────────────────────── 길찾기 ─────────────────────────

  /// 길을 시작할 지점. 지금 위치를 잡아 뒀으면 그쪽이 더 맞다.
  LatLng _routeOrigin(UserPreferences prefs) =>
      _currentLocation ?? _origin(prefs);

  Future<void> _findRoute(Recommendation item) async {
    final prefs = PreferencesStore.instance.notifier.value;
    // 그릴 때는 이미 await 를 여러 번 넘긴 뒤라 context 를 다시 볼 수 없다.
    final scheme = Theme.of(context).colorScheme;
    final origin = _routeOrigin(prefs);
    final destination = LatLng(item.latitude!, item.longitude!);
    setState(() {
      _routing = true;
      _routeError = null;
    });

    try {
      final result = await DirectionsService.instance.findRoute(
        origin: origin,
        destination: destination,
      );
      if (!mounted) return;
      setState(() => _route = result);

      await _enqueue(() async {
        final controller = _controller;
        if (controller == null) return;
        final layer = controller.routeLayer;
        if (_routeShape case final shape?) {
          await layer.removeRoute(shape);
        }
        _routeShape = await layer.addRoute(
          result.points,
          RouteStyle(
            scheme.primary,
            14,
            strokeColor: scheme.surfaceContainerLowest,
            strokeWidth: 3,
          ),
        );
        // 경로 전체가 화면에 들어와야 얼마나 가는 길인지 감이 온다.
        await controller.moveCamera(
          CameraUpdate.fitMapPoints(result.points, padding: 56),
        );
      });
    } on DirectionsException catch (error) {
      if (!mounted) return;
      setState(() => _routeError = error.message);
    } finally {
      if (mounted) setState(() => _routing = false);
    }
  }

  void _clearRoute() {
    setState(() {
      _route = null;
      _routeError = null;
    });
    _enqueue(() async {
      final shape = _routeShape;
      if (shape == null) return;
      await _controller?.routeLayer.removeRoute(shape);
      _routeShape = null;
    });
    _clearSelection();
  }

  // ───────────────────────── 목록 ─────────────────────────

  /// 지도에 찍을 수 있는 항목을 기준 위치에서 가까운 순으로.
  List<Recommendation> _pinned(FeedState state, InterestCategory? filter) {
    final items = [
      for (final item in state.feed?.all ?? const <Recommendation>[])
        if (item.hasCoordinate && (filter == null || item.category == filter))
          item,
    ];
    // 거리를 모르는 항목은 뒤로 민다.
    items.sort(
      (a, b) => (a.distanceKm ?? double.infinity).compareTo(
        b.distanceKm ?? double.infinity,
      ),
    );
    return items;
  }

  /// 지금 지도에 찍을 수 있는 카테고리만 칩으로 보여준다.
  ///
  /// 눌러도 아무것도 안 나오는 칩을 늘어놓을 이유가 없다.
  List<InterestCategory> _availableCategories(FeedState state) {
    final present = <InterestCategory>{
      for (final item in state.feed?.all ?? const <Recommendation>[])
        if (item.hasCoordinate) item.category,
    };
    return InterestCategory.values.where(present.contains).toList();
  }

  @override
  Widget build(BuildContext context) {
    final canShowMap = MapConfig.current.canShowMap;

    return Scaffold(
      body: ValueListenableBuilder<UserPreferences>(
        valueListenable: PreferencesStore.instance.notifier,
        builder: (context, prefs, _) => ValueListenableBuilder<FeedState>(
          valueListenable: RecommendationStore.instance.notifier,
          builder: (context, state, _) {
            final origin = _origin(prefs);
            final pinned = _pinned(state, _filter);
            // 처음 화면 맞추기는 필터와 무관하게 전체 기준으로 한 번만 한다.
            final all = _pinned(state, null);
            _requestOverlays(
              Theme.of(context).colorScheme,
              origin,
              prefs.distance.km,
              pinned,
            );
            _fitToPins(origin, all);

            final categories = _availableCategories(state);
            final media = MediaQuery.paddingOf(context);
            // 지도 위에 떠 있는 요약 알약과 칩 줄이 차지하는 높이.
            // 조작 버튼과 안내는 그 아래에 놓는다.
            final headerTop = media.top + 12;
            final headerHeight = 40.0 + (categories.length < 2 ? 0 : 8 + 48);
            final overlayTop = headerTop + headerHeight + 10;

            return LayoutBuilder(
              builder: (context, constraints) {
                // 로고를 얼마나 올릴지는 지도 영역 높이에 달렸다.
                _mapHeight = constraints.maxHeight;
                _requestDefaultGui(sheetVisible: pinned.isNotEmpty);

                return Stack(
                  children: [
                    // 지도는 상태 표시줄 뒤까지 화면을 다 채운다.
                    Positioned.fill(
                      child: !canShowMap
                          ? const _MapUnavailable(message: '이 빌드에는 지도 키가 없어요')
                          : _mapError != null
                          ? _MapUnavailable(message: _mapError!)
                          : KakaoMap(
                              option: KakaoMapOption(
                                position: origin,
                                zoomLevel: _initialZoom,
                              ),
                              onMapReady: _onMapReady,
                              onMapError: _onMapError,
                              onCameraMoveEnd: (position, _) {
                                if (position.zoomLevel == _zoom) return;
                                if (mounted) {
                                  setState(() => _zoom = position.zoomLevel);
                                }
                              },
                              // 빈 곳을 누르면 고른 것을 놓는다.
                              onTerrainClick: (_, _) => _clearSelection(),
                            ),
                    ),
                    Positioned(
                      top: headerTop,
                      left: 16,
                      right: 16,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SummaryPill(
                            text: pinned.isEmpty
                                ? prefs.summaryLabel
                                : '${prefs.summaryLabel} · ${pinned.length}곳',
                          ),
                          if (categories.length >= 2)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: _CategoryBar(
                                categories: categories,
                                selected: _filter,
                                onChanged: (value) => setState(() {
                                  _filter = value;
                                  _selectedId = null;
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // 지도가 없으면 조작 버튼은 할 일이 없다.
                    if (canShowMap && _mapError == null)
                      Positioned(
                        right: 16,
                        top: overlayTop,
                        child: MapControls(
                          onZoomIn: () => _zoomBy(1),
                          onZoomOut: () => _zoomBy(-1),
                          onRecenter: () => _recenter(prefs),
                          onLocate: _locate,
                          locating: _locating,
                          canZoomIn: _zoom < _maxZoom,
                          canZoomOut: _zoom > _minZoom,
                        ),
                      ),
                    if (_route != null || _routing || _routeError != null)
                      Positioned(
                        left: 16,
                        right: 72,
                        top: overlayTop,
                        child: _RouteNotice(
                          route: _route,
                          loading: _routing,
                          error: _routeError,
                          onClear: _clearRoute,
                        ),
                      )
                    else if (pinned.isEmpty)
                      // 좌표가 하나도 없으면 지도만 덩그러니 남는다.
                      // 왜 비었는지 알려 준다.
                      Positioned(
                        left: 16,
                        right: 72,
                        top: overlayTop,
                        child: _EmptyNotice(
                          loading: state.isInitialLoading,
                          filtered: _filter != null,
                        ),
                      ),
                    if (pinned.isNotEmpty)
                      NearbySheet(
                        items: pinned,
                        selectedId: _selectedId,
                        onSelect: _select,
                        now: state.feed?.baseDate,
                        // 떠 있는 독 뒤로 마지막 줄이 숨지 않게 한다.
                        bottomPadding: media.bottom + 16,
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  void _onMapError(Error error) {
    debugPrint('지도를 띄우지 못했습니다: $error');
    if (!mounted) return;
    setState(() {
      _mapError = error is KakaoAuthError
          ? '지도 앱 키가 승인되지 않았어요'
          : '지도를 불러오지 못했어요';
    });
  }

  void _onMapReady(KakaoMapController controller) {
    _controller = controller;
    _mapError = null;
    // 스타일 id 는 지도(네이티브)에 등록된 것이라, 지도가 다시 만들어지면
    // 들고 있던 id 가 가리키는 것이 없어진다. 캐시를 비워 다시 굽게 한다.
    _styles.clear();
    _pois.clear();
    _pinnedItems.clear();
    _originPoi = null;
    _currentPoi = null;
    _radiusShape = null;
    _routeShape = null;
    _overlaySignature = null;
    _fittedSignature = null;
    _guiSignature = null;
    if (mounted) setState(() {});
    // 지도가 없을 때 들어온 길찾기 요청이 있으면 이제 처리한다.
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeRouteRequest());
  }
}

/// 지도 위에 떠 있는 요약 알약. 기준 위치·범위와 찍힌 곳 수.
class _SummaryPill extends StatelessWidget {
  const _SummaryPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return GlassPanel(
      // 플랫폼 뷰 위에서는 흐림이 먹지 않으므로 반투명 면만 쓴다.
      blur: 0,
      opacity: 0.92,
      padding: const EdgeInsets.fromLTRB(12, 0, 14, 0),
      child: SizedBox(
        height: 40,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.place_rounded, size: 16, color: scheme.primary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleSmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 지도 위 카테고리 필터.
class _CategoryBar extends StatelessWidget {
  const _CategoryBar({
    required this.categories,
    required this.selected,
    required this.onChanged,
  });

  final List<InterestCategory> categories;
  final InterestCategory? selected;
  final ValueChanged<InterestCategory?> onChanged;

  @override
  Widget build(BuildContext context) {
    // 고를 것이 하나뿐이면 필터가 하는 일이 없다.
    if (categories.length < 2) return const SizedBox.shrink();

    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [
          SelectableChip(
            label: '전체',
            selected: selected == null,
            onTap: () => onChanged(null),
          ),
          for (final category in categories) ...[
            const SizedBox(width: 8),
            SelectableChip(
              label: category.label,
              icon: category.icon,
              selected: selected == category,
              onTap: () => onChanged(category),
            ),
          ],
        ],
      ),
    );
  }
}

/// 지도를 띄울 수 없을 때의 자리.
///
/// 지도만 못 그릴 뿐 주변 목록은 그대로 쓸 수 있다. 빈 화면을 두면
/// 고장으로 보이므로 왜 비었는지 적어 둔다.
class _MapUnavailable extends StatelessWidget {
  const _MapUnavailable({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.map_outlined, size: 32, color: scheme.outline),
              const SizedBox(height: 12),
              Text(
                message,
                style: textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                '아래 목록으로 주변 행사를 볼 수 있어요',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 길찾기 상태 안내.
class _RouteNotice extends StatelessWidget {
  const _RouteNotice({
    required this.route,
    required this.loading,
    required this.error,
    required this.onClear,
  });

  final RouteResult? route;
  final bool loading;
  final String? error;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    const modeIcon = Icons.directions_car_rounded;

    final (IconData icon, String message) = switch ((loading, error, route)) {
      (true, _, _) => (modeIcon, '길을 찾는 중이에요'),
      (_, final String reason, _) => (Icons.error_outline_rounded, reason),
      (_, _, final RouteResult found) => (
        modeIcon,
        // 자동차 최단 거리로 뽑은 경로다. 무엇 기준인지 밝혀 두지 않으면
        // 걸어가려는 사용자에게는 틀린 안내로 보인다.
        '차로 최단 ${found.distanceLabel} · ${found.durationLabel}',
      ),
      _ => (modeIcon, '길찾기'),
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(color: scheme.onSurface),
            ),
          ),
          IconButton(
            onPressed: onClear,
            icon: const Icon(Icons.close_rounded, size: 18),
            tooltip: '경로 지우기',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

/// 찍을 좌표가 없을 때의 안내.
class _EmptyNotice extends StatelessWidget {
  const _EmptyNotice({required this.loading, required this.filtered});

  final bool loading;

  /// 카테고리 필터 때문에 비었는지.
  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final message = switch ((loading, filtered)) {
      (true, _) => '주변 행사를 받아오는 중이에요',
      (false, true) => '이 카테고리는 지도에 찍을 곳이 없어요',
      (false, false) => '지도에 찍을 행사 좌표가 아직 없어요',
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(
            loading ? Icons.hourglass_empty_rounded : Icons.place_outlined,
            size: 18,
            color: scheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}
