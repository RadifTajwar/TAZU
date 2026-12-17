import 'package:driver_app/widgets/request_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

JoinRequest bid(String status) => JoinRequest.fromJson({
  'id': 3,
  'trip_id': 1,
  'rider_id': 2,
  'status': status,
  'pickup_lat': 23.7236,
  'pickup_lng': 90.3985,
  'pickup_address': 'Chankharpul',
  'dropoff_lat': 23.7639,
  'dropoff_lng': 90.3995,
  'dropoff_address': 'Tejgaon',
  'pickup_at': '2026-12-16T15:30:00Z',
  'distance_meters': 5470,
  'estimated_fare': 12100,
  'bid_amount': 10000,
  'currency': 'BDT',
  'message': 'Near the mosque',
  'rider': {'id': 2, 'name': 'Rafi'},
});

Future<void> pump(WidgetTester tester, JoinRequest r, ValueChanged<String> onAction, {bool started = false}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RequestCard(request: r, tripStarted: started, onAction: onAction),
          ),
        ),
      ),
    );

void main() {
  testWidgets('a pending bid shows the offer against the estimate and can be accepted', (tester) async {
    String? action;
    await pump(tester, bid('pending'), (a) => action = a);
    expect(find.text('Rafi'), findsOneWidget);
    expect(find.text('100 BDT'), findsOneWidget);
    expect(find.text('−21 BDT vs 121 BDT'), findsOneWidget);
    expect(find.text('Chankharpul'), findsOneWidget);
    expect(find.text('Tejgaon'), findsOneWidget);
    expect(find.text('“Near the mosque”'), findsOneWidget);
    await tester.tap(find.text('Accept'));
    expect(action, 'accept');
  });

  testWidgets('a rider on board is dropped off for the bid amount', (tester) async {
    String? action;
    await pump(tester, bid('picked_up'), (a) => action = a, started: true);
    await tester.tap(find.text('Dropped off, collect 100 BDT'));
    expect(action, 'dropoff');
  });

  testWidgets('accepted riders can only be picked up once the trip starts', (tester) async {
    await pump(tester, bid('accepted'), (_) {});
    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Start trip first'));
    expect(button.onPressed, isNull);
  });
}
