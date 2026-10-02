import 'package:flutter/material.dart';

/// 탭 화면 상단 제목 영역.
///
/// AppBar 대신 본문과 같은 흐름으로 두어, 모든 탭이 같은 여백과 같은 크기의
/// 큼직한 제목으로 시작하게 한다.
class TabHeader extends StatelessWidget {
  /// 좌우 여백을 스스로 갖는 기본형.
  const TabHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.eyebrow,
    this.trailing,
    this.titleStyle,
  }) : _inset = true;

  /// 부모가 이미 좌우 여백을 준 경우(리스트의 padding 등)에 쓰는 변형.
  const TabHeader.bare({
    super.key,
    required this.title,
    this.subtitle,
    this.eyebrow,
    this.trailing,
    this.titleStyle,
  }) : _inset = false;

  final String title;
  final String? subtitle;

  /// 제목 위의 작은 안내 글. 예: `오늘 밤의 하늘`
  final String? eyebrow;

  /// 우측 액션(아이콘 버튼 등).
  final Widget? trailing;

  /// 제목 글꼴을 바꿀 때(별자리 탭의 세리프 등).
  final TextStyle? titleStyle;

  final bool _inset;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final left = _inset ? 20.0 : 0.0;
    final right = _inset ? (trailing == null ? 20.0 : 16.0) : 0.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(left, 14, right, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (eyebrow != null) ...[
                  Text(
                    eyebrow!,
                    style: textTheme.labelMedium?.copyWith(
                      color: scheme.tertiary,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(title, style: titleStyle ?? textTheme.headlineMedium),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
