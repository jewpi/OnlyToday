import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/features/sky_map/data/constellation_catalog.dart';
import 'package:oneulman_app/features/sky_map/data/korean_names.dart';
import 'package:oneulman_app/features/sky_map/data/star_catalog.dart';

/// 화면에 이름이 붙는 조건. sky_painter 의 _labelMagnitude 와 같아야 한다.
const _labelMagnitude = 2.1;

/// 한글 음절 한 자라도 들어 있는지.
bool _hasHangul(String value) =>
    value.runes.any((r) => r >= 0xAC00 && r <= 0xD7A3);

void main() {
  group('별 이름', () {
    test('화면에 이름이 뜨는 별은 모두 한국어다', () {
      final labelled = StarCatalog.stars.where(
        (s) =>
            s.magnitude <= _labelMagnitude &&
            StarCatalog.properNames.containsKey(s.hr),
      );

      expect(labelled, isNotEmpty);
      for (final star in labelled) {
        final name = StarCatalog.nameOf(star);
        expect(
          _hasHangul(name),
          isTrue,
          reason: 'HR ${star.hr} (${StarCatalog.properNames[star.hr]}) → $name',
        );
      }
    });

    test('영문 고유명이 있는 별은 빠짐없이 한국어 이름을 갖는다', () {
      final missing = StarCatalog.properNames.keys
          .where((hr) => !KoreanStarNames.byHr.containsKey(hr))
          .map((hr) => '$hr(${StarCatalog.properNames[hr]})')
          .toList();

      expect(missing, isEmpty, reason: '한국어 이름 누락: ${missing.join(", ")}');
    });

    test('한국어 이름은 실재하는 별에만 붙어 있다', () {
      final hrs = StarCatalog.stars.map((s) => s.hr).toSet();
      for (final hr in KoreanStarNames.byHr.keys) {
        expect(hrs.contains(hr), isTrue, reason: 'HR $hr 이 카탈로그에 없다');
      }
    });

    test('이름이 서로 겹치지 않는다', () {
      final names = KoreanStarNames.byHr.values.toList();
      expect(names.toSet().length, names.length);
    });

    test('대표적인 별의 표기를 고정한다', () {
      String nameOfHr(int hr) =>
          StarCatalog.nameOf(StarCatalog.stars.firstWhere((s) => s.hr == hr));

      expect(nameOfHr(2491), '시리우스');
      expect(nameOfHr(7001), '베가');
      expect(nameOfHr(2061), '베텔게우스');
      // 우리말 자료가 음차보다 압도적으로 많이 쓰는 이름.
      expect(nameOfHr(424), '북극성');
    });
  });

  group('별자리 이름', () {
    test('모든 별자리가 한국어 이름을 갖는다', () {
      for (final constellation in ConstellationCatalog.constellations) {
        expect(
          _hasHangul(constellation.koreanName),
          isTrue,
          reason: constellation.name,
        );
        expect(constellation.koreanName.endsWith('자리'), isTrue);
      }
    });

    test('학명과 한국어 이름이 짝지어져 있다', () {
      final byName = {
        for (final c in ConstellationCatalog.constellations)
          c.name: c.koreanName,
      };

      expect(byName['Orion'], '오리온자리');
      expect(byName['Ursa Major'], '큰곰자리');
      expect(byName['Cassiopeia'], '카시오페이아자리');
      expect(byName['Cygnus'], '백조자리');
      expect(byName['Scorpius'], '전갈자리');
      expect(byName['Leo'], '사자자리');
    });
  });
}
