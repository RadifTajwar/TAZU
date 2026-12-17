import 'api/api_client.dart';
import 'api/documents_api.dart';
import 'api/driver_api.dart';
import 'api/trips_api.dart';
import 'auth/auth_controller.dart';
import 'auth/token_storage.dart';
import 'config/env.dart';
import 'inbox/inbox.dart';
import 'location/location_service.dart';
import 'models/user.dart';
import 'push/push_service.dart';
import 'realtime/realtime_client.dart';
import 'settings/app_settings.dart';

/// Everything an app needs, built once in `main()` and passed down.
/// Swap for a DI / state-management library (Riverpod, Bloc, get_it) as the apps grow.
class TazuServices {
  TazuServices._(
    this.api,
    this.auth,
    this.trips,
    this.driver,
    this.documents,
    this.realtime,
    this.push,
    this.location,
    this.settings,
    this.inbox,
  );

  /// [baseUrl], [tokens], [location] and [settings] are for tests: another API server, a token store in memory,
  /// a fake GPS, settings that are not saved.
  factory TazuServices.create(
    UserRole role, {
    String? baseUrl,
    TokenStorage? tokens,
    LocationService? location,
    AppSettings? settings,
  }) {
    tokens ??= TokenStorage(key: 'tazu.${role.name}.jwt');
    final api = ApiClient(tokens: tokens, baseUrl: baseUrl);
    final realtime = RealtimeClient(url: baseUrl == null ? null : Env.wsUrlFor(baseUrl));
    return TazuServices._(
      api,
      AuthController(role: role, tokens: tokens, api: api),
      TripsApi(api),
      DriverApi(api),
      DocumentsApi(api),
      realtime,
      PushService(),
      location ?? LocationService(),
      settings ?? (baseUrl == null ? AppSettings(prefix: 'tazu.${role.name}') : AppSettings.memory()),
      Inbox(role, realtime),
    );
  }

  final ApiClient api;
  final AuthController auth;
  final TripsApi trips;
  final DriverApi driver;
  final DocumentsApi documents;
  final RealtimeClient realtime;
  final PushService push;
  final LocationService location;

  /// Night mode and other preferences.
  final AppSettings settings;

  /// Notifications shown in the Inbox tab.
  final Inbox inbox;

  /// Call after sign-in: opens the WebSocket and registers for push.
  Future<void> onSignedIn() async {
    realtime.connect(auth.token!);
    await push.init(onTarget: (target) => auth.registerPushToken(target).catchError((_) {}));
  }

  Future<void> onSignedOut() {
    inbox.clear();
    return realtime.disconnect();
  }
}
