import 'package:flutter/material.dart';

import '../models/recommendation.dart';
import '../screens/detail/detail_screen.dart';
import 'pills.dart';
import 'poster_thumbnail.dart';
import 'pressable.dart';
import 'recommendation_card.dart';

/// 홈 가로 목록의 세로형 카드. 포스터가 얼굴이고 글은 그 아래에 짧게.
///
/// 같은 줄의 카드가 제목 길이와 무관하게 같은 높이를 갖도록 제목·이유 자리를
/// 고정한다. 높이는 [heightFor] 가 글자 크기 설정까지 반영해 계산한다.
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.item,
    required this.now,
    required this.isFavorite,
    required this.onFavoriteToggle,
    this.width,
    this.onTap,
  });

  final Recommendation item;
  final DateTime now;
  final bool isFavorite;
  final VoidCallback onFavoriteToggle;

  /// 카드 폭. `null` 이면 부모 폭(그리드).
  final double? width;

  /// 지정하지 않으면 상세 화면을 연다.
  final VoidCallback? onTap;

  /// 가로 목록에서 쓰는 기본 폭.
  static const double defaultWidth = 164;

  /// 포스터 자리 비율(가로/세로).
  static const double posterAspectRatio = 4 / 5;

  static const double _titleSize = 15;
  static const double _lineSize = 12;

  /// 폭이 [width] 인 카드의 전체 높이.
  ///
  /// 글줄 높이는 글꼴마다 소수점 아래에서 조금씩 달라, 정확히 맞추면 1px
  /// 미만으로 넘칠 수 있다. 끝에 여유를 조금 둔다.
  static double heightFor(BuildContext context, {double width = defaultWidth}) {
    final scaler = MediaQuery.textScalerOf(context);
    return PosterThumbnail.heightFor(width, posterAspectRatio) +
        8 +
        _titleLines(scaler) +
        3 +
        scaler.scale(_lineSize) * 1.4 +
        4 +
        _reasonLines(scaler) +
        8;
  }

  static double _titleLines(TextScaler scaler) =>
      scaler.scale(_titleSize) * 1.3 * 2;

  static double _reasonLines(TextScaler scaler) =>
      scaler.scale(_lineSize) * 1.4 * 2;

  @override
  Widget build(BuildContext context) {
    final fixed = width;
    if (fixed != null) {
      return SizedBox(width: fixed, child: _build(context, fixed));
    }
    return LayoutBuilder(
      builder: (context, constraints) => _build(context, constraints.maxWidth),
    );
  }

  Widget _build(BuildContext context, double width) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final urgent = item.isUrgent(now) || item.isHighlighted;

    return Pressable(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap:
              onTap ?? () => openRecommendationDetail(context, item, now: now),
          borderRadius: BorderRadius.circular(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.onSurface.withValues(alpha: 0.08),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: PosterThumbnail(
                      imageUrl: item.imageUrl,
                      isAiGenerated: item.isAiGenerated,
                      title: item.title,
                      category: item.category,
                      width: width,
                      aspectRatio: posterAspectRatio,
                      borderRadius: 20,
                    ),
                  ),
                  Positioned(
                    top: 10,
                    left: 10,
                    child: PeriodPill(
                      label: item.periodLabel(now),
                      urgent: urgent,
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: FavoriteButton(
                      isFavorite: isFavorite,
                      onPressed: onFavoriteToggle,
                      onDark: true,
                    ),
                  ),
                  Positioned(
                    left: 10,
                    bottom: 10,
                    child: TodayScoreBadge(
                      score: item.todayScore,
                      onDark: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // 글 영역의 높이만 고정해 같은 줄의 카드 높이를 맞추고, 안의
              // 글은 위로 붙인다. 제목이 한 줄이면 장소가 바로 따라온다.
              SizedBox(
                height:
                    _titleLines(scaler) +
                    3 +
                    scaler.scale(_lineSize) * 1.4 +
                    4 +
                    _reasonLines(scaler),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          fontSize: _titleSize,
                          height: 1.3,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.placeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(height: 1.4),
                      ),
                      const SizedBox(height: 4),
                      Flexible(
                        child: Text(
                          item.reason,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.tertiary,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
