/// 직접 선택 가능한 예시 지역.
///
/// 추후 주소 검색 API 결과로 교체되며, 좌표는 지역 중심점 근사값이다.
enum Region {
  seoul('서울', 37.5665, 126.9780),
  gyeonggi('경기', 37.4138, 127.5183),
  incheon('인천', 37.4563, 126.7052),
  gwangju('광주', 35.1595, 126.8526),
  daejeon('대전', 36.3504, 127.3845),
  busan('부산', 35.1796, 129.0756);

  const Region(this.label, this.latitude, this.longitude);

  final String label;
  final double latitude;
  final double longitude;
}

/// 위치 기준 방식.
enum LocationMode {
  /// GPS 기반 현재 위치.
  current,

  /// 사용자가 직접 선택한 지역.
  region,
}

/// 추천 기준 위치.
///
/// UI 는 [displayName] / [detailLabel] 만 사용하고,
/// 좌표는 추후 추천 API 요청 시 사용한다.
class UserLocation {
  const UserLocation._({
    required this.mode,
    this.region,
    this.latitude,
    this.longitude,
    this.resolvedAddress,
  });

  /// 현재 위치 사용. 좌표/주소는 위치 서비스가 채운다.
  const UserLocation.current({
    double? latitude,
    double? longitude,
    String? resolvedAddress,
  }) : this._(
         mode: LocationMode.current,
         latitude: latitude,
         longitude: longitude,
         resolvedAddress: resolvedAddress,
       );

  /// 직접 선택한 지역 사용.
  UserLocation.region(Region region)
    : this._(
        mode: LocationMode.region,
        region: region,
        latitude: region.latitude,
        longitude: region.longitude,
      );

  final LocationMode mode;
  final Region? region;
  final double? latitude;
  final double? longitude;

  /// 현재 위치를 역지오코딩한 주소(예: `서울 마포구 서교동`).
  final String? resolvedAddress;

  bool get isCurrent => mode == LocationMode.current;

  /// 짧은 이름. 예: `현재 위치`, `서울`
  String get displayName => isCurrent ? '현재 위치' : region!.label;

  /// 상세 설명. 예: `서울 마포구 서교동`, `서울 기준`
  String get detailLabel =>
      isCurrent ? (resolvedAddress ?? '현재 위치 기준') : '${region!.label} 기준';

  /// 저장용 표현. 좌표까지 남겨 실제 GPS 값으로 교체해도 그대로 쓸 수 있다.
  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'region': region?.name,
    'latitude': latitude,
    'longitude': longitude,
    'resolvedAddress': resolvedAddress,
  };

  /// 저장된 값에서 복원한다. 형식이 맞지 않으면 `null` 을 돌려준다.
  ///
  /// enum 이름이 바뀐 과거 데이터를 만나도 앱이 죽지 않도록 안전하게 파싱한다.
  static UserLocation? fromJson(Map<String, Object?> json) {
    final mode = LocationMode.values.asNameMap()[json['mode']];
    if (mode == null) return null;

    if (mode == LocationMode.region) {
      final region = Region.values.asNameMap()[json['region']];
      return region == null ? null : UserLocation.region(region);
    }
    return UserLocation.current(
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      resolvedAddress: json['resolvedAddress'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is UserLocation &&
      other.mode == mode &&
      other.region == region &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.resolvedAddress == resolvedAddress;

  @override
  int get hashCode =>
      Object.hash(mode, region, latitude, longitude, resolvedAddress);
}
