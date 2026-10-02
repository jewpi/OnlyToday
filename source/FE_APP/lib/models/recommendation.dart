import 'package:flutter/material.dart';

import 'interest_category.dart';

/// 홈 화면의 추천 섹션.
///
/// 세 섹션은 성격이 서로 달라 아이콘으로도 구분한다.
/// 끝나감(모래시계) · 막 시작함(깃발) · 오늘 조건이 좋음(해질녘).
enum RecommendationSection {
  /// 오늘 종료 또는 종료 임박 콘텐츠.
  onlyToday('오늘만', '!', '오늘 아니면 놓치는 경험', Icons.hourglass_bottom_rounded),

  /// 오늘 또는 최근 시작한 콘텐츠.
  fromToday('오늘부터', '!', '이제 막 시작한 새로운 경험', Icons.flag_rounded),

  /// 날씨 때문에 오늘이 사실상 마지막 기회인 야외 콘텐츠.
  maybeToday('오늘만', '?', '날씨 때문에 오늘이 마지막 기회', Icons.wb_twilight_rounded);

  const RecommendationSection(this.base, this.mark, this.subtitle, this.icon);

  /// 섹션 성격을 나타내는 아이콘.
  final IconData icon;

  /// 섹션 제목의 본문. 예: `오늘만`
  final String base;

  /// 섹션 제목 끝의 강조 기호. 예: `!`, `?`
  final String mark;

  final String subtitle;

  String get title => '$base$mark';

  static final Map<String, RecommendationSection> _byName = values.asNameMap();

  /// 서버가 보내는 이름(`onlyToday` 등)에서 찾는다. 모르는 값이면 `null`.
  static RecommendationSection? fromName(String? name) => _byName[name];
}

/// 추천 콘텐츠 한 건.
///
/// 서버 응답(`GET /api/v1/recommend`)의 항목 하나와 1:1 대응한다.
class Recommendation {
  const Recommendation({
    required this.id,
    required this.title,
    required this.category,
    required this.place,
    required this.section,
    required this.reason,
    required this.todayScore,
    this.distanceKm,
    this.startDate,
    this.endDate,
    this.badge,
    this.sourceUrl,
    this.imageUrl,
    this.isAiGenerated = false,
    this.isHighlighted = false,
    this.ruleScore,
    this.contentSimilarity,
    this.behaviorPreference,
    this.explicitInterestMatch,
    this.rankerScore,
    this.mlProbability,
    this.weatherAdverse = false,
    this.weatherPenalty = 0,
    this.latitude,
    this.longitude,
  });

  final String id;
  final String title;
  final InterestCategory category;
  final String place;

  /// 기준 위치로부터의 거리(km).
  ///
  /// 천문현상은 전국 공통이라 좌표가 없어 `null` 이다.
  final double? distanceKm;

  final RecommendationSection section;

  /// 개인화 추천 이유 한 줄.
  final String reason;

  /// Today Score (0~100).
  final int todayScore;

  final DateTime? startDate;
  final DateTime? endDate;

  /// 기간 라벨을 서버가 직접 지정할 때 사용(예: `9/9 관측`).
  /// 없으면 [periodLabel] 이 날짜로부터 계산한다.
  final String? badge;

  /// 원문 상세 페이지. 천문현상은 원문이 없어 `null`.
  final String? sourceUrl;

  /// 원본 포스터 또는 오늘만 서버에 저장된 콘텐츠별 AI 대체 이미지 주소.
  ///
  /// 생성 작업이 아직 끝나지 않았거나 비활성이면 `null`일 수 있다.
  final String? imageUrl;

  /// 공식 포스터가 아니라 생성형 AI로 만든 콘텐츠별 대체 이미지인지.
  final bool isAiGenerated;

  /// 중요 배지(강조 표시) 여부.
  final bool isHighlighted;

  /// 개인화 전 규칙 기반 점수. 행동 로그의 학습 문맥으로 함께 보낸다.
  final int? ruleScore;

