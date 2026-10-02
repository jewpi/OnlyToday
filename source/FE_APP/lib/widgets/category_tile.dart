import 'package:flutter/material.dart';

/// 홈 상단의 카테고리 타일. 둥근 네모 아이콘 아래 라벨.
///
/// 칩보다 크게 두어 첫 화면에서 무엇을 고를 수 있는지 한눈에 보인다.
/// 스크롤해 내려가면 같은 선택이 작은 칩([SelectableChip])으로 이어진다.
class CategoryTile extends StatelessWidget {
  const CategoryTile({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  /// 고를 수 없는 상태인지. 숨기지 않고 흐리게 남겨 눌러 보면 이유를 듣게 한다.
  final bool enabled;

  /// 타일 한 칸의 가로 폭. 목록 높이 계산에도 쓴다.
  static const double width = 56;

  /// 아이콘 네모 + 간격 + 라벨 한 줄.
  ///
  /// 글줄 높이는 글꼴마다 소수점 아래에서 조금씩 달라 정확히 맞추면 1px
  /// 미만으로 넘칠 수 있다. 여유를 조금 둔다.
  static double heightFor(BuildContext context) =>
      width + 7 + MediaQuery.textScalerOf(context).scale(12) * 1.3 + 3;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    const radius = BorderRadius.all(Radius.circular(20));
    // 눌림 잉크는 아이콘 네모 안에만 그린다. 라벨까지 감싸면 네모와 어긋난
    // 회색 사각형이 뒤에 비친다. 투명 Material 이 네모 위에서 잉크만 받고,
    // 색은 아래 AnimatedContainer 가 그린다.
    final tile = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      width: width,
      height: width,
      decoration: BoxDecoration(
        color: selected ? scheme.primary : scheme.surfaceContainerLowest,
        borderRadius: radius,
        border: selected ? null : Border.all(color: scheme.outline),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          splashColor: (selected ? scheme.onPrimary : scheme.primary)
              .withValues(alpha: 0.18),
          highlightColor: (selected ? scheme.onPrimary : scheme.primary)
              .withValues(alpha: 0.10),
          child: Center(
            child: Icon(
              icon,
              size: 22,
              color: selected ? scheme.onPrimary : scheme.onSurface,
            ),
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: label,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        // 라벨을 눌러도 같은 동작. 잉크는 위 네모에서만 나온다.
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                tile,
                const SizedBox(height: 7),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: scheme.onSurface,
                    // heightFor 와 같은 줄높이. 테마 기본값(1.33)에 맡기면
                    // 0.4px 가 남아 넘친다.
                    height: 1.3,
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
