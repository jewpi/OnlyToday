import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/map_config.dart';
import '../../core/theme/app_colors.dart';
import '../../models/recommendation.dart';
import '../../services/favorite_store.dart';
import '../../services/link_launcher.dart';
import '../../services/main_shell_controller.dart';
import '../../services/map_route_requests.dart';
import '../../services/recommendation_store.dart';
import '../../services/reliable_interaction_service.dart';
import '../../services/meetups_controller.dart';
import '../../services/reviews_controller.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/pills.dart';
import '../../widgets/poster_thumbnail.dart';
import '../../widgets/recommendation_card.dart';
import 'meetup_tab.dart';
import 'review_tab.dart';

/// 카드를 눌렀을 때. 클릭을 기록하고 상세 화면을 연다.
///
/// 예전에는 카드가 곧장 원문 링크를 열었다. 이제 원문은 상세 화면의 버튼이
/// 맡고, 원문이 없는 천문현상도 상세에서 내용을 볼 수 있다.
void openRecommendationDetail(
  BuildContext context,
  Recommendation item, {
  DateTime? now,
}) {
  unawaited(
    ReliableInteractionService.instance.recordInteraction(item.id, 'CLICK'),
  );
  DetailScreen.open(context, item, now: now);
}

/// 추천 콘텐츠 상세.
///
/// 포스터를 크게 보이고, 기간·장소·거리 같은 사실과 추천 이유를 정리한다.
/// 아래 고정 줄에서 길찾기(지도 탭)와 원문 열기로 이어진다.
class DetailScreen extends StatefulWidget {
  const DetailScreen({super.key, required this.item, required this.now});

  final Recommendation item;

  /// 기간 라벨 기준일. 서버가 계산한 '오늘'.
  final DateTime now;

  static Future<void> open(
    BuildContext context,
    Recommendation item, {
    DateTime? now,
  }) {
    final baseDate =
        now ??
        RecommendationStore.instance.value.feed?.baseDate ??
        DateTime.now();
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DetailScreen(item: item, now: baseDate),
      ),
    );
  }

  /// 포스터 영역 높이.
  static const double _heroHeight = 400;

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

/// 상세 탭. 소개(추천 이유·사실), 리뷰, 동행 모집.
enum DetailTab { about, reviews, companions }

class _DetailScreenState extends State<DetailScreen> {
  late final ReviewsController _reviews = ReviewsController(item.id);
  // 종료일이 없는 콘텐츠(천문 등)는 오늘 하루짜리 모집으로 본다.
  late final MeetupsController _meetups = MeetupsController(
    item.id,
    endDate: item.endDate ?? now,
  );
  DetailTab _tab = DetailTab.about;

  Recommendation get item => widget.item;
  DateTime get now => widget.now;

  @override
  void initState() {
    super.initState();
    // 탭 라벨에 개수를 보이려면 열자마자 받아 둔다. 가벼운 GET 하나다.
    _reviews.load();
    _meetups.load();
  }

  @override
  void dispose() {
    _reviews.dispose();
    _meetups.dispose();
    super.dispose();
  }

  bool get _canRoute => item.hasCoordinate && MapConfig.current.canFindRoute;

  bool get _hasSource => (item.sourceUrl ?? '').isNotEmpty;

  Future<void> _share(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final url = item.sourceUrl;
    final text = _hasSource ? '${item.title}\n$url' : item.title;
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(
      SnackBar(content: Text(_hasSource ? '링크를 복사했어요' : '제목을 복사했어요')),
    );
  }

  void _findRoute(BuildContext context) {
    // 지도 탭이 준비되는 대로 이 행사를 고르고 경로를 그린다.
    MapRouteRequests.instance.request(item);
    MainShellController.instance.select(MainShellController.map);
    Navigator.of(context).pop();
  }

