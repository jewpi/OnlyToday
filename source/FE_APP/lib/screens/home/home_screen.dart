import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/constants/app_assets.dart';
import '../../core/constants/app_strings.dart';
import '../../core/motion/motion.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/interest_category.dart';
import '../../models/recommendation.dart';
import '../../models/recommendation_feed.dart';
import '../../models/user_preferences.dart';
import '../../services/category_meta_store.dart';
import '../../services/favorite_store.dart';
import '../../services/main_shell_controller.dart';
import '../../services/preferences_store.dart';
import '../../services/recommendation_store.dart';
import '../../widgets/category_tile.dart';
import '../../widgets/entrance.dart';
import '../../widgets/error_view.dart';
import '../../widgets/hero_card.dart';
import '../../widgets/night_backdrop.dart';
import '../../widgets/notice_banner.dart';
import '../../widgets/poster_card.dart';
import '../../widgets/recommendation_exposure.dart';
import '../../widgets/selectable_chip.dart';
import '../../widgets/skeleton.dart';
import '../onboarding/location_screen.dart';
import '../search/search_screen.dart';
import '../sky/sky_screen.dart';
import 'widgets/recommendation_section_view.dart';
import 'widgets/update_prompt.dart';

/// 홈: 큼직한 헤드라인, 카테고리 필터, 오늘의 1순위 카드, 3개 추천 섹션.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.active = true});

  final bool active;

  /// 이 폭부터는 가로 목록 대신 그리드로 펼친다.
  static const double wideBreakpoint = 600;

  /// 넓은 화면에서 본문이 퍼지지 않게 잡는 최대 폭.
  static const double maxContentWidth = 1120;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final RecommendationStore _store = RecommendationStore.instance;
  final PreferencesStore _prefs = PreferencesStore.instance;

  /// `null` 이면 전체 카테고리.
  InterestCategory? _filter;

  @override
  void initState() {
    super.initState();
    // 위치나 활동 범위가 바뀌면 요청 조건이 달라지므로 다시 받아야 한다.
    _prefs.notifier.addListener(_loadFeed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadFeed();
      CategoryMetaStore.instance.load();
      promptUpdateIfAvailable(context);
    });
  }

  @override
  void dispose() {
    _prefs.notifier.removeListener(_loadFeed);
    super.dispose();
  }

  /// 조건이 달라졌을 때만 실제로 요청이 나간다.
  void _loadFeed() {
    _store.load(RecommendationQuery.from(_prefs.value));
  }

  void _editLocation() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const LocationScreen(isEditing: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<UserPreferences>(
      valueListenable: _prefs.notifier,
      builder: (context, prefs, _) => ValueListenableBuilder<FeedState>(
        valueListenable: _store.notifier,
        builder: (context, state, _) => Scaffold(
          body: SafeArea(
            // 아래는 독 뒤로 스크롤이 이어지도록 열어 두고, 목록 끝에 여백을 둔다.
            bottom: false,
            child: RefreshIndicator(
              onRefresh: _store.refresh,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: HomeScreen.maxContentWidth,
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) => CustomScrollView(
                      // 목록이 짧아도 당겨서 새로고침이 되도록 항상 스크롤을 허용한다.
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: _slivers(prefs, state, constraints.maxWidth),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<InterestCategory> _categories(UserPreferences prefs) =>
      prefs.interests.isEmpty ? InterestCategory.values : prefs.sortedInterests;

  List<Widget> _slivers(UserPreferences prefs, FeedState state, double width) {
    final feed = state.feed;
    final categories = _categories(prefs);
    // 필터가 관심사 목록에서 빠졌으면 전체로 되돌린다.
    final filter = categories.contains(_filter) ? _filter : null;

    return [
      SliverToBoxAdapter(
        child: Entrance.at(
          0,
          child: _HomeHeader(
            locationLabel: prefs.summaryLabel,
            // 서버가 계산한 '오늘'(KST)을 기준으로 삼는다.
            // 기기 시간대와 어긋나면 날짜 관련 버그가 여기서 바로 보인다.
            today: feed?.baseDate ?? DateTime.now(),
            endingTodayCount: feed?.endingTodayCount ?? 0,
            isLoading: state.isInitialLoading,
            onLocationTap: _editLocation,
            onSearchTap: () => SearchScreen.open(context),
          ),
        ),
      ),

      // 서버가 목록에 대해 덧붙인 사정.
      for (final note in feed?.notes ?? const <String>[])
        SliverToBoxAdapter(child: NoticeBanner(message: note)),

      // 낡은 목록을 보여 주는 중이라면 실패했다는 사실을 위에 알린다.
      if (state.error != null && state.hasData)
        SliverToBoxAdapter(
          child: NoticeBanner(
            message: '${state.error!.message} · 마지막으로 받은 목록이에요',
            icon: Icons.cloud_off_rounded,
            onRetry: _store.refresh,
          ),
        ),

      // 카테고리 필터. 처음에는 큼직한 타일, 스크롤해 내려가면 위에 붙은 칩 줄.
      SliverPersistentHeader(
        pinned: true,
        delegate: _CategoryHeaderDelegate(
          maxHeight: 10 + CategoryTile.heightFor(context) + 14,
          minHeight: 64,
          categories: categories,
          selected: filter,
          onChanged: (c) => setState(() => _filter = c),
          onDisabledTap: (c) => ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${c.label} 콘텐츠는 아직 모으는 중이에요')),
          ),
        ),
      ),

      ..._body(prefs, state, filter, width),

      SliverToBoxAdapter(
        child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 8),
      ),
    ];
  }

  /// 본문. 첫 로딩 · 실패 · 목록 셋 중 하나다.
  List<Widget> _body(
    UserPreferences prefs,
    FeedState state,
    InterestCategory? filter,
    double width,
  ) {
    if (state.isInitialLoading) {
      return const [SliverToBoxAdapter(child: _HomeSkeleton())];
    }

    final feed = state.feed;
    if (feed == null) {
      final error = state.error;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorView(
            message: error?.message ?? '추천을 받아오지 못했어요',
            hint: error?.isNetwork == true
                ? '네트워크 연결을 확인해주세요.\n마이 탭 > 설정에서 서버 주소도 바꿀 수 있어요.'
                : null,
            onRetry: () =>
                _store.load(RecommendationQuery.from(prefs), force: true),
          ),
        ),
      ];
    }

    final wide = width >= HomeScreen.wideBreakpoint;
    final itemsBySection = {
      for (final section in RecommendationSection.values)
        section: _itemsFor(feed, section, filter),
    };

    // 오늘의 1순위. 비어 있지 않은 첫 섹션의 첫 항목을 크게 올린다.
    final heroSection = RecommendationSection.values
        .where((s) => itemsBySection[s]!.isNotEmpty)
        .firstOrNull;
    final hero = heroSection == null
        ? null
        : itemsBySection[heroSection]!.first;

    final slivers = <Widget>[];
    var order = 1;

    final skyCount = feed.byCategories(SkyScreen.skyCategories).length;
    void openSky() =>
        MainShellController.instance.select(MainShellController.sky);
    final skyTeaser = _SkyTeaser(count: skyCount, onTap: openSky);

    if (hero != null) {
      final heroCard = RecommendationExposure(
        key: ValueKey('exposure-hero:${feed.requestId}:${hero.id}'),
        contentId: hero.id,
        requestId: feed.requestId,
        active: widget.active,
        child: ValueListenableBuilder<Set<String>>(
          valueListenable: FavoriteStore.instance.favorites,
          builder: (context, favorites, _) => HeroCard(
            item: hero,
            now: feed.baseDate,
            isFavorite: favorites.contains(hero.id),
            onFavoriteToggle: () => FavoriteStore.instance.toggle(hero),
          ),
        ),
      );
      slivers.add(
        SliverToBoxAdapter(
          child: Entrance.at(
            order++,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
              // 넓은 화면에서는 히어로 옆에 밤하늘 카드를 나란히 세운다.
              // 폰에서는 목록 맨 아래에 따로 놓는다.
              child: wide
                  ? Row(
                      // 두 카드 모두 높이가 정해져 있다. 세로로 늘리려 하면
                      // 슬리버 안의 무한 높이를 만나 깨진다.
                      children: [
                        Expanded(flex: 2, child: heroCard),
                        const SizedBox(width: 20),
                        Expanded(
                          child: _SkyTeaser(
                            count: skyCount,
                            onTap: openSky,
                            height: 236,
                          ),
                        ),
                      ],
                    )
                  : heroCard,
            ),
          ),
        ),
      );
    }

    for (final section in RecommendationSection.values) {
      final items = itemsBySection[section]!;
      // 1순위로 올린 항목은 바로 아래 줄에서 한 번 더 보이지 않게 뺀다.
      final rest = section == heroSection ? items.sublist(1) : items;
      // 그 항목 하나뿐이던 섹션은 히어로가 대신하므로 비었다고 말하지 않는다.
      if (rest.isEmpty && section == heroSection) continue;

      slivers.add(
        SliverToBoxAdapter(
          child: Entrance.at(
            order++,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: RecommendationSectionView(
                section: section,
                now: feed.baseDate,
                requestId: feed.requestId,
                active: widget.active,
                items: rest,
                count: items.length,
                wide: wide,
                emptyMessage: _emptyMessage(prefs, section, filter),
              ),
            ),
          ),
        ),
      );
    }

    if (!wide || hero == null) {
      slivers.add(
        SliverToBoxAdapter(
          child: Entrance.at(
            order++,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
              child: skyTeaser,
            ),
          ),
        ),
      );
    }

    return slivers;
  }

  /// 섹션 목록. 카테고리 필터는 화면에서 건다.
  ///
  /// 칩을 누를 때마다 서버를 다시 부르면 요청 속도 제한에 걸리고
  /// 화면도 매번 깜빡인다. 이미 받아 둔 목록을 거르는 편이 빠르다.
  List<Recommendation> _itemsFor(
    RecommendationFeed feed,
    RecommendationSection section,
    InterestCategory? filter,
  ) {
    final items = feed.section(section);
    if (filter == null) return items;
    return items.where((r) => r.category == filter).toList();
  }

  String _emptyMessage(
    UserPreferences prefs,
    RecommendationSection section,
    InterestCategory? filter,
  ) {
    if (filter != null) return '${filter.label} 중에는 아직 없어요';
    if (section == RecommendationSection.maybeToday) {
      // 원래 드문 조건이다. 비어 있는 게 정상이라고 알려 준다.
      return '오늘은 날씨 때문에 급한 야외 행사가 없어요';
    }
    return prefs.distance.isUnlimited
        ? '아직 모인 콘텐츠가 없어요'
        : '${prefs.distance.rangeLabel}에 맞는 콘텐츠가 없어요\n활동 범위를 늘려보세요';
  }
}

