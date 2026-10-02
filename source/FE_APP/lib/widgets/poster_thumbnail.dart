import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/constants/app_assets.dart';
import '../models/interest_category.dart';

/// 카드에 붙는 포스터 썸네일.
///
/// 원본 사이트 또는 서버에 캐시된 AI 생성 이미지에서 받는다. 원본은 느리거나
/// 404 가 날 수 있고 일부 콘텐츠에는 이미지가 없다. 그래서 세 가지 상태를
/// 모두 그린다 — 받는 중 · 실패 · 없음. 실제 이미지를 받을 수 없으면 앱에
/// 포함된 AI 생성 카테고리 포스터로 대체해 레이아웃이 흔들리지 않게 한다.
///
/// 포스터는 대개 세로 2:3 이라 가로 썸네일에 넣으면 크게 잘린다.
/// 같은 비율의 자리를 주고 [BoxFit.cover] 로 채운다.
class PosterThumbnail extends StatelessWidget {
  const PosterThumbnail({
    super.key,
    required this.imageUrl,
    required this.title,
    required this.category,
    required this.width,
    this.isAiGenerated = false,
    this.aspectRatio = defaultAspectRatio,
    this.borderRadius = 12,
  });

  /// 포스터 주소. 없으면 AI 생성 카테고리 포스터를 보여준다.
  final String? imageUrl;

  /// 서버가 콘텐츠 이름으로 생성해 저장한 이미지인지.
  final bool isAiGenerated;

  /// 대체 포스터 종류를 고를 때 가장 먼저 확인하는 콘텐츠 이름.
  final String title;

  final InterestCategory category;

  /// 썸네일 가로 길이. 세로는 [aspectRatio] 로 정해진다.
  final double width;

  /// 가로/세로 비율. 기본은 포스터 표준 2:3.
  ///
  /// 홈의 세로 카드처럼 조금 더 넓은 자리(4:5)에 넣을 때 바꾼다. 포스터는
  /// [BoxFit.cover] 로 채우므로 위아래가 조금 잘린다.
  final double aspectRatio;

  final double borderRadius;

  /// 포스터 표준 비율.
  static const double defaultAspectRatio = 2 / 3;

  static double heightFor(
    double width, [
    double aspectRatio = defaultAspectRatio,
  ]) => width / aspectRatio;

  static const _natureKeywords = <String>[
    '유성우',
    '월식',
    '일식',
    '천문',
    '별자리',
    '행성',
    '혜성',
    '오로라',
    '생태',
    '수목원',
    '식물원',
    '자연휴양림',
    '트레킹',
    '등산',
    '캠핑',
  ];
  static const _cultureKeywords = <String>[
    '전시',
    '공연',
    '연극',
    '뮤지컬',
    '콘서트',
    '오페라',
    '무용',
    '발레',
    '영화',
    '상영',
    '예술',
    '미술',
    '박물관',
    '작가',
    '연주',
    '음악회',
    '국악',
  ];
  static const _activityKeywords = <String>[
    '축제',
    '페스티벌',
    '팝업',
    '마켓',
    '체험',
    '경기',
    '야구',
    '축구',
    '농구',
    '배구',
    'e스포츠',
    'esports',
    '게임',
    '대회',
    '플리마켓',
    '박람회',
    '행사',
  ];

