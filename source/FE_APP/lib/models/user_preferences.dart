import 'distance_option.dart';
import 'interest_category.dart';
import 'user_location.dart';

/// 온보딩에서 수집한 개인화 설정 묶음.
class UserPreferences {
  const UserPreferences({
    this.interests = const {},
    this.distance = DistanceOption.km10,
    this.location,
  });

  final Set<InterestCategory> interests;
  final DistanceOption distance;
  final UserLocation? location;

  /// 온보딩 3단계를 모두 마쳤는지 여부.
  bool get isComplete => interests.isNotEmpty && location != null;

  /// enum 선언 순서로 정렬된 관심사 목록.
  List<InterestCategory> get sortedInterests =>
      InterestCategory.values.where(interests.contains).toList();

  /// 홈 상단에 표시하는 위치 + 범위 요약. 예: `현재 위치 · 10km 이내`
  String get summaryLabel =>
      '${location?.displayName ?? '위치 미설정'} · ${distance.rangeLabel}';

  /// 저장용 표현.
  Map<String, Object?> toJson() => {
    'interests': sortedInterests.map((c) => c.name).toList(),
    'distance': distance.name,
    'location': location?.toJson(),
  };

  /// 저장된 값에서 복원한다.
  ///
  /// 알 수 없는 항목은 조용히 버려서, 카테고리를 추가하거나 이름을 바꿔도
  /// 기존 사용자의 설정 전체가 날아가지 않게 한다.
  factory UserPreferences.fromJson(Map<String, Object?> json) {
    final names = InterestCategory.values.asNameMap();
    final interests = <InterestCategory>{
      for (final name in (json['interests'] as List<Object?>? ?? const []))
        ?names[name],
    };

    final location = switch (json['location']) {
      final Map<String, Object?> raw => UserLocation.fromJson(raw),
      _ => null,
    };

    return UserPreferences(
      interests: Set.unmodifiable(interests),
      distance:
          DistanceOption.values.asNameMap()[json['distance']] ??
          DistanceOption.km10,
      location: location,
    );
  }

  UserPreferences copyWith({
    Set<InterestCategory>? interests,
    DistanceOption? distance,
    UserLocation? location,
  }) {
    return UserPreferences(
      interests: interests ?? this.interests,
      distance: distance ?? this.distance,
      location: location ?? this.location,
    );
  }
}
