class ObserverLocation {
  const ObserverLocation({required this.latitude, required this.longitude});

  static const gwangju = ObserverLocation(
    latitude: 35.1595,
    longitude: 126.8526,
  );

  final double latitude;
  final double longitude;
}
