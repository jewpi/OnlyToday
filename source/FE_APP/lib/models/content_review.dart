/// 콘텐츠에 남긴 리뷰 한 건. 작성자 식별자는 서버가 주지 않고 [mine] 만 준다.
class ContentReview {
  const ContentReview({
    required this.id,
    required this.nickname,
    required this.rating,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
    this.profileImageUrl,
    this.mine = false,
  });

  final String id;
  final String nickname;
  final String? profileImageUrl;

  /// 1~5.
  final int rating;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// 지금 이 기기(또는 계정)가 쓴 리뷰인지.
  final bool mine;

  bool get edited => updatedAt.difference(createdAt).inSeconds > 5;

  static ContentReview? tryParse(Map<String, Object?> json) {
    final id = json['id'];
    final nickname = json['nickname'];
    final rating = json['rating'];
    final createdAt = DateTime.tryParse(json['createdAt'] as String? ?? '');
    final updatedAt = DateTime.tryParse(json['updatedAt'] as String? ?? '');
    if (id is! String ||
        nickname is! String ||
        rating is! num ||
        createdAt == null ||
        updatedAt == null) {
      return null;
    }
    return ContentReview(
      id: id,
      nickname: nickname,
      profileImageUrl: json['profileImageUrl'] as String?,
      rating: rating.round().clamp(1, 5),
      body: (json['body'] as String?) ?? '',
      createdAt: createdAt.toLocal(),
      updatedAt: updatedAt.toLocal(),
      mine: json['mine'] == true,
    );
  }
}

/// 한 콘텐츠의 리뷰 목록과 요약.
class ReviewList {
  const ReviewList({
    required this.items,
    required this.count,
    this.averageRating,
    this.mine,
  });

  const ReviewList.empty()
    : items = const [],
      count = 0,
      averageRating = null,
      mine = null;

  /// 내 리뷰가 있으면 맨 앞.
  final List<ContentReview> items;
  final int count;
  final double? averageRating;
  final ContentReview? mine;

  /// 내 것을 뺀 다른 사람들 리뷰.
  List<ContentReview> get others => [
    for (final item in items)
      if (!item.mine) item,
  ];

  factory ReviewList.fromJson(Map<String, Object?> json) {
    final items = <ContentReview>[];
    for (final value in (json['items'] as List<Object?>? ?? const [])) {
      if (value is! Map) continue;
      final parsed = ContentReview.tryParse(value.cast<String, Object?>());
      if (parsed != null) items.add(parsed);
    }
    final rawMine = json['mine'];
    final average = json['averageRating'];
    return ReviewList(
      items: items,
      count: (json['count'] as num?)?.toInt() ?? items.length,
      averageRating: average is num ? average.toDouble() : null,
      mine: rawMine is Map
          ? ContentReview.tryParse(rawMine.cast<String, Object?>())
          : null,
    );
  }
}