  Future<void> _openSource(BuildContext context) {
    return openExternalLink(
      context,
      item.sourceUrl!,
      failureMessage: '원문 페이지를 열 수 없어요',
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final urgent = item.isUrgent(now) || item.isHighlighted;
    final hasActions = _canRoute || _hasSource;

    return Scaffold(
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: _PosterHero(
                  item: item,
                  height: DetailScreen._heroHeight,
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          CategoryPill(category: item.category, height: 28),
                          PeriodPill(
                            label: item.periodLabel(now),
                            urgent: urgent,
                            height: 28,
                          ),
                          TodayScoreBadge(score: item.todayScore),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(item.title, style: textTheme.headlineMedium),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.place_rounded,
                            size: 16,
                            color: scheme.primaryDark,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              item.placeLabel,
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      AnimatedBuilder(
                        animation: Listenable.merge([_reviews, _meetups]),
                        builder: (context, _) => _TabSwitch(
                          current: _tab,
                          reviewCount: _reviews.count,
                          meetupCount: _meetups.count,
                          onChanged: (tab) => setState(() => _tab = tab),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (_tab == DetailTab.about) ...[
                        _ReasonBox(item: item),
                        const SizedBox(height: 18),
                        _FactGrid(facts: _facts()),
                        if (item.weatherAdverse) ...[
                          const SizedBox(height: 16),
                          _WeatherNote(penalty: item.weatherPenalty),
                        ],
                      ] else if (_tab == DetailTab.reviews)
                        ReviewTab(controller: _reviews)
                      else
                        MeetupTab(controller: _meetups, item: item),
                      SizedBox(
                        height: hasActions
                            ? 24 +
                                  56 +
                                  26 +
                                  MediaQuery.paddingOf(context).bottom
                            : 24 + MediaQuery.paddingOf(context).bottom,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  GlassIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: '뒤로',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  GlassIconButton(
                    icon: Icons.ios_share_rounded,
                    tooltip: '공유',
                    onPressed: () => _share(context),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder<Set<String>>(
                    valueListenable: FavoriteStore.instance.favorites,
                    builder: (context, favorites, _) {
                      final liked = favorites.contains(item.id);
                      return GlassIconButton(
                        icon: liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        tooltip: liked ? '찜 해제' : '찜하기',
                        filled: liked,
                        onPressed: () => FavoriteStore.instance.toggle(item),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          if (hasActions)
            Align(
              alignment: Alignment.bottomCenter,
              child: _ActionBar(
                onRoute: _canRoute ? () => _findRoute(context) : null,
                onSource: _hasSource ? () => _openSource(context) : null,
              ),
            ),
        ],
      ),
    );
  }

  /// 표로 보여줄 사실. 값이 없는 것은 넣지 않는다.
  List<(String, String)> _facts() {
    final facts = <(String, String)>[('기간', _periodText())];
    if (item.hasDistance) facts.add(('거리', item.distanceLabel!));
    facts.add(('장소', item.place.isEmpty ? '장소 미정' : item.place));
    facts.add(('분류', item.category.label));
    final badge = item.badge;
    if (badge != null && badge.isNotEmpty) facts.add(('일정', badge));
    return facts;
  }

  String _periodText() {
    final start = item.startDate;
    final end = item.endDate;
    String md(DateTime d) => '${d.month}.${d.day}';
    if (start != null && end != null) {
      if (_sameDay(start, end)) return '${start.month}월 ${start.day}일 하루';
      return '${md(start)} ~ ${md(end)}';
    }
    if (end != null) return '~ ${md(end)}';
    if (start != null) return '${md(start)} 부터';
    return '상시';
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

/// 소개 · 리뷰 전환. 알약 두 개가 든 트랙.
class _TabSwitch extends StatelessWidget {
  const _TabSwitch({
    required this.current,
    required this.reviewCount,
    required this.meetupCount,
    required this.onChanged,
  });

  final DetailTab current;
  final int? reviewCount;
  final int? meetupCount;
  final ValueChanged<DetailTab> onChanged;

  static String _withCount(String label, int? count) =>
      count == null || count == 0 ? label : '$label $count';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    Widget segment(DetailTab tab, String label) {
      final selected = tab == current;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            onTap: () => onChanged(tab),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? scheme.surfaceContainerLowest : null,
                borderRadius: BorderRadius.circular(14),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.06),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                label,
                style: textTheme.titleSmall?.copyWith(
                  color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          segment(DetailTab.about, '소개'),
          segment(DetailTab.reviews, _withCount('리뷰', reviewCount)),
          segment(DetailTab.companions, _withCount('동행', meetupCount)),
        ],
      ),
    );
  }
}

/// 흐린 포스터 배경 위에 원본 포스터를 세운 상단.
class _PosterHero extends StatelessWidget {
  const _PosterHero({required this.item, required this.height});

  final Recommendation item;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
    final backdrop = url == null || url.isEmpty
        ? fallback
        : CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            memCacheWidth: 240,
            placeholder: (context, _) => fallback,
            errorWidget: (context, _, _) => fallback,
          );

    return SizedBox(
      height: height,
      // 흐림은 상자 밖으로도 번진다. 잘라 두지 않으면 아래 본문 위에 뿌옇게 남는다.
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
              child: ColorFiltered(
                colorFilter: ColorFilter.mode(
                  AppColors.mainText.withValues(alpha: 0.35),
                  BlendMode.srcATop,
                ),
                child: Transform.scale(scale: 1.2, child: backdrop),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.55, 1],
                  colors: [
                    Colors.black.withValues(alpha: 0.25),
                    Colors.transparent,
                    scheme.surface,
                  ],
                ),
              ),
            ),
            Align(
              alignment: const Alignment(0, 0.15),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 30,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: PosterThumbnail(
                  imageUrl: item.imageUrl,
                  isAiGenerated: item.isAiGenerated,
                  title: item.title,
                  category: item.category,
                  width: 176,
                  borderRadius: 18,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 추천 이유. 서버가 만든 한 줄(콘텐츠 소개 + 행동 근거)을 그대로 보여준다.
class _ReasonBox extends StatelessWidget {
  const _ReasonBox({required this.item});

  final Recommendation item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (item.reason.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 14,
                color: scheme.tertiary,
              ),
              const SizedBox(width: 6),
              Text(
                '추천 이유',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.tertiary,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.reason,
            style: textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.45,
            ),
          ),
          if (item.explicitInterestMatch == true) ...[
            const SizedBox(height: 6),
            Text(
              '설정한 관심사와 맞는 콘텐츠예요',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 두 칸씩 놓는 사실 표.
class _FactGrid extends StatelessWidget {
  const _FactGrid({required this.facts});

  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    Widget cell((String, String) fact) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(fact.$1, style: textTheme.bodySmall),
        const SizedBox(height: 3),
        Text(
          fact.$2,
          style: textTheme.titleSmall?.copyWith(
            fontSize: 15,
            color: scheme.onSurface,
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        children: [
          for (var i = 0; i < facts.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: cell(facts[i])),
                const SizedBox(width: 18),
                Expanded(
                  child: i + 1 < facts.length
                      ? cell(facts[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 날씨 감점이 붙은 야외 콘텐츠 안내.
class _WeatherNote extends StatelessWidget {
  const _WeatherNote({required this.penalty});

  final int penalty;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.umbrella_rounded, size: 18, color: scheme.primaryDark),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '비나 폭염 예보가 있어 야외 활동에 주의가 필요해요'
              '${penalty > 0 ? ' · 점수 -$penalty' : ''}',
              style: textTheme.bodySmall?.copyWith(color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

/// 아래 고정 행동 줄: 길찾기 · 예매/원문 보기.
class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.onRoute, required this.onSource});

  final VoidCallback? onRoute;
  final VoidCallback? onSource;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: 0.9),
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              if (onRoute != null)
                Expanded(
                  flex: onSource == null ? 1 : 0,
                  child: SizedBox(
                    width: onSource == null ? null : 128,
                    child: OutlinedButton.icon(
                      onPressed: onRoute,
                      icon: const Icon(Icons.near_me_rounded, size: 20),
                      label: const Text('길찾기'),
                    ),
                  ),
                ),
              if (onRoute != null && onSource != null)
                const SizedBox(width: 10),
              if (onSource != null)
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onSource,
                    icon: const Icon(
                      Icons.confirmation_number_outlined,
                      size: 20,
                    ),
                    label: const Text('예매 · 원문 보기'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on ColorScheme {
  /// 아이콘에 쓰는 한 톤 어두운 주황.
  Color get primaryDark => AppColors.primaryDark;
}
