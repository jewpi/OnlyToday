import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../features/sky_map/widgets/star_map_view.dart';
import '../../models/interest_category.dart';
import '../../models/recommendation.dart';
import '../../models/user_preferences.dart';
import '../../services/favorite_store.dart';
import '../../services/preferences_store.dart';
import '../../services/recommendation_store.dart';
import '../../widgets/entrance.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/night_backdrop.dart';
import '../../widgets/recommendation_card.dart';
import '../../widgets/section_header.dart';
import '../../widgets/tab_header.dart';
import '../detail/detail_screen.dart';
import 'sky_fullscreen_page.dart';

/// 별자리 탭. 앱에서 유일하게 어두운 화면이다.
///
/// 화면 구성은 셋이다.
///  1. 밤하늘 뷰 — 실제 천구를 그리는 [StarMapView]
///  2. 오늘 밤 관측 조건 — 지금은 목업, 추후 날씨 API 로 교체
///  3. 오늘 밤 볼 만한 것 — 홈과 같은 응답에서 천문현상만 골라 낸다
class SkyScreen extends StatelessWidget {
  const SkyScreen({super.key, this.active = true});

  /// 이 탭이 실제로 보이는 중인지.
  ///
  /// MainShell 이 IndexedStack 으로 탭을 살려 두므로, 이 값이 없으면 다른 탭에
  /// 있는 동안에도 별자리 뷰의 회전 벡터 센서 구독과 시계가 계속 돈다.
  final bool active;

  /// 별자리 뷰에 넘길 기본 관측 좌표(서울 시청). 기준 위치가 없을 때만 쓴다.
  static const double _fallbackLat = 37.5665;
  static const double _fallbackLng = 126.9780;

  /// 이 탭에 싣는 카테고리. 밤하늘 화면이므로 천문현상만 둔다. 자연(단풍·꽃
  /// 같은 낮 콘텐츠)까지 넣으면 '오늘 밤 볼 만한 것' 이 아닌 카드가 섞인다.
  static const Set<InterestCategory> skyCategories = {
    InterestCategory.astronomy,
  };

