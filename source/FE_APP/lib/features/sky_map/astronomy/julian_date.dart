double julianDate(DateTime dateTime) {
  final utc = dateTime.toUtc();
  return utc.millisecondsSinceEpoch / Duration.millisecondsPerDay + 2440587.5;
}
