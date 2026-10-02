import 'package:flutter/material.dart';

/// 홈 추천 섹션 헤더.
///
/// 제목 끝의 강조 기호([mark])만 주황으로 칠해 브랜드 톤을 살린다.
/// 개수는 장식이 아니라 이 묶음이 몇 건인지 알려주는 정보라 부제 뒤에 붙인다.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.mark,
    this.subtitle,
    this.count,
    this.actionLabel,
    this.onAction,
    this.titleStyle,
    this.padding = const EdgeInsets.fromLTRB(20, 10, 20, 12),
  });

  final String title;
  final String? mark;
  final String? subtitle;

  /// 이 섹션의 콘텐츠 개수. `null` 이면 표시하지 않는다.
  final int? count;

  final String? actionLabel;
  final VoidCallback? onAction;

  /// 제목 글꼴을 바꿀 때(별자리 탭의 세리프 등).
  final TextStyle? titleStyle;

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final caption = switch ((subtitle, count)) {
      (final String text, final int n) => '$text · $n',
      (final String text, null) => text,
      (null, final int n) => '$n개',
      (null, null) => null,
    };

    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: title,
                    children: [
                      if (mark != null)
                        TextSpan(
                          text: mark,
                          style: TextStyle(color: scheme.primary),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle ?? textTheme.titleLarge,
                ),
                if (caption != null) ...[
                  const SizedBox(height: 2),
                  Text(caption, style: textTheme.bodySmall),
                ],
              ],
            ),
          ),
          if (actionLabel != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.fromLTRB(8, 4, 2, 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(actionLabel!),
                  const Icon(Icons.chevron_right_rounded, size: 16),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
