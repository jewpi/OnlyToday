import 'dart:async';

import 'package:flutter/material.dart';

import '../core/motion/motion.dart';
import '../models/recommendation.dart';
import '../screens/detail/detail_screen.dart';
import '../services/reliable_interaction_service.dart';
import 'pills.dart';
import 'poster_thumbnail.dart';
import 'pressable.dart';

/// 추천 콘텐츠 카드(가로 한 줄).
///
/// 찜 목록·별자리 탭·지도 시트처럼 세로로 쌓이는 곳에서 쓴다. 홈의 가로
/// 목록은 [PosterCard] 가 맡는다.
///
/// 카드 배경은 흰색으로 두고 기간 임박 배지 · Today Score · 찜 상태에만
/// 주황을 쓴다. 추천 이유는 상자 없이 진한 주황 한 줄로 둔다.
class RecommendationCard extends StatelessWidget {
  const RecommendationCard({
    super.key,
    required this.item,
    required this.isFavorite,
    required this.onFavoriteToggle,
    required this.now,
    this.width,
    this.onTap,
  });

  final Recommendation item;
  final bool isFavorite;
  final VoidCallback onFavoriteToggle;

  /// 기간 라벨 계산 기준 시각.
  final DateTime now;

  /// 고정 폭으로 쓸 때 지정. `null` 이면 부모 폭.
  final double? width;

  /// 카드를 눌렀을 때. 지정하지 않으면 상세 화면을 연다.
  final VoidCallback? onTap;

  /// 포스터 썸네일 가로 길이. 세로는 2:3 비율이라 126 이 된다.
  static const double thumbnailWidth = 84;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final urgent = item.isUrgent(now) || item.isHighlighted;

    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: scheme.onSurface.withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
          if (urgent)
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.12),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _resolveTap(context),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PosterThumbnail(
                  imageUrl: item.imageUrl,
                  isAiGenerated: item.isAiGenerated,
                  title: item.title,
                  category: item.category,
                  width: thumbnailWidth,
                  borderRadius: 16,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: CategoryPill(category: item.category),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: PeriodPill(
                              label: item.periodLabel(now),
                              urgent: urgent,
                            ),
                          ),
                          const Spacer(),
                          FavoriteButton(
                            isFavorite: isFavorite,
                            onPressed: onFavoriteToggle,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium?.copyWith(height: 1.3),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.place_outlined,
                            size: 14,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              // 천문현상은 전국 공통이라 거리를 붙이지 않는다.
                              item.placeLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(
                              item.reason,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.tertiary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TodayScoreBadge(score: item.todayScore),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final pressable = Pressable(child: card);
    if (width == null) return pressable;
    return SizedBox(width: width, child: pressable);
  }

  /// 실제로 연결할 탭 동작. 넘겨받은 것이 있으면 그것을, 없으면 상세 열기.
  VoidCallback _resolveTap(BuildContext context) {
    final customTap = onTap;
    if (customTap == null) {
      return () => openRecommendationDetail(context, item, now: now);
    }
    return () {
      unawaited(
        ReliableInteractionService.instance.recordInteraction(item.id, 'CLICK'),
      );
      customTap();
    };
  }
}

/// Today Score 배지.
///
/// 점수가 신호로 읽히려면 값에 따라 무게가 달라야 한다.
/// [strongThreshold] 이상만 그라데이션으로 채우고 빛이 한 번씩 스치게 해
/// 눈에 띄게 하고, 그 아래는 옅은 배경에 진한 주황 글씨로 조용히 둔다.
/// 모든 카드가 똑같이 강조되면 점수는 장식이 된다.
class TodayScoreBadge extends StatelessWidget {
  const TodayScoreBadge({super.key, required this.score, this.onDark = false});

  /// 이 값 이상이면 강조 표시한다.
  static const int strongThreshold = 88;

  /// 빛이 한 번 스치고 다음까지 기다리는 시간.
  static const Duration _sweepPeriod = Duration(milliseconds: 4200);

