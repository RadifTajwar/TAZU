import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rider_app/widgets/ride_panel.dart';
import 'package:tazu_core/tazu_core.dart';

void main() {
  testWidgets('RidePanel shows status, fare and cancel for a requested ride', (tester) async {
    final ride = Ride.fromJson({
      'id': 1,
      'rider_id': 2,
      'driver_id': null,
      'status': 'requested',
      'vehicle_type': 'bike',
      'pickup_lat': 23.78,
      'pickup_lng': 90.40,
      'dropoff_lat': 23.74,
      'dropoff_lng': 90.37,
      'distance_meters': 4966,
      'estimated_fare': 8000,
      'final_fare': null,
      'currency': 'BDT',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RidePanel(
            ride: ride,
            rides: RidesApi(ApiClient(tokens: TokenStorage())),
            onChanged: (_) {},
            onDone: () {},
            onError: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Finding a driver'), findsOneWidget);
    expect(find.text('80.00 BDT'), findsOneWidget);
    expect(find.text('Cancel ride'), findsOneWidget);
  });
}
