import 'package:flutter/material.dart';

/// 선택/해제 상태가 명확한 Chip.
///
/// 관심사 선택, 거리 선택, 지역 선택, 홈 카테고리 필터에서 공통으로 사용한다.
/// 선택 시 primary 주황으로 채워지고, 해제 시 흰 배경 + 부드러운 테두리.
class SelectableChip extends StatelessWidget {
  const SelectableChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.enabled = true,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  /// 고를 수 없는 상태인지.
  ///
  /// 숨기지 않고 흐리게 남긴다. 사라진 칩은 사용자가 이유를 알 수 없지만,
  /// 흐린 칩은 눌러 보고 이유를 들을 수 있다.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final background = switch ((selected, enabled)) {
      (true, _) => scheme.primary,
      (false, true) => scheme.surfaceContainerLowest,
      (false, false) => scheme.surfaceContainerLowest.withValues(alpha: 0.5),
    };
    final foreground = switch ((selected, enabled)) {
      (true, _) => scheme.onPrimary,
      (false, true) => scheme.onSurface,
      (false, false) => scheme.onSurfaceVariant.withValues(alpha: 0.6),
    };
    final border = selected
        ? scheme.primary
        : scheme.outline.withValues(alpha: enabled ? 1 : 0.4);

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: border, width: 1.2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: foreground),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: textTheme.labelLarge?.copyWith(
                    color: foreground,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
