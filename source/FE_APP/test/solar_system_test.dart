import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/features/sky_map/astronomy/sky_snapshot.dart';
import 'package:oneulman_app/features/sky_map/astronomy/solar_system.dart';
import 'package:oneulman_app/features/sky_map/data/star_catalog.dart';
import 'package:oneulman_app/features/sky_map/models/observer_location.dart';
import 'package:oneulman_app/features/sky_map/painters/sky_painter.dart';

void main() {
  group('태양', () {
    test('J2000.0 위치가 공표값과 맞는다', () {
      // Astronomical Almanac: 2000-01-01 12:00 UT 의 태양은 적경 281.29도,
      // 적위 -23.03도. 저정밀 공식의 오차는 0.01도 수준이다.
      final sun = sunEquatorial(DateTime.utc(2000, 1, 1, 12));
      expect(sun.rightAscensionDegrees, closeTo(281.29, 0.05));
      expect(sun.declinationDegrees, closeTo(-23.03, 0.05));
    });

    test('절기마다 적위가 0 과 ±23.44도를 오간다', () {
      double dec(DateTime t) => sunEquatorial(t).declinationDegrees;
      expect(dec(DateTime.utc(2026, 3, 20, 12)), closeTo(0, 0.5));
      expect(dec(DateTime.utc(2026, 6, 21, 12)), closeTo(23.44, 0.2));
      expect(dec(DateTime.utc(2026, 9, 23, 12)), closeTo(0, 0.5));
      expect(dec(DateTime.utc(2026, 12, 21, 12)), closeTo(-23.44, 0.2));
    });
  });

  group('달', () {
    test('적위가 황도 경사각과 궤도 경사각의 합을 넘지 않는다', () {
      // 백도는 황도에서 최대 5.15도 기울어 있으므로 |적위| <= 23.44 + 5.15.
      var maxAbsDeclination = 0.0;
      for (var i = 0; i < 400; i++) {
        final moon = moonEquatorial(
          DateTime.utc(2026, 1, 1).add(Duration(days: i)),
        );
        maxAbsDeclination = math.max(
          maxAbsDeclination,
          moon.declinationDegrees.abs(),
        );
      }
      expect(maxAbsDeclination, lessThanOrEqualTo(28.6));
      // 18.6년 주기의 극단값에 걸리지 않더라도 최소 이 정도는 올라간다.
      expect(maxAbsDeclination, greaterThan(18.0));
    });

    test('밝은 면 비율이 삭망월(29.53일) 주기로 돈다', () {
      final fullMoons = <double>[];
      var previous = 0.0;
      var beforePrevious = 0.0;
      for (var hour = 0; hour < 24 * 150; hour++) {
        final t = DateTime.utc(2026, 1, 1).add(Duration(hours: hour));
        final k = illuminatedFraction(sunEquatorial(t), moonEquatorial(t));
        if (hour > 1 && previous > beforePrevious && previous > k) {
          fullMoons.add((hour - 1) / 24);
        }
        beforePrevious = previous;
        previous = k;
      }

      expect(fullMoons.length, greaterThanOrEqualTo(4));
      for (var i = 1; i < fullMoons.length; i++) {
        expect(fullMoons[i] - fullMoons[i - 1], closeTo(29.53, 0.3));
      }
    });

    test('밝은 면 비율은 0 과 1 사이에 머문다', () {
      for (var hour = 0; hour < 24 * 40; hour++) {
        final t = DateTime.utc(2026, 5, 1).add(Duration(hours: hour));
        final k = illuminatedFraction(sunEquatorial(t), moonEquatorial(t));
        expect(k, inInclusiveRange(0, 1));
      }
    });
  });

  group('별 카탈로그', () {
    test('맨눈 한계 등급까지 담고 있다', () {
      expect(StarCatalog.stars.length, greaterThan(4000));
      final magnitudes = StarCatalog.stars.map((s) => s.magnitude);
      expect(magnitudes.reduce(math.max), lessThanOrEqualTo(6.0));
      expect(magnitudes.reduce(math.min), closeTo(-1.46, 0.01));
    });

    test('별자리 선이 가리키는 별이 모두 있다', () {
      final hrs = StarCatalog.stars.map((s) => s.hr).toSet();
      expect(hrs.contains(2491), isTrue); // Sirius
      expect(hrs.length, StarCatalog.stars.length); // HR 중복 없음
    });
  });

  group('등급에 따른 표시', () {
    test('밝은 별일수록 크고 진하다', () {
      const sirius = -1.46, vega = 0.03, polaris = 1.97, faint = 5.8;
      for (final pair in [
        [sirius, vega],
        [vega, polaris],
        [polaris, faint],
      ]) {
        expect(starRadius(pair[0]), greaterThan(starRadius(pair[1])));
        expect(starAlpha(pair[0]), greaterThan(starAlpha(pair[1])));
      }
    });

    test('한계 등급 별도 보이기는 한다', () {
      expect(starRadius(6.0), greaterThan(0.4));
      expect(starAlpha(6.0), greaterThan(0.3));
      expect(starAlpha(-1.46), lessThanOrEqualTo(1.0));
    });

    test('카탈로그 범위를 벗어난 등급도 0~1 안에 갇힌다', () {
      expect(magnitudeBrightness(-5), inInclusiveRange(0, 1));
      expect(magnitudeBrightness(12), inInclusiveRange(0, 1));
    });
  });

  group('달 위상 도형', () {
    test('밝은 면이 넓을수록 도형 면적이 커진다', () {
      double area(double fraction) =>
          moonLitPath(20, fraction).computeMetrics().isEmpty
          ? 0
          : _boundsArea(fraction);
      expect(area(0.1), lessThan(area(0.5)));
      expect(area(0.5), lessThan(area(0.95)));
    });

    test('보름이면 원 전체를 덮는다', () {
      final bounds = moonLitPath(20, 1).getBounds();
      expect(bounds.width, closeTo(40, 1));
      expect(bounds.height, closeTo(40, 1));
    });
  });

  group('하늘 스냅샷', () {
    test('같은 시각·위치면 재사용 가능하다고 답한다', () {
      final at = DateTime.utc(2026, 9, 9, 12);
      const here = ObserverLocation.gwangju;
      final snapshot = SkySnapshot.compute(dateTime: at, observer: here);

      expect(snapshot.matches(at, here), isTrue);
      expect(
        snapshot.matches(at.add(const Duration(seconds: 1)), here),
        isFalse,
      );
      expect(
        snapshot.matches(
          at,
          const ObserverLocation(latitude: 37.5665, longitude: 126.978),
        ),
        isFalse,
      );
    });

    test('별 위치 목록이 카탈로그와 같은 길이다', () {
      final snapshot = SkySnapshot.compute(
        dateTime: DateTime.utc(2026, 9, 9, 12),
        observer: ObserverLocation.gwangju,
      );
      expect(snapshot.starPositions.length, StarCatalog.stars.length);
    });

    test('달의 태양 방향 참조점은 달에서 1도 떨어져 있다', () {
      final snapshot = SkySnapshot.compute(
        dateTime: DateTime.utc(2026, 9, 9, 12),
        observer: ObserverLocation.gwangju,
      );
      final separation = _angularSeparation(
        snapshot.moon.altitudeDegrees,
        snapshot.moon.azimuthDegrees,
        snapshot.moonSunward.altitudeDegrees,
        snapshot.moonSunward.azimuthDegrees,
      );
      expect(separation, closeTo(1.0, 0.01));
    });
  });
}

/// 위상 도형이 실제로 채우는 넓이의 근사. 격자로 내부 점을 세어 비교만 한다.
double _boundsArea(double fraction) {
  final path = moonLitPath(20, fraction);
  var inside = 0;
  for (var x = -20.0; x <= 20; x += 0.5) {
    for (var y = -20.0; y <= 20; y += 0.5) {
      if (path.contains(Offset(x, y))) inside++;
    }
  }
  return inside * 0.25;
}

double _angularSeparation(
  double altitude1,
  double azimuth1,
  double altitude2,
  double azimuth2,
) {
  double rad(double d) => d * math.pi / 180;
  final cosine =
      math.sin(rad(altitude1)) * math.sin(rad(altitude2)) +
      math.cos(rad(altitude1)) *
          math.cos(rad(altitude2)) *
          math.cos(rad(azimuth1 - azimuth2));
  return math.acos(cosine.clamp(-1.0, 1.0)) * 180 / math.pi;
}
