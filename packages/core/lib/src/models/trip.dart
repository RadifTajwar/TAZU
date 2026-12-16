import '../maps/geo_math.dart';
import '../maps/polyline.dart';
import 'geo_point.dart';
import 'user.dart';

enum VehicleType {
  bike,
  car;

  static VehicleType parse(String value) => value == 'car' ? car : bike;

  String get label => this == bike ? 'Bike' : 'Car';
}

enum TripStatus {
  scheduled,
  started,
  completed,
  cancelled;

  static TripStatus parse(String value) =>
      TripStatus.values.firstWhere((s) => s.name == value, orElse: () => TripStatus.cancelled);

  bool get isOpen => this == scheduled || this == started;

  String get label => switch (this) {
    scheduled => 'Scheduled',
    started => 'On the road',
    completed => 'Completed',
    cancelled => 'Cancelled',
  };
}

/// A point on a route with its address.
class Stop {
  const Stop(this.point, this.address);

  final GeoPoint point;
  final String address;

  factory Stop.fromJson(Map<String, dynamic> json) => Stop(GeoPoint.fromJson(json), json['address'] as String? ?? '');

  Map<String, dynamic> toJson() => {...point.toJson(), 'address': address};

  /// The address, or the coordinates when none was typed.
  String get label => address.isEmpty ? point.toString() : address;
}

/// How a rider's pickup and dropoff fit a trip, and the suggested fare.
class TripMatch {
  const TripMatch({
    required this.distanceMeters,
    required this.roadDistance,
    required this.routePolyline,
    required this.pickupDetourMeters,
    required this.dropoffDetourMeters,
    required this.pickupEta,
    required this.estimatedFare,
    required this.farePerKm,
    required this.currency,
  });

  final int distanceMeters;

  /// True once quoted: [distanceMeters] is the road distance from pickup to dropoff.
  /// In search results it is an estimate along the driver's path.
  final bool roadDistance;

  /// The rider's road path (with a quote), or empty.
  final String routePolyline;
  final int pickupDetourMeters;
  final int dropoffDetourMeters;
  final DateTime pickupEta;

  /// Minor units (paisa). This is the suggested bid.
  final int estimatedFare;

  /// Minor units per km (2200 = 22 BDT).
  final int farePerKm;
  final String currency;

  factory TripMatch.fromJson(Map<String, dynamic> json) => TripMatch(
    distanceMeters: json['distance_meters'] as int,
    roadDistance: json['road_distance'] as bool? ?? false,
    routePolyline: json['route_polyline'] as String? ?? '',
    pickupDetourMeters: json['pickup_detour_meters'] as int,
    dropoffDetourMeters: json['dropoff_detour_meters'] as int,
    pickupEta: DateTime.parse(json['pickup_eta'] as String).toLocal(),
    estimatedFare: json['estimated_fare'] as int,
    farePerKm: json['fare_per_km'] as int,
    currency: json['currency'] as String,
  );
}

/// A route a driver posted: origin, via stops, destination, and a departure time.
class Trip {
  const Trip({
    required this.id,
    required this.driverId,
    required this.status,
    required this.vehicleType,
    required this.stops,
    required this.routePolyline,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.roadRoute,
    required this.departureAt,
    required this.seatsTotal,
    required this.seatsTaken,
    required this.note,
    this.driver,
    this.match,
    this.pendingCount = 0,
    this.ridersCarried = 0,
    this.corridorMeters = 500,
  });

  final int id;
  final int driverId;
  final TripStatus status;
  final VehicleType vehicleType;

  /// Origin, via stops in order, destination.
  final List<Stop> stops;

  /// The road path (encoded polyline); straight lines between stops when the
  /// backend has no road provider.
  final String routePolyline;

  /// Road distance and travel time when [roadRoute].
  final int distanceMeters;
  final int durationSeconds;
  final bool roadRoute;
  final DateTime departureAt;
  final int seatsTotal;
  final int seatsTaken;
  final String note;

  /// Set when riders load the trip.
  final Person? driver;

  /// Set by a search with a pickup and dropoff.
  final TripMatch? match;

  /// Bids waiting for the driver (driver's own trips).
  final int pendingCount;

  /// Riders dropped off on this trip (driver's own trips). Seats free up at drop-off.
  final int ridersCarried;

  /// Riders may put pickup and dropoff up to this far from [path], on each side
  /// (500 m = a 1 km wide corridor).
  final int corridorMeters;

  Stop get origin => stops.first;
  Stop get destination => stops.last;
  List<Stop> get via => stops.length > 2 ? stops.sublist(1, stops.length - 1) : const [];
  int get seatsLeft => seatsTotal - seatsTaken;

  /// The path to draw on the map.
  List<GeoPoint> get path {
    final p = decodePolyline(routePolyline);
    return p.length >= 2 ? p : [for (final s in stops) s.point];
  }

  /// "Jatrabari → Chankharpul → Gulshan 1"
  String get routeLabel => stops.map((s) => s.label).join(' → ');

  factory Trip.fromJson(Map<String, dynamic> json) => Trip(
    id: json['id'] as int,
    driverId: json['driver_id'] as int,
    status: TripStatus.parse(json['status'] as String),
    vehicleType: VehicleType.parse(json['vehicle_type'] as String),
    stops: [for (final s in json['waypoints'] as List) Stop.fromJson(s as Map<String, dynamic>)],
    routePolyline: json['route_polyline'] as String? ?? '',
    distanceMeters: json['distance_meters'] as int,
    durationSeconds: json['duration_seconds'] as int? ?? 0,
    roadRoute: json['road_route'] as bool? ?? false,
    departureAt: DateTime.parse(json['departure_at'] as String).toLocal(),
    seatsTotal: json['seats_total'] as int,
    seatsTaken: json['seats_taken'] as int,
    note: json['note'] as String? ?? '',
    driver: json['driver'] == null ? null : Person.fromJson(json['driver'] as Map<String, dynamic>),
    match: json['match'] == null ? null : TripMatch.fromJson(json['match'] as Map<String, dynamic>),
    pendingCount: json['pending_count'] as int? ?? 0,
    ridersCarried: json['riders_carried'] as int? ?? 0,
    corridorMeters: json['corridor_meters'] as int? ?? 500,
  );

  /// Whether [p] is inside the corridor riders can tap in.
  bool inCorridor(GeoPoint p) => distanceToPathMeters(p, path) <= corridorMeters;
}
