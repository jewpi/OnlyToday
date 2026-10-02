import 'package:flutter/material.dart';

import '../../../core/config/server_config.dart';
import '../../../services/category_meta_store.dart';
import '../../../services/recommendation_store.dart';

/// 서버 주소를 바꾸는 시트.
///
/// 지금 주소는 고정이지만, 로컬에서 서버를 띄워 붙거나 서버를 옮길 때
/// 앱을 다시 배포하지 않아도 되게 해 둔다. 개발 중에 특히 쓸모가 있다.
Future<void> showServerAddressSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => const _ServerAddressSheet(),
  );
}

class _ServerAddressSheet extends StatefulWidget {
  const _ServerAddressSheet();

  @override
  State<_ServerAddressSheet> createState() => _ServerAddressSheetState();
}

class _ServerAddressSheetState extends State<_ServerAddressSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: ServerConfig.instance.baseUrl,
  );

  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save(String raw) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    if (!await ServerConfig.instance.update(raw)) {
      if (!mounted) return;
      setState(() => _error = 'http:// 또는 https:// 로 시작하는 주소여야 해요');
      return;
    }

    // 주소가 바뀌면 이전 서버에서 받은 목록은 버리고 새로 받는다.
    RecommendationStore.instance.reset();
    CategoryMetaStore.instance.reset();

    navigator.pop();
    messenger.showSnackBar(
      SnackBar(content: Text('서버 주소를 ${ServerConfig.instance.baseUrl} 로 바꿨어요')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        // 키보드가 올라와도 입력칸이 가리지 않게 한다.
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('서버 주소', style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            '개발용 설정이에요. 로컬 서버로 바꿔 붙일 때 씁니다.',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              hintText: ServerConfig.defaultBaseUrl,
              errorText: _error,
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.dns_outlined),
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: _save,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _save(ServerConfig.defaultBaseUrl),
                  child: const Text('기본값으로'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => _save(_controller.text),
                  child: const Text('저장'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