/// 목록이 도착하기 전 자리를 지키는 뼈대. 히어로 하나와 카드 한 줄.
class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    final posterHeight = PosterCard.defaultWidth / PosterCard.posterAspectRatio;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: SkeletonBox(height: 236, radius: 24),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 28, 20, 14),
          child: SkeletonBox(width: 120, height: 22, radius: 8),
        ),
        SizedBox(
          height: posterHeight + 70,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: 3,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, _) => SizedBox(
              width: PosterCard.defaultWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(height: posterHeight, radius: 20),
                  const SizedBox(height: 10),
                  const SkeletonBox(width: 130, height: 14),
                  const SizedBox(height: 6),
                  const SkeletonBox(width: 90, height: 12),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.locationLabel,
    required this.today,
    required this.endingTodayCount,
    required this.isLoading,
    required this.onLocationTap,
    required this.onSearchTap,
  });

  static const List<String> _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  final String locationLabel;
  final DateTime today;

  /// 오늘 종료되는 콘텐츠 수. 상단 문구의 재료다.
  final int endingTodayCount;

  /// 아직 첫 목록을 기다리는 중인지.
  final bool isLoading;

  final VoidCallback onLocationTap;
  final VoidCallback onSearchTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.asset(
                  AppAssets.appIcon,
                  width: 36,
                  height: 36,
                  cacheWidth: 108,
                  errorBuilder: (context, _, _) =>
                      const SizedBox.square(dimension: 36),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                AppStrings.appName,
                style: textTheme.titleLarge?.copyWith(
                  fontSize: 22,
                  color: scheme.primary,
                  letterSpacing: -0.5,
                ),
              ),
              const Spacer(),
              _RoundIconButton(
                icon: Icons.search_rounded,
                tooltip: '검색',
                onPressed: onSearchTap,
              ),
            ],
          ),
          const SizedBox(height: 18),
          // 날짜와 기준 위치를 한 줄에. 위치 알약은 '현재 위치 · 20km 이내'처럼
          // 길어서 로고·버튼과 같은 줄에 두면 좁은 폰에서 잘린다.
          Row(
            children: [
              Expanded(
                child: Text(
                  '${today.month}월 ${today.day}일 ${_weekdays[today.weekday - 1]}요일',
                  style: textTheme.labelMedium?.copyWith(
                    color: scheme.tertiary,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // 알약은 제 폭을 갖고 날짜가 남는 자리를 쓴다. 글자 크기를 크게
              // 키운 기기에서만 알약 쪽이 줄임표로 접힌다.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: _LocationPill(
                  label: locationLabel,
                  onTap: onLocationTap,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 화면에서 가장 큰 자리를 차지하는 문구는 정보를 담아야 한다.
          // 오늘 끝나는 게 있으면 그 수를, 없으면 조용한 안내를 보여준다.
          if (isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: SkeletonBox(width: 240, height: 34, radius: 8),
            )
          else if (endingTodayCount > 0)
            _EndingTodayLine(count: endingTodayCount)
          else
            Text('오늘 시작하기 좋은 것들', style: textTheme.headlineLarge),
        ],
      ),
    );
  }
}

