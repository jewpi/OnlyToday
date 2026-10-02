import 'package:flutter/material.dart';

import '../../../services/api_client.dart';
import '../../../services/profile_store.dart';

/// 닉네임 바꾸기 시트. 저장에 성공하면 스낵바로 알린다.
Future<void> showNicknameSheet(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _NicknameSheet(),
  );
  if (saved == null) return;
  messenger.showSnackBar(SnackBar(content: Text('이제 $saved 님으로 보여요')));
}

class _NicknameSheet extends StatefulWidget {
  const _NicknameSheet();

  @override
  State<_NicknameSheet> createState() => _NicknameSheetState();
}

class _NicknameSheetState extends State<_NicknameSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: ProfileStore.instance.displayName ?? '',
  );
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() => _error = null));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _text => _controller.text.trim();

  bool get _valid =>
      _text.length >= ProfileStore.minChars &&
      _text.length <= ProfileStore.maxChars &&
      _text != ProfileStore.instance.displayName;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ProfileStore.instance.save(_text);
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('닉네임', style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            '리뷰, 동행 모집, 방 대화에 이 이름으로 보여요. 이미 남긴 글의 이름도 함께 바뀌어요.',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            enabled: !_saving,
            maxLength: ProfileStore.maxChars,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _valid && !_saving ? _save() : null,
            decoration: InputDecoration(
              labelText:
                  '닉네임 (${ProfileStore.minChars}~${ProfileStore.maxChars}자)',
              hintText: '예: 전시러버',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _valid && !_saving ? _save : null,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('저장'),
          ),
        ],
      ),
    );
  }
}
