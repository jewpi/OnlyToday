import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../features/sky_map/widgets/star_map_view.dart';

/// 별자리 지도를 화면 가득 띄우는 페이지.
///
/// 카드 안에서는 하늘이 손바닥만 해서 별자리를 알아보기 어렵다. 여기서는
/// 상태 표시줄과 내비게이션 바까지 감추고 하늘만 남긴다.
class SkyFullscreenPage extends StatefulWidget {
  const SkyFullscreenPage({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.observedAt,
  });

  final double latitude;
  final double longitude;
  final DateTime observedAt;

  /// 별자리 뷰를 전체화면으로 연다.
  static Future<void> open(
    BuildContext context, {
    required double latitude,
    required double longitude,
    required DateTime observedAt,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SkyFullscreenPage(
          latitude: latitude,
          longitude: longitude,
          observedAt: observedAt,
        ),
      ),
    );
  }

  @override
  State<SkyFullscreenPage> createState() => _SkyFullscreenPageState();
}

class _SkyFullscreenPageState extends State<SkyFullscreenPage> {
  @override
  void initState() {
    super.initState();
    // 시스템 바를 감춘다. sticky 라서 사용자가 쓸어 올려 잠깐 불러내도 곧 다시
    // 숨는다. 이 페이지를 벗어날 때 dispose 에서 원래대로 돌린다.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
      overlays: SystemUiOverlay.values,
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          StarMapView(
            latitude: widget.latitude,
            longitude: widget.longitude,
            observedAt: widget.observedAt,
            // 전체화면 안에서 또 전체화면으로 갈 곳은 없다.
            borderRadius: 0,
          ),
          // 시스템 바를 감춘 터라 뒤로 가는 길이 눈에 보여야 한다.
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 12, 14, 0),
                child: IconButton.filledTonal(
                  key: const Key('sky-fullscreen-close'),
                  tooltip: '닫기',
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFF172235)
                        .withValues(alpha: 0.85),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
