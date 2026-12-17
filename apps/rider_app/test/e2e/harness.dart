// Helpers for end-to-end tests: the real app screens against a real TAZU API.
//
// Run with the API up (MySQL, Redis, DEV_OTP_CODE=123456):
//   TAZU_E2E_API=http://localhost:8080 flutter test test/e2e
// Without TAZU_E2E_API these tests are skipped.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

final e2eApi = Platform.environment['TAZU_E2E_API'];

/// The API's ADMIN_PASSWORD (in development it defaults to tazu-admin), to approve drivers' documents.
final e2eAdminPassword = Platform.environment['TAZU_E2E_ADMIN_PASSWORD'] ?? 'tazu-admin';
final skipE2e = e2eApi == null ? 'Set TAZU_E2E_API=http://localhost:8080 to run end-to-end tests' : null;

const devOtp = '123456';

// The route from the product brief, and points along it.
const jatrabari = GeoPoint(23.7104, 90.4348);
const chankharpul = GeoPoint(23.7236, 90.3985);
const gulshan1 = GeoPoint(23.7806, 90.4163);
const moghbazar = GeoPoint(23.7521, 90.4054); // ~200 m off the route
const tejgaon = GeoPoint(23.7639, 90.3925); // ~1.1 km off the route
const nearChankharpul = GeoPoint(23.7245, 90.3995);
const nearMoghbazar = GeoPoint(23.7510, 90.4060);

final _rand = Random();

/// A fresh Bangladeshi-looking phone number, so every run registers new people.
String newPhone() => '019${(10000000 + _rand.nextInt(89999999))}';

/// Lets real network calls run (flutter_test blocks HTTP by default), and serves
/// blank map tiles locally so tests don't load OpenStreetMap.
Future<void> allowRealNetwork(WidgetTester tester) async {
  WidgetController.hitTestWarningShouldBeFatal = true; // a tap that misses is a failed step
  HttpOverrides.global = null;
  TazuMap.cacheTiles = false; // the disk cache needs a platform plugin
  final server = (await tester.runAsync(() => HttpServer.bind(InternetAddress.loopbackIPv4, 0)))!;
  server.listen((req) {
    req.response
      ..headers.contentType = ContentType('image', 'png')
      ..add(_blankPng)
      ..close();
  });
  addTearDown(() => server.close(force: true));
  TazuMap.tileUrl = 'http://127.0.0.1:${server.port}/{z}/{x}/{y}.png';
}

// A 1x1 grey PNG.
final blankPng = _blankPng;
final _blankPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mN8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

/// Pumps frames while letting real I/O finish, until [finder] shows or [timeout] passes.
Future<void> waitFor(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 15)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}

/// Pumps for a while with real I/O, e.g. so an API call can answer.
Future<void> settle(WidgetTester tester, [Duration d = const Duration(milliseconds: 800)]) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Where [p] is on the visible map, relative to the map's top left.
Offset mapOffsetOf(WidgetTester tester, GeoPoint p, {Finder? map}) {
  final mapFinder = map ?? find.byType(FlutterMap);
  final layer = find.descendant(of: mapFinder, matching: find.byType(TileLayer));
  final camera = MapCamera.of(tester.element(layer.first));
  return camera.latLngToScreenOffset(LatLng(p.lat, p.lng));
}

/// Taps the map at [p], first dragging the map (as a person would) if [p] is
/// off screen. Waits out the double-tap window so the map reports a tap.
Future<void> tapMapAt(WidgetTester tester, GeoPoint p, {Finder? map, double top = 30}) async {
  // The top screen's map: screens underneath (e.g. a home tab with a map) stay in the tree.
  final mapFinder = (map ?? find.byType(FlutterMap)).last;
  final box = tester.renderObject<RenderBox>(mapFinder);
  // [top] keeps clear of anything drawn over the top of the map.
  final inner = Rect.fromLTRB(30, top, box.size.width - 70, box.size.height - 30); // right: zoom buttons
  for (var i = 0; i < 30 && !inner.contains(mapOffsetOf(tester, p, map: mapFinder)); i++) {
    final center = inner.center;
    var delta = center - mapOffsetOf(tester, p, map: mapFinder);
    final max = box.size.shortestSide / 2 - 10;
    if (delta.distance > max) delta = delta / delta.distance * max;
    // Start beside the middle, so the drag doesn't begin on a pin.
    final start = box.localToGlobal(center - delta / 2 + const Offset(0, 0));
    final gesture = await tester.startGesture(start);
    for (var step = 1; step <= 10; step++) {
      await gesture.moveBy(delta / 10, timeStamp: Duration(milliseconds: 100 * step));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 300)); // hold still: no fling
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 500));
  }
  final offset = mapOffsetOf(tester, p, map: mapFinder);
  expect(inner.contains(offset), isTrue, reason: '$p is not inside the visible map');
  await tester.tapAt(box.localToGlobal(offset));
  await tester.pump(const Duration(milliseconds: 400));
}

