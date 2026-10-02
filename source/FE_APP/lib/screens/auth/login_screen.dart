import 'package:flutter/material.dart';

import '../../core/config/auth_config.dart';
import '../../core/constants/app_assets.dart';
import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../models/app_user.dart';
import '../../services/auth_service.dart';
import '../../services/auth_store.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/social_login_button.dart';
import '../onboarding/interest_screen.dart';

/// 로그인 화면.
///
/// 로그인은 선택이다. '둘러보기'로도 앱 전체를 쓸 수 있고, 로그인하면 기기의
/// 기존 행동 이력을 서버 계정에 합쳐 다른 기기에서도 개인화를 이어 간다.
///
/// 콘솔 키가 주입되지 않은 빌드에서는 해당 소셜 버튼을 그리지 않는다.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.returnToPrevious = false});

  /// 이미 온보딩을 마친 사용자가 마이 화면에서 로그인한 경우에는
  /// 관심사 설정을 다시 시작하지 않고 기존 화면으로 돌아간다.
  final bool returnToPrevious;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final AuthStore _auth = AuthStore.instance;

  /// 로그인 여부와 무관하게 온보딩 단계를 마쳤는지 보고 다음 화면을 정한다.
  void _goNext() {
    if (widget.returnToPrevious) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const InterestScreen()),
    );
  }

  Future<void> _signIn(AuthProvider provider) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final signedIn = await _auth.signIn(provider);
      if (!mounted) return;
      // 취소는 실패가 아니다. 조용히 제자리에 둔다.
      if (!signedIn) return;
      _goNext();
    } on AuthException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final config = AuthConfig.current;

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: _LoginDecor()),
          SafeArea(
            child: LayoutBuilder(
              // 작은 화면에서도 잘리지 않도록, 남는 공간은 Spacer 로 채우되
              // 공간이 모자라면 스크롤되게 한다.
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: IntrinsicHeight(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: ValueListenableBuilder<AuthProvider?>(
                        valueListenable: _auth.pending,
                        builder: (context, pending, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Spacer(flex: 6),
                            const Center(child: AppLogo(size: 184)),
                            const SizedBox(height: 40),
                            const _BrandTitle(),
                            const Spacer(flex: 5),
                            if (config.has(AuthProvider.kakao)) ...[
                              SocialLoginButton(
                                label: '카카오로 시작하기',
                                leading: const BrandMark(
                                  asset: AppAssets.kakaoSymbol,
                                  size: 20,
                                ),
                                backgroundColor: AppColors.kakaoYellow,
                                foregroundColor: AppColors.kakaoText,
                                shadowColor: AppColors.kakaoYellow.withValues(
                                  alpha: 0.4,
                                ),
                                borderRadius: 18,
                                busy: pending == AuthProvider.kakao,
                                onPressed: pending != null
                                    ? null
                                    : () => _signIn(AuthProvider.kakao),
                              ),
                              const SizedBox(height: 10),
                            ],
                            if (config.has(AuthProvider.google)) ...[
                              SocialLoginButton(
                                label: 'Google로 시작하기',
                                leading: const BrandMark(
                                  asset: AppAssets.googleG,
                                  size: 20,
                                ),
                                backgroundColor: scheme.surfaceContainerLowest,
                                foregroundColor: scheme.onSurface,
                                borderColor: scheme.outline,
                                borderRadius: 18,
                                busy: pending == AuthProvider.google,
                                onPressed: pending != null
                                    ? null
                                    : () => _signIn(AuthProvider.google),
                              ),
                              const SizedBox(height: 6),
                            ],
                            _BrowseButton(
                              // 소셜 버튼이 하나도 없으면 둘러보기가 유일한 진입로다.
                              // 그때까지 흐린 글씨로 두면 화면이 고장 난 것처럼 보인다.
                              primary: !config.hasAny,
                              onPressed: pending != null ? null : _goNext,
                            ),
                            const SizedBox(height: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 앱 이름과 슬로건. 이름은 작은 안내 글로, 슬로건이 헤드라인이다.
class _BrandTitle extends StatelessWidget {
  const _BrandTitle();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        Text(
          AppStrings.appName,
          textAlign: TextAlign.center,
          style: textTheme.labelLarge?.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          AppStrings.tagline,
          textAlign: TextAlign.center,
          style: textTheme.headlineMedium?.copyWith(fontSize: 30, height: 1.2),
        ),
        const SizedBox(height: 12),
        Text(
          '오늘 끝나는 공연·전시·축제를\n내 위치와 취향에 맞춰 골라드려요',
          textAlign: TextAlign.center,
          style: textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            height: 1.55,
          ),
        ),
      ],
    );
  }
}

/// 로그인 없이 둘러보기. 보통은 소셜 버튼보다 한 단계 가벼운 보조 액션이다.
class _BrowseButton extends StatelessWidget {
  const _BrowseButton({required this.onPressed, this.primary = false});

  final VoidCallback? onPressed;

  /// 화면의 유일한 진입로일 때 주 버튼처럼 보이게 한다.
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (primary) {
      return FilledButton(
        onPressed: onPressed,
        child: const Text('로그인 없이 둘러보기'),
      );
    }

    return Center(
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: scheme.onSurfaceVariant,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: const StadiumBorder(),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '로그인 없이 둘러보기',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// 마스코트 뒤의 장식. 옅은 원 두 겹과 아이콘의 노란 반짝임을 이어받은 별.
///
/// 터치는 그대로 아래로 통과시킨다.
class _LoginDecor extends StatelessWidget {
  const _LoginDecor();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          // 마스코트가 놓이는 높이(화면의 위쪽 35% 근처)를 원의 중심으로 잡는다.
          final center = Offset(width / 2, height * 0.36);

          return CustomPaint(
            painter: _LoginDecorPainter(center: center, width: width),
          );
        },
      ),
    );
  }
}

