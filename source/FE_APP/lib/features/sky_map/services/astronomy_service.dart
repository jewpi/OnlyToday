import '../astronomy/coordinate_converter.dart';
import '../models/horizontal_coordinate.dart';
import '../models/observer_location.dart';
import '../models/star.dart';

class AstronomyService {
  const AstronomyService();

  HorizontalCoordinate horizontalPosition({
    required Star star,
    required ObserverLocation observer,
    required DateTime dateTime,
  }) => equatorialToHorizontal(
    rightAscensionDegrees: star.rightAscensionDegrees,
    declinationDegrees: star.declinationDegrees,
    latitudeDegrees: observer.latitude,
    longitudeDegrees: observer.longitude,
    dateTime: dateTime,
  );
}
