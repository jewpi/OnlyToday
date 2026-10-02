import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/recommendation.dart';
import '../../services/api_client.dart';
import '../../services/favorite_store.dart';
import '../../services/recommendation_store.dart';
import '../../services/search_intent.dart';
import '../../services/speech_input.dart';
import '../../widgets/recommendation_card.dart';
import '../detail/detail_screen.dart';

/// 검색. 서버를 부르지 않고 홈이 이미 받아 둔 오늘의 추천 안에서 찾는다.
///
/// 세 단계로 찾는다.
/// 1. 친 말 그대로: 낱말이 모두 들어 있는 항목(제목·장소·카테고리·이유).
/// 2. 앱 규칙: "나는 오늘 뮤지컬이 보고싶어" 같은 문장을 카테고리·키워드·
///    거리로 바꿔 거른다. 마이크로 말한 문장은 대개 여기서 풀린다.
/// 3. 서버(Gemini): 규칙이 아무것도 뽑지 못한 문장만 보낸다. 서버에 키가
///    없으면 '이해하지 못함' 이 와서 2단계까지로 동작한다.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SearchScreen()));
  }

  /// 최근 검색어 저장 키와 개수.
  static const String recentKey = 'recent_searches';
  static const int recentLimit = 8;

  /// 타이핑이 멈춘 뒤 서버 해석을 부르기까지 기다리는 시간.
  static const Duration remoteDebounce = Duration(milliseconds: 900);

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  List<String> _recent = const [];

  /// 서버 해석 결과. 같은 문장을 두 번 묻지 않는다.
  final Map<String, SearchIntent> _remote = {};
  final Set<String> _remotePending = {};
  Timer? _remoteTimer;

  bool _listening = false;
  bool _micUnavailable = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onQueryChanged);
    _loadRecent();
  }

  @override
  void dispose() {
    _remoteTimer?.cancel();
    if (_listening) SpeechInput.instance.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _recent = prefs.getStringList(SearchScreen.recentKey) ?? const [];
    });
  }

  /// 방금 쓴 검색어를 맨 앞에 둔다. 같은 말은 하나만 남긴다.
  Future<void> _remember(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final next = [
      trimmed,
      ..._recent.where((q) => q != trimmed),
    ].take(SearchScreen.recentLimit).toList();
    setState(() => _recent = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(SearchScreen.recentKey, next);
  }

  Future<void> _clearRecent() async {
    setState(() => _recent = const []);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(SearchScreen.recentKey);
  }

  void _use(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _remember(query);
    _requestRemote(query, immediate: true);
  }

  void _submit(String query) {
    _remember(query);
    _requestRemote(query, immediate: true);
  }

  void _onQueryChanged() {
    setState(() {});
    _requestRemote(_controller.text);
  }

  List<Recommendation> get _pool => _dedupe(
    RecommendationStore.instance.notifier.value.feed?.all ??
        const <Recommendation>[],
  );

  /// 규칙으로 못 푼 문장만 서버에 묻는다. 타이핑 중엔 잠시 기다린다.
  void _requestRemote(String raw, {bool immediate = false}) {
    _remoteTimer?.cancel();
    final query = raw.trim();
    if (query.isEmpty || !_needsRemote(query)) return;
    if (_remote.containsKey(query) || _remotePending.contains(query)) return;
    if (immediate) {
      _fetchRemote(query);
      return;
    }
    _remoteTimer = Timer(
      SearchScreen.remoteDebounce,
      () => _fetchRemote(query),
    );
  }

  bool _needsRemote(String query) {
    if (query.length < 2) return false;
    if (search(_pool, query).isNotEmpty) return false;
    return !SearchIntentParser.parse(query).understood;
  }

  Future<void> _fetchRemote(String query) async {
    setState(() => _remotePending.add(query));
    SearchIntent intent;
    try {
      intent = SearchIntent.fromJson(
        await ApiClient.instance.parseSearchIntent(query),
      );
    } on ApiException {
      intent = const SearchIntent.empty(source: 'error');
    }
    if (!mounted) return;
    setState(() {
      _remotePending.remove(query);
      _remote[query] = intent;
    });
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await SpeechInput.instance.stop();
      return;
    }
    _focus.unfocus();
    final ready = await SpeechInput.instance.initialize();
    if (!mounted) return;
    if (!ready) {
      setState(() => _micUnavailable = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('마이크를 쓸 수 없어요. 음성 인식 권한을 확인해주세요')),
      );
      return;
    }
    setState(() => _listening = true);
    await SpeechInput.instance.listen(
      onResult: (text, isFinal) {
        if (!mounted) return;
        _controller.text = text;
        _controller.selection = TextSelection.collapsed(offset: text.length);
        if (isFinal && text.trim().isNotEmpty) _submit(text);
      },
      onDone: () {
        if (mounted) setState(() => _listening = false);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _controller.text.trim();

    return Scaffold(
      body: SafeArea(
        child: ValueListenableBuilder<FeedState>(
          valueListenable: RecommendationStore.instance.notifier,
          builder: (context, state, _) {
            final feed = state.feed;
            final pool = _dedupe(feed?.all ?? const <Recommendation>[]);
            final now = feed?.baseDate ?? DateTime.now();
            final outcome = resolve(
              pool,
              query,
              remote: _remote[query],
              remotePending: _remotePending.contains(query),
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: '뒤로',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                      Expanded(
                        child: _SearchField(
                          controller: _controller,
                          focusNode: _focus,
                          listening: _listening,
                          micEnabled: !_micUnavailable,
                          onSubmitted: _submit,
                          onClear: () => _controller.clear(),
                          onMicTap: _toggleMic,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_listening) const _ListeningBanner(),
                Expanded(
                  child: query.isEmpty
                      ? _Idle(
                          poolCount: pool.length,
                          recent: _recent,
                          onRecentTap: _use,
                          onClearRecent: _clearRecent,
                        )
                      : outcome.results.isEmpty
                      ? _NoResults(query: query, outcome: outcome)
                      : ValueListenableBuilder<Set<String>>(
                          valueListenable: FavoriteStore.instance.favorites,
                          builder: (context, favorites, _) =>
                              ListView.separated(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  4,
                                  20,
                                  24,
                                ),
                                itemCount: outcome.results.length + 1,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 12),
                                itemBuilder: (context, index) {
                                  if (index == 0) {
                                    return _ResultHeader(
                                      count: outcome.results.length,
                                      intent: outcome.intent,
                                    );
                                  }
                                  final item = outcome.results[index - 1];
                                  return RecommendationCard(
                                    item: item,
                                    now: now,
                                    isFavorite: favorites.contains(item.id),
                                    onFavoriteToggle: () =>
                                        FavoriteStore.instance.toggle(item),
                                    onTap: () {
                                      _remember(query);
                                      openRecommendationDetail(
                                        context,
                                        item,
                                        now: now,
                                      );
                                    },
                                  );
                                },
                              ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static List<Recommendation> _dedupe(Iterable<Recommendation> items) {
    final seen = <String>{};
    return [
      for (final item in items)
        if (seen.add(item.id)) item,
    ];
  }

  /// 세 단계 검색을 한 번에 푼다. 순수 함수라 테스트에서 바로 부른다.
  ///
  /// 1. 친 말 그대로 찾아 있으면 그것.
  /// 2. 없으면 앱 규칙 해석. 조건을 뽑았으면 그 결과(없어도 조건은 보여준다).
  /// 3. 규칙도 못 풀면 서버 해석 [remote] 를 쓴다. 아직 오지 않았으면
  ///    [remotePending] 으로 기다리는 중이라고 알린다.
  static SearchOutcome resolve(
    List<Recommendation> pool,
    String query, {
    SearchIntent? remote,
    bool remotePending = false,
  }) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const SearchOutcome(results: []);

    final plain = search(pool, trimmed);
    if (plain.isNotEmpty) return SearchOutcome(results: plain);

    final local = SearchIntentParser.parse(trimmed);
    if (local.understood) {
      return SearchOutcome(
        results: SearchIntentParser.apply(local, pool),
        intent: local,
      );
    }
    if (remote != null && remote.understood) {
      return SearchOutcome(
        results: SearchIntentParser.apply(remote, pool),
        intent: remote,
      );
    }
    return SearchOutcome(
      results: const [],
      remotePending: remotePending,
      remoteFailed: remote != null,
    );
  }

  /// [query] 의 낱말이 모두 들어 있는 항목을 Today Score 순으로.
  ///
  /// 대소문자와 띄어쓰기는 무시한다. '서울숲 재즈' 로 '서울숲재즈피크닉' 을
  /// 찾을 수 있어야 한다.
  static List<Recommendation> search(List<Recommendation> pool, String query) {
    final terms = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .map(_compact)
        .where((t) => t.isNotEmpty)
        .toList();
    if (terms.isEmpty) return const [];
    final matched = [
      for (final item in pool)
        if (terms.every(_haystack(item).contains)) item,
    ]..sort((a, b) => b.todayScore.compareTo(a.todayScore));
    return matched;
  }

  static String _haystack(Recommendation item) => _compact(
    '${item.title} ${item.place} ${item.category.label} ${item.reason}'
        .toLowerCase(),
  );

  static String _compact(String text) => text.replaceAll(RegExp(r'\s+'), '');
}

/// 한 번의 검색이 어떻게 풀렸는지.
class SearchOutcome {
  const SearchOutcome({
    required this.results,
    this.intent,
    this.remotePending = false,
    this.remoteFailed = false,
  });

  final List<Recommendation> results;

  /// 문장을 조건으로 바꿔 찾았으면 그 조건. 친 말 그대로 찾았으면 null.
  final SearchIntent? intent;

  /// 서버 해석을 기다리는 중.
  final bool remotePending;

  /// 서버도 이해하지 못했거나(키 없음 포함) 부르지 못했다.
  final bool remoteFailed;
}

/// 흰 알약 모양 입력 칸. 지우기 버튼은 글자가 있을 때만, 마이크는 항상.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.listening,
    required this.micEnabled,
    required this.onSubmitted,
    required this.onClear,
    required this.onMicTap,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool listening;
  final bool micEnabled;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final VoidCallback onMicTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      height: 48,
      padding: const EdgeInsets.fromLTRB(14, 0, 4, 0),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: listening ? scheme.primary : scheme.outline),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: onSubmitted,
              style: textTheme.bodyLarge,
              decoration: InputDecoration(
                hintText: listening ? '말해보세요' : '오늘 뭐 볼까? 말로도 찾아요',
                hintStyle: textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                border: InputBorder.none,
                isCollapsed: true,
              ),
            ),
          ),
          if (controller.text.isNotEmpty && !listening)
            IconButton(
              tooltip: '지우기',
              onPressed: onClear,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.cancel_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ),
          IconButton(
            tooltip: listening ? '듣기 멈추기' : '말로 찾기',
            onPressed: micEnabled ? onMicTap : null,
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              backgroundColor: listening ? scheme.primary : Colors.transparent,
              foregroundColor: listening
                  ? scheme.onPrimary
                  : scheme.onSurfaceVariant,
            ),
            icon: Icon(
              listening ? Icons.stop_rounded : Icons.mic_rounded,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }
}

/// 듣는 동안 입력 칸 아래에 뜨는 안내. 마이크가 살아 있음을 맥박으로 보인다.
class _ListeningBanner extends StatefulWidget {
  const _ListeningBanner();

  @override
  State<_ListeningBanner> createState() => _ListeningBannerState();
}

class _ListeningBannerState extends State<_ListeningBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Row(
        children: [
          FadeTransition(
            opacity: Tween(begin: 0.35, end: 1.0).animate(_pulse),
            child: Icon(
              Icons.graphic_eq_rounded,
              size: 18,
              color: scheme.primary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '듣고 있어요. "오늘 뮤지컬 보고 싶어" 처럼 말해보세요',
              style: textTheme.bodySmall?.copyWith(color: scheme.primary),
            ),
          ),
        ],
      ),
    );
  }
}