  /// 계정 행동으로 만든 취향 벡터와 콘텐츠 설명의 코사인 유사도(0~1).
  final double? contentSimilarity;

  final double? behaviorPreference;
  final bool? explicitInterestMatch;

  /// LambdaMART가 계산한 상대 순위 점수. 확률이 아니므로 범위 제한이 없다.
  final double? rankerScore;

  /// 학습 모델이 예측한 긍정 행동 확률(0~1).
  final double? mlProbability;

  /// 비나 폭염 때문에 야외 콘텐츠에 날씨 감점이 적용됐는지 여부.
  final bool weatherAdverse;
  final int weatherPenalty;

  /// 행사 장소의 위도·경도.
  ///
  /// 지도에 핀을 찍을 때 쓴다. 천문현상처럼 장소가 '전국' 인 항목과,
  /// 수집 원본에 좌표가 없던 항목은 `null` 이다.
  final double? latitude;
  final double? longitude;

  /// 지도에 찍을 수 있는 항목인지.
  bool get hasCoordinate => latitude != null && longitude != null;

  /// 거리를 화면에 표시할 수 있는지.
  ///
  /// 천문현상은 전국에서 보이는 것이라 거리가 의미 없다.
  /// 서버가 아직 `0.0` 을 보내는 동안에도 카테고리로 걸러 낸다.
  bool get hasDistance =>
      distanceKm != null && category != InterestCategory.astronomy;

  String? get distanceLabel =>
      hasDistance ? '${distanceKm!.toStringAsFixed(1)}km' : null;

  /// 카드 부제. 거리가 없으면 장소만 보여준다.
  String get placeLabel {
    final distance = distanceLabel;
    return distance == null ? place : '$place · $distance';
  }

  /// 오늘([now]) 기준 종료까지 남은 일수. 종료일이 없으면 `null`.
  int? daysLeft(DateTime now) {
    final end = endDate;
    if (end == null) return null;
    return _dateOnly(end).difference(_dateOnly(now)).inDays;
  }

  /// 오늘 종료이거나 내일 종료면 임박으로 취급한다.
  bool isUrgent(DateTime now) {
    final left = daysLeft(now);
    return left != null && left >= 0 && left <= 1;
  }

  /// 카드에 표시하는 기간 라벨.
  ///
  /// 섹션마다 사용자가 알고 싶은 날짜가 다르다.
  /// '오늘부터'에서는 언제 끝나는지보다 막 시작했다는 사실이 핵심이라,
  /// 같은 항목이라도 어느 섹션에 놓였는지에 따라 다른 쪽을 보여준다.
  String periodLabel(DateTime now) {
    if (badge != null) return badge!;

    final today = _dateOnly(now);
    final startLabel = _startLabel(today);
    final endLabel = _endLabel(today);

    if (section == RecommendationSection.fromToday) {
      return startLabel ?? endLabel ?? '상시';
    }
    return endLabel ?? startLabel ?? '상시';
  }

  /// 종료일 기준 라벨. 종료일이 없거나 한참 남았으면 `null`.
  String? _endLabel(DateTime today) {
    final end = endDate;
    if (end == null) return null;
    final left = _dateOnly(end).difference(today).inDays;
    if (left < 0) return '종료';
    if (left == 0) return '오늘 종료';
    if (left <= 7) return 'D-$left';
    return '~${end.month}.${end.day}';
  }

  /// 시작일 기준 라벨. 시작일이 없거나 한참 지났으면 `null`.
  String? _startLabel(DateTime today) {
    final start = startDate;
    if (start == null) return null;
    final since = today.difference(_dateOnly(start)).inDays;
    if (since == 0) return '오늘 시작';
    if (since > 0 && since <= 7) return '$since일 전 시작';
    if (since < 0) return '${-since}일 후 시작';
    return null;
  }

