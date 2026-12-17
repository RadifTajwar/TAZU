import 'package:geolocator/geolocator.dart';

import '../models/geo_point.dart';

class LocationException implements Exception {
  LocationException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Device GPS access with permission handling.
class LocationService {
  Future<void> ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw LocationException('Location services are turned off.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      throw LocationException('Location permission is required.');
    }
  }

  Future<GeoPoint> current() async {
    await ensurePermission();
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
    return GeoPoint(p.latitude, p.longitude);
  }

  /// Position updates every [distanceFilterMeters] of movement, with heading.
  /// Asks for location permission first, so a driver who never granted it is asked
  /// when their trip starts (instead of riders silently getting no live location).
  Stream<({GeoPoint point, double heading})> watch({int distanceFilterMeters = 10}) async* {
    await ensurePermission();
    yield* Geolocator.getPositionStream(
      locationSettings: LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: distanceFilterMeters),
    ).map((p) => (point: GeoPoint(p.latitude, p.longitude), heading: p.heading));
  }
}
