import 'package:driver_app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

// One harness for both apps' end-to-end tests.
import '../../../rider_app/test/e2e/harness.dart';

void main() {
  testWidgets('driver: sign up, post a trip (move/remove/undo stops), accept a bid, drive it to the end', (
    tester,
  ) async {
    await allowRealNetwork(tester);
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final services = TazuServices.create(
      UserRole.driver,
      baseUrl: e2eApi,
      tokens: TokenStorage.memory(),
      location: FakeLocation(chankharpul),
    );
    await tester.pumpWidget(DriverApp(services: services));
    final driverName = 'Driver ${newPhone().substring(7)}';
    await signUpThroughUi(tester, phone: newPhone(), name: driverName, driver: true);

    // With documents required (REQUIRE_DRIVER_DOCUMENTS=true) a new driver only sees their documents
    // until approved (documents_flow_test does that through the screens); approve through the API here.
    // With documents optional (the default) the app opens straight away.
    // Signed up: either the documents page or the app (see below).
    await waitFor(
      tester,
      find.byWidgetPredicate(
        (w) => w is Text && (w.data == 'Add your documents to start driving' || w.data == 'Ready to drive?'),
      ),
    );
    final me = ApiUser.withToken(services.auth.token!, services.auth.user!.id);
    if ((await tester.runAsync(me.documentsRequired))!) {
      await waitFor(tester, find.text('Add your documents to start driving'));
      await tester.runAsync(me.getApproved);
    }
    await waitFor(tester, find.text('Ready to drive?')); // live, when the approval comes in
    await tapOn(tester, find.text('Menu'));
    expect(find.textContaining(driverName), findsOneWidget);
    await tapOn(tester, find.text('Home'));
    // The map opens full screen, with the big round button to post.
    await tapOn(tester, find.byTooltip('Full screen map'));
    await waitFor(tester, find.text('No trips posted'));
    await settle(tester, const Duration(seconds: 1));
    await tapOn(tester, find.byTooltip('Close map'));
    await tapOn(tester, find.text('Post a trip'));
    await waitFor(tester, find.text('Tap the map where you start.'));

    // From, To, then a via stop placed wrongly.
    await tapMapAt(tester, jatrabari, top: 120);
    await tapMapAt(tester, gulshan1, top: 120);
    await waitFor(tester, find.textContaining('by road'));
    await tapMapAt(tester, tejgaon, top: 120);
    expect(find.text('Via'), findsOneWidget);

    // Move the via stop to Chankharpul with its move button.
    await tapOn(tester, find.byKey(const ValueKey('move-stop-1')));
    await tester.pump();
    expect(find.textContaining('should be'), findsOneWidget);
    await tapMapAt(tester, chankharpul, top: 120);
    expect(find.text('Via'), findsOneWidget); // moved, not added

    // Remove it, then undo the removal.
    await tapOn(tester, find.byKey(const ValueKey('remove-stop-1')));
    await tester.pump();
    expect(find.text('Via'), findsNothing);
    await tapOn(tester, find.byTooltip('Undo'));
    await tester.pump();
    expect(find.text('Via'), findsOneWidget);

    // Stops are named from the map by themselves; posting needs a name for every stop.
    final names = find.byType(TextField);
    await waitFor(tester, find.text('Gulshan Road, Gulshan'));
    await tester.enterText(names.at(1), '');
    await tapOn(tester, find.text('Post trip'));
    await tester.pump();
    expect(find.textContaining('Give every stop a name'), findsOneWidget);
    await tester.enterText(names.at(0), 'Jatrabari');
    await tester.enterText(names.at(1), 'Chankharpul');
    await tester.enterText(names.at(2), 'Gulshan 1');
    await tapOn(tester, find.text('Post trip'));

    // The trip page opens: scheduled, no bids yet.
    await waitFor(tester, find.text('Start trip'));
    final tripId = (await tester.runAsync(() async {
      final mine = await ApiUser.register(role: 'rider', name: 'Rafi Rider');
      final trips = (await mine.get('/trips/'))['trips'] as List;
      final trip = trips.cast<Map<String, dynamic>>().firstWhere((t) => (t['driver'] as Map)['name'] == driverName);
      final id = (trip['id'] as num).toInt();
      await mine.post('/trips/$id/join', {
        'pickup': chankharpul.toJson(),
        'pickup_address': 'Chankharpul',
        'dropoff': moghbazar.toJson(),
        'dropoff_address': 'Moghbazar',
        'bid_amount': 9000,
        'message': 'near the mosque',
      });
      return id;
    }))!;
    expect(tripId, isPositive);

    // The bid arrives live.
    await waitFor(tester, find.text('Accept'));
    expect(find.textContaining('near the mosque'), findsOneWidget);
    await tapOn(tester, find.text('Accept'));
    await waitFor(tester, find.text('Start trip first'));

    await tapOn(tester, find.text('Start trip'));
    await waitFor(tester, find.text('Picked up'));
    // Bidding is closed once the trip is on the road.
    expect(find.text('Bidding closed when you started the trip.'), findsOneWidget);
    await tapOn(tester, find.text('Picked up'));
    await waitFor(tester, find.textContaining('Dropped off, collect'));

    // Finishing with a rider on board is refused.
    await tapOn(tester, find.text('Finish trip'));
    await tapOn(tester, find.text('Yes'));
    await waitFor(tester, find.textContaining('still on board'));

    await tapOn(tester, find.textContaining('Dropped off, collect'));
    await settle(tester, const Duration(seconds: 2));
    debugPrint(
      'SNACK ${tester.widgetList<SnackBar>(find.byType(SnackBar)).map((b) => (b.content as Text).data).toList()}',
    );
    await waitFor(tester, find.textContaining('in cash from Rafi Rider'));

    await tapOn(tester, find.text('Finish trip'));
    expect(find.text('Finish the trip?'), findsOneWidget); // nobody left waiting, so no warning
    await tapOn(tester, find.text('Yes'));
    await waitFor(tester, find.text('Completed'));

    // Back home: the cash is in this week's earnings, and the bid is in the inbox.
    await tapOn(tester, find.byType(BackButton));
    await waitFor(tester, find.text('Ready to drive?'));
    await tapOn(tester, find.text('Earnings').last);
    await waitFor(tester, find.text('BDT 90'));
    expect(find.text('Riders dropped off'), findsOneWidget);
    await tapOn(tester, find.text('Inbox'));
    await waitFor(tester, find.textContaining('New bid: 90 BDT'));

    await tearDownApp(tester, services);
  }, skip: skipE2e != null);
}
