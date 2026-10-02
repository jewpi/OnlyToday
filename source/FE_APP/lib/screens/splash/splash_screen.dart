import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/config/server_config.dart';
import '../../core/constants/app_strings.dart';
import '../../services/auth_store.dart';
import '../../services/favorite_store.dart';
import '../../services/preferences_store.dart';
import '../../services/profile_store.dart';
import '../../widgets/app_logo.dart';
import '../auth/login_screen.dart';
import '../main_shell.dart';

/// 앱 진입 화면.
///
/// 저장된 설정을 읽는 동안 로고를 보여주고,
/// 온보딩을 이미 마친 사용자는 로그인을 건너뛰고 바로 홈으로 보낸다.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  /// 로고를 최소한 이만큼은 보여줘서 화면이 깜빡이지 않게 한다.
  static const Duration holdDuration = Duration(milliseconds: 1600);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    // 저장된 값 로딩과 최소 노출 시간을 함께 기다린다.
    await Future.wait<void>([
      PreferencesStore.instance.load(),
      FavoriteStore.instance.load(),
      AuthStore.instance.load(),
      ProfileStore.instance.load(),
      // 서버 주소는 첫 요청 전에 정해져 있어야 한다.
      ServerConfig.instance.load(),
      Future<void>.delayed(SplashScreen.holdDuration),
    ]);
    await FavoriteStore.instance.syncWithAccount();
    if (!mounted) return;

    final onboarded = PreferencesStore.instance.value.isComplete;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => onboarded ? const MainShell() : const LoginScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOut,
          builder: (context, value, child) => Opacity(
            opacity: value,
            child: Transform.translate(
              offset: Offset(0, (1 - value) * 12),
              child: child,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppLogo(size: 132),
              const SizedBox(height: 28),
              Text(
                AppStrings.appName,
                style: textTheme.labelLarge?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                AppStrings.tagline,
                textAlign: TextAlign.center,
                style: textTheme.titleLarge,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
