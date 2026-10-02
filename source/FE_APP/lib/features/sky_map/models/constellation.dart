class ConstellationEdge {
  const ConstellationEdge(this.fromHr, this.toHr);

  final int fromHr;
  final int toHr;
}

class Constellation {
  const Constellation({
    required this.name,
    required this.koreanName,
    required this.edges,
  });

  /// IAU 학명(라틴어). 다른 자료와 맞춰 볼 때 쓴다.
  final String name;

  /// 화면에 그리는 이름.
  final String koreanName;

  final List<ConstellationEdge> edges;
}
