import '../models/geo_point.dart';
import '../models/ride.dart';
import 'api_client.dart';

class RidesApi {
  RidesApi(this._api);

  final ApiClient _api;

  Map<String, dynamic> _body(
    VehicleType vehicle,
    GeoPoint pickup,
    GeoPoint dropoff, {
    String pickupAddress = '',
    String dropoffAddress = '',
  }) => {
    'vehicle_type': vehicle.name,
    'pickup': pickup.toJson(),
    'pickup_address': pickupAddress,
    'dropoff': dropoff.toJson(),
    'dropoff_address': dropoffAddress,
  };

  Future<FareEstimate> estimate(VehicleType vehicle, GeoPoint pickup, GeoPoint dropoff) async =>
      FareEstimate.fromJson(await _api.post('/rides/estimate', _body(vehicle, pickup, dropoff)));

  Future<Ride> request(
    VehicleType vehicle,
    GeoPoint pickup,
    GeoPoint dropoff, {
    String pickupAddress = '',
    String dropoffAddress = '',
  }) async {
    final res = await _api.post(
      '/rides/',
      _body(vehicle, pickup, dropoff, pickupAddress: pickupAddress, dropoffAddress: dropoffAddress),
    );
    return Ride.fromJson(res['ride'] as Map<String, dynamic>);
  }

  Future<Ride?> active() async {
    final ride = (await _api.get('/rides/active'))['ride'];
    return ride == null ? null : Ride.fromJson(ride as Map<String, dynamic>);
  }

  Future<Ride> get(int id) async => _ride(await _api.get('/rides/$id'));
  Future<Ride> cancel(int id, {String reason = ''}) async =>
      _ride(await _api.post('/rides/$id/cancel', {'reason': reason}));

  // Driver actions.
  Future<Ride> accept(int id) async => _ride(await _api.post('/rides/$id/accept'));
  Future<Ride> start(int id) async => _ride(await _api.post('/rides/$id/start'));
  Future<Ride> complete(int id) async => _ride(await _api.post('/rides/$id/complete'));

  Ride _ride(Map<String, dynamic> res) => Ride.fromJson(res['ride'] as Map<String, dynamic>);
}