/// 결과 목록 맨 위. 몇 개 찾았는지와 문장을 어떻게 읽었는지.
class _ResultHeader extends StatelessWidget {
  const _ResultHeader({required this.count, required this.intent});

  final int count;
  final SearchIntent? intent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);

    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$count개 찾았어요', style: muted),
          if (intent != null) ...[
            const SizedBox(height: 6),
            _IntentChip(intent: intent!),
          ],
        ],
      ),
    );
  }
}

/// 해석된 조건. 규칙은 슬라이더 아이콘, 서버(AI)는 반짝이 아이콘.
class _IntentChip extends StatelessWidget {
  const _IntentChip({required this.intent});

  final SearchIntent intent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final label = intent.fromServer
        ? 'AI가 이해한 조건 · ${intent.summary}'
        : '${intent.summary}(으)로 찾았어요';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            intent.fromServer ? Icons.auto_awesome_rounded : Icons.tune_rounded,
            size: 14,
            color: scheme.primary,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelMedium?.copyWith(
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 아직 아무것도 치지 않았을 때. 최근 검색어와 검색 범위 안내.
class _Idle extends StatelessWidget {
  const _Idle({
    required this.poolCount,
    required this.recent,
    required this.onRecentTap,
    required this.onClearRecent,
  });

  final int poolCount;
  final List<String> recent;
  final ValueChanged<String> onRecentTap;
  final VoidCallback onClearRecent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        if (recent.isNotEmpty) ...[
          Row(
            children: [
              Text('최근 검색', style: textTheme.titleSmall),
              const Spacer(),
              TextButton(
                onPressed: onClearRecent,
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onSurfaceVariant,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('지우기'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final query in recent)
                ActionChip(
                  label: Text(query),
                  avatar: Icon(
                    Icons.history_rounded,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                  onPressed: () => onRecentTap(query),
                ),
            ],
          ),
          const SizedBox(height: 28),
        ],
        Text(
          poolCount > 0 ? '오늘 추천 $poolCount개에서 찾아요' : '아직 받아 둔 추천이 없어요',
          style: textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        Text(
          poolCount > 0
              ? '제목, 장소, 카테고리로 찾거나 마이크를 눌러 문장으로 말해보세요.\n'
                    '"청계천 근처 축제 있어?" 처럼 말하면 조건으로 바꿔 찾아요.'
              : '홈에서 목록을 받은 뒤 다시 시도해주세요.',
          style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _NoResults extends StatelessWidget {
  const _NoResults({required this.query, required this.outcome});

  final String query;
  final SearchOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final intent = outcome.intent;

    if (outcome.remotePending) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(height: 14),
            Text('문장을 이해하고 있어요…', style: textTheme.titleSmall),
          ],
        ),
      );
    }

    final String title;
    final String hint;
    if (intent != null) {
      // 키워드는 요약에서 이미 따옴표로 감싸져 있다.
      title = '${intent.summary}에 맞는 오늘의 추천이 없어요';
      hint = '오늘 추천에 뽑힌 콘텐츠 안에서만 찾아요.\n다른 카테고리나 장소로 다시 말해보세요.';
    } else if (outcome.remoteFailed) {
      title = '무슨 말인지 알아듣지 못했어요';
      hint = '"오늘 뮤지컬 보고 싶어", "청계천 근처 축제" 처럼\n카테고리나 장소를 넣어 말해보세요.';
    } else {
      title = "'$query'에 맞는 오늘의 추천이 없어요";
      hint = '오늘 추천에 뽑힌 콘텐츠 안에서만 찾아요.\n다른 말로 다시 찾아보세요.';
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              intent == null && outcome.remoteFailed
                  ? Icons.hearing_disabled_rounded
                  : Icons.search_off_rounded,
              size: 36,
              color: scheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
