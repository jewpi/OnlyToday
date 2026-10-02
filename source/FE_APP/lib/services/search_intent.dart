import '../models/interest_category.dart';
import '../models/recommendation.dart';

/// 검색 문장에서 뽑아낸 조건.
///
/// "나는 오늘 뮤지컬이 보고싶어" → 카테고리 뮤지컬, 키워드 없음.
/// "청계천 근처 축제 있어?" → 카테고리 축제, 키워드 청계천, 5km 이내.
class SearchIntent {
  const SearchIntent({
    this.category,
    this.keywords = const [],
    this.maxDistanceKm,
    this.source = 'rules',
  });

  /// 아무것도 뽑지 못한 상태.
  const SearchIntent.empty({this.source = 'rules'})
    : category = null,
      keywords = const [],
      maxDistanceKm = null;

  final InterestCategory? category;

  /// 제목·장소·이유에서 찾을 낱말. 띄어쓰기는 무시하고 비교한다.
  final List<String> keywords;

  final double? maxDistanceKm;

  /// 누가 해석했는지. `rules`(앱 규칙) / `gemini`(서버) / `none`(서버 키 없음) / `error`.
  final String source;

  bool get understood =>
      category != null || keywords.isNotEmpty || maxDistanceKm != null;

  bool get fromServer => source == 'gemini';

  /// 화면에 보여주는 해석 요약. 예: `뮤지컬 · '청계천' · 5km 이내`
  String get summary => [
    if (category != null) category!.label,
    for (final word in keywords) "'$word'",
    if (maxDistanceKm != null) '${_km(maxDistanceKm!)} 이내',
  ].join(' · ');

  static String _km(double value) =>
      value == value.roundToDouble() ? '${value.round()}km' : '${value}km';

  /// 서버(`/api/v1/search/intent`) 응답에서 만든다. 모르는 값은 버린다.
  factory SearchIntent.fromJson(Map<String, Object?> json) {
    final source = (json['source'] as String?) ?? 'gemini';
    if (json['understood'] == false) return SearchIntent.empty(source: source);
    final distance = json['maxDistanceKm'];
    return SearchIntent(
      category: InterestCategory.fromName(json['category'] as String?),
      keywords: [
        for (final word in (json['keywords'] as List<Object?>? ?? const []))
          if (word is String && word.trim().isNotEmpty) word.trim(),
      ],
      maxDistanceKm: distance is num && distance > 0
          ? distance.toDouble()
          : null,
      source: source,
    );
  }

  @override
  String toString() =>
      'SearchIntent($category, $keywords, $maxDistanceKm, $source)';
}

/// 앱 안에서 즉시 도는 규칙 해석기.
///
/// 조사를 떼고, 군말을 버리고, 카테고리 말과 거리 표현을 조건으로 바꾼다.
/// 남은 낱말은 제목·장소에서 찾을 키워드다. 서버를 부르지 않으므로 오프라인
/// 에서도 되고 타이핑마다 돌려도 부담이 없다.
abstract final class SearchIntentParser {
  /// 뒤에 붙는 조사. 긴 것부터 떼야 '에서' 가 '서' 만 남기지 않는다.
  static const List<String> _particles = [
    '이랑',
    '에서',
    '으로',
    '까지',
    '부터',
    '에는',
    '에도',
    '이나',
    '하고',
    '은',
    '는',
    '이',
    '가',
    '을',
    '를',
    '도',
    '에',
    '로',
    '와',
    '과',
    '랑',
    '만',
    '의',
    '나',
    '요',
  ];

  /// 검색 조건이 되지 못하는 말. 주어·시점·바람·요청 표현.
  static const Set<String> _stopwords = {
    '나',
    '나는',
    '난',
    '내가',
    '저는',
    '전',
    '제가',
    '우리는',
    '우린',
    '오늘은',
    '오늘도',
    '지금은',
    '내',
    '우리',
    '저',
    '제',
    '너',
    '오늘',
    '지금',
    '이따',
    '나중',
    '요즘',
    '좀',
    '뭐',
    '뭔가',
    '어떤',
    '어디',
    '무슨',
    '것',
    '거',
    '게',
    '곳',
    '데',
    '볼',
    '갈',
    '할',
    '보고',
    '가고',
    '하고',
    '보러',
    '가러',
    '볼만한',
    '갈만한',
    '할만한',
    '보기',
    '가기',
    '있는',
    '하는',
    '되는',
    '있어',
    '있나',
    '있니',
    '있을까',
    '있으면',
    '없어',
    '없나',
    '있는지',
    '추천',
    '알려',
    '찾아',
    '보여',
    '해',
    '줘',
    '주세요',
    '해줘',
    '좋아',
    '좋은',
    '좋을',
    '재밌는',
    '재미있는',
    '괜찮은',
    '멋진',
    '근사한',
    '싶어',
    '싶다',
    '싶은데',
    '싶네',
    '싶습니다',
    '애들',
    '아이',
    '아이들',
    '친구',
    '가족',
    '연인',
    '부모님',
    '데이트',
    '혼자',
    '같이',
    '함께',
    '한번',
    '하나',
    '그냥',
    '진짜',
    '정말',
    '많이',
    '조금',
    '만한',
    '만하',
    '안에',
    '이내',
    '정도',
    '쯤',
    '근데',
    '그리고',
    '아니면',
  };

