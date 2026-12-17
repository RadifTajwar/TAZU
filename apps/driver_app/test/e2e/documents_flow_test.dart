import 'package:driver_app/documents/picture_picker.dart';
import 'package:driver_app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

// One harness for both apps' end-to-end tests.
import '../../../rider_app/test/e2e/harness.dart';

void main() {
  testWidgets('driver: sign up, add documents, rejected NID fixed, approved live, then can post a trip', (
    tester,
  ) async {
    await allowRealNetwork(tester);
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // No camera or gallery in a test: every pick gives the same small picture.
    var picks = 0;
    DocumentPictures.pick = (context, what) async {
      picks++;
      return PickedPicture(bytes: blankPng, filename: 'pic$picks.png');
    };

    final services = TazuServices.create(
      UserRole.driver,
      baseUrl: e2eApi,
      tokens: TokenStorage.memory(),
      location: FakeLocation(chankharpul),
    );
    await tester.pumpWidget(DriverApp(services: services));
    await signUpThroughUi(tester, phone: newPhone(), name: 'Docs Driver ${newPhone().substring(7)}', driver: true);

    // Documents optional (REQUIRE_DRIVER_DOCUMENTS off, the default): the app opens, and
    // Documents in the menu says they are optional.
    // Signed up: either the documents page or the app (see below).
    await waitFor(
      tester,
      find.byWidgetPredicate(
        (w) => w is Text && (w.data == 'Add your documents to start driving' || w.data == 'Ready to drive?'),
      ),
    );
    final me = ApiUser.withToken(services.auth.token!, services.auth.user!.id);
    if (!(await tester.runAsync(me.documentsRequired))!) {
      await waitFor(tester, find.text('Ready to drive?'));
      await tapOn(tester, find.text('Menu'));
      await waitFor(tester, find.text('Optional for now'));
      await tapOn(tester, find.text('Documents'));
      await waitFor(tester, find.text('Documents are optional for now'));
      expect(find.text('Send for review'), findsOneWidget);
      await tearDownApp(tester, services);
      return;
    }

    // Documents required: straight to the documents, nothing else until approved.
    await waitFor(tester, find.text('Add your documents to start driving'));
    expect(find.text('Post a trip'), findsNothing);
    expect(find.text('6 more documents to go.'), findsOneWidget);
    expect(find.text('Fitness certificate'), findsNothing, reason: 'a bike needs no fitness certificate');
    final send = find.widgetWithText(FilledButton, 'Send for review');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    Future<void> openDoc(String key) async {
      await tapOn(tester, find.byKey(ValueKey('doc-$key')));
      await waitFor(tester, find.text('Save'));
    }

    Future<void> save() async {
      await tapOn(tester, find.text('Save'));
      await waitFor(tester, find.text('Your documents'));
      await settle(tester); // the list reloads
    }

    final expiry = DateTime.now().add(const Duration(days: 400)).toIso8601String().substring(0, 10);

    // Photo.
    await openDoc('profile_photo');
    await tapOn(tester, find.text('Save'));
    expect(find.text('Add a picture first.'), findsOneWidget);
    await tapOn(tester, find.byKey(const ValueKey('pick-photo')));
    await save();
    await waitFor(tester, find.text('5 more documents to go.'));

    // NID: both sides and a real-looking number.
    await openDoc('nid');
    await tapOn(tester, find.byKey(const ValueKey('pick-front')));
    await tester.enterText(find.widgetWithText(TextFormField, 'NID number'), '12345');
    await tapOn(tester, find.text('Save'));
    expect(find.text('Add a picture of the back side.'), findsOneWidget);
    await tapOn(tester, find.byKey(const ValueKey('pick-back')));
    await tapOn(tester, find.text('Save'));
    await waitFor(tester, find.textContaining("NID number doesn't look right"));
    await tester.enterText(find.widgetWithText(TextFormField, 'NID number'), '1234 5678 90');
    await save();

    // Driving licence: number and expiry; a past date is refused on the page.
    await openDoc('driving_licence');
    await tapOn(tester, find.byKey(const ValueKey('pick-front')));
    await tapOn(tester, find.byKey(const ValueKey('pick-back')));
    await tester.enterText(find.widgetWithText(TextFormField, 'Licence number'), 'DK0123456L00001');
    await tester.enterText(find.widgetWithText(TextFormField, 'Expiry date'), '2020-01-01');
    await tapOn(tester, find.text('Save'));
    expect(find.text('This one has expired. Add a valid one.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Expiry date'), expiry);
    await save();

    await openDoc('vehicle_registration');
    await tapOn(tester, find.byKey(const ValueKey('pick-front')));
    await tapOn(tester, find.byKey(const ValueKey('pick-back')));
    await tester.enterText(find.widgetWithText(TextFormField, 'Registration number'), 'DHAKA METRO-HA 11-2233');
    await save();

    await openDoc('tax_token');
    await tapOn(tester, find.byKey(const ValueKey('pick-photo')));
    await tester.enterText(find.widgetWithText(TextFormField, 'Expiry date'), expiry);
    await save();

    await openDoc('vehicle_photo');
    await tapOn(tester, find.byKey(const ValueKey('pick-photo')));
    await save();

    // All there: send them.
    expect(find.textContaining('more document'), findsNothing);
    await tapOn(tester, find.text('Send for review'));
    await waitFor(tester, find.text('We are checking your documents'));

    // The admin rejects the NID: the page changes by itself.
    final driverId = services.auth.user!.id;
    await tester.runAsync(
      () => Admin.call('POST', '/drivers/$driverId/documents/nid/reject', {'reason': 'The back side is blurry'}),
    );
    await waitFor(tester, find.text('Some documents need fixing'));
    expect(find.text('Rejected: The back side is blurry'), findsOneWidget);

    // Open it: the pictures already sent are shown; replace the back side and save.
    await openDoc('nid');
    await waitFor(tester, find.text('Back side · tap to change'));
    await settle(tester);
    expect(find.text('Rejected: The back side is blurry'), findsOneWidget); // on the form, the list is behind it
    await tapOn(tester, find.byKey(const ValueKey('pick-back')));
    await save();
    await tapOn(tester, find.text('Send for review again'));
    await waitFor(tester, find.text('We are checking your documents'));

    // Approved: the trips screen opens by itself, and posting works.
    await tester.runAsync(() => Admin.call('POST', '/drivers/$driverId/approve'));
    await waitFor(tester, find.text('Ready to drive?'));
    final trip = await tester.runAsync(
      () => ApiUser.withToken(services.auth.token!, driverId).postBriefTrip(note: 'approved driver'),
    );
    expect(trip, isPositive);

    // Documents stay reachable from the menu.
    await tapOn(tester, find.text('Menu'));
    await tapOn(tester, find.text('Documents'));
    await waitFor(tester, find.text('You are approved'));

    await tearDownApp(tester, services);
  }, skip: skipE2e != null);
}
