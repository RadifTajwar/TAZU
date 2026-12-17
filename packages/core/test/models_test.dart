import 'package:flutter_test/flutter_test.dart';
import 'package:tazu_core/tazu_core.dart';

/// The API shapes, as returned by the Go backend.
Map<String, dynamic> tripJson({Map<String, dynamic>? match}) => {
  'id': 1,
  'driver_id': 7,
  'status': 'scheduled',
  'vehicle_type': 'bike',
  'origin_address': 'Jatrabari',
  'destination_address': 'Gulshan 1',
  'waypoints': [
    {'lat': 23.7104, 'lng': 90.4348, 'address': 'Jatrabari'},
    {'lat': 23.7236, 'lng': 90.3985, 'address': 'Chankharpul'},
    {'lat': 23.7806, 'lng': 90.4163, 'address': 'Gulshan 1'},
  ],
  'route_polyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
  'distance_meters': 10568,
  'duration_seconds': 1500,
  'road_route': true,
  'departure_at': '2026-12-16T15:00:00Z',
  'seats_total': 1,
  'seats_taken': 0,
  'note': '',
  'created_at': '2026-12-16T12:00:00Z',
  'driver': {
    'id': 7,
    'name': 'Karim',
    'vehicle_type': 'bike',
    'vehicle_model': 'Honda CB Hornet',
    'vehicle_plate': 'DHAKA METRO-HA 12-3456',
    'rating': 5,
  },
  'match': ?match,
};

const matchJson = {
  'distance_meters': 5470,
  'road_distance': true,
  'pickup_detour_meters': 0,
  'dropoff_detour_meters': 1134,
  'pickup_eta': '2026-12-16T15:12:00Z',
  'estimated_fare': 12100,
  'fare_per_km': 2200,
  'currency': 'BDT',
};

void main() {
  test('Trip.fromJson parses the route, driver and match', () {
    final trip = Trip.fromJson(tripJson(match: matchJson));
    expect(trip.status, TripStatus.scheduled);
    expect(trip.origin.address, 'Jatrabari');
    expect(trip.via.single.address, 'Chankharpul');
    expect(trip.destination.address, 'Gulshan 1');
    expect(trip.routeLabel, 'Jatrabari → Chankharpul → Gulshan 1');
    expect(trip.seatsLeft, 1);
    expect(trip.driver!.vehicle!.label, 'Honda CB Hornet · DHAKA METRO-HA 12-3456');
    expect(trip.match!.estimatedFare, 12100);
    expect(formatMoney(trip.match!.farePerKm, 'BDT'), '22 BDT');
    expect(trip.departureAt.isUtc, isFalse);
    expect(trip.roadRoute, isTrue);
    expect(trip.path.length, 3);
    expect(trip.match!.roadDistance, isTrue);
  });

  test('decodePolyline reads Google polylines and falls back to stops', () {
    final pts = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    expect(pts.map((p) => [p.lat, p.lng]), [
      [38.5, -120.2],
      [40.7, -120.95],
      [43.252, -126.453],
    ]);
    final straight = Trip.fromJson({...tripJson(), 'route_polyline': ''});
    expect(straight.path.map((p) => p.lat), [23.7104, 23.7236, 23.7806]);
  });

  test('JoinRequest.fromJson parses a bid with its trip', () {
    final join = JoinRequest.fromJson({
      'id': 3,
      'trip_id': 1,
      'rider_id': 2,
      'status': 'picked_up',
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
      'message': '',
      'trip': tripJson(),
    });
    expect(join.status, JoinStatus.pickedUp);
    expect(join.status.isRiding, isTrue);
    expect(join.bidLabel, '100 BDT');
    expect(join.estimateLabel, '121 BDT');
    expect(join.trip!.driver!.name, 'Karim');
    expect(join.pickup.label, 'Chankharpul');
  });

  test('VerifyResult tells new numbers apart', () {
    expect(VerifyResult.fromJson({'registered': true, 'token': 'jwt'}).registered, isTrue);
    final fresh = VerifyResult.fromJson({'registered': false, 'registration_token': 'reg'});
    expect(fresh.registered, isFalse);
    expect(fresh.registrationToken, 'reg');
  });

  test('formatting', () {
    expect(formatMoney(12100, 'BDT'), '121 BDT');
    expect(formatMoney(12150, 'BDT'), '121.50 BDT');
    expect(formatDistance(800), '800 m');
    expect(formatDistance(5470), '5.5 km');
    expect(formatDuration(1500), '25 min');
    expect(formatDuration(4500), '1 h 15 min');
    expect(formatDuration(7200), '2 h');
    final now = DateTime(2026, 12, 16, 10);
    expect(formatWhen(DateTime(2026, 12, 16, 21), now: now), 'Today, 9:00 PM');
    expect(formatWhen(DateTime(2026, 12, 17, 0, 5), now: now), 'Tomorrow, 12:05 AM');
    expect(formatWhen(DateTime(2026, 12, 19, 9, 30), now: now), 'Sat 19 Dec, 9:30 AM');
  });

  test('the corridor is 500 m each side of the route', () {
    final trip = Trip.fromJson({...tripJson(), 'route_polyline': '', 'corridor_meters': 500});
    const chankharpul = GeoPoint(23.7236, 90.3985);
    const moghbazar = GeoPoint(23.7521, 90.4054); // ~200 m off the Chankharpul–Gulshan leg
    const tejgaon = GeoPoint(23.7639, 90.3995); // ~1.1 km off
    expect(trip.inCorridor(chankharpul), isTrue);
    expect(trip.inCorridor(moghbazar), isTrue);
    expect(trip.inCorridor(tejgaon), isFalse);
    expect(distanceToPathMeters(tejgaon, trip.path), closeTo(1134, 30));
  });

  test('samplePath spaces points evenly and keeps the ends', () {
    const a = GeoPoint(23.70, 90.40), b = GeoPoint(23.71, 90.40); // ~1.1 km
    final pts = samplePath([a, b], 300);
    expect(pts.first.lat, a.lat);
    expect(pts.last.lat, b.lat);
    expect(pts.length, 5); // 0, 300, 600, 900 m, end
    expect(distanceMeters(pts[0], pts[1]), closeTo(300, 1));
  });

  test('Env.wsUrl swaps the scheme', () {
    expect(Env.wsUrl.scheme, anyOf('ws', 'wss'));
    expect(Env.wsUrl.path, '/ws');
  });
}
