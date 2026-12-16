import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rider_app/main.dart';
import 'package:tazu_core/tazu_core.dart';

import 'harness.dart';

void main() {
  testWidgets('rider: sign up, find a driver, move/clear/undo points, bid, get accepted', (tester) async {
    await allowRealNetwork(tester);
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final driverName = 'Karim ${newPhone().substring(7)}'; // unique, as earlier runs leave trips behind
    final driver = await tester.runAsync(() => ApiUser.register(role: 'driver', name: driverName));
    final tripId = (await tester.runAsync(() => driver!.postBriefTrip()))!;

    final services = TazuServices.create(UserRole.rider, baseUrl: e2eApi, tokens: TokenStorage.memory());
    await tester.pumpWidget(RiderApp(services: services));
    await signUpThroughUi(tester, phone: newPhone(), name: 'Rafi Rider');

    // Find screen: every upcoming trip before any point is set.
    await waitFor(tester, find.text('Where are you going?'));
    await waitForInList(tester, find.textContaining(driverName));

    // Points: pickup, then dropoff.
    await tapMapAt(tester, chankharpul);
    expect(find.text('Pickup name'), findsOneWidget);
    expect(find.text('Dropoff: tap the map'), findsOneWidget);
    await tapMapAt(tester, moghbazar);
    await waitFor(tester, find.textContaining('pass your pickup and dropoff'));
    await waitForInList(tester, find.textContaining(driverName));

    // Clear the pickup: the search goes back to all trips, and the next tap sets the pickup again.
    await tester.tap(find.byKey(const ValueKey('clear-pickup')));
    await settle(tester);
    expect(find.text('Pickup: tap the map'), findsOneWidget);
    expect(find.textContaining('Upcoming trips'), findsOneWidget);

    // Undo brings it back (and the matching search).
    await tester.tap(find.text('Undo'));
    await waitFor(tester, find.textContaining('pass your pickup and dropoff'));
    expect(find.text('Pickup name'), findsOneWidget);
    await waitForInList(tester, find.textContaining(driverName));

    // Open the trip.
    await tester.tap(find.textContaining(driverName).first);
    await waitFor(tester, find.textContaining('Estimated fare'));
    expect(find.text('Your part of the trip'), findsOneWidget);

    // A tap outside the 1 km band is refused and changes nothing.
    await tapMapAt(tester, tejgaon);
    await settle(tester, const Duration(milliseconds: 300));
    expect(find.textContaining('from the driver\'s route'), findsOneWidget);
    expect(find.textContaining('Estimated fare'), findsOneWidget);

    // Clearing the dropoff removes the old price at once, so no bid is sent on it.
    await tester.tap(find.byKey(const ValueKey('clear-dropoff')));
    await settle(tester, const Duration(milliseconds: 300));
    expect(find.textContaining('Estimated fare'), findsNothing);
    expect(find.textContaining('Send bid'), findsNothing);

    // Tap the dropoff again, then move it by tapping near it.
    await tapMapAt(tester, moghbazar);
    await waitFor(tester, find.textContaining('Estimated fare'));
    await tester.enterText(find.byKey(const ValueKey('name-pickup')), 'Chankharpul');
    await tester.enterText(find.byKey(const ValueKey('name-dropoff')), 'Moghbazar');

    // Send the bid: back on My rides, waiting for the driver.
    ScaffoldMessenger.of(tester.element(find.text('Your part of the trip'))).removeCurrentSnackBar();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.ensureVisible(find.textContaining('Send bid'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.textContaining('Send bid'));
    await waitFor(tester, find.text('Waiting for the driver'));

    // The driver accepts in their app: the rider sees it without refreshing.
    final requests = (await tester.runAsync(() => driver!.get('/trips/$tripId/requests')))!;
    final joinId = (((requests['requests'] as List).first as Map)['id'] as num).toInt();
    await tester.runAsync(() => driver!.post('/joins/$joinId/accept'));
    await waitFor(tester, find.text('Accepted'));

    await tearDownApp(tester, services);
  }, skip: skipE2e != null);
}
