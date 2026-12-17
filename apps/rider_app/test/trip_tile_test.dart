import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rider_app/widgets/trip_tile.dart';
import 'package:tazu_core/tazu_core.dart';

Trip trip({bool withMatch = true}) => Trip.fromJson({
  'id': 1,
  'driver_id': 7,
  'status': 'scheduled',
  'vehicle_type': 'bike',
  'waypoints': [
    {'lat': 23.7104, 'lng': 90.4348, 'address': 'Jatrabari'},
    {'lat': 23.7236, 'lng': 90.3985, 'address': 'Chankharpul'},
    {'lat': 23.7806, 'lng': 90.4163, 'address': 'Gulshan 1'},
  ],
  'distance_meters': 10568,
  'departure_at': DateTime.now().add(const Duration(hours: 2)).toUtc().toIso8601String(),
  'seats_total': 1,
  'seats_taken': 0,
  'note': '',
  'driver': {
    'id': 7,
    'name': 'Karim',
    'vehicle_type': 'bike',
    'vehicle_model': 'Honda CB Hornet',
    'vehicle_plate': 'X',
  },
  if (withMatch)
    'match': {
      'distance_meters': 5470,
      'pickup_detour_meters': 0,
      'dropoff_detour_meters': 1134,
      'pickup_eta': DateTime.now().add(const Duration(hours: 2, minutes: 12)).toUtc().toIso8601String(),
      'estimated_fare': 12100,
      'fare_per_km': 2200,
      'currency': 'BDT',
    },
});

Future<void> pump(WidgetTester tester, Trip t, VoidCallback onTap) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: TripTile(trip: t, onTap: onTap),
    ),
  ),
);

void main() {
  testWidgets('a matched trip shows the route, driver and fare estimate', (tester) async {
    var tapped = false;
    await pump(tester, trip(), () => tapped = true);
    expect(find.text('Jatrabari'), findsOneWidget);
    expect(find.text('Gulshan 1'), findsOneWidget);
    expect(find.text('Chankharpul'), findsNothing, reason: 'the list shows only where the trip starts and ends');
    expect(find.text('~121 BDT'), findsOneWidget);
    expect(find.textContaining('Karim · Honda CB Hornet · 1 seat left'), findsOneWidget);
    expect(find.textContaining('your part 5.5 km'), findsOneWidget);
    await tester.tap(find.byType(TripTile));
    expect(tapped, isTrue);
  });

  testWidgets('a browsed trip has no fare until you set your points', (tester) async {
    await pump(tester, trip(withMatch: false), () {});
    expect(find.textContaining('BDT'), findsNothing);
  });
}
