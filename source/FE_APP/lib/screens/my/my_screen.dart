import 'package:flutter/material.dart';

import '../../models/app_user.dart';
import '../../models/user_preferences.dart';
import '../../services/auth_store.dart';
import '../../services/favorite_store.dart';
import '../../services/preferences_store.dart';
import '../../services/profile_store.dart';
import '../../widgets/tab_header.dart';
import '../auth/login_screen.dart';
import '../onboarding/distance_screen.dart';
import '../onboarding/interest_screen.dart';
import '../onboarding/location_screen.dart';
import 'settings_screen.dart';
import 'widgets/nickname_sheet.dart';
import 'widgets/setting_tile.dart';

/// 마이 탭. 온보딩에서 선택한 값을 확인하고 수정한다.
///
/// 앱 자체에 관한 것(업데이트, 개발용 서버 주소)은 오른쪽 위 톱니의
/// [SettingsScreen] 으로 뺐다. 첫 화면에는 취향과 계정만 보인다.
class MyScreen extends StatelessWidget {
  const MyScreen({super.key});

  void _push(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  Future<void> _login(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const LoginScreen(returnToPrevious: true),
      ),
    );
  }

  /// 저장된 설정과 찜을 모두 지우고 로그인 화면으로 되돌린다.
  ///
  /// 소셜 세션까지 끊는다. 앱에서만 지우면 다음 로그인에서 계정 선택 없이
  /// 곧바로 다시 들어와, 사용자는 로그아웃이 안 된 것으로 느낀다.
  Future<void> _logout(BuildContext context) async {
    // 마지막 찜 변경을 계정에 먼저 반영한 뒤 세션을 끊는다.
    await FavoriteStore.instance.syncWithAccount();
    if (FavoriteStore.instance.hasPendingChanges) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('찜 변경사항을 서버에 저장하지 못했어요. 연결을 확인하고 다시 시도해주세요.'),
          ),
        );
      }
      return;
    }
    await AuthStore.instance.signOut();
    await Future.wait<void>([
      PreferencesStore.instance.reset(),
      FavoriteStore.instance.clear(),
    ]);
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ValueListenableBuilder<UserPreferences>(
          valueListenable: PreferencesStore.instance.notifier,
          builder: (context, prefs, _) => ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              MediaQuery.paddingOf(context).bottom + 12,
            ),
            children: [
              TabHeader.bare(
                eyebrow: '내 설정',
                title: '마이',
                trailing: IconButton(
                  tooltip: '설정',
                  onPressed: () => SettingsScreen.open(context),
                  icon: Icon(
                    Icons.settings_outlined,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const _ProfileHeader(),
              const SizedBox(height: 20),
              Text('개인화 설정', style: textTheme.titleSmall),
              const SizedBox(height: 10),
              Card(
                child: Column(
                  children: [
                    SettingTile(
                      icon: Icons.favorite_rounded,
                      title: '관심사',
                      value: prefs.interests.isEmpty
                          ? '선택 안 함'
                          : prefs.sortedInterests
                                .map((c) => c.label)
                                .join(' · '),
                      onTap: () =>
                          _push(context, const InterestScreen(isEditing: true)),
                    ),
                    const Divider(indent: 20, endIndent: 20),
                    SettingTile(
                      icon: Icons.radar_rounded,
                      title: '활동 가능 거리',
                      value: prefs.distance.rangeLabel,
                      onTap: () =>
                          _push(context, const DistanceScreen(isEditing: true)),
                    ),
                    const Divider(indent: 20, endIndent: 20),
                    SettingTile(
                      icon: Icons.place_rounded,
                      title: '위치 설정',
                      value: prefs.location?.detailLabel ?? '미설정',
                      onTap: () =>
                          _push(context, const LocationScreen(isEditing: true)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              ValueListenableBuilder<AppUser?>(
                valueListenable: AuthStore.instance.user,
                builder: (context, user, _) => Center(
                  child: TextButton(
                    key: const ValueKey('account-auth-action'),
                    onPressed: () =>
                        user == null ? _login(context) : _logout(context),
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.onSurfaceVariant,
                    ),
                    child: Text(user == null ? '로그인' : '로그아웃'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 프로필 영역.
///
/// 로그인했으면 제공자가 준 닉네임과 사진을, 아니면 둘러보기 상태를 보여준다.
class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ValueListenableBuilder<AppUser?>(
      valueListenable: AuthStore.instance.user,
      builder: (context, user, _) => ValueListenableBuilder<String?>(
        valueListenable: ProfileStore.instance.nickname,
        builder: (context, custom, _) {
          final name = custom ?? user?.nickname;
          return Row(
            children: [
              _Avatar(imageUrl: user?.profileImageUrl),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name ?? '둘러보기 사용자', style: textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      user == null
                          ? (custom == null
                                ? '로그인하면 취향과 찜을 안전하게 저장할 수 있어요'
                                : '둘러보기 중 · 로그인하면 취향과 찜을 안전하게 저장할 수 있어요')
                          : '${user.provider.label}로 로그인했어요',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '닉네임 바꾸기',
                onPressed: () => showNicknameSheet(context),
                icon: Icon(Icons.edit_rounded, color: scheme.onSurfaceVariant),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 프로필 사진. 없거나 못 불러오면 기본 아이콘으로 돌아간다.
class _Avatar extends StatelessWidget {
  const _Avatar({this.imageUrl});

  final String? imageUrl;

  static const double _size = 56;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Icon(
      Icons.person_rounded,
      size: 30,
      color: scheme.primary,
    );

    return Container(
      width: _size,
      height: _size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: imageUrl == null
          ? fallback
          : Image.network(
              imageUrl!,
              fit: BoxFit.cover,
              // 사진 하나 때문에 화면이 깨지면 안 된다.
              errorBuilder: (context, _, _) => fallback,
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : fallback,
            ),
    );
  }
}
