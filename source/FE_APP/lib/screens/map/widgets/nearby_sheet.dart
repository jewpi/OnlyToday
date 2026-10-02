import 'package:flutter/material.dart';

import '../../../models/recommendation.dart';
import '../../../widgets/pills.dart';
import '../../../widgets/poster_thumbnail.dart';

/// 지도 아래에서 끌어 올리는 주변 행사 목록.
///
/// 핀만 있으면 무엇이 있는지 하나씩 눌러 봐야 안다. 가까운 순으로 훑어보고
/// 고르는 편이 빠르다. 목록에서 고르면 그 핀으로 지도가 움직인다.
class NearbySheet extends StatelessWidget {
  const NearbySheet({
    super.key,
    required this.items,
    required this.selectedId,
    required this.onSelect,
    this.now,
    this.bottomPadding = 16,
  });

  final List<Recommendation> items;
  final String? selectedId;
  final ValueChanged<Recommendation> onSelect;

  /// 기간 배지 기준일. 없으면 배지를 그리지 않는다.
  final DateTime? now;

  /// 목록 끝 여백. 떠 있는 독 뒤로 마지막 줄이 숨지 않게 한다.
  final double bottomPadding;

  /// 접었을 때 차지하는 화면 비율.
  ///
  /// 떠 있는 독이 시트 아래 90px 쯤을 덮는다. 그 위로 손잡이·제목과 첫 줄이
  /// 온전히 보여야 접힌 채로도 가장 가까운 곳 하나는 바로 누를 수 있다.
  static const double minSize = 0.3;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return DraggableScrollableSheet(
      initialChildSize: minSize,
      minChildSize: minSize,
      maxChildSize: 0.8,
      snap: true,
      snapSizes: const [minSize, 0.55, 0.8],
      builder: (context, controller) => DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: scheme.onSurface.withValues(alpha: 0.14),
              blurRadius: 40,
              offset: const Offset(0, -12),
            ),
          ],
        ),
        child: ListView.separated(
          controller: controller,
          padding: EdgeInsets.fromLTRB(0, 10, 0, bottomPadding),
          // 손잡이 + 제목이 첫 항목이라 하나 더 센다.
          itemCount: items.length + 1,
          separatorBuilder: (_, _) => const SizedBox.shrink(),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        Icon(
                          Icons.place_rounded,
                          size: 17,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '가까운 순 ${items.length}곳',
                          style: textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
              );
            }

            final item = items[index - 1];
            return _NearbyTile(
              item: item,
              now: now,
              selected: item.id == selectedId,
              onTap: () => onSelect(item),
            );
          },
        ),
      ),
    );
  }
}

class _NearbyTile extends StatelessWidget {
  const _NearbyTile({
    required this.item,
    required this.now,
    required this.selected,
    required this.onTap,
  });

  final Recommendation item;
  final DateTime? now;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final baseDate = now;

    return Material(
      color: selected ? scheme.primaryContainer.withValues(alpha: 0.5) : null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Row(
            children: [
              PosterThumbnail(
                imageUrl: item.imageUrl,
                isAiGenerated: item.isAiGenerated,
                title: item.title,
                category: item.category,
                width: 56,
                borderRadius: 14,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CategoryPill(category: item.category, height: 22),
                        if (baseDate != null) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: PeriodPill(
                              label: item.periodLabel(baseDate),
                              urgent:
                                  item.isUrgent(baseDate) || item.isHighlighted,
                              height: 22,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.placeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
