import 'api/api_client.dart';
import 'api/driver_api.dart';
import 'api/trips_api.dart';
import 'auth/auth_controller.dart';
import 'auth/token_storage.dart';
import 'config/env.dart';
import 'location/location_service.dart';
import 'models/user.dart';
import 'push/push_service.dart';
import 'realtime/realtime_client.dart';

/// Everything an app needs, built once in `main()` and passed down.
/// Swap for a DI / state-management library (Riverpod, Bloc, get_it) as the apps grow.
class TazuServices {
  TazuServices._(this.api, this.auth, this.trips, this.driver, this.realtime, this.push, this.location);

  /// [baseUrl] and [tokens] are for tests: another API server, and a token store in memory.
  factory TazuServices.create(UserRole role, {String? baseUrl, TokenStorage? tokens}) {
    tokens ??= TokenStorage(key: 'tazu.${role.name}.jwt');
    final api = ApiClient(tokens: tokens, baseUrl: baseUrl);
    return TazuServices._(
      api,
      AuthController(role: role, tokens: tokens, api: api),
      TripsApi(api),
      DriverApi(api),
      RealtimeClient(url: baseUrl == null ? null : Env.wsUrlFor(baseUrl)),
      PushService(),
      LocationService(),
    );
  }

  final ApiClient api;
  final AuthController auth;
  final TripsApi trips;
  final DriverApi driver;
  final RealtimeClient realtime;
  final PushService push;
  final LocationService location;

  /// Call after sign-in: opens the WebSocket and registers for push.
  Future<void> onSignedIn() async {
    realtime.connect(auth.token!);
    await push.init(onTarget: (target) => auth.registerPushToken(target).catchError((_) {}));
  }

  Future<void> onSignedOut() => realtime.disconnect();
}
