import 'package:flutter/material.dart';

/// 사용자가 온보딩에서 선택하는 관심사 카테고리.
///
/// 추천 콘텐츠의 카테고리 필터와 1:1로 대응한다.
enum InterestCategory {
  exhibition('전시', Icons.palette_outlined),
  performance('공연', Icons.music_note_outlined),
  musical('뮤지컬', Icons.theater_comedy_outlined),
  popup('팝업', Icons.storefront_outlined),
  festival('축제', Icons.celebration_outlined),
  sports('스포츠', Icons.sports_baseball_outlined),
  nature('자연', Icons.park_outlined),
  astronomy('천문', Icons.nights_stay_outlined),
  localEvent('지역행사', Icons.location_city_outlined);

  const InterestCategory(this.label, this.icon);

  final String label;
  final IconData icon;

  static final Map<String, InterestCategory> _byName = values.asNameMap();

  /// 서버가 보내는 이름(`exhibition` 등)에서 찾는다. 모르는 값이면 `null`.
  ///
  /// 서버와 앱이 같은 enum name 을 쓰기로 합의했다(BE_TO_FE 2절 ②).
  static InterestCategory? fromName(String? name) => _byName[name];
}
