import 'package:driver_app/widgets/offer_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

void main() {
  testWidgets('OfferCard calls onAccept', (tester) async {
    var accepted = false;
    final ride = Ride.fromJson({
      'id': 7,
      'rider_id': 2,
      'driver_id': null,
      'status': 'requested',
      'vehicle_type': 'car',
      'pickup_lat': 23.78,
      'pickup_lng': 90.40,
      'pickup_address': 'Gulshan 1',
      'dropoff_lat': 23.74,
      'dropoff_lng': 90.37,
      'dropoff_address': 'Dhanmondi 27',
      'distance_meters': 4966,
      'estimated_fare': 20000,
      'final_fare': null,
      'currency': 'BDT',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OfferCard(ride: ride, onAccept: () => accepted = true, onDecline: () {}),
        ),
      ),
    );
    expect(find.text('New car request'), findsOneWidget);
    expect(find.text('200.00 BDT'), findsOneWidget);
    await tester.tap(find.text('Accept'));
    expect(accepted, isTrue);
  });
}
