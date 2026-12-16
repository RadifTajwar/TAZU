import '../models/geo_point.dart';
import 'api_client.dart';

class DriverApi {
  DriverApi(this._api);

  final ApiClient _api;

  Future<void> goOnline(GeoPoint at) => _api.post('/drivers/me/online', at.toJson());
  Future<void> goOffline() => _api.post('/drivers/me/offline');

  /// HTTP fallback; prefer [RealtimeClient.sendLocation] while connected.
  Future<void> updateLocation(GeoPoint at, {double heading = 0}) =>
      _api.post('/drivers/me/location', {...at.toJson(), 'heading': heading});
}
