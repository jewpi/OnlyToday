import 'package:flutter/material.dart';

import '../../../services/link_launcher.dart';
import '../../../services/update_checker.dart';

/// 이번 앱 실행에서 이미 물어봤는지.
///
/// 홈이 다시 만들어질 때마다 띄우면 성가시다. 한 번이면 충분하다.
bool _askedThisSession = false;

/// 새 APK 가 있으면 받으러 갈지 물어본다.
///
/// 안드로이드는 스토어를 거치지 않은 앱을 스스로 갱신하지 못한다.
/// 앱이 켜질 때 서버에 물어보는 것이 팀에 새 빌드를 알리는 유일한 방법이다.
/// 확인에 실패하면 아무것도 하지 않는다.
Future<void> promptUpdateIfAvailable(BuildContext context) async {
  if (_askedThisSession) return;
  _askedThisSession = true;

  final update = await UpdateChecker.check();
  if (update == null || !context.mounted) return;

  final go = await showDialog<bool>(
    context: context,
    builder: (context) => _UpdateDialog(update: update),
  );
  if (go != true || !context.mounted) return;

  await openExternalLink(
    context,
    update.downloadUrl,
    failureMessage: '다운로드 페이지를 열 수 없어요',
  );
}

/// 테스트에서 세션 상태를 되돌린다.
@visibleForTesting
void resetUpdatePromptForTest() => _askedThisSession = false;

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({required this.update});

  final UpdateInfo update;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final size = update.sizeLabel;

    return AlertDialog(
      icon: Icon(Icons.system_update_rounded, color: scheme.primary),
      title: Text(
        update.versionName.isEmpty
            ? '새 버전이 있어요'
            : '새 버전이 있어요 (${update.versionName})',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (update.notes case final notes? when notes.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(notes, style: textTheme.bodySmall),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            size == null
                ? '브라우저로 받은 뒤 눌러서 설치하면 돼요.'
                : '$size · 브라우저로 받은 뒤 눌러서 설치하면 돼요.',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('나중에'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
          child: const Text('받으러 가기'),
        ),
      ],
    );
  }
}
