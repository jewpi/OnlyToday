class Star {
  const Star({
    required this.hr,
    required this.catalogName,
    required this.rightAscensionDegrees,
    required this.declinationDegrees,
    required this.magnitude,
  });

  final int hr;
  final String catalogName;
  final double rightAscensionDegrees;
  final double declinationDegrees;
  final double magnitude;
}
