import 'package:flutter/material.dart';

/// 지도 오른쪽에 세로로 붙는 조작 버튼 묶음.
///
/// 손가락 두 개를 쓰기 어려운 상황(한 손 조작, 장갑)에서도 배율을 바꿀 수
/// 있어야 한다. 핀치 줌만 두면 그 사용자는 지도를 제대로 못 쓴다.
class MapControls extends StatelessWidget {
  const MapControls({
    super.key,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onRecenter,
    required this.onLocate,
    required this.locating,
    this.canZoomIn = true,
    this.canZoomOut = true,
  });

  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;

  /// 기준 위치와 활동 반경이 보이도록 되돌린다.
  final VoidCallback onRecenter;

  /// 단말 GPS 로 지금 있는 곳을 찍는다.
  final VoidCallback onLocate;

  /// GPS 를 기다리는 중인지.
  final bool locating;

  final bool canZoomIn;
  final bool canZoomOut;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 확대·축소는 한 덩어리로 붙여 둬야 손가락을 옮기지 않고 연달아 누른다.
        MapControlGroup(
          children: [
            MapControlButton(
              icon: Icons.add_rounded,
              tooltip: '확대',
              onPressed: canZoomIn ? onZoomIn : null,
            ),
            const MapControlDivider(),
            MapControlButton(
              icon: Icons.remove_rounded,
              tooltip: '축소',
              onPressed: canZoomOut ? onZoomOut : null,
            ),
          ],
        ),
        const SizedBox(height: 10),
        MapControlGroup(
          children: [
            MapControlButton(
              icon: Icons.crop_free_rounded,
              tooltip: '기준 위치와 범위 보기',
              onPressed: onRecenter,
            ),
          ],
        ),
        const SizedBox(height: 10),
        MapControlGroup(
          children: [
            MapControlButton(
              icon: Icons.my_location_rounded,
              tooltip: '지금 내 위치',
              highlighted: true,
              busy: locating,
              onPressed: locating ? null : onLocate,
            ),
          ],
        ),
      ],
    );
  }
}

/// 버튼 하나 이상을 담는 떠 있는 흰 상자.
class MapControlGroup extends StatelessWidget {
  const MapControlGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: scheme.onSurface.withValues(alpha: 0.18),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class MapControlDivider extends StatelessWidget {
  const MapControlDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 1,
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

class MapControlButton extends StatelessWidget {
  const MapControlButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.highlighted = false,
    this.busy = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// 주 동작이라 색을 주는지.
  final bool highlighted;

  /// 진행 중이라 표시를 돌릴지.
  final bool busy;

  static const double _size = 44;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final color = highlighted ? scheme.primary : scheme.onSurface;

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: _size,
          height: _size,
          child: Center(
            child: busy
                ? SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: scheme.primary,
                    ),
                  )
                : Icon(
                    icon,
                    size: 21,
                    // 못 누르는 상태를 색으로 알려 준다.
                    color: enabled
                        ? color
                        : scheme.onSurfaceVariant.withValues(alpha: 0.4),
                  ),
          ),
        ),
      ),
    );
  }
}
