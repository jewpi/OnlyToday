import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../models/recommendation.dart';
import '../screens/detail/detail_screen.dart';
import 'pills.dart';
import 'poster_thumbnail.dart';
import 'pressable.dart';
import 'recommendation_card.dart';

/// 홈 맨 위의 오늘 1순위 카드.
///
/// 포스터는 세로형인데 카드는 가로형이라 그대로 채우면 제목이 잘린다.
/// 포스터를 흐리게 번져 배경으로 깔고, 원본은 오른쪽에 온전히 세운다.
class HeroCard extends StatelessWidget {
  const HeroCard({
    super.key,
    required this.item,
    required this.now,
    required this.isFavorite,
    required this.onFavoriteToggle,
    this.height = 236,
    this.onTap,
  });

  final Recommendation item;
  final DateTime now;
  final bool isFavorite;
  final VoidCallback onFavoriteToggle;
  final double height;
  final VoidCallback? onTap;

  static const double _posterWidth = 96;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final urgent = item.isUrgent(now) || item.isHighlighted;
    const white = AppColors.white;

    return Pressable(
      scale: 0.985,
      child: Semantics(
        button: true,
        label: '${item.title} 상세 보기',
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: AppColors.mainText.withValues(alpha: 0.18),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: SizedBox(
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _BlurredBackdrop(item: item),
                  // 글자가 놓이는 아래쪽만 어둡게 눌러 흰 글자가 읽히게 한다.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.3, 1],
                        colors: [Color(0x00120F0C), Color(0xE6120F0C)],
                      ),
                    ),
                  ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap:
                          onTap ??
                          () =>
                              openRecommendationDetail(context, item, now: now),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                PeriodPill(
                                  label: item.periodLabel(now),
                                  urgent: urgent,
                                  height: 28,
                                ),
                                const SizedBox(width: 6),
                                TodayScoreBadge(
                                  score: item.todayScore,
                                  onDark: true,
                                ),
                                const Spacer(),
                                FavoriteButton(
                                  isFavorite: isFavorite,
                                  onPressed: onFavoriteToggle,
                                  onDark: true,
                                  size: 36,
                                ),
                              ],
                            ),
                            const Spacer(),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.category.label,
                                        style: textTheme.labelMedium?.copyWith(
                                          color: AppColors.star,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.titleLarge?.copyWith(
                                          color: white,
                                          height: 1.2,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item.placeLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: white.withValues(alpha: 0.74),
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        item.reason,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: white.withValues(alpha: 0.94),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 14),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.35,
                                        ),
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
                                    width: _posterWidth,
                                    borderRadius: 14,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 포스터를 크게 흐려 깐 배경. 이미지가 없으면 대체 포스터를 같은 방식으로.
class _BlurredBackdrop extends StatelessWidget {
  const _BlurredBackdrop({required this.item});

  final Recommendation item;

  @override
  Widget build(BuildContext context) {
    final fallback = Image.asset(
      PosterThumbnail.fallbackAssetFor(
        title: item.title,
        category: item.category,
      ),
      fit: BoxFit.cover,
      cacheWidth: 256,
      errorBuilder: (context, _, _) =>
          const ColoredBox(color: AppColors.nightSurface),
    );
    final url = item.imageUrl;

    final image = url == null || url.isEmpty
        ? fallback
        : CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            // 흐릴 것이라 작게 받아도 된다.
            memCacheWidth: 200,
            placeholder: (context, _) => fallback,
            errorWidget: (context, _, _) => fallback,
          );

    return ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(
          AppColors.mainText.withValues(alpha: 0.32),
          BlendMode.srcATop,
        ),
        // 흐림이 가장자리에서 옅어지지 않도록 조금 키워 깐다.
        child: Transform.scale(scale: 1.15, child: image),
      ),
    );
  }
}
