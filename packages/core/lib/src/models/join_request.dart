import '../format.dart';
import 'geo_point.dart';
import 'trip.dart';
import 'user.dart';

enum JoinStatus {
  pending,
  accepted,
  rejected,
  withdrawn,
  cancelled,
  pickedUp,
  droppedOff;

  static JoinStatus parse(String value) => switch (value) {
    'pending' => pending,
    'accepted' => accepted,
    'rejected' => rejected,
    'withdrawn' => withdrawn,
    'picked_up' => pickedUp,
    'dropped_off' => droppedOff,
    _ => cancelled,
  };

  /// The driver has agreed to take the rider and the ride isn't over.
  bool get isRiding => this == accepted || this == pickedUp;

  bool get isLive => this == pending || isRiding;

  String get label => switch (this) {
    pending => 'Waiting for the driver',
    accepted => 'Accepted',
    rejected => 'Not accepted',
    withdrawn => 'Withdrawn',
    cancelled => 'Cancelled',
    pickedUp => 'On board',
    droppedOff => 'Completed',
  };
}

/// A rider's bid to ride part of a driver's trip.
class JoinRequest {
  const JoinRequest({
    required this.id,
    required this.tripId,
    required this.riderId,
    required this.status,
    required this.pickup,
    required this.dropoff,
    required this.pickupAt,
    required this.distanceMeters,
    this.roadDistance = false,
    required this.estimatedFare,
    required this.bidAmount,
    required this.currency,
    required this.message,
    this.rider,
    this.trip,
  });

  final int id;
  final int tripId;
  final int riderId;
  final JoinStatus status;
  final Stop pickup;
  final Stop dropoff;
  final DateTime pickupAt;
  final int distanceMeters;

  /// [distanceMeters] is the road distance from pickup to dropoff.
  final bool roadDistance;

  /// Minor units: the 22 BDT/km suggestion.
  final int estimatedFare;

  /// Minor units: what the rider offers.
  final int bidAmount;
  final String currency;
  final String message;

  /// Set for the driver.
  final Person? rider;

  /// Set for the rider (with the driver inside).
  final Trip? trip;

  String get bidLabel => formatMoney(bidAmount, currency);
  String get estimateLabel => formatMoney(estimatedFare, currency);

  factory JoinRequest.fromJson(Map<String, dynamic> json) => JoinRequest(
    id: json['id'] as int,
    tripId: json['trip_id'] as int,
    riderId: json['rider_id'] as int,
    status: JoinStatus.parse(json['status'] as String),
    pickup: Stop(
      GeoPoint((json['pickup_lat'] as num).toDouble(), (json['pickup_lng'] as num).toDouble()),
      json['pickup_address'] as String? ?? '',
    ),
    dropoff: Stop(
      GeoPoint((json['dropoff_lat'] as num).toDouble(), (json['dropoff_lng'] as num).toDouble()),
      json['dropoff_address'] as String? ?? '',
    ),
    pickupAt: DateTime.parse(json['pickup_at'] as String).toLocal(),
    distanceMeters: json['distance_meters'] as int,
    roadDistance: json['road_distance'] as bool? ?? false,
    estimatedFare: json['estimated_fare'] as int,
    bidAmount: json['bid_amount'] as int,
    currency: json['currency'] as String,
    message: json['message'] as String? ?? '',
    rider: json['rider'] == null ? null : Person.fromJson(json['rider'] as Map<String, dynamic>),
    trip: json['trip'] == null ? null : Trip.fromJson(json['trip'] as Map<String, dynamic>),
  );
}
