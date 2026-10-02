import 'package:flutter/material.dart';

import '../../models/user_preferences.dart';
import '../../services/preferences_store.dart';
import '../../widgets/app_logo.dart';
import '../main_shell.dart';

/// 온보딩 완료: 선택한 설정을 요약하고 메인 홈으로 보낸다.
class OnboardingCompleteScreen extends StatelessWidget {
  const OnboardingCompleteScreen({super.key});

  void _goHome(BuildContext context) {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const MainShell()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: ValueListenableBuilder<UserPreferences>(
            valueListenable: PreferencesStore.instance.notifier,
            builder: (context, prefs, _) {
              final interests = prefs.sortedInterests
                  .map((c) => c.label)
                  .join(' · ');
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Spacer(flex: 2),
                  // 체크 표시 대신 마스코트가 맞이한다. 설정이 끝났다는 신호는
                  // 아래 문구가 충분히 준다.
                  const Center(child: AppLogo(size: 120)),
                  const SizedBox(height: 28),
                  Text(
                    '준비 완료!',
                    textAlign: TextAlign.center,
                    style: textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '이제 오늘 갈 만한 경험을\n딱 맞게 추천해드릴게요',
                    textAlign: TextAlign.center,
                    style: textTheme.bodyLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 32),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      child: Column(
                        children: [
                          _SummaryRow(
                            icon: Icons.favorite_rounded,
                            label: '관심사',
                            value: interests.isEmpty ? '선택 안 함' : interests,
                          ),
                          const Divider(),
                          _SummaryRow(
                            icon: Icons.radar_rounded,
                            label: '활동 범위',
                            value: prefs.distance.rangeLabel,
                          ),
                          const Divider(),
                          _SummaryRow(
                            icon: Icons.place_rounded,
                            label: '기준 위치',
                            value: prefs.location?.displayName ?? '미설정',
                            caption: prefs.location?.detailLabel,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(flex: 3),
                  FilledButton(
                    onPressed: () => _goHome(context),
                    child: const Text('오늘 뭐 할지 보러가기'),
                  ),
                  const SizedBox(height: 16),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.label,
    required this.value,
    this.caption,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: scheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(value, style: textTheme.titleSmall),
                if (caption != null && caption != value)
                  Text(caption!, style: textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