/// Signs in through the phone screen, registering a new account (and vehicle for drivers).
Future<void> signUpThroughUi(
  WidgetTester tester, {
  required String phone,
  required String name,
  bool driver = false,
}) async {
  await waitFor(tester, find.text('Send code'));
  await tester.enterText(find.widgetWithText(TextField, 'Phone number'), phone);
  await tester.tap(find.text('Send code'));
  await waitFor(tester, find.widgetWithText(TextField, 'Code'));
  await tester.enterText(find.widgetWithText(TextField, 'Code'), devOtp);
  await tester.tap(find.text('Verify'));
  await waitFor(tester, find.text('Create your account'));
  await tester.enterText(find.widgetWithText(TextField, 'Full name'), name);
  if (driver) {
    await tester.enterText(find.widgetWithText(TextField, 'Model'), 'Honda CB Hornet');
    await tester.enterText(find.widgetWithText(TextField, 'Number plate'), 'DHAKA METRO-HA 11-2233');
  }
  await tester.tap(find.text('Create account'));
}

/// The other side of a test, driven straight through the API.
class ApiUser {
  ApiUser._(this._dio, this.id);

  final Dio _dio;
  final int id;

  static Future<ApiUser> register({required String role, String name = 'Test User', String? phone}) async {
    final dio = Dio(BaseOptions(baseUrl: '$e2eApi/api/v1', contentType: 'application/json'));
    phone ??= newPhone();
    await dio.post<dynamic>('/auth/otp/request', data: {'phone': phone, 'role': role});
    final v = (await dio.post<Map<String, dynamic>>(
      '/auth/otp/verify',
      data: {'phone': phone, 'role': role, 'code': devOtp},
    )).data!;
    var res = v;
    if (v['registered'] != true) {
      res = (await dio.post<Map<String, dynamic>>(
        '/auth/register',
        data: {
          'registration_token': v['registration_token'],
          'name': name,
          if (role == 'driver') ...{
            'vehicle_type': 'bike',
            'vehicle_model': 'Honda CB Hornet',
            'vehicle_plate': 'DHAKA METRO-HA 12-3456',
          },
        },
      )).data!;
    }
    dio.options.headers['Authorization'] = 'Bearer ${res['token']}';
    final user = ApiUser._(dio, (res['user_id'] as num).toInt());
    // Only approved drivers may post trips.
    if (role == 'driver') await user.getApproved();
    return user;
  }

  /// Signs in an existing account by its token (e.g. the one the app under test made).
  static ApiUser withToken(String token, int id) {
    final dio = Dio(BaseOptions(baseUrl: '$e2eApi/api/v1', contentType: 'application/json'));
    dio.options.headers['Authorization'] = 'Bearer $token';
    return ApiUser._(dio, id);
  }

  /// Uploads a bike driver's documents, sends them for review and approves them as the admin.
  Future<void> getApproved() async {
    final o = await get('/drivers/me/documents/');
    if (o['can_drive'] == true) return;
    if (o['status'] == 'new' || o['status'] == 'rejected') {
      final expiry = DateTime.now().add(const Duration(days: 700)).toIso8601String().substring(0, 10);
      final docs = <String, (Map<String, String>, List<String>)>{
        'profile_photo': ({}, ['photo']),
        'nid': ({'number': '1234567890'}, ['front', 'back']),
        'driving_licence': ({'number': 'DK0123456L00001', 'expires_on': expiry}, ['front', 'back']),
        'vehicle_registration': ({'number': 'DHAKA METRO-HA 12-3456'}, ['front', 'back']),
        'tax_token': ({'expires_on': expiry}, ['photo']),
        'vehicle_photo': ({}, ['photo']),
      };
      for (final MapEntry(key: type, value: (fields, sides)) in docs.entries) {
        await _dio.post<dynamic>(
          '/drivers/me/documents/$type',
          data: FormData.fromMap({
            ...fields,
            for (final side in sides) side: MultipartFile.fromBytes(_blankPng, filename: '$side.png'),
          }),
        );
      }
      await post('/drivers/me/documents/submit');
    }
    await Admin.call('POST', '/drivers/$id/approve');
  }

