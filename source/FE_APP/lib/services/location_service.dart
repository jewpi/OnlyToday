import 'package:flutter/widgets.dart' show Locale;
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

import '../models/user_location.dart';

/// 위치를 가져오지 못한 이유. [message] 는 그대로 사용자에게 보여줘도 되는 문구다.
class LocationUnavailable implements Exception {
  const LocationUnavailable(this.message);

  final String message;

  @override
  String toString() => 'LocationUnavailable: $message';
}

/// 위치 조회 인터페이스.
///
/// UI 는 이 인터페이스만 의존한다. 조회에 실패하면 [LocationUnavailable] 을
/// 던진다 — 실패를 숨기고 엉뚱한 좌표를 돌려주면 사용자가 잘못된 위치 기준으로
/// 추천을 받으면서도 그 사실을 모른다.
abstract interface class LocationService {
  /// 앱이 쓰는 구현체. 기본은 실제 GPS 다.
  ///
  /// 위젯 테스트에는 플랫폼 채널이 없어 geolocator 호출이 실패하므로,
  /// 테스트는 setUp 에서 [MockLocationService] 로 바꿔 끼운다.
  static LocationService instance = const GeolocatorLocationService();

  /// 현재 위치를 조회한다. 권한 요청/GPS 처리는 구현체 책임.
  Future<UserLocation> getCurrentLocation();

  /// 직접 선택 가능한 지역 목록을 반환한다.
  Future<List<Region>> getSelectableRegions();
}

/// 단말 GPS 로 현재 위치를 구하고 좌표를 주소로 옮기는 구현.
class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService({
    this.timeLimit = const Duration(seconds: 15),
  });

  final Duration timeLimit;

  @override
  Future<UserLocation> getCurrentLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationUnavailable('휴대폰의 위치 서비스가 꺼져 있어요');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationUnavailable('위치 권한이 차단돼 있어요. 설정에서 허용해주세요');
    }
    if (permission == LocationPermission.denied) {
      throw const LocationUnavailable('위치 권한을 허용해야 현재 위치를 쓸 수 있어요');
    }

    final Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeLimit,
        ),
      );
    } catch (_) {
      // 실내라 위성을 못 잡거나 시간 안에 못 받은 경우다.
      throw const LocationUnavailable('위치를 확인하지 못했어요. 잠시 후 다시 시도해주세요');
    }

    return UserLocation.current(
      latitude: position.latitude,
      longitude: position.longitude,
      resolvedAddress: await _describe(position),
    );
  }

  @override
  Future<List<Region>> getSelectableRegions() async => Region.values;

  /// 좌표를 한국어 주소로 옮긴다.
  ///
  /// 역지오코딩은 네트워크를 타므로 실패할 수 있는데, 그때도 좌표 자체는
  /// 멀쩡하다. 주소만 비우고 위치는 살린다 — 화면은 주소가 없으면
  /// '현재 위치 기준' 으로 대신 표시한다.
  Future<String?> _describe(Position position) async {
    try {
      final places = await Geocoding(locale: const Locale('ko', 'KR'))
          .placemarkFromCoordinates(position.latitude, position.longitude);
      if (places.isEmpty) return null;
      return _formatAddress(places.first);
    } catch (_) {
      return null;
    }
  }
}

/// Placemark 의 행정구역 필드를 큰 단위부터 이어 붙인다.
///
/// 안드로이드 Geocoder 는 나라·기기에 따라 같은 값을 여러 필드에 중복해서
/// 채우거나 일부를 비워둔다. 비어 있지 않은 것만, 중복 없이, 앞의 셋까지만 쓴다.
String? _formatAddress(Placemark place) {
  final parts = <String>[];
  for (final candidate in [
    place.administrativeArea,
    place.locality,
    place.subLocality,
    place.thoroughfare,
  ]) {
    final value = candidate?.trim() ?? '';
    if (value.isEmpty || parts.contains(value)) continue;
    parts.add(value);
  }
  return parts.isEmpty ? null : parts.take(3).join(' ');
}

/// 실제 GPS 없이 고정된 위치를 돌려주는 Mock 구현. 테스트 전용이다.
class MockLocationService implements LocationService {
  const MockLocationService({this.latency = const Duration(milliseconds: 700)});

  final Duration latency;

  @override
  Future<UserLocation> getCurrentLocation() async {
    await Future<void>.delayed(latency);
    return const UserLocation.current(
      latitude: 37.5563,
      longitude: 126.9236,
      resolvedAddress: '서울 마포구 서교동',
    );
  }

  @override
  Future<List<Region>> getSelectableRegions() async => Region.values;
}
