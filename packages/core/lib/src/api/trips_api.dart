import '../maps/polyline.dart';
import '../models/earning.dart';
import '../models/geo_point.dart';
import '../models/join_request.dart';
import '../models/trip.dart';
import 'api_client.dart';

/// Shared-ride endpoints: drivers post trips, riders bid to join part of them.
class TripsApi {
  TripsApi(this._api);

  final ApiClient _api;

  // ------------------------------------------------------------------ riders

  /// Open trips with free seats. With [pickup] and [dropoff], only trips that pass
  /// both (in order), each with its fare estimate in [Trip.match].
  Future<List<Trip>> search({GeoPoint? pickup, GeoPoint? dropoff, DateTime? at}) async {
    final res = await _api.get(
      '/trips/',
      query: {
        if (pickup != null && dropoff != null) ...{
          'pickup_lat': pickup.lat,
          'pickup_lng': pickup.lng,
          'dropoff_lat': dropoff.lat,
          'dropoff_lng': dropoff.lng,
        },
        if (at != null) 'at': at.toUtc().toIso8601String(),
      },
    );
    return _trips(res);
  }

  Future<Trip> get(int id) async => Trip.fromJson((await _api.get('/trips/$id'))['trip'] as Map<String, dynamic>);

  /// Prices a pickup/dropoff on a trip (22 BDT per km of the rider's part).
  Future<TripMatch> quote(int tripId, GeoPoint pickup, GeoPoint dropoff) async => TripMatch.fromJson(
    await _api.post('/trips/$tripId/quote', {'pickup': pickup.toJson(), 'dropoff': dropoff.toJson()}),
  );

  /// Sends the driver a bid. [bidAmount] is in minor units.
  /// A short name for the place at [p] ("Chankharpul, Bangshal"), or "" when none is known.
  /// Never throws: a missing name only means the person types one.
  Future<String> placeName(GeoPoint p) async {
    try {
      final res = await _api.get('/places/reverse', query: {'lat': p.lat, 'lng': p.lng});
      return (res['name'] as String?) ?? '';
    } on ApiException {
      return '';
    }
  }

  Future<JoinRequest> join(
    int tripId, {
    required Stop pickup,
    required Stop dropoff,
    required DateTime pickupAt,
    required int bidAmount,
    String message = '',
  }) async {
    final res = await _api.post('/trips/$tripId/join', {
      'pickup': pickup.point.toJson(),
      'pickup_address': pickup.address,
      'dropoff': dropoff.point.toJson(),
      'dropoff_address': dropoff.address,
      'pickup_at': pickupAt.toUtc().toIso8601String(),
      'bid_amount': bidAmount,
      'message': message,
    });
    return _join(res);
  }

  Future<List<JoinRequest>> myJoins() async => [
    for (final j in (await _api.get('/joins/mine'))['joins'] as List) JoinRequest.fromJson(j as Map<String, dynamic>),
  ];

  Future<JoinRequest> getJoin(int id) async => _join(await _api.get('/joins/$id'));

  Future<JoinRequest> withdraw(int joinId) async => _join(await _api.post('/joins/$joinId/withdraw'));

  /// The driver's last position, while you are riding with them.
  Future<GeoPoint?> driverLocation(int tripId) async {
    try {
      return GeoPoint.fromJson(await _api.get('/trips/$tripId/driver-location'));
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  // ------------------------------------------------------------------ drivers

  /// Posts a trip. [seats] only matters for cars; bikes carry one rider.
  Future<Trip> create({
    required List<Stop> stops,
    required DateTime departureAt,
    int seats = 1,
    String note = '',
  }) async {
    final res = await _api.post('/trips/', {
      'stops': [for (final s in stops) s.toJson()],
      'departure_at': departureAt.toUtc().toIso8601String(),
      'seats': seats,
      'note': note,
    });
    return _trip(res);
  }

  /// The road route through [stops] for the driver's vehicle, before posting.
  Future<RoutePreview> routePreview(List<Stop> stops) async => RoutePreview.fromJson(
    await _api.post('/trips/route-preview', {
      'stops': [for (final s in stops) s.toJson()],
    }),
  );

  Future<List<Trip>> mine({bool past = false}) async =>
      _trips(await _api.get('/trips/mine', query: {if (past) 'past': 'true'}));

  /// Riders this driver dropped off between [from] and [to] (what they paid in cash).
  Future<List<Earning>> earnings({required DateTime from, required DateTime to}) async => [
    for (final e
        in (await _api.get(
              '/trips/earnings',
              query: {'from': from.toUtc().toIso8601String(), 'to': to.toUtc().toIso8601String()},
            ))['earnings']
            as List)
      Earning.fromJson(e as Map<String, dynamic>),
  ];

  /// The week starting [monday] (local time).
  Future<EarningsWeek> week(DateTime monday) async =>
      EarningsWeek(monday, await earnings(from: monday, to: monday.add(const Duration(days: 7))));

  Future<List<JoinRequest>> requests(int tripId) async => [
    for (final j in (await _api.get('/trips/$tripId/requests'))['requests'] as List)
      JoinRequest.fromJson(j as Map<String, dynamic>),
  ];

  Future<Trip> start(int tripId) async => _trip(await _api.post('/trips/$tripId/start'));
  Future<Trip> complete(int tripId) async => _trip(await _api.post('/trips/$tripId/complete'));
  Future<Trip> cancel(int tripId) async => _trip(await _api.post('/trips/$tripId/cancel'));

  Future<JoinRequest> accept(int joinId) async => _join(await _api.post('/joins/$joinId/accept'));
  Future<JoinRequest> reject(int joinId) async => _join(await _api.post('/joins/$joinId/reject'));

  /// Removes an accepted rider before pickup (e.g. a no-show).
  Future<JoinRequest> drop(int joinId) async => _join(await _api.post('/joins/$joinId/drop'));
  Future<JoinRequest> pickUp(int joinId) async => _join(await _api.post('/joins/$joinId/pickup'));
  Future<JoinRequest> dropOff(int joinId) async => _join(await _api.post('/joins/$joinId/dropoff'));

  List<Trip> _trips(Map<String, dynamic> res) => [
    for (final t in res['trips'] as List) Trip.fromJson(t as Map<String, dynamic>),
  ];
  Trip _trip(Map<String, dynamic> res) => Trip.fromJson(res['trip'] as Map<String, dynamic>);
  JoinRequest _join(Map<String, dynamic> res) => JoinRequest.fromJson(res['join'] as Map<String, dynamic>);
}

/// A road route the driver can check before posting a trip.
class RoutePreview {
  const RoutePreview({
    required this.path,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.road,
  });

  final List<GeoPoint> path;
  final int distanceMeters;
  final int durationSeconds;

  /// False when the backend has no road provider (straight lines).
  final bool road;

  factory RoutePreview.fromJson(Map<String, dynamic> json) => RoutePreview(
    path: decodePolyline(json['route_polyline'] as String? ?? ''),
    distanceMeters: (json['distance_meters'] as num).round(),
    durationSeconds: (json['duration_seconds'] as num).round(),
    road: json['road_route'] as bool? ?? false,
  );
}
