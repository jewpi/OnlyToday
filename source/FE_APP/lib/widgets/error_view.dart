import 'package:flutter/material.dart';

/// 아무것도 보여 줄 수 없을 때의 화면.
///
/// 무엇이 잘못됐는지와 무엇을 할 수 있는지를 함께 준다.
/// "오류가 발생했습니다" 만 띄우면 사용자는 앱을 껐다 켜는 수밖에 없다.
class ErrorView extends StatelessWidget {
  const ErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    this.hint,
  });

  final String message;

  /// 사용자가 직접 손볼 수 있는 게 있을 때의 안내.
  final String? hint;

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.cloud_off_rounded,
              size: 30,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            textAlign: TextAlign.center,
            style: textTheme.titleMedium,
          ),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Text(
              hint!,
              textAlign: TextAlign.center,
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('다시 시도'),
            style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
          ),
        ],
      ),
    );
  }
}
