import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../models/content_review.dart';
import '../../services/profile_store.dart';
import '../../services/reviews_controller.dart';
import '../../widgets/report_sheet.dart';

/// 상세 화면의 리뷰 탭. 요약 → 내 리뷰 쓰기 → 다른 사람 리뷰.
///
/// 한 사람이 한 콘텐츠에 리뷰 하나만 남긴다. 이미 썼으면 같은 칸이 수정
/// 폼이 되고 삭제 버튼이 생긴다. 로그인하지 않아도 남길 수 있고, 그때는
/// 서버가 정한 '익명 xxxx' 로 보인다.
class ReviewTab extends StatefulWidget {
  const ReviewTab({super.key, required this.controller});

  final ReviewsController controller;

  /// 리뷰 글 최대 길이. 서버와 같다.
  static const int maxBodyChars = 300;

  @override
  State<ReviewTab> createState() => _ReviewTabState();
}

class _ReviewTabState extends State<ReviewTab> {
  final TextEditingController _body = TextEditingController();
  int _rating = 0;

  /// 폼을 서버의 내 리뷰로 채웠는지. 사용자가 고치기 시작한 뒤에는 덮지 않는다.
  String? _filledFromId;

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
    widget.controller.addListener(_syncForm);
    _syncForm();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncForm);
    _body.dispose();
    super.dispose();
  }

  void _syncForm() {
    final mine = widget.controller.list?.mine;
    if (mine == null) {
      if (_filledFromId != null) {
        // 내 리뷰가 지워졌다. 폼을 비운다.
        _filledFromId = null;
        _rating = 0;
        _body.clear();
      }
      return;
    }
    if (_filledFromId == mine.id && _body.text == mine.body) return;
    if (_filledFromId == null || _filledFromId == mine.id) {
      _filledFromId = mine.id;
      _rating = mine.rating;
      _body.text = mine.body;
    }
    setState(() {});
  }

  bool get _dirty {
    final mine = widget.controller.list?.mine;
    if (mine == null) return _rating > 0;
    return mine.rating != _rating || mine.body != _body.text.trim();
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final wasMine = widget.controller.list?.mine != null;
    FocusScope.of(context).unfocus();
    final ok = await widget.controller.save(
      rating: _rating,
      body: _body.text.trim(),
    );
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (wasMine ? '리뷰를 고쳤어요' : '리뷰를 남겼어요')
              : (widget.controller.error ?? '리뷰를 저장하지 못했어요'),
        ),
      ),
    );
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('리뷰를 지울까요?'),
        content: const Text('지운 리뷰는 되돌릴 수 없어요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            child: const Text('지우기'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await widget.controller.remove();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok ? '리뷰를 지웠어요' : (widget.controller.error ?? '리뷰를 지우지 못했어요'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final list = controller.list;
        if (list == null) {
          if (controller.loading) return const _Loading();
          return _LoadFailed(
            message: controller.error ?? '리뷰를 불러올 수 없어요',
            onRetry: controller.load,
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Summary(list: list),
            const SizedBox(height: 16),
            _Composer(
              rating: _rating,
              body: _body,
              mine: list.mine,
              saving: controller.saving,
              canSave: _rating > 0 && _dirty && !controller.saving,
              onRating: (value) => setState(() => _rating = value),
              onSave: _save,
              onDelete: list.mine == null ? null : _delete,
            ),
            const SizedBox(height: 24),
            _OthersHeader(count: list.others.length),
            const SizedBox(height: 10),
            if (list.others.isEmpty)
              _EmptyOthers(hasMine: list.mine != null)
            else
              for (final review in list.others) ...[
                _ReviewCard(review: review),
                const SizedBox(height: 10),
              ],
          ],
        );
      },
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 48),
    child: Center(
      child: SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2.4),
      ),
    ),
  );
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Text(message, style: textTheme.titleSmall),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
            child: const Text('다시 시도'),
          ),
        ],
      ),
    );
  }
}

/// 평균 별점과 개수.
class _Summary extends StatelessWidget {
  const _Summary({required this.list});

  final ReviewList list;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final average = list.averageRating;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Text(
            average == null ? '-' : average.toStringAsFixed(1),
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stars(rating: average ?? 0, size: 18),
              const SizedBox(height: 4),
              Text(
                list.count == 0 ? '아직 리뷰가 없어요' : '리뷰 ${list.count}개',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 내 리뷰 쓰기·고치기 칸.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.rating,
    required this.body,
    required this.mine,
    required this.saving,
    required this.canSave,
    required this.onRating,
    required this.onSave,
    required this.onDelete,
  });

  final int rating;
  final TextEditingController body;
  final ContentReview? mine;
  final bool saving;
  final bool canSave;
  final ValueChanged<int> onRating;
  final VoidCallback onSave;
  final VoidCallback? onDelete;

