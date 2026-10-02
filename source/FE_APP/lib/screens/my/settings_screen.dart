import 'package:flutter/material.dart';

import '../../core/config/server_config.dart';
import '../../services/link_launcher.dart';
import '../../services/update_checker.dart';
import 'widgets/server_address_sheet.dart';
import 'widgets/setting_tile.dart';

/// 마이 탭 오른쪽 위 톱니로 들어오는 설정.
///
/// 취향(관심사·거리·위치)은 마이 탭에 그대로 두고, 앱 자체에 관한 것만
/// 여기 모은다. 서버 주소는 개발용이라 첫 화면에서 보이지 않게 한 칸 아래로
/// 내렸다.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
  }

  /// 새 APK 가 있는지 직접 확인한다.
  ///
  /// 홈에서 앱 실행마다 한 번 자동으로 보지만, 팀원이 방금 올라온 빌드를
  /// 바로 받고 싶을 때가 있어 손으로 부를 길을 남긴다.
  Future<void> _checkUpdate(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!UpdateChecker.supportsSelfUpdate) {
      messenger.showSnackBar(
        const SnackBar(content: Text('개발용 앱은 flutter run으로 업데이트해주세요')),
      );
      return;
    }
    messenger.showSnackBar(const SnackBar(content: Text('최신 버전을 확인하는 중이에요')));

    final update = await UpdateChecker.check();
    if (!context.mounted) return;

    if (update == null) {
      messenger.showSnackBar(const SnackBar(content: Text('이미 최신 버전이에요')));
      return;
    }
    await openExternalLink(
      context,
      update.downloadUrl,
      failureMessage: '다운로드 페이지를 열 수 없어요',
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('설정'),
        leading: IconButton(
          tooltip: '뒤로',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          Text('앱 정보', style: textTheme.titleSmall),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: [
                SettingTile(
                  icon: Icons.system_update_rounded,
                  title: '업데이트',
                  value: '최신 버전 확인하기',
                  onTap: () => _checkUpdate(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('개발자 설정', style: textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(
            '팀 개발용이에요. 평소에는 건드리지 않아도 돼요.',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ValueListenableBuilder<String>(
              valueListenable: ServerConfig.instance.notifier,
              builder: (context, baseUrl, _) => SettingTile(
                icon: Icons.dns_outlined,
                title: '서버 주소',
                value: baseUrl,
                onTap: () => showServerAddressSheet(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