/// 추천 기준 위치를 보여주고 바꾸러 가는 알약.
class _LocationPill extends StatelessWidget {
  const _LocationPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      label: '추천 기준 위치 $label, 변경',
      child: Material(
        color: scheme.surfaceContainerLowest,
        shape: StadiumBorder(side: BorderSide(color: scheme.outline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
            child: SizedBox(
              height: 38,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.place_rounded,
                    size: 16,
                    color: AppColors.primaryDark,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelLarge?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.expand_more_rounded,
                    size: 16,
                    color: scheme.onSurfaceVariant,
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

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: 38,
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        iconSize: 20,
        style: IconButton.styleFrom(
          backgroundColor: scheme.surfaceContainerLowest,
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline),
        ),
        icon: Icon(icon),
      ),
    );
  }
}

/// `오늘만 볼 수 있는 경험 N개` 헤드라인.
///
/// 숫자가 0 에서 올라오며 멈춘다. 셈이 끝나는 순간에 시선이 숫자에 머무는데,
/// 그 숫자가 이 화면에서 가장 중요한 값이다.
class _EndingTodayLine extends StatelessWidget {
  const _EndingTodayLine({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: count.toDouble()),
      duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => Text.rich(
        TextSpan(
          children: [
            const TextSpan(text: '오늘만 볼 수 있는\n경험 '),
            TextSpan(
              text: '${value.round()}개',
              style: TextStyle(color: scheme.primary),
            ),
            const WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: EdgeInsets.only(left: 10),
                child: _AiChip(),
              ),
            ),
          ],
        ),
        style: textTheme.headlineLarge,
      ),
    );
  }
}

