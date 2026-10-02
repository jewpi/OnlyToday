import '../models/constellation.dart';

abstract final class ConstellationCatalog {
  static const constellations = <Constellation>[
    Constellation(
      name: 'Orion',
      koreanName: '오리온자리',
      edges: [
        ConstellationEdge(2061, 1790),
        ConstellationEdge(1790, 1852),
        ConstellationEdge(1852, 1903),
        ConstellationEdge(1903, 1948),
        ConstellationEdge(1948, 1713),
        ConstellationEdge(1713, 2004),
        ConstellationEdge(2004, 1948),
        ConstellationEdge(2061, 1948),
      ],
    ),
    Constellation(
      name: 'Ursa Major',
      koreanName: '큰곰자리',
      edges: [
        ConstellationEdge(4301, 4295),
        ConstellationEdge(4295, 4554),
        ConstellationEdge(4554, 4660),
        ConstellationEdge(4660, 4905),
        ConstellationEdge(4905, 5054),
        ConstellationEdge(5054, 5191),
        ConstellationEdge(4660, 4301),
      ],
    ),
    Constellation(
      name: 'Cassiopeia',
      koreanName: '카시오페이아자리',
      edges: [
        ConstellationEdge(21, 168),
        ConstellationEdge(168, 264),
        ConstellationEdge(264, 403),
        ConstellationEdge(403, 542),
      ],
    ),
    Constellation(
      name: 'Cygnus',
      koreanName: '백조자리',
      edges: [
        ConstellationEdge(7924, 7796),
        ConstellationEdge(7796, 7417),
        ConstellationEdge(7528, 7796),
        ConstellationEdge(7796, 7949),
      ],
    ),
    Constellation(
      name: 'Scorpius',
      koreanName: '전갈자리',
      edges: [
        ConstellationEdge(5984, 5953),
        ConstellationEdge(5953, 6134),
        ConstellationEdge(6134, 6241),
        ConstellationEdge(6241, 6527),
        ConstellationEdge(6527, 6553),
        ConstellationEdge(6553, 6580),
      ],
    ),
    Constellation(
      name: 'Leo',
      koreanName: '사자자리',
      edges: [
        ConstellationEdge(3982, 4057),
        ConstellationEdge(4057, 4357),
        ConstellationEdge(4357, 4534),
        ConstellationEdge(4534, 3982),
      ],
    ),
  ];
}
