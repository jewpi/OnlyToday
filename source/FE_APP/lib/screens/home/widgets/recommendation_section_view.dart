import 'package:flutter/material.dart';

import '../../../models/recommendation.dart';
import '../../../services/favorite_store.dart';
import '../../../widgets/poster_card.dart';
import '../../../widgets/recommendation_exposure.dart';
import '../../../widgets/section_header.dart';

/// 홈의 추천 섹션 하나(헤더 + 카드 목록).
///
/// 폰에서는 가로로 넘기는 세로형 카드 줄, 넓은 화면에서는 그리드로 펼친다.
class RecommendationSectionView extends StatelessWidget {
  const RecommendationSectionView({
    super.key,
    required this.section,
    required this.items,
    required this.now,
    required this.requestId,
    this.count,
    this.active = true,
    this.wide = false,
    this.emptyMessage = '조건에 맞는 콘텐츠가 아직 없어요',
  });

  final RecommendationSection section;
  final List<Recommendation> items;
  final DateTime now;
  final String requestId;

  /// 헤더에 보여줄 개수. 히어로로 뺀 항목까지 포함한 전체 수다.
  /// `null` 이면 [items] 길이를 쓴다.
  final int? count;

  final bool active;

  /// 그리드로 펼칠지.
  final bool wide;

  final String emptyMessage;

  static const double _cardGap = 12;
  static const double _listPadding = 20;

  @override
  Widget build(BuildContext context) {
    final total = count ?? items.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: section.base,
          mark: section.mark,
          subtitle: section.subtitle,
          count: total == 0 ? null : total,
          actionLabel: items.isEmpty ? null : '더보기',
          onAction: items.isEmpty
              ? null
              : () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${section.title} 전체 보기는 준비 중이에요')),
                ),
        ),
        if (items.isEmpty)
          _EmptySection(message: emptyMessage)
        else
          ValueListenableBuilder<Set<String>>(
            valueListenable: FavoriteStore.instance.favorites,
            builder: (context, favorites, _) => wide
                ? _Grid(
                    items: items,
                    now: now,
                    requestId: requestId,
                    active: active,
                    favorites: favorites,
                  )
                : _Row(
                    items: items,
                    now: now,
                    requestId: requestId,
                    active: active,
                    favorites: favorites,
                  ),
          ),
      ],
    );
  }

  static Widget _card(
    Recommendation item, {
    required DateTime now,
    required String requestId,
    required bool active,
    required Set<String> favorites,
    double? width,
  }) {
    return RecommendationExposure(
      key: ValueKey('exposure-widget:$requestId:${item.id}'),
      contentId: item.id,
      requestId: requestId,
      active: active,
      child: PosterCard(
        item: item,
        now: now,
        width: width,
        isFavorite: favorites.contains(item.id),
        onFavoriteToggle: () => FavoriteStore.instance.toggle(item),
      ),
    );
  }
}

/// 가로로 넘기는 카드 줄.
class _Row extends StatelessWidget {
  const _Row({
    required this.items,
    required this.now,
    required this.requestId,
    required this.active,
    required this.favorites,
  });

  final List<Recommendation> items;
  final DateTime now;
  final String requestId;
  final bool active;
  final Set<String> favorites;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: PosterCard.heightFor(context),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: RecommendationSectionView._listPadding,
        ),
        itemCount: items.length,
        separatorBuilder: (_, _) =>
            const SizedBox(width: RecommendationSectionView._cardGap),
        itemBuilder: (context, index) => RecommendationSectionView._card(
          items[index],
          now: now,
          requestId: requestId,
          active: active,
          favorites: favorites,
          width: PosterCard.defaultWidth,
        ),
      ),
    );
  }
}

/// 넓은 화면의 그리드. 폭에 맞춰 2~5열.
class _Grid extends StatelessWidget {
  const _Grid({
    required this.items,
    required this.now,
    required this.requestId,
    required this.active,
    required this.favorites,
  });

  final List<Recommendation> items;
  final DateTime now;
  final String requestId;
  final bool active;
  final Set<String> favorites;

  static const double _gap = 16;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: RecommendationSectionView._listPadding,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = (constraints.maxWidth / 200).floor().clamp(2, 5);
          final cellWidth =
              (constraints.maxWidth - _gap * (columns - 1)) / columns;
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: _gap,
              mainAxisSpacing: 20,
              mainAxisExtent: PosterCard.heightFor(context, width: cellWidth),
            ),
            itemCount: items.length,
            itemBuilder: (context, index) => RecommendationSectionView._card(
              items[index],
              now: now,
              requestId: requestId,
              active: active,
              favorites: favorites,
            ),
          );
        },
      ),
    );
  }
}

class _EmptySection extends StatelessWidget {
  const _EmptySection({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        height: 112,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.explore_off_outlined, color: scheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
