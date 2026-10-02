import 'package:flutter/material.dart';

import '../../models/recommendation.dart';
import '../../services/favorite_store.dart';
import '../../services/recommendation_store.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/entrance.dart';
import '../../widgets/recommendation_card.dart';
import '../../widgets/tab_header.dart';

/// 찜 탭. 찜한 콘텐츠가 없으면 Empty State 를 보여준다.
///
/// 찜은 항목 전체를 저장해 두므로, 서버 추천 목록에서 빠진 뒤에도 남아 있다.
class FavoriteScreen extends StatelessWidget {
  const FavoriteScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ValueListenableBuilder<List<Recommendation>>(
          valueListenable: FavoriteStore.instance.items,
          builder: (context, items, _) {
            // 기간 라벨은 서버가 계산한 '오늘'을 기준으로 삼는다.
            final now =
                RecommendationStore.instance.value.feed?.baseDate ??
                DateTime.now();
            final bottom = MediaQuery.paddingOf(context).bottom;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TabHeader(
                  eyebrow: '저장한 경험',
                  title: '찜',
                  subtitle: items.isEmpty ? null : '${items.length}개 저장됨',
                ),
                Expanded(
                  child: items.isEmpty
                      ? const EmptyState(
                          icon: Icons.favorite_border_rounded,
                          title: '아직 찜한 경험이 없어요',
                          description:
                              '마음에 드는 경험의 하트를 눌러\n나중에 다시 볼 수 있게 저장해보세요',
                        )
                      : ListView.separated(
                          padding: EdgeInsets.fromLTRB(20, 4, 20, bottom + 12),
                          itemCount: items.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final item = items[index];
                            // 등장 지연을 무한정 늘리면 아래쪽 카드가 늦게 뜬다.
                            return Entrance.at(
                              index.clamp(0, 5),
                              child: RecommendationCard(
                                item: item,
                                now: now,
                                isFavorite: true,
                                onFavoriteToggle: () =>
                                    FavoriteStore.instance.toggle(item),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
