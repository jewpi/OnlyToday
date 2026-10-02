import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../core/motion/motion.dart';
import '../services/main_shell_controller.dart';
import '../widgets/floating_dock.dart';
import 'favorite/favorite_screen.dart';
import 'home/home_screen.dart';
import 'map/map_screen.dart';
import 'my/my_screen.dart';
import 'sky/sky_screen.dart';

/// 메인 앱 골격: 다섯 탭을 IndexedStack 으로 살려 두고, 폰에서는 아래에
/// 떠 있는 독으로, 넓은 화면에서는 왼쪽 레일로 오간다.
///
/// 독은 목록을 아래로 스크롤하는 동안 활성 탭 하나로 접혀 콘텐츠를 가리지
/// 않고, 위로 스크롤하거나 탭을 바꾸면 다시 펼쳐진다.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  /// 이 폭부터는 독 대신 왼콽 레일을 쓴다.
  static const double railBreakpoint = 600;

  static const List<DockDestination> destinations = [
    DockDestination(
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      label: '홈',
    ),
    DockDestination(
      icon: Icons.map_outlined,
      selectedIcon: Icons.map_rounded,
      label: '지도',
    ),
    DockDestination(
      icon: Icons.auto_awesome_outlined,
      selectedIcon: Icons.auto_awesome_rounded,
      label: '별자리',
    ),
    DockDestination(
      icon: Icons.favorite_border_rounded,
      selectedIcon: Icons.favorite_rounded,
      label: '찜',
    ),
    DockDestination(
      icon: Icons.person_outline_rounded,
      selectedIcon: Icons.person_rounded,
      label: '마이',
    ),
  ];

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell>
    with SingleTickerProviderStateMixin {
  final MainShellController _controller = MainShellController.instance;

  /// 독이 활성 탭 하나로 접혀 있는지.
  bool _collapsed = false;

  /// 탭이 바뀔 때 새 화면이 떠오르며 들어오는 전환.
  ///
  /// [IndexedStack] 은 화면 상태를 살려 두는 대신 전환이 없어 뚝 끊긴다.
  /// 스택 전체에 짧은 페이드를 씌우면 상태를 잃지 않고도 연결감이 생긴다.
  late final AnimationController _swap = AnimationController(
    vsync: this,
    duration: Motion.slow,
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    // 새로 열린 셸은 홈에서 시작한다. 로그아웃 뒤 다시 들어왔을 때 이전에
    // 보던 탭이 남아 있으면 안 된다. 듣기 전에 맞춰야 setState 가 안 불린다.
    _controller.index.value = MainShellController.home;
    _controller.index.addListener(_onIndexChanged);
  }

  @override
  void dispose() {
    _controller.index.removeListener(_onIndexChanged);
    _swap.dispose();
    super.dispose();
  }

  void _onIndexChanged() {
    if (!mounted) return;
    setState(() => _collapsed = false);
    if (!Motion.reduced(context)) _swap.forward(from: 0);
  }

  void _select(int index) {
    if (index == _controller.index.value) {
      if (_collapsed) setState(() => _collapsed = false);
      return;
    }
    _controller.select(index);
  }

  /// 세로 스크롤 방향에 따라 독을 접고 펼친다.
  ///
  /// 가로 카드 목록을 넘길 때는 반응하지 않는다. 그건 페이지를 내려가는
  /// 동작이 아니다.
  bool _onScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    switch (notification.direction) {
      case ScrollDirection.reverse:
        if (!_collapsed) setState(() => _collapsed = true);
      case ScrollDirection.forward:
        if (_collapsed) setState(() => _collapsed = false);
      case ScrollDirection.idle:
        break;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _controller.index,
      builder: (context, index, _) {
        // 별자리 뷰는 회전 벡터 센서를 구독하므로 지금 보이는 탭인지 알려 준다.
        // IndexedStack 은 안 보이는 탭도 살려 두기 때문에, 넘기지 않으면 다른
        // 탭에 있는 동안에도 센서가 계속 돈다.
        final tabs = <Widget>[
          HomeScreen(active: index == MainShellController.home),
          const MapScreen(),
          SkyScreen(active: index == MainShellController.sky),
          const FavoriteScreen(),
          const MyScreen(),
        ];

        final stack = AnimatedBuilder(
          animation: _swap,
          child: IndexedStack(index: index, children: tabs),
          builder: (context, child) {
            final t = Curves.easeOutCubic.transform(_swap.value);
            return Opacity(
              opacity: 0.35 + 0.65 * t,
              child: Transform.translate(
                offset: Offset(0, (1 - t) * 12),
                child: child,
              ),
            );
          },
        );

        return LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= MainShell.railBreakpoint) {
              return Scaffold(
                body: Row(
                  children: [
                    SideRail(
                      destinations: MainShell.destinations,
                      selectedIndex: index,
                      onSelected: _select,
                      onLogoTap: () => _select(MainShellController.home),
                    ),
                    Expanded(child: stack),
                  ],
                ),
              );
            }

            final media = MediaQuery.of(context);
            final theme = Theme.of(context);
            // 스낵바는 중첩 Scaffold 중 가장 바깥(이 셸)의 아래에 뜬다. 그대로
            // 두면 독 뒤에 숨으므로, 이 Scaffold 가 읽는 테마에서 독 높이만큼
            // 띄운다. 상세처럼 셸 밖에 뜨는 화면은 영향을 받지 않는다.
            return Theme(
              data: theme.copyWith(
                snackBarTheme: theme.snackBarTheme.copyWith(
                  insetPadding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    media.padding.bottom + FloatingDock.clearance,
                  ),
                ),
              ),
              child: Scaffold(
                body: Stack(
                  children: [
                    // 탭 화면들이 독 뒤까지 스크롤되되, 마지막 내용은 독 위에서
                    // 끝나도록 아래 여백을 시스템 여백처럼 넘긴다.
                    MediaQuery(
                      data: media.copyWith(
                        padding: media.padding.copyWith(
                          bottom: media.padding.bottom + FloatingDock.clearance,
                        ),
                      ),
                      child: NotificationListener<UserScrollNotification>(
                        onNotification: _onScroll,
                        child: stack,
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: media.padding.bottom + FloatingDock.bottomInset,
                      child: Center(
                        child: FloatingDock(
                          destinations: MainShell.destinations,
                          selectedIndex: index,
                          onSelected: _select,
                          collapsed: _collapsed,
                          onExpandRequested: () =>
                              setState(() => _collapsed = false),
                          dark: index == MainShellController.sky,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
