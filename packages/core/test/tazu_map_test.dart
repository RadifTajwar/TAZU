import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

void main() {
  testWidgets('TazuMap draws the route, the 500 m corridor and the pins on OpenStreetMap', (tester) async {
    const route = [GeoPoint(23.7104, 90.4348), GeoPoint(23.7215, 90.4196), GeoPoint(23.7925, 90.4078)];
    GeoPoint? tapped;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TazuMap(
            center: route.first,
            showMyLocation: false,
            lines: const [MapLine('route', route)],
            corridor: const MapCorridor(route, 500),
            fit: route,
            pins: const [
              MapPin('from', GeoPoint(23.7104, 90.4348), PinKind.origin, title: 'Jatrabari'),
              MapPin('to', GeoPoint(23.7925, 90.4078), PinKind.destination, title: 'Gulshan'),
            ],
            onTap: (p) => tapped = p,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(TileLayer), findsOneWidget);
    final polylines = tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines;
    expect(polylines.single.points, hasLength(3));
    final circles = tester.widget<CircleLayer>(find.byType(CircleLayer)).circles;
    expect(circles, isNotEmpty);
    expect(circles.every((c) => c.useRadiusInMeter && c.radius == 500), isTrue);
    expect(find.byIcon(Icons.location_on), findsNWidgets(2));
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);

    await tester.tap(find.byType(FlutterMap), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tapped, isNotNull);
  });
}