  /// 말의 끝이 이렇게 끝나면 동사·요청 표현으로 보고 버린다.
  static const List<String> _verbEndings = [
    '싶어',
    '싶다',
    '싶은데',
    '싶네요',
    '싶어요',
    '싶습니다',
    '줘',
    '주세요',
    '해줘',
    '해주세요',
    '할까',
    '볼까',
    '갈까',
    '있나',
    '있어',
    '있어요',
    '없어',
    '없나',
    '없어요',
    '있을까',
    '있습니까',
    '있나요',
    '될까',
    '어때',
    '어떨까',
    '보자',
    '가자',
    '하자',
    '할래',
    '볼래',
    '갈래',
    '해요',
    '에요',
    '예요',
    '이야',
    '이에요',
    '인데',
    '거든',
    '건데',
  ];

  /// 카테고리로 읽는 말. 첫 번째 것만 카테고리가 되고 나머지는 키워드로 남는다.
  static const Map<String, InterestCategory> _categoryWords = {
    '뮤지컬': InterestCategory.musical,
    '공연': InterestCategory.performance,
    '콘서트': InterestCategory.performance,
    '연주회': InterestCategory.performance,
    '음악회': InterestCategory.performance,
    '리사이틀': InterestCategory.performance,
    '독주회': InterestCategory.performance,
    '연극': InterestCategory.performance,
    '클래식': InterestCategory.performance,
    '국악': InterestCategory.performance,
    '오페라': InterestCategory.performance,
    '무용': InterestCategory.performance,
    '발레': InterestCategory.performance,
    '전시': InterestCategory.exhibition,
    '전시회': InterestCategory.exhibition,
    '미술': InterestCategory.exhibition,
    '미술관': InterestCategory.exhibition,
    '갤러리': InterestCategory.exhibition,
    '사진전': InterestCategory.exhibition,
    '박물관': InterestCategory.exhibition,
    '팝업': InterestCategory.popup,
    '팝업스토어': InterestCategory.popup,
    '축제': InterestCategory.festival,
    '페스티벌': InterestCategory.festival,
    '불꽃놀이': InterestCategory.festival,
    '마켓': InterestCategory.festival,
    '플리마켓': InterestCategory.festival,
    '스포츠': InterestCategory.sports,
    '경기': InterestCategory.sports,
    '야구': InterestCategory.sports,
    '축구': InterestCategory.sports,
    '농구': InterestCategory.sports,
    '배구': InterestCategory.sports,
    '마라톤': InterestCategory.sports,
    '자연': InterestCategory.nature,
    '공원': InterestCategory.nature,
    '산책': InterestCategory.nature,
    '숲': InterestCategory.nature,
    '수목원': InterestCategory.nature,
    '식물원': InterestCategory.nature,
    '캠핑': InterestCategory.nature,
    '등산': InterestCategory.nature,
    '트레킹': InterestCategory.nature,
    '천문': InterestCategory.astronomy,
    '별': InterestCategory.astronomy,
    '별자리': InterestCategory.astronomy,
    '유성우': InterestCategory.astronomy,
    '천체': InterestCategory.astronomy,
    '관측': InterestCategory.astronomy,
    '행성': InterestCategory.astronomy,
    '지역행사': InterestCategory.localEvent,
    '동네행사': InterestCategory.localEvent,
    '마을행사': InterestCategory.localEvent,
  };

  /// 거리 표현. 값은 km.
  static const Map<String, double> _distanceWords = {
    '걸어서': 2,
    '도보': 2,
    '걸어갈': 2,
    '가까운': 5,
    '가까이': 5,
    '근처': 5,
    '주변': 5,
    '인근': 5,
    '동네': 5,
    '멀지않은': 10,
  };

