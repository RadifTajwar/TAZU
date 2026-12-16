import 'package:driver_app/widgets/trip_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tazu_core/tazu_core.dart';

Trip trip(String status, {int taken = 0, int carried = 0}) => Trip.fromJson({
  'id': 1,
  'driver_id': 7,
  'status': status,
  'vehicle_type': 'car',
  'waypoints': [
    {'lat': 23.7104, 'lng': 90.4348, 'address': 'Jatrabari'},
    {'lat': 23.7806, 'lng': 90.4163, 'address': 'Gulshan 1'},
  ],
  'distance_meters': 9000,
  'departure_at': DateTime.now().toUtc().toIso8601String(),
  'seats_total': 2,
  'seats_taken': taken,
  'riders_carried': carried,
});

void main() {
  test('open trips count seats; finished trips count the riders carried', () {
    expect(seatsLine(trip('scheduled', taken: 1)), '1/2 seats taken');
    expect(seatsLine(trip('completed', carried: 1)), 'Carried 1 rider');
    expect(seatsLine(trip('completed', carried: 2)), 'Carried 2 riders');
    expect(seatsLine(trip('cancelled')), 'No riders');
  });
}
