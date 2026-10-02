import 'package:flutter/material.dart';

import '../models/interest_category.dart';

/// 카드·상세에 붙는 작은 알약 배지의 공통 모양.
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    this.icon,
    this.border,
    this.height = 24,
  });

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;
  final Color? border;
  final double height;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      height: height,
      padding: EdgeInsets.fromLTRB(icon == null ? 8 : 7, 0, 8, 0),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: border == null ? null : Border.all(color: border!),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: 3),
          ],
          // 좁은 자리(Flexible 안)에 놓이면 글자가 줄임표로 줄어들어야 한다.
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 기간 배지. 임박(오늘 종료·D-1)은 주황, 오늘 시작은 먹색, 나머지는 흰색.
class PeriodPill extends StatelessWidget {
  const PeriodPill({
    super.key,
    required this.label,
    required this.urgent,
    this.height = 24,
  });

  final String label;
  final bool urgent;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final starting = label.contains('시작');

    if (urgent) {
      return Pill(
        label: label,
        height: height,
        background: scheme.primary,
        foreground: scheme.onPrimary,
      );
    }
    if (starting) {
      return Pill(
        label: label,
        height: height,
        background: scheme.onSurface,
        foreground: scheme.surface,
      );
    }
    return Pill(
      label: label,
      height: height,
      background: scheme.surfaceContainerLowest,
      foreground: scheme.onSurfaceVariant,
      border: scheme.outline,
    );
  }
}

/// 카테고리 배지. 연한 주황 바탕에 진한 주황 글자.
class CategoryPill extends StatelessWidget {
  const CategoryPill({super.key, required this.category, this.height = 24});

  final InterestCategory category;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Pill(
      label: category.label,
      icon: category.icon,
      height: height,
      background: scheme.primaryContainer,
      foreground: scheme.onPrimaryContainer,
    );
  }
}
