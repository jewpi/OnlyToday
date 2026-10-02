import 'package:flutter/material.dart';

import '../../models/interest_category.dart';
import '../../services/preferences_store.dart';
import '../../widgets/selectable_chip.dart';
import 'distance_screen.dart';
import 'onboarding_scaffold.dart';

/// 온보딩 1단계: 취향(관심사) 선택.
///
/// [isEditing] 이 true 면 마이 탭에서 진입한 것으로, 저장 후 pop 한다.
class InterestScreen extends StatefulWidget {
  const InterestScreen({super.key, this.isEditing = false});

  final bool isEditing;

  @override
  State<InterestScreen> createState() => _InterestScreenState();
}

class _InterestScreenState extends State<InterestScreen> {
  final PreferencesStore _store = PreferencesStore.instance;
  late final Set<InterestCategory> _selected = {..._store.value.interests};

  void _toggle(InterestCategory category) {
    setState(() {
      if (!_selected.remove(category)) {
        _selected.add(category);
      }
    });
  }

  void _clear() => setState(_selected.clear);

  void _submit() {
    _store.setInterests(_selected);
    if (widget.isEditing) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const DistanceScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasSelection = _selected.isNotEmpty;

    final String buttonLabel;
    if (widget.isEditing) {
      buttonLabel = '저장';
    } else if (hasSelection) {
      buttonLabel = '다음';
    } else {
      buttonLabel = '1개 이상 선택해주세요';
    }

    return OnboardingScaffold(
      step: widget.isEditing ? null : 1,
      title: '어떤 경험을 좋아하세요?',
      description: '관심 있는 항목을 선택하면\n오늘 갈 만한 경험을 더 잘 추천해드려요.',
      buttonLabel: buttonLabel,
      onNext: hasSelection ? _submit : null,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '${_selected.length}개 선택',
                  style: textTheme.titleSmall?.copyWith(
                    color: hasSelection
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                if (hasSelection)
                  TextButton(
                    onPressed: _clear,
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.onSurfaceVariant,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('초기화'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 12,
              children: [
                for (final category in InterestCategory.values)
                  SelectableChip(
                    label: category.label,
                    icon: category.icon,
                    selected: _selected.contains(category),
                    onTap: () => _toggle(category),
                  ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
