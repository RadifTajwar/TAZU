import 'package:flutter_test/flutter_test.dart';
import 'package:tazu_core/tazu_core.dart';

void main() {
  test('Ride.fromJson parses the API shape', () {
    final ride = Ride.fromJson({
      'id': 1,
      'rider_id': 2,
      'driver_id': null,
      'status': 'in_progress',
      'vehicle_type': 'bike',
      'pickup_lat': 23.781,
      'pickup_lng': 90.407,
      'pickup_address': 'Gulshan 1',
      'dropoff_lat': 23.7465,
      'dropoff_lng': 90.376,
      'dropoff_address': 'Dhanmondi 27',
      'distance_meters': 4966,
      'estimated_fare': 8000,
      'final_fare': null,
      'currency': 'BDT',
    });
    expect(ride.status, RideStatus.inProgress);
    expect(ride.status.isActive, isTrue);
    expect(ride.vehicleType, VehicleType.bike);
    expect(ride.fareLabel, '80.00 BDT');
  });

  test('Env.wsUrl swaps the scheme', () {
    expect(Env.wsUrl.scheme, anyOf('ws', 'wss'));
    expect(Env.wsUrl.path, '/ws');
  });
}