class _LoginDecorPainter extends CustomPainter {
  const _LoginDecorPainter({required this.center, required this.width});

  final Offset center;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    ring.color = AppColors.softBorder;
    canvas.drawCircle(center, width * 0.42, ring);
    ring.color = AppColors.softBorder.withValues(alpha: 0.45);
    canvas.drawCircle(center, width * 0.62, ring);

    // 네 꼭지 별. (중심, 크기, 색)
    final sparkles = <(Offset, double, Color)>[
      (
        center + Offset(-width * 0.31, -width * 0.2),
        9,
        AppColors.primaryOrange,
      ),
      (center + Offset(width * 0.33, -width * 0.3), 6, AppColors.primaryOrange),
      (center + Offset(width * 0.36, width * 0.14), 7, AppColors.accentOrange),
      (center + Offset(-width * 0.37, width * 0.22), 5, AppColors.accentOrange),
    ];
    for (final (point, radius, color) in sparkles) {
      canvas.drawPath(_sparkle(point, radius), Paint()..color = color);
    }

    final dot = Paint()..color = AppColors.lightOrange;
    canvas.drawCircle(center + Offset(width * 0.28, width * 0.36), 4, dot);
    canvas.drawCircle(center + Offset(-width * 0.34, -width * 0.02), 3, dot);
  }

  /// 안쪽으로 오목한 네 꼭지 별.
  static Path _sparkle(Offset c, double r) {
    final inner = r * 0.36;
    return Path()
      ..moveTo(c.dx, c.dy - r)
      ..lineTo(c.dx + inner, c.dy - inner)
      ..lineTo(c.dx + r, c.dy)
      ..lineTo(c.dx + inner, c.dy + inner)
      ..lineTo(c.dx, c.dy + r)
      ..lineTo(c.dx - inner, c.dy + inner)
      ..lineTo(c.dx - r, c.dy)
      ..lineTo(c.dx - inner, c.dy - inner)
      ..close();
  }

  @override
  bool shouldRepaint(_LoginDecorPainter oldDelegate) =>
      oldDelegate.center != center || oldDelegate.width != width;
}
