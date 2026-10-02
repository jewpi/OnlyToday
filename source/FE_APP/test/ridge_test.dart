import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/features/sky_map/astronomy/projection.dart';
import 'package:oneulman_app/features/sky_map/astronomy/sky_snapshot.dart';
import 'package:oneulman_app/features/sky_map/models/device_orientation.dart';
import 'package:oneulman_app/features/sky_map/models/observer_location.dart';
import 'package:oneulman_app/features/sky_map/painters/sky_painter.dart';

const _size = Size(400, 300);

SkyPainter _painterLookingAt({double altitude = 0, double roll = 0}) =>
    SkyPainter(
      snapshot: SkySnapshot.compute(
        dateTime: DateTime.utc(2026, 9, 14, 12),
        observer: ObserverLocation.gwangju,
      ),
      orientation: DeviceOrientation(
        azimuthDegrees: 180,
        altitudeDegrees: altitude,
        rollDegrees: roll,
      ),
      fieldOfViewDegrees: 60,
    );

/// 실제로 그려 보고 예외 없이 끝나는지 확인한다.
void _paint(SkyPainter painter) {
  final recorder = PictureRecorder();
  painter.paint(Canvas(recorder), _size);
  recorder.endRecording().dispose();
}

GroundRegion _groundOf(SkyPainter painter) => SkyProjection(
  camera: painter.orientation,
  size: _size,
  fieldOfViewDegrees: painter.fieldOfViewDegrees,
).groundRegion();

void main() {
  for (var layer = 0; layer < ridgeLayers.length; layer++) {
    group('$layer번째 겹의 능선 높이', () {
      test('낮은 산 범위를 벗어나지 않는다', () {
        for (var azimuth = 0.0; azimuth < 360; azimuth += 0.25) {
          final height = ridgeAltitudeDegrees(azimuth, layer: layer);
          // 지평선 아래로 꺼지면 능선 위 빛줄기가 땅에 묻힌다.
          expect(height, greaterThanOrEqualTo(0.25));
          // 너무 높으면 산이 아니라 벽이 된다.
          expect(height, lessThan(16));
        }
      });

      test('북쪽에서 한 바퀴가 이음매 없이 닫힌다', () {
        // 주파수를 정수로만 쓴 덕분에 0도와 360도가 같은 높이여야 한다.
        expect(
          ridgeAltitudeDegrees(0, layer: layer),
          closeTo(ridgeAltitudeDegrees(360, layer: layer), 1e-9),
        );
        expect(
          ridgeAltitudeDegrees(12, layer: layer),
          closeTo(ridgeAltitudeDegrees(372, layer: layer), 1e-9),
        );
      });

      test('이웃한 방위끼리 높이가 이어진다', () {
        // 한 칸 사이에 크게 튀면 능선이 톱니처럼 보인다.
        for (var azimuth = 0.0; azimuth < 360; azimuth += ridgeSampleDegrees) {
          final here = ridgeAltitudeDegrees(azimuth, layer: layer);
          final next = ridgeAltitudeDegrees(
            azimuth + ridgeSampleDegrees,
            layer: layer,
          );
          expect((next - here).abs(), lessThan(0.9), reason: '방위 $azimuth');
        }
      });

      test('밋밋하지 않게 오르내린다', () {
        final heights = [
          for (var azimuth = 0.0; azimuth < 360; azimuth += 1)
            ridgeAltitudeDegrees(azimuth, layer: layer),
        ];
        final lowest = heights.reduce(math.min);
        final highest = heights.reduce(math.max);
        expect(highest - lowest, greaterThan(2));
      });

      test('눈은 높은 봉우리에만 얹힌다', () {
        var snowy = 0;
        var total = 0;
        for (var azimuth = 0.0; azimuth < 360; azimuth += ridgeSampleDegrees) {
          total++;
          if (ridgeAltitudeDegrees(azimuth, layer: layer) >
              ridgeLayers[layer].snowLineDegrees) {
            snowy++;
          }
        }
        // 능선이 다 덮이면 산이 아니라 안개 띠로 보이고, 하나도 없으면
        // 밋밋한 검은 실루엣만 남는다.
        expect(snowy / total, greaterThan(0.1));
        expect(snowy / total, lessThan(0.5));
      });

      test('같은 방위는 늘 같은 높이다', () {
        // 화면을 둘러봤다 돌아와도 산이 제자리에 있어야 한다.
        expect(
          ridgeAltitudeDegrees(137.5, layer: layer),
          ridgeAltitudeDegrees(137.5, layer: layer),
        );
      });
    });
  }

  group('겹쳐 놓은 산맥', () {
    test('먼 산이 앞 산보다 평균적으로 높이 솟는다', () {
      // 앞 산이 더 높으면 뒷산이 통째로 가려 겹친 보람이 없다.
      var farHigher = 0;
      for (var azimuth = 0.0; azimuth < 360; azimuth += 1) {
        if (ridgeAltitudeDegrees(azimuth, layer: 0) >
            ridgeAltitudeDegrees(azimuth, layer: 1)) {
          farHigher++;
        }
      }
      expect(farHigher, greaterThan(270));
    });

    test('겹마다 능선 모양이 다르다', () {
      // 위상이 같으면 두 겹이 포개져 한 겹처럼 보인다.
      var different = 0;
      for (var azimuth = 0.0; azimuth < 360; azimuth += 1) {
        final gap =
            ridgeAltitudeDegrees(azimuth, layer: 0) -
            ridgeAltitudeDegrees(azimuth, layer: 1);
        if (gap.abs() > 1) different++;
      }
      expect(different, greaterThan(180));
    });

    test('앞 산일수록 눈이 밝다', () {
      // 멀수록 대기에 씻겨 흐려 보이는 공기 원근을 뒤집으면 안 된다.
      expect(
        ridgeLayers.last.snow.computeLuminance(),
        greaterThan(ridgeLayers.first.snow.computeLuminance()),
      );
    });
  });

  group('능선을 얹은 하늘 그리기', () {
    test('지평선이 보일 때 예외 없이 그려진다', () {
      final painter = _painterLookingAt();
      expect(_groundOf(painter).hasHorizon, isTrue);
      _paint(painter);
    });

    test('올려다봐 지평선이 화면 밖이어도 그려진다', () {
      final painter = _painterLookingAt(altitude: 80);
      expect(_groundOf(painter).hasHorizon, isFalse);
      _paint(painter);
    });

    test('내려다봐 화면이 전부 땅이어도 그려진다', () {
      final painter = _painterLookingAt(altitude: -80);
      expect(_groundOf(painter).coversScreen, isTrue);
      _paint(painter);
    });

    test('기기를 비틀어도 그려진다', () {
      _paint(_painterLookingAt(roll: 37));
    });
  });
}