  static final RegExp _splitter = RegExp(r'[\s,\.!\?~·…]+');
  static final RegExp _kilometers = RegExp(r'(\d+(?:\.\d+)?)\s*(?:km|킬로|키로)');

  static SearchIntent parse(String raw) {
    var text = raw.trim().toLowerCase();
    if (text.isEmpty) return const SearchIntent.empty();

    double? maxDistance;
    final km = _kilometers.firstMatch(text);
    if (km != null) {
      maxDistance = double.tryParse(km.group(1)!);
      text = text.replaceFirst(km.group(0)!, ' ');
    }

    InterestCategory? category;
    final keywords = <String>[];
    for (final token in text.split(_splitter)) {
      // '나는'·'난' 처럼 조사를 떼면 한 글자만 남는 말은 통째로 걸러야 한다.
      if (token.isEmpty || _stopwords.contains(token)) continue;
      final word = _stripParticles(token);
      if (word.isEmpty) continue;

      final distance = _distanceWords[word];
      if (distance != null) {
        maxDistance ??= distance;
        continue;
      }
      final matched = _categoryWords[word];
      if (matched != null) {
        if (category == null) {
          category = matched;
          continue;
        }
        // 두 번째 카테고리 말은 제목 검색어로 남긴다('재즈 콘서트' 의 재즈처럼).
      }
      if (_stopwords.contains(word) || _isVerb(word)) continue;
      // 한 글자는 검색어로 너무 헐겁다('수', '안'). 카테고리 말('별', '숲')은
      // 위에서 이미 걸렸다.
      if (word.length < 2) continue;
      if (!keywords.contains(word)) keywords.add(word);
    }

    return SearchIntent(
      category: category,
      keywords: keywords,
      maxDistanceKm: maxDistance,
    );
  }

  /// 조사를 뗀다. 두 글자 미만이 남으면 조사가 아니라 낱말의 일부로 본다
  /// ('아이' 의 '이', '작가' 의 '가').
  static String _stripParticles(String token) {
    var word = token;
    for (var pass = 0; pass < 2; pass++) {
      var stripped = false;
      for (final particle in _particles) {
        if (word.length - particle.length >= 2 && word.endsWith(particle)) {
          final candidate = word.substring(0, word.length - particle.length);
          // 카테고리 말 자체가 조사처럼 끝나는 경우('전시')는 건드리지 않는다.
          if (_categoryWords.containsKey(word) || _stopwords.contains(word)) {
            return word;
          }
          word = candidate;
          stripped = true;
          break;
        }
      }
      if (!stripped) break;
    }
    return word;
  }

  static bool _isVerb(String word) =>
      _verbEndings.any((ending) => word.endsWith(ending));

  /// [intent] 로 [pool] 을 걸러 Today Score 순으로 돌려준다.
  ///
  /// 키워드가 둘 이상인데 모두 맞는 항목이 없으면 하나라도 맞는 항목으로
  /// 느슨하게 넓힌다. 말로 한 문장은 낱말이 흐트러지기 쉽다.
  static List<Recommendation> apply(
    SearchIntent intent,
    List<Recommendation> pool,
  ) {
    if (!intent.understood) return const [];
    final compactKeywords = intent.keywords.map(_compact).toList();

    Iterable<Recommendation> base = pool;
    if (intent.category != null) {
      base = base.where((item) => item.category == intent.category);
    }
    if (intent.maxDistanceKm != null) {
      base = base.where(
        (item) =>
            item.distanceKm != null &&
            item.distanceKm! <= intent.maxDistanceKm!,
      );
    }
    final candidates = base.toList();
    if (compactKeywords.isEmpty) {
      return candidates..sort(_byScore);
    }

    int hits(Recommendation item) {
      final haystack = _haystack(item);
      return compactKeywords.where(haystack.contains).length;
    }

    var matched = [
      for (final item in candidates)
        if (hits(item) == compactKeywords.length) item,
    ];
    if (matched.isEmpty && compactKeywords.length > 1) {
      matched =
          [
            for (final item in candidates)
              if (hits(item) > 0) item,
          ]..sort((a, b) {
            final byHits = hits(b).compareTo(hits(a));
            return byHits != 0 ? byHits : _byScore(a, b);
          });
      return matched;
    }
    return matched..sort(_byScore);
  }

  static int _byScore(Recommendation a, Recommendation b) =>
      b.todayScore.compareTo(a.todayScore);

  static String _haystack(Recommendation item) => _compact(
    '${item.title} ${item.place} ${item.category.label} ${item.reason}'
        .toLowerCase(),
  );

  static String _compact(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'\s+'), '');
}