  /// 이름에 분명한 단서가 있으면 그것을 우선하고, 없으면 카테고리로 고른다.
  ///
  /// `별빛 음악회`처럼 흔한 공연명까지 자연 행사로 오인하지 않도록 `별`, `달`
  /// 한 글자 키워드는 쓰지 않고 `유성우`, `별자리`처럼 의미가 분명한 말만 쓴다.
  static String fallbackAssetFor({
    required String title,
    required InterestCategory category,
  }) {
    final normalizedTitle = title.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (_containsAny(normalizedTitle, _natureKeywords)) {
      return AppAssets.aiFallbackNature;
    }
    if (_containsAny(normalizedTitle, _cultureKeywords)) {
      return AppAssets.aiFallbackCulture;
    }
    if (_containsAny(normalizedTitle, _activityKeywords)) {
      return AppAssets.aiFallbackActivity;
    }
    return switch (category) {
      InterestCategory.exhibition => AppAssets.aiFallbackCulture,
      InterestCategory.performance => AppAssets.aiFallbackCulture,
      InterestCategory.musical => AppAssets.aiFallbackCulture,
      InterestCategory.nature => AppAssets.aiFallbackNature,
      InterestCategory.astronomy => AppAssets.aiFallbackNature,
      InterestCategory.popup => AppAssets.aiFallbackActivity,
      InterestCategory.festival => AppAssets.aiFallbackActivity,
      InterestCategory.sports => AppAssets.aiFallbackActivity,
      InterestCategory.localEvent => AppAssets.aiFallbackActivity,
    };
  }

  static bool _containsAny(String title, Iterable<String> keywords) =>
      keywords.any(title.contains);

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final url = imageUrl;

    return SizedBox(
      width: width,
      height: heightFor(width, aspectRatio),
      child: ClipRRect(
        borderRadius: radius,
        child: url == null || url.isEmpty
            ? _Fallback(title: title, category: category)
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                imageBuilder: (context, provider) => Stack(
                  fit: StackFit.expand,
                  children: [
                    Image(image: provider, fit: BoxFit.cover),
                    if (isAiGenerated) const _AiBadge(),
                  ],
                ),
                // 원본은 최대 2MB 짜리도 있다. 카드에 보일 크기로만 디코딩해
                // 메모리와 셀룰러 데이터를 아낀다.
                memCacheWidth: _decodeWidth(context),
                fadeInDuration: const Duration(milliseconds: 200),
                placeholder: (context, _) =>
                    _Fallback(title: title, category: category, dimmed: true),
                errorWidget: (context, _, _) =>
                    _Fallback(title: title, category: category),
              ),
      ),
    );
  }

  /// 실제 화면 픽셀 기준으로 디코딩할 가로 크기.
  int _decodeWidth(BuildContext context) =>
      (width * MediaQuery.devicePixelRatioOf(context)).round();
}

/// 이미지가 없거나 못 받았을 때 사용하는 AI 생성 카테고리 포스터.
class _Fallback extends StatelessWidget {
  const _Fallback({
    required this.title,
    required this.category,
    this.dimmed = false,
  });

  final String title;
  final InterestCategory category;

  /// 아직 받는 중인지. 실패와 구분되게 조금 더 흐리게 둔다.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      PosterThumbnail.fallbackAssetFor(title: title, category: category),
      fit: BoxFit.cover,
      cacheWidth: 256,
      errorBuilder: (context, _, _) => _IconFallback(category: category),
    );

    return Semantics(
      image: true,
      excludeSemantics: true,
      label: '${category.label} AI 생성 대체 포스터',
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (dimmed) Opacity(opacity: 0.4, child: image) else image,
          if (!dimmed) const _AiBadge(),
        ],
      ),
    );
  }
}

/// 공식 포스터와 혼동하지 않도록 생성 이미지 위에 항상 붙인다.
class _AiBadge extends StatelessWidget {
  const _AiBadge();

  @override
  Widget build(BuildContext context) => const Positioned(
    right: 4,
    bottom: 4,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Color(0x94000000),
        borderRadius: BorderRadius.all(Radius.circular(5)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(
          'AI',
          style: TextStyle(
            color: Colors.white,
            fontSize: 8,
            height: 1,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ),
  );
}

/// 에셋 자체가 빠진 개발 실수를 만나도 카드가 깨지지 않는 최종 안전망.
class _IconFallback extends StatelessWidget {
  const _IconFallback({required this.category});

  final InterestCategory category;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.primaryContainer,
      child: Center(
        child: Icon(
          category.icon,
          size: 26,
          color: scheme.primary.withValues(alpha: 0.5),
        ),
      ),
    );
  }
}
