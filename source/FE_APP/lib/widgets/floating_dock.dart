import 'package:flutter/material.dart';

import '../core/constants/app_assets.dart';
import '../core/motion/motion.dart';
import '../core/theme/app_colors.dart';
import 'glass_panel.dart';

/// 독의 한 자리.
class DockDestination {
  const DockDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// 화면 아래에 떠 있는 탭 메뉴.
///
/// 하단 바처럼 화면 폭을 다 차지하지 않고 알약 하나로 떠 있다. 활성 탭만
/// 주황 알약에 라벨을 함께 보이고 나머지는 아이콘만 둔다. 목록을 아래로
/// 스크롤하는 동안에는 활성 알약 하나로 접혀 콘텐츠를 가리지 않는다.
///
/// 접힌 알약을 누르면 다시 펼쳐진다([onExpandRequested]).
class FloatingDock extends StatelessWidget {
  const FloatingDock({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.collapsed = false,
    this.onExpandRequested,
    this.dark = false,
  });

  final List<DockDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// 활성 탭 하나만 남기고 접혔는지.
  final bool collapsed;

  /// 접힌 알약을 눌렀을 때. 펼치는 일을 부모가 맡는다.
  final VoidCallback? onExpandRequested;

  /// 어두운 화면(별자리 탭) 위에 놓이는지.
  final bool dark;

  /// 알약 안 버튼 크기.
  static const double itemSize = 48;

  /// 독 전체 높이(버튼 + 안쪽 여백).
  static const double height = itemSize + 12;

  /// 화면 아래 가장자리에서 띄우는 거리.
  static const double bottomInset = 18;

  /// 스크롤 콘텐츠가 독 뒤에 숨지 않도록 아래에 비워 둘 높이.
  static const double clearance = height + bottomInset + 12;

  /// 접힌 상태에서도 남는 활성 알약. 테스트가 독을 펼칠 때 이 키를 누른다.
  static const Key activeKey = Key('dock-active');

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '주 메뉴',
      child: GlassPanel(
        dark: dark,
        padding: const EdgeInsets.all(6),
        child: AnimatedSize(
          duration: Motion.medium,
          curve: Motion.emphasized,
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, destination) in destinations.indexed)
                if (index == selectedIndex)
                  _ActivePill(
                    key: activeKey,
                    destination: destination,
                    onTap: collapsed
                        ? (onExpandRequested ?? () {})
                        : () => onSelected(index),
                  )
                else if (!collapsed) ...[
                  if (index > 0) const SizedBox(width: 2),
                  _DockItem(
                    destination: destination,
                    dark: dark,
                    onTap: () => onSelected(index),
                  ),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 활성 탭. 주황 알약에 아이콘과 라벨.
class _ActivePill extends StatelessWidget {
  const _ActivePill({
    super.key,
    required this.destination,
    required this.onTap,
  });

  final DockDestination destination;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: true,
      label: destination.label,
      child: Material(
        color: AppColors.primaryOrange,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 16, 0),
            child: SizedBox(
              height: FloatingDock.itemSize,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    destination.selectedIcon,
                    size: 21,
                    color: AppColors.mainText,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    destination.label,
                    style: textTheme.labelLarge?.copyWith(
                      color: AppColors.mainText,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 비활성 탭. 아이콘만.
class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.destination,
    required this.dark,
    required this.onTap,
  });

  final DockDestination destination;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = dark
        ? AppColors.white.withValues(alpha: 0.72)
        : AppColors.secondaryText;

    return Tooltip(
      message: destination.label,
      child: Semantics(
        button: true,
        label: destination.label,
        child: InkResponse(
          onTap: onTap,
          radius: FloatingDock.itemSize / 2,
          child: SizedBox.square(
            dimension: FloatingDock.itemSize,
            child: Center(
              child: Icon(destination.icon, size: 23, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

/// 넓은 화면(태블릿·웹)에서 독 대신 왼쪽에 세워 두는 레일.
///
/// 같은 목적지를 받아 세로로 늘어놓는다. 마지막 항목(마이)은 아래로 내려
/// 프로필 자리처럼 둔다.
class SideRail extends StatelessWidget {
  const SideRail({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.onLogoTap,
  });

  final List<DockDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback? onLogoTap;

  static const double width = 92;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final last = destinations.length - 1;

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest.withValues(alpha: 0.8),
        border: Border(right: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            const SizedBox(height: 20),
            Semantics(
              button: true,
              label: '오늘만 홈',
              child: InkWell(
                onTap: onLogoTap,
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(
                  AppAssets.appIcon,
                  width: 48,
                  height: 48,
                  cacheWidth: 144,
                  errorBuilder: (context, _, _) =>
                      const SizedBox.square(dimension: 48),
                ),
              ),
            ),
            const SizedBox(height: 24),
            for (final (index, destination) in destinations.indexed) ...[
              if (index == last) const Spacer(),
              _RailItem(
                destination: destination,
                selected: index == selectedIndex,
                onTap: () => onSelected(index),
              ),
              if (index < last - 1) const SizedBox(height: 6),
            ],
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final DockDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final foreground = selected ? AppColors.mainText : scheme.onSurfaceVariant;

    return Tooltip(
      message: destination.label,
      child: Semantics(
        button: true,
        selected: selected,
        label: destination.label,
        child: Material(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 64,
              height: 64,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    selected ? destination.selectedIcon : destination.icon,
                    size: 22,
                    color: foreground,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    destination.label,
                    style: textTheme.labelSmall?.copyWith(
                      color: foreground,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
