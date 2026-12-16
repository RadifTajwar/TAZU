import '../models/geo_point.dart';

/// Build-time configuration, passed with `--dart-define` or `--dart-define-from-file`.
///
///   flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8080
class Env {
  const Env._();

  /// Defaults to the host machine as seen from the Android emulator.
  /// Use http://localhost:8080 for the iOS simulator.
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8080');

  /// WebSocket URL derived from [apiBaseUrl] (http -> ws, https -> wss).
  static Uri get wsUrl => wsUrlFor(apiBaseUrl);

  static Uri wsUrlFor(String apiBaseUrl) {
    final base = Uri.parse(apiBaseUrl);
    return base.replace(scheme: base.scheme == 'https' ? 'wss' : 'ws', path: '/ws');
  }
}

/// Map center used before the device location is known (Dhaka). Change to your launch city.
const kDefaultMapCenter = GeoPoint(23.8103, 90.4125);