  /// 주기 중 실제로 빛이 지나가는 구간의 비율.
  static const double _sweepSpan = 0.26;

  final int score;

  /// 포스터나 밤 배경처럼 어두운 면 위에 놓이는지. 약한 점수를 반투명 검정
  /// 위 흰 글씨로 바꾼다.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final strong = score >= strongThreshold;
    final foreground = strong
        ? scheme.onPrimary
        : onDark
        ? Colors.white
        : scheme.onPrimaryContainer;

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(7, 0, 9, 0),
      child: SizedBox(
        height: 24,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bolt_rounded, size: 14, color: foreground),
            const SizedBox(width: 1),
            Text(
              'Today $score',
              style: textTheme.labelSmall?.copyWith(
                color: foreground,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w700,
                height: 1,
              ),
            ),
          ],
        ),
      ),
    );

    if (!strong) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: onDark
              ? Colors.black.withValues(alpha: 0.45)
              : scheme.primaryContainer,
          borderRadius: BorderRadius.circular(999),
        ),
        child: content,
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.34),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [scheme.primary, scheme.secondary],
            ),
          ),
          // 빛이 스치는 동안 배지만 다시 그리고 카드 전체는 건드리지 않는다.
          child: RepaintBoundary(
            child: AmbientBuilder(
              period: _sweepPeriod,
              // 멈춰 있을 때는 빛이 지나간 뒤의 평상 상태로 둔다.
              staticFrame: 0.7,
              child: content,
              builder: (context, t, child) => Stack(
                children: [
                  ?child,
                  if (t < _sweepSpan)
                    Positioned.fill(child: _Sheen(progress: t / _sweepSpan)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 배지 위를 한 번 스치는 빛.
class _Sheen extends StatelessWidget {
  const _Sheen({required this.progress});

  /// 0 이면 왼쪽 바깥, 1 이면 오른쪽 바깥.
  final double progress;

  @override
  Widget build(BuildContext context) {
    const band = 0.24;
    final center = -0.3 + progress * 1.6;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.34),
            Colors.white.withValues(alpha: 0),
          ],
          // stops 은 오름차순이어야 한다. clamp 해도 순서는 유지된다.
          stops: [
            (center - band).clamp(0.0, 1.0),
            center.clamp(0.0, 1.0),
            (center + band).clamp(0.0, 1.0),
          ],
        ),
      ),
    );
  }
}

/// 찜 버튼. 누르면 하트가 한 번 부풀었다 제자리로 돌아온다.
///
/// [onDark] 면 포스터 위에 놓인 것으로 보고 반투명 흰 원 위에 그린다.
class FavoriteButton extends StatelessWidget {
  const FavoriteButton({
    super.key,
    required this.isFavorite,
    required this.onPressed,
    this.onDark = false,
    this.size = 32,
  });

  final bool isFavorite;
  final VoidCallback onPressed;
  final bool onDark;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final idle = onDark ? Colors.white : scheme.onSurfaceVariant;

    return SizedBox.square(
      dimension: size,
      child: IconButton(
        onPressed: onPressed,
        tooltip: isFavorite ? '찜 해제' : '찜하기',
        padding: EdgeInsets.zero,
        iconSize: 18,
        style: IconButton.styleFrom(
          backgroundColor: onDark
              ? Colors.black.withValues(alpha: 0.28)
              : Colors.transparent,
          shape: const CircleBorder(),
        ),
        icon: TweenAnimationBuilder<double>(
          // 찜 상태가 바뀔 때만 목표값이 바뀌므로, 그때만 움직인다.
          tween: Tween<double>(end: isFavorite ? 1 : 0),
          duration: Motion.medium,
          curve: Curves.easeOut,
          // 중간에 가장 크게 부풀고 양 끝에서 제자리로 돌아오는 포물선.
          builder: (context, t, child) =>
              Transform.scale(scale: 1 + 0.25 * 4 * t * (1 - t), child: child),
          child: Icon(
            isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: isFavorite ? scheme.primary : idle,
          ),
        ),
      ),
    );
  }
}