  /// 서버 응답 항목에서 만든다.
  ///
  /// 카테고리나 섹션이 앱이 모르는 값이면 [FormatException] 을 던진다.
  /// 부르는 쪽에서 그 항목만 건너뛰고 나머지는 살린다.
  factory Recommendation.fromJson(Map<String, Object?> json) {
    final category = InterestCategory.fromName(json['category'] as String?);
    if (category == null) {
      throw FormatException('알 수 없는 category: ${json['category']}');
    }
    final section = RecommendationSection.fromName(json['section'] as String?);
    if (section == null) {
      throw FormatException('알 수 없는 section: ${json['section']}');
    }

    return Recommendation(
      id: json['id']! as String,
      title: json['title']! as String,
      category: category,
      place: (json['place'] as String?) ?? '',
      distanceKm: _toDouble(json['distanceKm']),
      section: section,
      reason: (json['reason'] as String?) ?? '',
      todayScore: (json['todayScore'] as num?)?.round() ?? 0,
      startDate: _toDate(json['startDate']),
      endDate: _toDate(json['endDate']),
      badge: json['badge'] as String?,
      sourceUrl: json['sourceUrl'] as String?,
      imageUrl: json['imageUrl'] as String?,
      isAiGenerated: json['isAiGenerated'] as bool? ?? false,
      isHighlighted: json['isHighlighted'] as bool? ?? false,
      ruleScore: (json['ruleScore'] as num?)?.round(),
      contentSimilarity: _toDouble(json['contentSimilarity']),
      behaviorPreference: _toDouble(json['behaviorPreference']),
      explicitInterestMatch: json['explicitInterestMatch'] as bool?,
      rankerScore: _toDouble(json['rankerScore']),
      mlProbability: _toDouble(json['mlProbability']),
      weatherAdverse: json['weatherAdverse'] as bool? ?? false,
      weatherPenalty: (json['weatherPenalty'] as num?)?.round() ?? 0,
      latitude: _toLatitude(json['lat']),
      longitude: _toLongitude(json['lng']),
    );
  }

  /// 찜 목록에 저장해 두는 표현.
  ///
  /// 찜한 콘텐츠는 내일이면 서버 응답에서 빠질 수 있다.
  /// id 만 저장하면 그때 카드를 그릴 수 없으므로 항목 전체를 남긴다.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'category': category.name,
    'place': place,
    'distanceKm': distanceKm,
    'section': section.name,
    'reason': reason,
    'todayScore': todayScore,
    'startDate': _fromDate(startDate),
    'endDate': _fromDate(endDate),
    'badge': badge,
    'sourceUrl': sourceUrl,
    'imageUrl': imageUrl,
    'isAiGenerated': isAiGenerated,
    'isHighlighted': isHighlighted,
    'lat': latitude,
    'lng': longitude,
    'ruleScore': ruleScore,
    'contentSimilarity': contentSimilarity,
    'behaviorPreference': behaviorPreference,
    'explicitInterestMatch': explicitInterestMatch,
    'rankerScore': rankerScore,
    'mlProbability': mlProbability,
    'weatherAdverse': weatherAdverse,
    'weatherPenalty': weatherPenalty,
  };

  /// 한국 범위(33.0~39.5)를 벗어난 위도는 버린다.
  ///
  /// 수집 원본이 0 이나 빈 값을 넣어 보내는 경우가 있는데, 그대로 믿으면
  /// 핀이 아프리카 앞바다에 찍힌다. 서버 파이프라인과 같은 범위를 쓴다.
  static double? _toLatitude(Object? value) {
    final v = _toDouble(value);
    return v != null && v >= 33.0 && v <= 39.5 ? v : null;
  }

  /// 한국 범위(124.0~132.0)를 벗어난 경도는 버린다.
  static double? _toLongitude(Object? value) {
    final v = _toDouble(value);
    return v != null && v >= 124.0 && v <= 132.0 ? v : null;
  }

  static double? _toDouble(Object? value) => switch (value) {
    final num n => n.toDouble(),
    _ => null,
  };

  /// `2026-09-09` 형태의 날짜. 파싱할 수 없으면 `null`.
  static DateTime? _toDate(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  static String? _fromDate(DateTime? date) => date == null
      ? null
      : '${date.year.toString().padLeft(4, '0')}-'
            '${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}';

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}
