class DeviceOrientation {
  const DeviceOrientation({
    required this.azimuthDegrees,
    required this.altitudeDegrees,
    required this.rollDegrees,
  });

  const DeviceOrientation.initial()
    : azimuthDegrees = 180,
      altitudeDegrees = 25,
      rollDegrees = 0;

  final double azimuthDegrees;
  final double altitudeDegrees;

  /// 시선 축을 중심으로 기기가 비틀린 각도. 어디를 겨누는지와는 무관하다.
  ///
  /// 화면은 이 값을 그대로 반영해 그린다. 기기를 비틀면 하늘도 땅도 함께
  /// 반대로 돌아, 창밖의 실제 하늘과 겹쳐 보인다.
  final double rollDegrees;
}
