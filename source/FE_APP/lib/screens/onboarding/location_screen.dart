import 'package:flutter/material.dart';

import '../../models/user_location.dart';
import '../../services/location_service.dart';
import '../../services/preferences_store.dart';
import '../../widgets/selectable_chip.dart';
import 'onboarding_complete_screen.dart';
import 'onboarding_scaffold.dart';

/// 온보딩 3단계: 추천 기준 위치 설정.
///
/// "현재 위치 사용"은 [LocationService] 를 통해 조회한다.
class LocationScreen extends StatefulWidget {
  const LocationScreen({
    super.key,
    this.isEditing = false,
    this.locationService,
  });

  final bool isEditing;

  /// 생략하면 [LocationService.instance] (실제 GPS) 를 쓴다.
  final LocationService? locationService;

  @override
  State<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends State<LocationScreen> {
  final PreferencesStore _store = PreferencesStore.instance;
  late UserLocation? _selected = _store.value.location;
  bool _locating = false;

  LocationService get _locationService =>
      widget.locationService ?? LocationService.instance;

  Future<void> _useCurrentLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final location = await _locationService.getCurrentLocation();
      if (!mounted) return;
      setState(() => _selected = location);
    } on LocationUnavailable catch (error) {
      if (!mounted) return;
      // 실패를 삼키면 사용자가 엉뚱한 위치 기준으로 추천을 받으면서도 그 사실을
      // 모른다. 이유를 알려주고 아래 지역 선택으로 넘어갈 수 있게 둔다.
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _selectRegion(Region region) {
    setState(() => _selected = UserLocation.region(region));
  }

  void _submit() {
    final location = _selected;
    if (location == null) return;
    _store.setLocation(location);
    if (widget.isEditing) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const OnboardingCompleteScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final selected = _selected;
    final usingCurrent = selected?.isCurrent ?? false;

    return OnboardingScaffold(
      step: widget.isEditing ? null : 3,
      title: '어디를 기준으로 추천할까요?',
      description: '현재 위치를 사용하거나 지역을 직접 선택할 수 있어요.',
      buttonLabel: widget.isEditing ? '저장' : '다음',
      onNext: selected == null || _locating ? null : _submit,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CurrentLocationTile(
              selected: usingCurrent,
              loading: _locating,
              address: usingCurrent ? selected?.resolvedAddress : null,
              onTap: _useCurrentLocation,
            ),
            const SizedBox(height: 28),
            Text('직접 지역 선택', style: textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              '지역을 선택하면 그 지역을 중심으로 추천해요.',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 12,
              children: [
                for (final region in Region.values)
                  SelectableChip(
                    label: region.label,
                    selected: !usingCurrent && selected?.region == region,
                    onTap: () => _selectRegion(region),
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

/// "현재 위치 사용" 선택 타일.
class _CurrentLocationTile extends StatelessWidget {
  const _CurrentLocationTile({
    required this.selected,
    required this.loading,
    required this.address,
    required this.onTap,
  });

  final bool selected;
  final bool loading;
  final String? address;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final String subtitle;
    if (loading) {
      subtitle = '위치를 확인하고 있어요...';
    } else if (selected) {
      subtitle = address ?? '현재 위치 기준으로 추천해요';
    } else {
      subtitle = 'GPS 기반으로 내 주변 경험을 추천해요';
    }

    final Widget trailing;
    if (loading) {
      trailing = SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2, color: scheme.primary),
      );
    } else if (selected) {
      trailing = Icon(Icons.check_circle_rounded, color: scheme.primary);
    } else {
      trailing = Icon(
        Icons.chevron_right_rounded,
        color: scheme.onSurfaceVariant,
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primaryContainer
                : scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: selected ? scheme.primary : scheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.my_location_rounded,
                  color: selected ? scheme.onPrimary : scheme.primary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('현재 위치 사용', style: textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: textTheme.bodySmall?.copyWith(
                        color: selected
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}