  static const List<String> _ratingWords = [
    '',
    '아쉬워요',
    '그냥 그래요',
    '괜찮아요',
    '좋아요',
    '최고예요',
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final name = ProfileStore.instance.displayName;
    final who = name == null
        ? '익명으로 남겨요 · 마이 탭에서 닉네임을 정할 수 있어요'
        : '$name 님으로 남겨요';

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.rate_review_rounded, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Text(
                mine == null ? '내 리뷰 남기기' : '내 리뷰',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.primary,
                  letterSpacing: 1,
                ),
              ),
              const Spacer(),
              Text(
                rating > 0 ? _ratingWords[rating] : '별을 눌러 점수를 주세요',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          StarPicker(value: rating, onChanged: saving ? null : onRating),
          const SizedBox(height: 12),
          TextField(
            controller: body,
            enabled: !saving,
            minLines: 2,
            maxLines: 5,
            maxLength: ReviewTab.maxBodyChars,
            textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              hintText: '어땠는지 짧게 남겨주세요 (선택)',
              filled: true,
              fillColor: scheme.surfaceContainerLowest,
              counterStyle: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: scheme.outlineVariant),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: scheme.outlineVariant),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  who,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (onDelete != null)
                TextButton(
                  onPressed: saving ? null : onDelete,
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onSurfaceVariant,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('삭제'),
                ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: canSave ? onSave : null,
                // 테마의 전체 폭 버튼 크기는 Row 안에서 쓸 수 없다.
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                child: saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(mine == null ? '리뷰 남기기' : '수정 저장'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OthersHeader extends StatelessWidget {
  const _OthersHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Text(
      count == 0 ? '다른 사람들의 리뷰' : '다른 사람들의 리뷰 $count',
      style: textTheme.titleSmall,
    );
  }
}

class _EmptyOthers extends StatelessWidget {
  const _EmptyOthers({required this.hasMine});

  final bool hasMine;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: Text(
          hasMine ? '아직 다른 리뷰가 없어요. 첫 리뷰를 남기셨네요!' : '첫 리뷰를 남겨보세요',
          style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// 다른 사람 리뷰 한 장.
class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.review});

  final ContentReview review;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Avatar(review: review),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      review.nickname,
                      style: textTheme.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Stars(rating: review.rating.toDouble(), size: 14),
                        const SizedBox(width: 8),
                        Text(
                          '${formatReviewDate(review.updatedAt)}'
                          '${review.edited ? ' · 수정됨' : ''}',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!review.mine)
                ReportIconButton(
                  target: ReportTarget.review,
                  targetId: review.id,
                  title: '리뷰 신고',
                ),
            ],
          ),
          if (review.body.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              review.body,
              style: textTheme.bodyMedium?.copyWith(height: 1.5),
            ),
          ],
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.review});

  final ContentReview review;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final url = review.profileImageUrl;
    final initial = review.nickname.trim().isEmpty
        ? '?'
        : review.nickname.trim().characters.first;
    return ClipOval(
      child: SizedBox(
        width: 36,
        height: 36,
        child: url == null || url.isEmpty
            ? Container(
                color: scheme.primaryContainer,
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(color: scheme.primary),
                ),
              )
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => Container(
                  color: scheme.primaryContainer,
                  alignment: Alignment.center,
                  child: Text(initial),
                ),
              ),
      ),
    );
  }
}

/// 별점 표시. 반 개 단위로 채운다.
class Stars extends StatelessWidget {
  const Stars({super.key, required this.rating, this.size = 16});

  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            rating >= i - 0.25
                ? Icons.star_rounded
                : rating >= i - 0.75
                ? Icons.star_half_rounded
                : Icons.star_outline_rounded,
            size: size,
            color: color,
          ),
      ],
    );
  }
}

/// 별 다섯 개를 눌러 점수를 고른다.
class StarPicker extends StatelessWidget {
  const StarPicker({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        for (var i = 1; i <= 5; i++)
          IconButton(
            tooltip: '$i점',
            onPressed: onChanged == null ? null : () => onChanged!(i),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            icon: Icon(
              i <= value ? Icons.star_rounded : Icons.star_outline_rounded,
              size: 32,
              color: i <= value ? scheme.primary : scheme.outline,
            ),
          ),
      ],
    );
  }
}

/// 리뷰 날짜. 오늘·어제는 말로, 그 밖은 월.일.
String formatReviewDate(DateTime when, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final day = DateTime(when.year, when.month, when.day);
  final base = DateTime(today.year, today.month, today.day);
  final diff = base.difference(day).inDays;
  if (diff <= 0) return '오늘';
  if (diff == 1) return '어제';
  if (when.year != today.year) return '${when.year}.${when.month}.${when.day}';
  return '${when.month}.${when.day}';
}