  @override
  Widget build(BuildContext context) {
    // 카드·배지·버튼이 어두운 면 위에서도 읽히도록 밤 테마로 감싼다.
    return Theme(
      data: AppTheme.night,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: AppColors.night,
          body: NightBackdrop(
            child: SafeArea(
              bottom: false,
              child: ValueListenableBuilder<UserPreferences>(
                valueListenable: PreferencesStore.instance.notifier,
                builder: (context, prefs, _) => ValueListenableBuilder<FeedState>(
                  valueListenable: RecommendationStore.instance.notifier,
                  builder: (context, state, _) {
                    final location = prefs.location;
                    final lat = location?.latitude ?? _fallbackLat;
                    final lng = location?.longitude ?? _fallbackLng;
                    final feed = state.feed;
                    // 홈이 이미 받아 둔 응답을 나눠 쓴다. 탭을 옮겼다고 다시 부르지 않는다.
                    final now = feed?.baseDate ?? DateTime.now();
                    final tonight =
                        feed?.byCategories(skyCategories) ??
                        const <Recommendation>[];

                    return CustomScrollView(
                      slivers: [
                        SliverToBoxAdapter(
                          child: Entrance.at(
                            0,
                            child: TabHeader(
                              eyebrow: '오늘 밤의 하늘',
                              title: '오늘 밤',
                              titleStyle: AppTypography.night(size: 46),
                              subtitle:
                                  '${_dateLabel(now)} · ${location?.displayName ?? '위치 미설정'}',
                              trailing: GlassIconButton(
                                icon: Icons.fullscreen_rounded,
                                tooltip: '전체화면 별지도',
                                iconSize: 22,
                                onPressed: () => SkyFullscreenPage.open(
                                  context,
                                  latitude: lat,
                                  longitude: lng,
                                  observedAt: now,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Entrance.at(
                            1,
                            child: const _ObservingConditions(),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Entrance.at(
                            2,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                              child: AspectRatio(
                                aspectRatio: 4 / 3,
                                child: Builder(
                                  builder: (context) => StarMapView(
                                    latitude: lat,
                                    longitude: lng,
                                    observedAt: now,
                                    active: active,
                                    onTap: () => SkyFullscreenPage.open(
                                      context,
                                      latitude: lat,
                                      longitude: lng,
                                      observedAt: now,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Entrance.at(
                            3,
                            child: SectionHeader(
                              title: '오늘 밤 볼 만한 것',
                              subtitle: '하늘이 맑을 때 가기 좋은 경험',
                              count: tonight.isEmpty ? null : tonight.length,
                              titleStyle: AppTypography.night(
                                size: 22,
                                height: 1.2,
                                letterSpacing: -0.3,
                              ),
                              padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
                            ),
                          ),
                        ),
                        if (tonight.isEmpty)
                          SliverToBoxAdapter(
                            child: _NoTonightItems(
                              loading: state.isInitialLoading,
                            ),
                          )
                        else
                          _TonightList(items: tonight, now: now),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: MediaQuery.paddingOf(context).bottom + 12,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const List<String> _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  static String _dateLabel(DateTime date) =>
      '${date.month}월 ${date.day}일 ${_weekdays[date.weekday - 1]}요일';
}

/// 오늘 밤 볼 만한 게 없을 때.
///
/// 천문현상은 원래 며칠에 한 번씩만 있다. 비어 있는 게 정상이라고 말해 준다.
class _NoTonightItems extends StatelessWidget {
  const _NoTonightItems({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          children: [
            Icon(
              loading ? Icons.hourglass_empty_rounded : Icons.bedtime_outlined,
              color: AppColors.star,
            ),
            const SizedBox(height: 10),
            Text(
              loading ? '오늘 밤 목록을 받아오는 중이에요' : '오늘 밤은 특별한 천문현상이 없어요',
              textAlign: TextAlign.center,
              style: textTheme.titleSmall,
            ),
            if (!loading) ...[
              const SizedBox(height: 4),
              Text(
                '유성우나 행성 근접이 있는 날 다시 채워집니다',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 오늘 밤 관측 조건 요약. 유리 알약 셋.
///
/// 지금 값은 목업이다. 파이프라인의 날씨 보강(enricher)이 API 로 열리면
/// 그 응답으로 교체한다.
class _ObservingConditions extends StatelessWidget {
  const _ObservingConditions();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(20, 2, 20, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _ConditionChip(icon: Icons.wb_twilight_rounded, label: '일몰 18:42'),
          _ConditionChip(icon: Icons.nightlight_round, label: '달 상현 62%'),
          _ConditionChip(icon: Icons.visibility_outlined, label: '관측 맑음'),
        ],
      ),
    );
  }
}

class _ConditionChip extends StatelessWidget {
  const _ConditionChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return GlassPanel(
      dark: true,
      blur: 0,
      elevated: false,
      opacity: 0.55,
      padding: const EdgeInsets.fromLTRB(10, 0, 12, 0),
      child: SizedBox(
        height: 34,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: AppColors.star),
            const SizedBox(width: 6),
            Text(
              label,
              style: textTheme.labelLarge?.copyWith(
                fontSize: 13,
                color: AppColors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TonightList extends StatelessWidget {
  const _TonightList({required this.items, required this.now});

  final List<Recommendation> items;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: ValueListenableBuilder<Set<String>>(
        valueListenable: FavoriteStore.instance.favorites,
        builder: (context, favorites, _) => SliverList.builder(
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return _TonightRow(
              index: index,
              item: item,
              now: now,
              isFavorite: favorites.contains(item.id),
              onFavoriteToggle: () => FavoriteStore.instance.toggle(item),
              last: index == items.length - 1,
            );
          },
        ),
      ),
    );
  }
}

/// 번호를 앞세운 한 줄. 플라네타리움 안내판처럼 01, 02 로 센다.
class _TonightRow extends StatelessWidget {
  const _TonightRow({
    required this.index,
    required this.item,
    required this.now,
    required this.isFavorite,
    required this.onFavoriteToggle,
    required this.last,
  });

  final int index;
  final Recommendation item;
  final DateTime now;
  final bool isFavorite;
  final VoidCallback onFavoriteToggle;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final first = index == 0;
    final ringColor = first
        ? AppColors.white
        : AppColors.white.withValues(alpha: 0.3);
    final numberColor = first
        ? AppColors.white
        : AppColors.white.withValues(alpha: 0.6);

    final meta = [
      item.category.label,
      if (item.hasDistance) item.distanceLabel!,
      item.periodLabel(now),
    ].join(' · ');

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => openRecommendationDetail(context, item, now: now),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: ringColor, width: 1.5),
                ),
                child: Text(
                  (index + 1).toString().padLeft(2, '0'),
                  style: textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: numberColor,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              FavoriteButton(
                isFavorite: isFavorite,
                onPressed: onFavoriteToggle,
                size: 36,
              ),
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
