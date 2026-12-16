import 'geo_point.dart';

enum RideStatus {
  requested,
  accepted,
  inProgress,
  completed,
  cancelled;

  static RideStatus parse(String value) => switch (value) {
    'requested' => requested,
    'accepted' => accepted,
    'in_progress' => inProgress,
    'completed' => completed,
    _ => cancelled,
  };

  bool get isActive => this == requested || this == accepted || this == inProgress;

  String get label => switch (this) {
    requested => 'Finding a driver',
    accepted => 'Driver on the way',
    inProgress => 'On trip',
    completed => 'Completed',
    cancelled => 'Cancelled',
  };
}

enum VehicleType { bike, car }

/// Formats an amount in minor units, e.g. 8000 -> "80.00 BDT".
String formatMoney(int minor, String currency) => '${(minor / 100).toStringAsFixed(2)} $currency';

class Ride {
  const Ride({
    required this.id,
    required this.riderId,
    required this.driverId,
    required this.status,
    required this.vehicleType,
    required this.pickup,
    required this.pickupAddress,
    required this.dropoff,
    required this.dropoffAddress,
    required this.distanceMeters,
    required this.estimatedFare,
    required this.finalFare,
    required this.currency,
  });

  final int id;
  final int riderId;
  final int? driverId;
  final RideStatus status;
  final VehicleType vehicleType;
  final GeoPoint pickup;
  final String pickupAddress;
  final GeoPoint dropoff;
  final String dropoffAddress;
  final int distanceMeters;
  final int estimatedFare;
  final int? finalFare;
  final String currency;

  String get fareLabel => formatMoney(finalFare ?? estimatedFare, currency);

  factory Ride.fromJson(Map<String, dynamic> json) => Ride(
    id: json['id'] as int,
    riderId: json['rider_id'] as int,
    driverId: json['driver_id'] as int?,
    status: RideStatus.parse(json['status'] as String),
    vehicleType: VehicleType.values.byName(json['vehicle_type'] as String),
    pickup: GeoPoint((json['pickup_lat'] as num).toDouble(), (json['pickup_lng'] as num).toDouble()),
    pickupAddress: json['pickup_address'] as String? ?? '',
    dropoff: GeoPoint((json['dropoff_lat'] as num).toDouble(), (json['dropoff_lng'] as num).toDouble()),
    dropoffAddress: json['dropoff_address'] as String? ?? '',
    distanceMeters: json['distance_meters'] as int,
    estimatedFare: json['estimated_fare'] as int,
    finalFare: json['final_fare'] as int?,
    currency: json['currency'] as String,
  );
}

class FareEstimate {
  const FareEstimate({required this.distanceMeters, required this.fare, required this.currency});

  final int distanceMeters;
  final int fare;
  final String currency;

  String get fareLabel => formatMoney(fare, currency);

  factory FareEstimate.fromJson(Map<String, dynamic> json) => FareEstimate(
    distanceMeters: json['distance_meters'] as int,
    fare: json['fare'] as int,
    currency: json['currency'] as String,
  );
}
