# tazu_core

Shared code for the rider and driver apps:

| Folder | What's in it |
| --- | --- |
| `config/` | `Env`: API base URL from `--dart-define` |
| `models/` | `User`, `Person`, `Vehicle`, `Trip`, `Stop`, `TripMatch`, `JoinRequest`, `GeoPoint` |
| `api/` | `ApiClient` (Dio + bearer token) and typed APIs: auth (with registration), trips (trips, bids, quotes), driver |
| `auth/` | `TokenStorage` (secure storage) and `AuthController` (sign in, then register new numbers) |
| `realtime/` | `RealtimeClient`: WebSocket with auto-reconnect |
| `push/` | `PushService`: FCM placeholder |
| `location/` | `LocationService`: GPS permission, current position, stream |
| `maps/` | `TazuMap`: Google Maps behind TAZU types (pins, route lines, fit to points) |
| `theme/` | `TazuTheme` |
| `widgets/` | `PhoneLoginScreen`, `RegisterScreen`, `SessionGate` (splash / login / sign-up / home), `RouteSummary` |
| `format.dart` | Money (whole taka), distance and time formatting |
| `services.dart` | `TazuServices`: builds and holds all of the above for an app |

Import everything with `import 'package:tazu_core/tazu_core.dart';`.