  Future<Map<String, dynamic>> post(String path, [Object? body]) async =>
      (await _dio.post<Map<String, dynamic>>(path, data: body)).data ?? const {};

  /// Whether the server makes drivers register documents before driving (REQUIRE_DRIVER_DOCUMENTS).
  Future<bool> documentsRequired() async => (await get('/drivers/me/documents/'))['required'] as bool? ?? true;

  Future<Map<String, dynamic>> get(String path) async => (await _dio.get<Map<String, dynamic>>(path)).data!;

  /// Posts Jatrabari -> Chankharpul -> Gulshan 1, leaving in [departIn]. Returns the trip id.
  Future<int> postBriefTrip({Duration departIn = const Duration(hours: 1), String note = 'E2E trip'}) async {
    final res = await post('/trips/', {
      'stops': [
        {...jatrabari.toJson(), 'address': 'Jatrabari'},
        {...chankharpul.toJson(), 'address': 'Chankharpul'},
        {...gulshan1.toJson(), 'address': 'Gulshan 1'},
      ],
      'departure_at': DateTime.now().add(departIn).toUtc().toIso8601String(),
      'seats': 1,
      'note': note,
    });
    return ((res['trip'] as Map)['id'] as num).toInt();
  }
}

/// The admin API (document review), signed in with [e2eAdminPassword].
abstract final class Admin {
  static final _dio = Dio(
    BaseOptions(
      baseUrl: '$e2eApi/api/v1/admin',
      contentType: 'application/json',
      headers: {'Authorization': 'Basic ${base64Encode(utf8.encode('admin:$e2eAdminPassword'))}'},
    ),
  );

  static Future<Map<String, dynamic>> call(String method, String path, [Object? body]) async =>
      (await _dio.request<Map<String, dynamic>>(
        path,
        data: body,
        options: Options(method: method),
      )).data ??
      const {};
}

/// Waits for [text] in the list on screen, scrolling the list down to it if needed.
Future<void> waitForInList(WidgetTester tester, Finder finder, {Finder? list}) async {
  final end = DateTime.now().add(const Duration(seconds: 15));
  while (DateTime.now().isBefore(end)) {
    await settle(tester, const Duration(milliseconds: 300));
    if (finder.evaluate().isNotEmpty) return;
    final scrollable = list ?? find.byType(Scrollable).last;
    try {
      await tester.scrollUntilVisible(finder, 300, scrollable: scrollable, maxScrolls: 30);
      return;
    } on StateError {
      // The list is not there yet, or does not have it yet.
    }
  }
  throw TestFailure('Timed out waiting for $finder in a list');
}

/// Signs out of the realtime socket and unmounts the app, letting its timers run out.
Future<void> tearDownApp(WidgetTester tester, TazuServices services) async {
  await tester.runAsync(services.realtime.dispose);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 30));
}

/// Scrolls [finder] into view, then taps it, like a person would.
Future<void> tapOn(WidgetTester tester, Finder finder) async {
  // Let any call still in flight finish, so the button is enabled again.
  await settle(tester, const Duration(milliseconds: 600));
  // A message from an earlier step may still cover the bottom of the screen.
  ScaffoldMessenger.maybeOf(tester.element(finder.first))?.removeCurrentSnackBar();
  await tester.ensureVisible(finder.first);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(finder.first);
  await tester.pump(const Duration(milliseconds: 300));
}

/// GPS that stays at one place (no location plugin in tests).
class FakeLocation extends LocationService {
  FakeLocation(this.at);

  GeoPoint at;

  @override
  Future<void> ensurePermission() async {}

  @override
  Future<GeoPoint> current() async => at;

  @override
  Stream<({GeoPoint point, double heading})> watch({int distanceFilterMeters = 10}) =>
      Stream.value((point: at, heading: 0.0));
}