/// 헤드라인 옆의 작은 'AI 추천' 표시.
class _AiChip extends StatelessWidget {
  const _AiChip();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      height: 30,
      padding: const EdgeInsets.fromLTRB(8, 0, 11, 0),
      decoration: BoxDecoration(
        color: AppColors.mainText,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.auto_awesome_rounded,
            size: 14,
            color: AppColors.star,
          ),
          const SizedBox(width: 4),
          Text(
            'AI 추천',
            style: textTheme.labelLarge?.copyWith(
              fontSize: 13,
              color: AppColors.white,
              letterSpacing: 0,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

/// 카테고리 필터 헤더.
///
/// 펼쳐져 있을 때는 아이콘 타일, 위에 붙으면 작은 칩으로 바뀐다. 둘은 같은
/// 선택을 공유하므로 어느 쪽에서 골라도 목록이 같이 걸러진다.
class _CategoryHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _CategoryHeaderDelegate({
    required this.maxHeight,
    required this.minHeight,
    required this.categories,
    required this.selected,
    required this.onChanged,
    required this.onDisabledTap,
  });

  final double maxHeight;
  final double minHeight;
  final List<InterestCategory> categories;
  final InterestCategory? selected;
  final ValueChanged<InterestCategory?> onChanged;

  /// 아직 데이터가 없는 카테고리를 눌렀을 때.
  final ValueChanged<InterestCategory> onDisabledTap;

  @override
  double get maxExtent => maxHeight;

  @override
  double get minExtent => minHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final t = (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0);
    final meta = CategoryMetaStore.instance;

    return ClipRect(
      child: ValueListenableBuilder<Object?>(
        valueListenable: meta.notifier,
        builder: (context, _, _) => Stack(
          fit: StackFit.expand,
          children: [
            // 위에 붙는 동안 뒤 콘텐츠가 비치는 유리면이 나타난다.
            if (t > 0)
              Opacity(
                opacity: t,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.9),
                      border: Border(
                        bottom: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                  ),
                ),
              ),
            if (t < 1)
              Positioned(
                top: 10,
                left: 0,
                right: 0,
                height: CategoryTile.heightFor(context),
                child: IgnorePointer(
                  ignoring: t > 0.5,
                  child: Opacity(
                    opacity: 1 - t,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      children: [
                        CategoryTile(
                          label: '전체',
                          icon: Icons.apps_rounded,
                          selected: selected == null,
                          onTap: () => onChanged(null),
                        ),
                        for (final category in categories) ...[
                          const SizedBox(width: 12),
                          () {
                            // 수집기가 아직 안 내보내는 카테고리는 고를 수 없다.
                            // 어떤 게 그런지는 서버가 알려 준다(하드코딩하지 않는다).
                            final enabled = meta.hasData(category);
                            return CategoryTile(
                              label: category.label,
                              icon: category.icon,
                              selected: selected == category,
                              enabled: enabled,
                              onTap: enabled
                                  ? () => onChanged(category)
                                  : () => onDisabledTap(category),
                            );
                          }(),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            if (t > 0)
              Positioned(
                bottom: 12,
                left: 0,
                right: 0,
                height: 40,
                child: IgnorePointer(
                  ignoring: t < 0.5,
                  child: Opacity(
                    opacity: t,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      children: [
                        SelectableChip(
                          label: '전체',
                          selected: selected == null,
                          onTap: () => onChanged(null),
                        ),
                        for (final category in categories) ...[
                          const SizedBox(width: 8),
                          () {
                            final enabled = meta.hasData(category);
                            return SelectableChip(
                              label: category.label,
                              icon: category.icon,
                              selected: selected == category,
                              enabled: enabled,
                              onTap: enabled
                                  ? () => onChanged(category)
                                  : () => onDisabledTap(category),
                            );
                          }(),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_CategoryHeaderDelegate oldDelegate) =>
      oldDelegate.maxHeight != maxHeight ||
      oldDelegate.minHeight != minHeight ||
      oldDelegate.selected != selected ||
      oldDelegate.categories != categories;
}

/// 별자리 탭으로 건너가는 밤하늘 카드.
class _SkyTeaser extends StatelessWidget {
  const _SkyTeaser({
    required this.count,
    required this.onTap,
    this.height = 148,
  });

  /// 오늘 밤 볼 만한 것(천문현상) 개수.
  final int count;
  final VoidCallback onTap;

  /// 카드 높이. 기본값은 제목이 두 줄로 접히는 좁은 화면까지 넉넉하다.
  final double height;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    const white = AppColors.white;

    return Semantics(
      button: true,
      label: '별자리 탭으로 이동',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: height,
          child: NightBackdrop(
            starCount: 36,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '오늘 밤의 하늘',
                              style: textTheme.labelMedium?.copyWith(
                                color: AppColors.star,
                                letterSpacing: 1.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              count > 0 ? '오늘 밤 볼 만한 것 $count개' : '오늘 밤 하늘 보기',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.night(
                                size: 22,
                                height: 1.25,
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '실시간 별지도 · 관측 조건',
                              style: textTheme.bodySmall?.copyWith(
                                color: white.withValues(alpha: 0.7),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: white.withValues(alpha: 0.28),
                          ),
                        ),
                        child: const Icon(
                          Icons.chevron_right_rounded,
                          color: white,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
